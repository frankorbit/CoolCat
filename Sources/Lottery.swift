import AppKit
import SwiftUI

final class LotteryController: NSObject, ObservableObject {
    private struct Response: Decodable {
        let lottery: FishLottery
        let fish: Int
        let now: Double
    }
    private struct Order: Codable {
        let day: Int
        let number, event: String
    }
    let cloud: CloudVisitClient
    var notice: ((String) -> Void)?
    var shop: (() -> Void)?
    var back: (() -> Void)?
    @Published private(set) var state: FishLottery?
    @Published private(set) var fish = 0
    @Published private(set) var busy = false
    @Published private(set) var checking = false
    @Published private(set) var older = [FishLottery.Letter]()
    @Published private(set) var more = false
    @Published var draft = ""
    @Published var message = ""
    @Published var letter: FishLottery.Letter?
    @Published var history = false
    private var uid: Int?
    private var latest = 0.0
    private var window: NSPanel?
    private var pendingKey: String { "CoolCat.Lottery.order.\(uid ?? 0)" }
    private var order: Order? {
        get { UserDefaults.standard.data(forKey:pendingKey).flatMap { try? JSONDecoder().decode(Order.self,from:$0) } }
        set {
            if let newValue { UserDefaults.standard.set(try? JSONEncoder().encode(newValue),forKey:pendingKey) }
            else { UserDefaults.standard.removeObject(forKey:pendingKey) }
        }
    }
    init(_ cloud: CloudVisitClient) { self.cloud = cloud }
    static func valid(_ number: String) -> Bool {
        number.utf8.count == 3 && number.utf8.allSatisfy { (48...57).contains($0) }
    }
    static func date(_ day: Int) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier:"en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT:0)
        f.dateFormat = "yyyy.MM.dd"
        return f.string(from: Date(timeIntervalSince1970:Double(day)*86400))
    }
    func reset() {
        window?.orderOut(nil)
        uid = nil
        latest = 0
        fish = 0
        state = nil
        letter = nil
        history = false
        busy = false
        checking = false
        more = false
        older = []
        message = ""
        draft = ""
        back = nil
    }
    func sync(_ battle: BattleState) {
        guard let id = cloud.user?.id, let data = battle.lottery else { if uid != nil { reset() }; return }
        if uid != id { reset(); uid = id }
        apply(data, balance:battle.fish, now:battle.now)
    }
    private func apply(_ data: FishLottery, balance: Int, now: Double) {
        guard now >= latest, let uid else { return }
        latest = now
        if data.day != state?.day {
            if state != nil { message = "已换期，请重新选号" }
            draft = ""
            older = []
        }
        if let pending = order {
            if pending.day != data.day || data.ticket != nil { order = nil }
            else if draft.isEmpty { draft = pending.number }
        }
        if data.ticket != nil && state?.ticket == nil { message = "" }
        if checking {
            checking = false
            message = data.ticket == nil && order != nil ? "尚未查到订单，可重新确认" : ""
        }
        if fish != balance { fish = balance }
        if state != data {
            state = data
            if older.isEmpty { more = data.more }
        }
        let key = "CoolCat.Lottery.notified.\(uid)"
        let defaults = UserDefaults.standard
        if let newest = data.letters.first(where: { $0.seen == 0 }), newest.day > defaults.integer(forKey:key) {
            defaults.set(newest.day,forKey:key)
            if defaults.object(forKey:"CoolCat.Lottery.alert") as? Bool != false {
                notice?("鱼干彩票开奖啦，去邮件查看结果")
            }
        }
    }
    var canBuy: Bool {
        guard let state, state.sales, state.ticket == nil, fish > 0, !busy, !checking, cloud.connected else { return false }
        return Self.valid(draft)
    }
    func buy() {
        guard canBuy, let state else { return }
        let saved = order
        let id = saved.flatMap { $0.day == state.day && $0.number == draft ? $0.event : nil } ??
            UUID().uuidString.lowercased().replacingOccurrences(of:"-",with:"")
        order = Order(day:state.day,number:draft,event:id)
        submit(["action":"buy","day":state.day,"number":draft,"event":id])
    }
    func open(_ item: FishLottery.Letter) {
        letter = item
        if item.seen == 0 && cloud.connected && !busy { submit(["action":"read","day":item.day]) }
    }
    var letters: [FishLottery.Letter] { (state?.letters ?? []) + older }
    func loadMore() {
        guard more, !busy, let last = letters.last else { return }
        submit(["action":"history","before":last.day])
    }
    private func submit(_ fields: [String:Any]) {
        busy = true
        message = ""
        var payload = fields
        payload["op"] = "lottery"
        cloud.battleCommand(payload) { [weak self, uid] result in
            guard let self, self.uid == uid else { return }
            self.busy = false
            do {
                let data = try result.get()
                if fields["before"] != nil {
                    let page = try JSONDecoder().decode(FishLottery.Page.self,from:data)
                    guard self.letters.last?.day == fields["before"] as? Int else { return }
                    self.older += page.letters
                    self.more = page.more
                } else {
                    let reply = try JSONDecoder().decode(Response.self,from:data)
                    self.apply(reply.lottery,balance:reply.fish,now:reply.now)
                    if fields["action"] as? String == "read", let day = fields["day"] as? Int,
                       let i = self.older.firstIndex(where: { $0.day == day }) {
                        let old = self.older[i]
                        self.older[i] = .init(day:day,hits:old.hits,prize:old.prize,seen:1,number:old.number,draw:old.draw)
                    }
                }
            } catch {
                let e = error as NSError
                if fields["event"] != nil && !(e.domain == "CoolCat.Cloud" && (400...499).contains(e.code)) {
                    self.checking = true
                    self.message = "正在核对订单，请稍候"
                    self.cloud.refresh()
                } else { self.message = e.localizedDescription }
            }
        }
    }
    func show(_ item: FishLottery.Letter? = nil, returning: @escaping () -> Void) {
        back = returning
        history = false
        letter = nil
        if !busy && !checking { message = "" }
        if let item { open(item) }
        if window == nil {
            let panel = NSPanel(contentRect:NSRect(x:0,y:0,width:356,height:456),
                                styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
            panel.isReleasedWhenClosed = false
            panel.isFloatingPanel = true
            panel.hidesOnDeactivate = false
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isMovableByWindowBackground = true
            panel.title = "鱼干彩票"
            panel.contentView = NSHostingView(rootView: LotteryView(model:self,cloud:cloud))
            panel.center()
            window = panel
        }
        NSApp.activate(ignoringOtherApps:true)
        window?.makeKeyAndOrderFront(nil)
        cloud.refresh()
    }
    func goBack() {
        if letter != nil && history { letter = nil; return }
        if history { history = false; return }
        window?.orderOut(nil)
        back?()
    }
    func openShop() { window?.orderOut(nil); shop?() }
}

