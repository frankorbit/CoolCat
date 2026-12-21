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
    private weak var window: ArcadeCardPanel?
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
        if showing { window?.dismiss() }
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
        window = nil
    }
    func sync(_ battle: BattleState) {
        guard let id = cloud.user?.id, let data = battle.lottery else { if uid != nil { reset() }; return }
        if uid != id { reset(); uid = id }
        apply(data, balance:battle.fish, now:battle.now)
    }
    private func apply(_ data: FishLottery, balance: Int, now: Double) {
        guard now >= latest, let uid else { return }
        latest = now
        let reveal = showing && letter == nil && !history && state?.ticket != nil
            ? data.letters.first { $0.day == state?.day && $0.seen == 0 } : nil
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
        if let reveal { open(reveal) }
        let key = "CoolCat.Lottery.notified.\(uid)"
        let defaults = UserDefaults.standard
        if let newest = data.letters.first(where: { $0.seen == 0 }), newest.day > defaults.integer(forKey:key) {
            defaults.set(newest.day,forKey:key)
            if reveal == nil && defaults.object(forKey:"CoolCat.Lottery.alert") as? Bool != false {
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
    private var showing: Bool { window?.isVisible == true && window?.contentView is NSHostingView<LotteryView> }
    func show(_ item: FishLottery.Letter? = nil, in panel: ArcadeCardPanel, returning: @escaping () -> Void) {
        window = panel
        history = false
        letter = nil
        if !busy && !checking { message = "" }
        if let item { open(item) }
        panel.present(LotteryView(model:self,cloud:cloud),title:"鱼干彩票",returning:returning)
        cloud.refresh()
    }
    func goBack() {
        if letter != nil && history { letter = nil; return }
        if history { history = false; return }
        window?.returnToMenu()
    }
    func openShop() { window?.dismiss(); shop?() }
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

    @State private var happy = false
    private var inHistory: Bool { model.history && model.letter == nil }
    private var detail: String {
        if !cloud.connected { return "离线中 · 仅显示上次同步的记录" }
        if !model.message.isEmpty { return model.message }
        if model.letter != nil { return "奖金自动入账 · 回看不重复结算" }
        if inHistory { return "点开票根，回看开奖" }
        if let data = model.state, data.unread > 0 { return "有 \(data.unread) 封开奖信待拆  ·  查看票根 ›" }
        if let previous = model.state?.previous { return "上期 \(previous)  ·  每日一张，购后不可改号" }
        return "每日限购一张 · 购后不可改号"
    }
    private func switchPage() {
        model.history = model.letter == nil && !model.history
        model.letter = nil
        if !model.checking { model.message = "" }
    }
    var body: some View {
        CardShell(title:inHistory ? "我的票根" : "鱼干彩票",
                  link:model.letter != nil || model.history ? "今日票" : "票根",
                  back:model.goBack, action:switchPage) {
            Image(nsImage:happy && model.letter != nil ? CardArt.happy : CardArt.kitten).frame(height:80,alignment:.top).zIndex(1).allowsHitTesting(false)
            VStack(spacing:0) {
                HStack {
                    Text(inHistory ? "往期开奖" : "\(LotteryController.date(model.letter?.day ?? model.state?.day ?? 0)) 期")
                        .font(.system(size:12,weight:.bold,design:.rounded))
                    Spacer()
                    Text(model.letter != nil ? "开奖信" : "小鱼干  \(model.fish) 条")
                        .font(.system(size:12,weight:.bold))
                }.padding(.horizontal,17).frame(height:42).background(Color.butter)
                if let letter = model.letter { LotteryDraw(letter:letter,happy:$happy).id(letter.day) }
                else if inHistory { history }
                else if let data = model.state { ticket(data) }
                else { Spacer(); Text("正在同步票根…"); Spacer() }
            }
            .frame(width:324,height:284,alignment:.top)
            .background(Color.cream).clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:18,style:.continuous).strokeBorder(Color.white.opacity(0.5),lineWidth:1.5))
            .shadow(color:Color.black.opacity(0.18),radius:1,y:4)
            Button(action:switchPage) {
                Text(detail).lineLimit(1).minimumScaleFactor(0.75).font(.system(size:12,weight:.medium))
                    .foregroundColor((model.state?.unread ?? 0) > 0 && model.letter == nil && !model.history ? .butter : .white.opacity(0.86))
                    .frame(width:324,height:36)
            }.disabled(model.letter != nil || model.history || !model.message.isEmpty || (model.state?.unread ?? 0) == 0)
        }
    }
    private var rule: some View {
        TicketRule().stroke(Color.cocoa.opacity(0.4),style:StrokeStyle(lineWidth:1,dash:[4,4]))
            .frame(height:1).padding(.horizontal,12)
            .overlay(HStack { Circle().frame(width:13).offset(x:-6); Spacer(); Circle().frame(width:13).offset(x:6) }.foregroundColor(.night).frame(height:13))
    }
    private var history: some View {
        ScrollView {
            VStack(spacing:0) {
                if model.letters.isEmpty {
                    Image(systemName:"ticket").font(.system(size:32)).padding(.top,76)
                    Text("还没有开过奖的票根").padding(.top,10)
                }
                ForEach(model.letters) { item in
                    Button(action:{model.open(item)}) {
                        HStack(spacing:9) {
                            Circle().fill(item.seen == 0 ? Color.berry : .clear).frame(width:7,height:7)
                            Text(LotteryController.date(item.day))
                            Spacer()
                            Text(item.number).font(.system(size:18,weight:.heavy,design:.rounded)).tracking(2)
                            Spacer()
                            Text(item.seen == 0 ? "拆信" : item.hits == 0 ? "未中奖" : "+\(item.prize) 条")
                                .foregroundColor(item.seen == 0 || item.hits > 0 ? .berry : .cocoa)
                            Image(systemName:"chevron.right").font(.system(size:11))
                        }.padding(.horizontal,16).frame(height:54).contentShape(Rectangle())
                    }.disabled(model.busy)
                    rule
                }
                if model.more { Button("更早的票根",action:model.loadMore).padding().disabled(model.busy || !cloud.connected) }
            }
        }
    }
    private func ticket(_ data: FishLottery) -> some View {
        let locked = model.busy || model.checking || !data.sales || !cloud.connected
        return VStack(spacing:0) {
            HStack {
                Text(data.ticket == nil ? "选择三位号码" : "我的号码")
                Spacer()
                Text("次日 00:00 开奖 · 北京时间").font(.system(size:11,weight:.medium)).foregroundColor(.cocoa)
            }.padding(.horizontal,20).frame(height:39)
            if let number = data.ticket {
                HStack(spacing:10) {
                    ForEach(Array(number.enumerated()),id:\.offset) { _, digit in
                        Text(String(digit)).font(.system(size:34,weight:.heavy,design:.rounded))
                            .frame(width:52,height:52).background(Color.white).cornerRadius(11)
                            .overlay(RoundedRectangle(cornerRadius:11).stroke(Color.butter,lineWidth:2))
                    }
                }
            } else {
                HStack(spacing:9) {
                    TextField("请输入号码",text:$model.draft)
                        .textFieldStyle(PlainTextFieldStyle()).multilineTextAlignment(.center)
                        .font(.system(size:model.draft.isEmpty ? 16 : 33,weight:.bold,design:.rounded))
                        .frame(width:191,height:52).background(Color.white).cornerRadius(12)
                        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Color.butter,lineWidth:2).allowsHitTesting(false))
                        .disabled(locked)
                        .onChange(of:model.draft) { value in
                            if !model.busy && !model.checking {
                                model.message = value.isEmpty || LotteryController.valid(value) ? "" : "请输入 3 位半角数字"
                            }
                        }
                    Button(action:{model.draft = String(format:"%03d",Int.random(in:0...999))}) {
                        HStack(spacing:6) { Image(systemName:"shuffle"); Text("机选") }
                            .frame(width:84,height:52).background(Color.butter.opacity(0.43)).cornerRadius(12)
                    }.disabled(locked)
                }
            }
            Text("同一位置数字相同即命中，按最高档发奖")
                .font(.system(size:11,weight:.medium)).foregroundColor(.cocoa).frame(height:31)
            rule
            HStack(spacing:0) {
                ForEach(1...3,id:\.self) { n in
                    if n > 1 { Divider().frame(height:29) }
                    VStack(spacing:3) {
                        Text("中 \(n) 位").font(.system(size:11)).foregroundColor(.cocoa)
                        Text("\([0,2,5,20][n]) 条").font(.system(size:17,weight:.heavy,design:.rounded))
                            .foregroundColor(n == 3 ? .berry : .plum)
                    }.frame(width:92)
                }
            }.frame(height:59)
            if data.ticket != nil {
                Text("✓  已购票  ·  开奖后查收邮件").foregroundColor(Color(red:0.09,green:0.34,blue:0.26))
                    .frame(width:284,height:42).background(Color(red:0.79,green:0.94,blue:0.84)).cornerRadius(12)
            } else if !data.sales { action("暂停售票",true) {} }
            else if model.fish < 1 { action("鱼干不足  ·  去商店",!cloud.connected,model.openShop) }
            else {
                action(model.busy ? "提交中…" : model.checking ? "正在核对订单…" : "确认购买  ·  1 条小鱼干",
                       !model.canBuy,model.buy)
            }
        }.frame(maxHeight:.infinity,alignment:.top)
    }
    private func action(_ title:String,_ disabled:Bool,_ run:@escaping () -> Void) -> some View {
        Button(action:run) {
            Text(title).font(.system(size:15,weight:.bold)).frame(width:284,height:42)
                .background(disabled ? Color.plum.opacity(0.09) : .butter).cornerRadius(12)
                .background(RoundedRectangle(cornerRadius:12).fill(disabled ? Color.clear : .orange).offset(y:3))
        }.disabled(disabled)
    }
}

/// Animate the already-settled server ticket. No purchase, credit or read on replay.
struct LotteryDraw: View {
    let letter: FishLottery.Letter
    @Binding var happy: Bool
    @State private var time = 0.0
    @State private var timer: Timer?
    @Environment(\.accessibilityReduceMotion) private var reduced
    static let finish = 2.24
    static let duration = 3.42

    private func stop() {
        timer?.invalidate()
        timer = nil
    }
    private func skip() { stop(); time = Self.duration }
    private func play() {
        stop()
        if reduced { skip(); return }
        time = 0
        let start = CACurrentMediaTime()
        let tick = Timer(timeInterval:1/60,repeats:true) { _ in
            time = min(Self.duration,CACurrentMediaTime()-start)
            if time >= Self.duration { stop() }
        }
        timer = tick
        RunLoop.main.add(tick,forMode:.common)
    }
    var body: some View {
        DrawFrame(letter:letter,time:time,control:time < Self.finish ? skip : play)
            .onAppear(perform:play)
            .onDisappear { stop(); happy = false }
            .onChange(of:time >= Self.finish) { happy = $0 && letter.hits > 0 }
            .onChange(of:reduced) { if $0 { skip() } }
    }
}

struct DrawFrame: View {
    let letter: FishLottery.Letter
    let time: Double
    let control: () -> Void
    private var revealed: Bool { time >= LotteryDraw.finish }
    private var won: Bool { letter.hits > 0 }
    private func reel(_ index:Int, _ digit:Int, _ hit:Bool) -> some View {
        let duration = 1.1 + 0.45*Double(index)
        let t = min(1,time/duration)
        let distance = Double(15+index*5)
        let travel = distance * pow(1-t,2)
        let position = Double(digit+30)-travel
        let settle = min(1,max(0,(time-duration)/0.21))
        let bounce = sin(.pi*settle)*(1-settle)
        let baseline = CGFloat((position-floor(position))*57 + 7*bounce)
        let center = Int(position)
        return ZStack {
            RoundedRectangle(cornerRadius:12).fill(revealed && hit ? Color.butter : .cream)
            Group {
                Text(String((center+9)%10)).offset(y:baseline+57)
                Text(String(center%10)).offset(y:baseline)
                Text(String((center+1)%10)).offset(y:baseline-57)
            }.font(.system(size:40,weight:.heavy,design:.rounded))
            LinearGradient(gradient:Gradient(colors:[.plum.opacity(0.18),.clear,.clear,.plum.opacity(0.12)]),
                           startPoint:.top,endPoint:.bottom)
        }
        .frame(width:62,height:62).clipShape(RoundedRectangle(cornerRadius:12))
        .scaleEffect(1+0.07*bounce)
    }
    var body: some View {
        VStack(spacing:0) {
            Text(revealed ? "本期开奖号码" : "正在开奖…").foregroundColor(.cocoa).frame(height:32)
            HStack(spacing:10) {
                ForEach(Array(letter.draw.enumerated()),id:\.offset) { i, token in
                    reel(i,token.wholeNumberValue ?? 0,letter.number.dropFirst(i).first == token)
                }
            }
            .padding(9).background(Color.night).cornerRadius(19)
            .overlay(RoundedRectangle(cornerRadius:19).strokeBorder(Color.butter,lineWidth:2))
            HStack(spacing:9) {
                Text("我的号码").foregroundColor(.cocoa)
                ForEach(Array(letter.number.enumerated()),id:\.offset) { i, token in
                    let hit = revealed && letter.draw.dropFirst(i).first == token
                    Text(String(token)).font(.system(size:17,weight:.heavy,design:.rounded))
                        .frame(width:25,height:25).background(hit ? Color.butter : .white).cornerRadius(7)
                }
            }.frame(height:44)
            Text(!revealed ? "等待号码落定" : won ? "命中 \(letter.hits) 位  ·  +\(letter.prize) 条小鱼干" : "本期未中奖")
                .font(.system(size:19,weight:.heavy)).foregroundColor(revealed && won ? .berry : .plum)
                .scaleEffect(revealed ? 1 + 0.08*sin(.pi*min(1,(time-LotteryDraw.finish)/0.24)) : 1)
                .frame(height:32)
            Button(action:control) {
                HStack(spacing:6) {
                    Image(systemName:revealed ? "arrow.clockwise" : "forward.fill")
                    Text(revealed ? "再看一次" : "跳过动画")
                }.frame(width:118,height:31).background(Color.butter.opacity(0.48)).clipShape(Capsule())
            }.padding(.top,7)
        }
        .frame(width:324,height:242,alignment:.top)
        .overlay(Group {
            if won && revealed && time < LotteryDraw.duration {
                Confetti(age:(time-LotteryDraw.finish)/(LotteryDraw.duration-LotteryDraw.finish))
            }
        }.allowsHitTesting(false))
        .clipped()
    }
}

private struct Confetti: View {
    let age: Double
    var body: some View {
        ZStack {
            ForEach(0..<28,id:\.self) { i in
                let side = i%2 == 0 ? 1.0 : -1.0
                let spread = sin(Double(i)*19.17)
                let x = side*(141.0 + spread*15.0 - 14.0*sin(age * .pi))
                let speed = 415.0 + 94.0*cos(Double(i)*5.37)
                let y = 71.0+spread*20.0-age*speed+436.0*age*age
                RoundedRectangle(cornerRadius:1.2)
                    .fill([Color.berry,.orange,.purple,.pink,.green][i%5])
                    .frame(width:4,height:8)
                    .rotationEffect(.degrees(Double(i*43)+age*480))
                    .offset(x:x,y:y)
                    .opacity(min(1,min(age*12,4*(1-age))))
            }
        }
    }
}