private struct TicketRule: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to:CGPoint(x:0,y:rect.midY))
        p.addLine(to:CGPoint(x:rect.width,y:rect.midY))
        return p
    }
}

struct LotteryView: View {
    @ObservedObject var model: LotteryController
    @ObservedObject var cloud: CloudVisitClient
    private let ink = Color(red:0.25,green:0.15,blue:0.11)
    private let subtle = Color(red:0.48,green:0.34,blue:0.24)
    private let gold = Color(red:1,green:0.78,blue:0.29)
    private let mint = Color(red:0.63,green:0.9,blue:0.78)
    private let paper = Color(red:1,green:0.95,blue:0.84)
    private var detail: String {
        if !cloud.connected { return "离线中 · 仅显示上次同步的记录" }
        if !model.message.isEmpty { return model.message }
        if let letter = model.letter { return letter.hits > 0 ? "奖金自动入账，无需领取" : "本期已结算" }
        if model.history { return "点击票根查看开奖信" }
        if let previous = model.state?.previous { return "上期开奖号码   \(previous)" }
        return "每天限购一张"
    }
    var body: some View {
        VStack(spacing:13) {
            HStack {
                Button(action:model.goBack) { Label("返回",systemImage:"chevron.left") }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Image(systemName:"ticket.fill").rotationEffect(.degrees(-15))
                Text("鱼干彩票").font(.system(size:19,weight:.heavy))
                Spacer()
                Button(model.letter != nil ? "今日票 ›" : "往期 ›") {
                    model.history = model.letter == nil
                    model.letter = nil
                }.disabled(model.history && model.letter == nil)
            }.padding(.horizontal,4)
            VStack(spacing:0) {
                HStack {
                    Text(model.history && model.letter == nil ? "我的票根" :
                         "\(LotteryController.date(model.letter?.day ?? model.state?.day ?? 0)) 期")
                    Spacer()
                    Text("余额  \(model.fish) 条").font(.system(size:13,weight:.bold,design:.rounded))
                }.padding(.horizontal,16).frame(height:44).background(gold)
                if let letter = model.letter { result(letter) }
                else if model.history { history }
                else if let data = model.state { ticket(data) }
                else { Spacer(); Text("正在同步票根…"); Spacer() }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(Color(red:1,green:0.99,blue:0.95))
            .clipShape(RoundedRectangle(cornerRadius:17))
            .overlay(RoundedRectangle(cornerRadius:17).stroke(ink,lineWidth:2))
            .shadow(color:ink.opacity(0.16),radius:0,x:0,y:4)
            Text(detail).lineLimit(1).minimumScaleFactor(0.8).foregroundColor(subtle).frame(height:18)
        }
        .font(.system(size:13,weight:.semibold)).foregroundColor(ink)
        .buttonStyle(PlainButtonStyle()).padding(.horizontal,18).padding(.top,31).padding(.bottom,15)
        .frame(width:356,height:456).background(paper).environment(\.colorScheme,.light)
    }
    private var rule: some View {
        TicketRule().stroke(subtle.opacity(0.45),style:StrokeStyle(lineWidth:1,dash:[4,4]))
            .frame(height:1).padding(.horizontal,14)
    }
    private func digits(_ number:String, matching:String? = nil) -> some View {
        HStack(spacing:9) {
            ForEach(Array(number.enumerated()),id:\.offset) { idx, char in
                let hit = matching.map { Array($0).indices.contains(idx) && Array($0)[idx] == char } ?? false
                Text(String(char)).font(.system(size:31,weight:.heavy,design:.rounded))
                    .frame(width:48,height:49).background(hit ? mint : paper)
                    .cornerRadius(10).overlay(RoundedRectangle(cornerRadius:10).stroke(hit ? ink : gold,lineWidth:1.5))
            }
        }
    }
    private func result(_ letter: FishLottery.Letter) -> some View {
        VStack(spacing:11) {
            Text("开奖号码").foregroundColor(subtle)
            digits(letter.draw,matching:letter.number)
            Text("我的号码").foregroundColor(subtle)
            digits(letter.number,matching:letter.draw)
            rule
            Text(letter.hits == 0 ? "本期未中奖" : "命中 \(letter.hits) 位  ·  已到账 \(letter.prize) 条")
                .font(.system(size:17,weight:.bold))
        }.frame(maxHeight:.infinity)
    }
    private var history: some View {
        ScrollView {
            VStack(spacing:0) {
                if model.letters.isEmpty { Text("暂无已开奖的票根").padding(.top,100) }
                ForEach(model.letters) { item in
                    Button(action:{model.open(item)}) {
                        HStack {
                            Circle().fill(item.seen == 0 ? gold : Color.clear).frame(width:7,height:7)
                            Text(LotteryController.date(item.day))
                            Spacer()
                            Text(item.number).font(.system(size:17,weight:.bold,design:.monospaced))
                            Spacer()
                            Text(item.hits == 0 ? "未中奖" : "+\(item.prize) 条").foregroundColor(subtle)
                            Image(systemName:"chevron.right")
                        }.padding(13).contentShape(Rectangle())
                    }.disabled(model.busy)
                    rule
                }
                if model.more { Button("更早的票根",action:model.loadMore).padding().disabled(model.busy || !cloud.connected) }
            }
        }
    }
    private func ticket(_ data:FishLottery) -> some View {
        VStack(spacing:12) {
            Text(data.ticket == nil ? "输入三位数字  ·  000 至 999" : "已购票  ·  我的号码")
                .foregroundColor(subtle)
            if let number = data.ticket { digits(number) }
            else {
                TextField("000",text:$model.draft)
                    .textFieldStyle(PlainTextFieldStyle()).multilineTextAlignment(.center)
                    .font(.system(size:32,weight:.bold,design:.monospaced))
                    .frame(width:170,height:49).background(paper).cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius:10).stroke(gold,lineWidth:2).allowsHitTesting(false))
                    .disabled(model.busy || model.checking || !data.sales || !cloud.connected)
                    .onChange(of:model.draft) { value in
                        if !model.busy && !model.checking {
                            model.message = value.isEmpty || LotteryController.valid(value) ? "" : "请输入 3 位半角数字"
                        }
                    }
            }
            Text("\(LotteryController.date(data.day+1))  00:00 开奖 · 北京时间").font(.system(size:12))
            rule
            HStack(spacing:32) {
                ForEach(1...3,id:\.self) { n in
                    VStack(spacing:4) {
                        Text("中 \(n) 位").foregroundColor(subtle)
                        Text("\([0,2,5,20][n]) 条").font(.system(size:17,weight:.heavy))
                    }
                }
            }
            Text("每天一张，购后不可改号，同位同数取最高奖").font(.system(size:11)).foregroundColor(subtle)
            if data.ticket != nil {
                Text("已扣 1 条  ·  开奖后请查收邮件").font(.system(size:15,weight:.bold))
                    .frame(width:276,height:40).background(mint).cornerRadius(12)
            }
            else if !data.sales { action("暂停售票",true,paper) {} }
            else if model.fish < 1 { action("鱼干不足  ·  去商店",!cloud.connected,gold,model.openShop) }
            else {
                action(model.busy ? "提交中…" : model.checking ? "正在核对订单…" : "确认购买  ·  1 条小鱼干",
                       !model.canBuy, model.canBuy ? gold : paper, model.buy)
            }
        }.frame(maxHeight:.infinity)
    }
    private func action(_ title:String,_ disabled:Bool,_ color:Color,_ run:@escaping () -> Void) -> some View {
        Button(action:run) {
            Text(title).font(.system(size:15,weight:.bold)).frame(width:276,height:40)
                .background(color).cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius:12).stroke(disabled ? subtle.opacity(0.35) : ink,lineWidth:1.5))
        }.disabled(disabled)
    }
}
