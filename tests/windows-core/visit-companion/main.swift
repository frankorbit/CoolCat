import AppKit
import Network

// tests/windows-core/visit-companion 的 Swift 那一半：真的 Sources/VisitCompanion*.swift，接上假网络（VisitNetworkStub.swift）
// 和假时钟（下面的 CACurrentMediaTime 遮住 QuartzCore 的），跑和 main.cpp 一模一样的一串调用，打印一模一样格式的结果。
// 和全部 Sources 一起编（除了 app 入口 main.swift 和 VisitNetwork.swift）；CatRoam.swift 去掉 isHome / pos / surfaceID 的
// private(set)，好把客人猫直接摆在地上（不跑漫游：两边的随机数不一样）。

var fakeNow: CFTimeInterval = 1000
/// 假时钟：同一个模块里的声明遮住 QuartzCore 的 CACurrentMediaTime，VisitCompanion 里的超时、拴绳、打架都按它算
func CACurrentMediaTime() -> CFTimeInterval { fakeNow }

func f1(_ value: Double) -> String { String(format: "%.1f", value) }
func f1(_ value: CGFloat) -> String { String(format: "%.1f", Double(value)) }
func opt(_ value: String?) -> String { value ?? "nil" }
func flag(_ value: Bool) -> String { value ? "1" : "0" }
func line(_ text: String) { print(text) }

var busyNow: VisitBusyReason?

func tripStateName(_ state: VisitCompanion.TripState) -> String {
    switch state {
    case .knocking: return "knocking"
    case .going: return "going"
    case .away: return "away"
    case .snatched: return "snatched"
    }
}

func injuryList(_ set: Set<FightInjury>) -> String {
    let raw = set.map(\.rawValue).sorted()
    return raw.isEmpty ? "-" : raw.joined(separator: ",")
}

func state(_ c: VisitCompanion, _ tag: String) {
    line("== " + tag)
    if let trip = c.trip {
        line("trip \(tripStateName(trip.state)) host=\(trip.hostName) letter=\(opt(trip.letter))"
             + " style=\(trip.noteStyle?.rawValue ?? "nil") answering=\(flag(trip.answering))"
             + " read=\(flag(trip.letterRead)) leashedUntil=\(trip.leashedUntil.map { f1($0) } ?? "nil")"
             + " unleashed=\(flag(trip.unleashed)) events=\(trip.eventCount)"
             + " last=\(trip.lastEvent?.rawValue ?? "nil")"
             + " fight=\(trip.fightResult.map { flag($0) } ?? "nil") since=\(f1(trip.since))"
             + " extra=\(f1(trip.extraStay)) lines=\(trip.log.lines.count)")
    } else {
        line("trip none")
    }
    let knock = c.knocking
    line("out=\(flag(c.isOut)) exit=\(flag(c.exitEdge != nil)) carrying=\(flag(c.isCarryingLetter))"
         + " knocking=\(knock.map { "\($0.hostName)/\(flag($0.hasLetter))/\(flag($0.answering))" } ?? "nil")"
         + " leashedLeft=\(c.leashedLeft.map { f1($0) } ?? "nil")")
    line("pending=\(c.pendingGuests.count) knockReq=\(c.knockRequest?.guest.profile.displayName ?? "nil")"
         + " awaiting=\(c.awaitingKnock.count) incoming=\(c.incoming.count) visitors=\(c.visitors.count)")
    for v in c.visitors {
        line("visitor \(v.profile.displayName) leaving=\(flag(v.leaving)) letter=\(opt(v.letter))"
             + " style=\(v.noteStyle.rawValue) reply=\(opt(v.reply)) ack=\(flag(v.readAckSent))"
             + " bubble=\(flag(v.bubble != nil)) dismissed=\(flag(v.bubbleDismissed))"
             + " closed=\(flag(v.overlayClosed)) v=\(v.version)"
             + " reaction=\(v.reaction?.event.rawValue ?? "nil")"
             + " queued=\(v.queued?.rawValue ?? "nil")"
             + " leash=\(v.leash.map { f1($0.until) } ?? "nil") injuries=\(injuryList(v.injuries))"
             + " arrived=\(f1(v.arrived)) extra=\(f1(v.extraStay))")
    }
    var active = ""
    for info in c.activeVisitors {
        active += info.name + (info.note != nil ? "+note" : "") + (info.hasReplied ? "+replied" : "") + " "
    }
    line("active=" + active)
    let reply = c.homeReply.map { "\($0.hostName):\($0.text)" } ?? "nil"
    let note = c.tripNote.map {
        "\(opt($0.content.header))//\($0.content.text)//\(flag($0.home))//\(f1($0.duration))"
    } ?? "nil"
    line("homeReply=\(reply) tripNote=\(note) history=\(c.tripHistory.count)")
    var mail = ""
    for letter in c.mailbox.letters { mail += "\(letter.from):\(letter.text) " }
    line("mailbox=" + mail)
    var guests = ""
    for guest in c.notebook.recentGuests {
        guests += guest.name + "(" + guest.notes.joined(separator: ",") + ") "
    }
    line("notebook won=\(c.notebook.fightsWon) lost=\(c.notebook.fightsLost) guests=" + guests)
    line("myInjuries=\(injuryList(MyInjuries.shared.state.current(at: Date()))) fight="
         + (c.fight.map { flag($0.hostWins) } ?? "nil") + " fightRequest=\(flag(c.fightRequest != nil))"
         + " replying=\(flag(c.replyingToVisitorID != nil))")
}

func lookText(_ look: VisitorLook?) -> String {
    guard let look else { return "nil" }
    var effects = ""
    for effect in look.effects {
        switch effect {
        case .stars(let progress): effects += "stars(\(f1(progress)))"
        case .anger: effects += "anger"
        case .leash: effects += "leash"
        case .hackles: effects += "hackles"
        case .tear: effects += "tear"
        case .victory: effects += "victory"
        }
        effects += ";"
    }
    return "pose=\(look.pose) facing=\(f1(look.facing)) hidden=\(flag(look.hidden)) crouch=\(f1(look.crouch))"
        + " effects=" + effects
}

func printItems(_ tag: String, _ menu: NSMenu?) {
    guard let menu else {
        line(tag + " nil")
        return
    }
    for item in menu.items {
        line(tag + " " + (item.isSeparatorItem ? "---" : "\(item.title) [\(flag(item.isEnabled))]"))
    }
}

func guestProfile(_ name: String) -> CatProfile {
    CatProfile(name: name, breed: "大橘", coat: "orangeWhite", eye: "warmAmber", petID: nil, accessory: "none")
}

func incoming(_ c: VisitCompanion, _ label: String) -> VisitLink {
    let link = VisitLink(label: label)
    c.network.onIncoming?(link)
    return link
}

func advance(_ seconds: Double) {
    fakeNow += seconds
    line("-- t=" + f1(fakeNow))
}

/// 客人猫落了地（站在屏幕底边 x 处）：不跑漫游（随机数两边不一样），直接摆好
func ground(_ c: VisitCompanion, _ index: Int, _ x: CGFloat) {
    c.visitors[index].roam.isHome = false
    c.visitors[index].roam.pos = CGPoint(x: x, y: 0)
    c.visitors[index].roam.surfaceID = 0
}

func testWorld() -> RoamWorld {
    RoamWorld(floor: RoamSurface(id: 0, minX: 0, maxX: 1440, y: 0), windowTops: [], seat: .zero, homeRect: .zero,
              keyIdle: 0, userActive: false, mustStayHome: false, scale: 1, screenTop: 900)
}

/// 打架落下的伤是随机挑的（两边随机数不一样）：开打后换成定好的
func setFightInjuries(_ c: VisitCompanion, _ injuries: [FightInjury]) {
    guard let f = c.fight else { return }
    c.fight = VisitFight(visitorID: f.visitorID, start: f.start, hostWins: f.hostWins, injuries: injuries,
                         hostFeet: f.hostFeet, guestFeet: f.guestFeet)
}

func step(_ c: VisitCompanion, _ index: Int, _ world: RoamWorld) -> VisitorLook? {
    var visitor = c.visitors[index]
    let look = c.stepActions(&visitor, host: world, now: fakeNow, time: 0)
    c.visitors[index] = visitor
    return look
}

func run() {
    _ = NSApplication.shared
    let settings = CatSettings.shared
    settings.catName = "小黑"
    settings.visits = true
    settings.visitDoorMode = .open
    settings.visitNoteDefaultStyle = .envelope
    settings.autoVisitRandomNote = false
    settings.scale = 1

    let c = VisitCompanion()
    c.onNotice = { line("notice " + $0) }
    c.onTripNote = { line("tripnote " + $0) }
    c.onRequestReply = { info in
        line("requestReply \(info.name) note=\(opt(info.note)) replied=\(flag(info.hasReplied))")
    }
    c.busyReason = { busyNow }
    c.setEnabled(true, name: "小黑", door: .open)
    let endpoint = NWEndpointStub.endpoint
    c.network.peers = [
        VisitNetwork.Peer(id: "A1", name: "小王", endpoint: endpoint, version: 7, door: .open),
        VisitNetwork.Peer(id: "B2", name: "小李", endpoint: endpoint, version: 7, door: .closed),
        VisitNetwork.Peer(id: "C3", name: "老张", endpoint: endpoint, version: 1, door: .open),
        VisitNetwork.Peer(id: "D4", name: "小赵", endpoint: endpoint, version: 4, door: .closed)
    ]
    let wang = c.network.peers[0]
    let li = c.network.peers[1]
    let zhang = c.network.peers[2]
    state(c, "start")

    // MARK: 出门：敲门 → 来吧 → 出门 → 在对方家遇到的事 → 走了
    line("# G1 trip with events")
    line("visit=" + flag(c.visit(wang)))
    state(c, "knocking")
    c.trip!.link.deliver(.welcome)
    c.trip!.link.deliver(.welcome)
    state(c, "welcome")
    c.catWentAway()
    state(c, "away")
    advance(1)
    c.trip!.link.deliver(.happened(event: "hit"))
    advance(0.2)
    c.trip!.link.deliver(.happened(event: "bully"))
    advance(0.5)
    c.trip!.link.deliver(.happened(event: "bully"))
    advance(1)
    c.trip!.link.deliver(.happened(event: "feed"))
    advance(1)
    c.trip!.link.deliver(.happened(event: "leash", seconds: 120))
    state(c, "leashed")
    line("recall=" + flag(c.recall(byUser: true)))
    advance(1)
    c.trip!.link.deliver(.happened(event: "leash", seconds: 300))
    advance(1)
    c.trip!.link.deliver(.happened(event: "unleash"))
    c.trip!.link.deliver(.happened(event: "unleash"))
    c.trip!.link.deliver(.happened(event: "nope"))
    c.trip!.link.deliver(.read)
    c.trip!.link.deliver(.read)
    state(c, "after events")
    advance(1)
    c.trip!.link.deliver(.fought(won: false, injuries: ["blackEye", "bump", "blackEye", "x"]))
    c.trip!.link.deliver(.fought(won: true))
    state(c, "fought")
    c.trip!.link.deliver(.bye())
    flushLinks()
    state(c, "home")
    c.dismissTripNote()

    line("# G2 busy")
    line("visit=" + flag(c.visit(wang, letter: "  下午茶？\n", style: .urgent)))
    c.trip!.link.deliver(.busy(reason: "meeting"))
    state(c, "busy")
    line("visit=" + flag(c.visit(wang, letter: "hi")))
    c.trip!.link.deliver(.busy(reason: "whatever"))
    state(c, "busy unknown")

    line("# G3 closed door, answering, no answer")
    line("visit=" + flag(c.visit(li, letter: "你好")))
    c.trip!.link.deliver(.answering)
    c.trip!.link.deliver(.answering)
    state(c, "answering")
    advance(39)
    c.tick(now: fakeNow)
    state(c, "still answering")
    advance(2)
    c.tick(now: fakeNow)
    state(c, "no answer")

    line("# G4 old peer, knock timeout")
    line("visit=" + flag(c.visit(zhang, letter: "hi")))
    advance(9)
    c.tick(now: fakeNow)
    state(c, "knock timeout")

    line("# G5 going timeout")
    c.visit(wang)
    c.trip!.link.deliver(.welcome)
    advance(41)
    c.tick(now: fakeNow)
    flushLinks()
    state(c, "going timeout")

    line("# G6 away timeout")
    c.visit(wang)
    c.trip!.link.deliver(.welcome)
    c.catWentAway()
    c.trip!.link.deliver(.happened(event: "feed"))
    advance(211)
    c.tick(now: fakeNow)
    state(c, "away +211")
    advance(30)
    c.tick(now: fakeNow)
    flushLinks()
    state(c, "away timeout")
    c.dismissTripNote()

    line("# G7 leashed, recalled urgently")
    c.visit(wang)
    c.trip!.link.deliver(.welcome)
    c.catWentAway()
    c.trip!.link.deliver(.happened(event: "leash", seconds: 600))
    advance(300)
    c.tick(now: fakeNow)
    state(c, "leashed +300")
    line("recall=" + flag(c.recall()))
    c.recallUrgently()
    flushLinks()
    state(c, "recalled urgently")
    c.dismissTripNote()

    line("# G8 reply brought home")
    c.visit(wang, letter: "吃饭吗")
    c.trip!.link.deliver(.welcome)
    c.catWentAway()
    c.trip!.link.deliver(.read)
    c.trip!.link.deliver(.bye(reply: "  好呀 \t"))
    state(c, "reply home")
    c.dismissHomeReply()

    line("# G9 disconnected")
    c.visit(wang)
    c.trip!.link.deliver(.welcome)
    c.catWentAway()
    c.trip!.link.remoteClose()
    state(c, "disconnected")

    line("# G10 fight won abroad")
    c.visit(wang)
    c.trip!.link.deliver(.welcome)
    c.catWentAway()
    c.trip!.link.deliver(.fought(won: true))
    c.trip!.link.deliver(.bye())
    state(c, "fight won")
    c.dismissTripNote()

    line("# G11 recall while knocking, antisocial")
    c.visit(wang)
    line("recall=" + flag(c.recall(byUser: true)))
    settings.visitDoorMode = .antisocial
    c.setEnabled(true, name: "小黑", door: .antisocial)
    line("visit=" + flag(c.visit(wang)))
    settings.visitDoorMode = .open
    c.setEnabled(true, name: "小黑", door: .open)
    state(c, "guest done")

    // MARK: 来客
    line("# H1 guests arrive")
    let inA = incoming(c, "inA")
    state(c, "connected")
    inA.deliver(.knock(profile: guestProfile("阿橘"), version: 7, letter: "你好呀", style: "envelope"))
    inA.deliver(.enter)
    let inB = incoming(c, "inB")
    inB.deliver(.knock(profile: guestProfile("老猫"), version: 2))
    inB.deliver(.enter)
    let inC = incoming(c, "inC")
    inC.deliver(.knock(profile: guestProfile("花花"), version: 7, letter: "看大字", style: "fullScreen"))
    inC.deliver(.enter)
    inC.deliver(.enter)
    state(c, "three guests")
    ground(c, 0, 300)
    ground(c, 1, 700)
    ground(c, 2, 1000)
    state(c, "grounded")

    line("# H2 feed, actions")
    var fed = ""
    for name in c.feedVisitors() { fed += name + " " }
    line("fed=" + fed)
    let world = testWorld()
    for i in c.visitors.indices { line("look " + lookText(step(c, i, world))) }
    state(c, "feeding")
    advance(4)
    for i in c.visitors.indices { _ = step(c, i, world) }
    state(c, "fed")
    c.perform(.leash, onVisitorIn: c.visitors[0].window)
    c.perform(.leash, onVisitorIn: c.visitors[1].window)
    printItems("menuA", c.actionMenu(forVisitorID: c.visitors[0].id))
    line("look " + lookText(step(c, 0, world)))
    c.perform(.hit, onVisitorIn: c.visitors[0].window)
    line("look " + lookText(step(c, 0, world)))
    state(c, "leashed and hit")
    printItems("menuA", c.actionMenu(forVisitorID: c.visitors[0].id))
    printItems("menuB", c.actionMenu(forVisitorID: c.visitors[1].id))
    printItems("menuC", c.actionMenu(forVisitorID: c.visitors[2].id))
    advance(2)
    _ = step(c, 0, world)
    let account = AccountCombat.shared
    account.signIn(43001)
    account.receive(uid:43001,power:10,stamina:100,ack:[])
    for _ in 1...6 {
        c.perform(.hit, onVisitorIn:c.visitors[0].window)
        _ = step(c,0,world)
        advance(2)
        _ = step(c,0,world)
    }
    precondition(account.pending.map(\.kind) == Array(repeating:"punch",count:6))
    account.signOut()
    inA.deliver(.recall)
    state(c, "recall while leashed")
    c.perform(.unleash, onVisitorIn: c.visitors[0].window)
    state(c, "unleashed")
    printItems("menuA", c.actionMenu(forVisitorID: c.visitors[0].id))
    c.perform(.bully, onVisitorIn: c.visitors[1].window)
    _ = step(c, 1, world)
    advance(1.5)
    _ = step(c, 1, world)
    state(c, "bullied old guest")

    line("# H3 replies")
    c.requestReply(visitorID: c.visitors[1].id)
    line("reply=" + flag(c.reply(to: c.visitors[2].id, text: "  好的 ")))
    line("reply=" + flag(c.reply(to: c.visitors[2].id, text: "again")))
    line("reply=" + flag(c.reply(to: c.visitors[1].id, text: "   ")))
    c.replyingToVisitorID = c.visitors[1].id
    line("reply=" + flag(c.reply(to: c.visitors[1].id, text: "下次见")))
    c.dismissNotePresentation(visitorID: c.visitors[0].id)
    state(c, "replied")

    line("# H4 fights")
    // 要走的几只走出屏幕了（不跑漫游，直接拿掉）
    c.visitors.removeAll { $0.leaving }
    let inD = incoming(c, "inD")
    inD.deliver(.knock(profile: guestProfile("大黄"), version: 7))
    inD.deliver(.enter)
    ground(c, 0, 600)
    let home = VisitHostCat(cat: (CGPoint(x: 500, y: 0), 0), playmate: nil)
    c.requestFight(visitorID: c.visitors[0].id)
    c.requestFight(visitorID: c.visitors[0].id)
    let mate = c.playmateForHost(near: CGPoint(x: 500, y: 0))
    line("partner " + (mate.map { "\(f1($0.pos.x))/\($0.surfaceID.map { "\($0)" } ?? "nil")/\(flag($0.homeAfter))" }
                       ?? "nil"))
    line("playdate=" + flag(c.updatePlaydate(now: fakeNow, canPlay: true, autoPlay: true, userBusy: false)))
    c.forcedFightOutcome = true
    c.updateFight(host: world, home: home, now: fakeNow)
    setFightInjuries(c, [.blackEye])
    line("host " + lookText(c.hostFightLook(now: fakeNow)) + " guest " + lookText(c.fightLook(for: c.visitors[0], now: fakeNow)))
    printItems("menuD", c.actionMenu(forVisitorID: c.visitors[0].id))
    advance(1)
    c.updateFight(host: world, home: home, now: fakeNow)
    line("host " + lookText(c.hostFightLook(now: fakeNow)))
    advance(1)
    c.updateFight(host: world, home: home, now: fakeNow)
    line("host " + lookText(c.hostFightLook(now: fakeNow)))
    advance(3)
    c.updateFight(host: world, home: home, now: fakeNow)
    line("host " + lookText(c.hostFightLook(now: fakeNow)) + " guest " + lookText(c.fightLook(for: c.visitors[0], now: fakeNow)))
    advance(0.5)
    c.updateFight(host: world, home: home, now: fakeNow)
    line("host " + lookText(c.hostFightLook(now: fakeNow)) + " guest " + lookText(c.fightLook(for: c.visitors[0], now: fakeNow)))
    advance(2.5)
    c.updateFight(host: world, home: home, now: fakeNow)
    state(c, "fight won at home")

    let inE = incoming(c, "inE")
    inE.deliver(.knock(profile: guestProfile("小白"), version: 7))
    inE.deliver(.enter)
    ground(c, 1, 400)
    c.forcedFightOutcome = false
    c.requestFight(visitorID: c.visitors[1].id)
    c.updateFight(host: world, home: home, now: fakeNow)
    setFightInjuries(c, [.bump])
    advance(4.7)
    c.updateFight(host: world, home: home, now: fakeNow)
    line("host " + lookText(c.hostFightLook(now: fakeNow)) + " guest " + lookText(c.fightLook(for: c.visitors[1], now: fakeNow)))
    advance(3)
    c.updateFight(host: world, home: home, now: fakeNow)
    state(c, "fight lost at home")
    c.requestFight(visitorID: c.visitors[1].id)
    advance(26)
    c.updateFight(host: world, home: VisitHostCat(cat: nil, playmate: nil), now: fakeNow)
    c.visit(wang)
    c.requestFight(visitorID: c.visitors[1].id)
    c.recall()
    state(c, "fight requests")

    line("# H5 closed door")
    settings.visitDoorMode = .closed
    c.setEnabled(true, name: "小黑", door: .closed)
    flushLinks()
    state(c, "door closed")
    let inF = incoming(c, "inF")
    inF.deliver(.knock(profile: guestProfile("敲门猫"), version: 7, letter: "开门呀", style: "urgent"))
    let inG = incoming(c, "inG")
    inG.deliver(.knock(profile: guestProfile("排队猫"), version: 7))
    let inH = incoming(c, "inH")
    inH.deliver(.knock(profile: guestProfile("旧猫"), version: 4))
    flushLinks()
    state(c, "knocks")
    advance(31)
    c.tick(now: fakeNow)
    flushLinks()
    state(c, "no answer")
    let inI = incoming(c, "inI")
    inI.deliver(.knock(profile: guestProfile("开门猫"), version: 7))
    c.answerKnock(open: true)
    state(c, "opened")
    advance(61)
    c.tick(now: fakeNow)
    state(c, "enter timeout")
    _ = incoming(c, "inJ")
    advance(11)
    c.tick(now: fakeNow)
    state(c, "silent connection")
    let inK = incoming(c, "inK")
    inK.deliver(.knock(profile: guestProfile("断线猫"), version: 7))
    inK.remoteClose()
    state(c, "knocker left")

    line("# H6 refusals")
    busyNow = .meeting
    let inL = incoming(c, "inL")
    inL.deliver(.knock(profile: guestProfile("开会猫"), version: 7))
    busyNow = nil
    settings.visits = false
    let inM = incoming(c, "inM")
    inM.deliver(.knock(profile: guestProfile("关串门猫"), version: 7))
    settings.visits = true
    settings.visitDoorMode = .antisocial
    c.setEnabled(true, name: "小黑", door: .antisocial)
    let inN = incoming(c, "inN")
    inN.deliver(.knock(profile: guestProfile("不合群猫"), version: 7))
    settings.visitDoorMode = .open
    c.setEnabled(true, name: "小黑", door: .open)
    let inO = incoming(c, "inO")
    inO.deliver(.knock(profile: guestProfile("挤猫"), version: 7))
    let inR = incoming(c, "inR")
    inR.deliver(.knock(profile: guestProfile("挤猫二"), version: 7))
    let inS = incoming(c, "inS")
    inS.deliver(.knock(profile: guestProfile("挤不下"), version: 7))
    flushLinks()
    state(c, "refusals")
    // 两只排着的进门（不然下面关门时一起关掉的顺序两边不一样：Swift 的字典无序）
    inO.deliver(.enter)
    inR.deliver(.enter)

    line("# H7 knock answered by door change")
    settings.visitDoorMode = .closed
    c.setEnabled(true, name: "小黑", door: .closed)
    c.sendEveryoneHome()
    flushLinks()
    let inP = incoming(c, "inP")
    inP.deliver(.knock(profile: guestProfile("门外猫"), version: 7))
    settings.visitDoorMode = .open
    c.setEnabled(true, name: "小黑", door: .open)
    inP.deliver(.enter)
    state(c, "door opened")

    line("# H8 everyone home, off")
    c.visit(wang)
    c.sendEveryoneHome()
    flushLinks()
    state(c, "everyone home")
    // 上面直接拿掉的客人猫留下的连接：按建的顺序断开（关串门时一起关的顺序两边不一样：Swift 的字典无序）
    for link in allLinks where link.label.hasPrefix("in") {
        link.remoteClose()
    }
    _ = incoming(c, "inQ")
    settings.visits = false
    c.setEnabled(false, name: "小黑", door: .open)
    flushLinks()
    state(c, "off")
}

// MARK: - 机械飞爪

let clawScene = ClawScene(unit: 1, top: 900, launchSpot: CGPoint(x: 300, y: 400), dropSpot: CGPoint(x: 700, y: 300),
                          time: 0)
var snatchBlockNow: VisitBusyReason?

func preyText(_ p: CatProfile?) -> String {
    guard let p else { return "nil" }
    return "\(p.displayName)/\(p.breed)/\(opt(p.petID))/\(p.coat)/\(p.injuries == nil ? "-" : "hurt")"
}

func clawState(_ k: VisitCompanion, _ tag: String) {
    line("== " + tag)
    if let p = k.clawGrab {
        line("claw stage=\(p.stage) peer=\(p.peerName) prey=\(preyText(p.prey))"
             + " standIn=\(p.standIn.map { "\($0)" } ?? "nil") v=\(p.version) missed=\(flag(p.missed))"
             + " reason=\(opt(p.missReason)) escaped=\(flag(p.escaped)) hasVisitor=\(flag(p.visitorID != nil))")
    } else {
        line("claw none")
    }
    line("rig=\(k.clawRig.map { "\($0.mission)" } ?? "nil") link=\(k.clawLink?.label ?? "nil")"
         + " incoming=\(k.incoming.count) visitors=\(k.visitors.count) fightRequest=\(flag(k.fightRequest != nil))"
         + " fight=\(flag(k.fight != nil))")
    for v in k.visitors {
        line("visitor \(preyText(v.profile)) clawed=\(flag(v.clawed)) carried=\(flag(v.roam.isCarried))"
             + " leaving=\(flag(v.leaving)) v=\(v.version) link=\(flag(v.link != nil))"
             + " pos=\(f1(v.roam.pos.x)),\(f1(v.roam.pos.y))")
    }
    if let trip = k.trip {
        line("trip \(tripStateName(trip.state)) host=\(trip.hostName) grabbed=\(flag(trip.grabbed))"
             + " exit=\(flag(k.exitEdge != nil))")
    } else {
        line("trip none")
    }
}

/// 每 0.1 秒推一帧飞爪
func clawFrames(_ k: VisitCompanion, _ seconds: Double) {
    for _ in 0..<Int((seconds / 0.1).rounded()) {
        fakeNow += 0.1
        k.stepClaw(now: fakeNow, scene: clawScene)
    }
    line("-- t=" + f1(fakeNow))
}

func runClaw() {
    let settings = CatSettings.shared
    settings.visits = true
    settings.visitDoorMode = .open
    let k = VisitCompanion()
    k.onNotice = { line("notice " + $0) }
    k.onTripNote = { line("tripnote " + $0) }
    k.busyReason = { busyNow }
    k.snatchBlocker = { snatchBlockNow }
    k.setEnabled(true, name: "小黑", door: .open)
    let endpoint = NWEndpointStub.endpoint
    k.network.peers = [
        VisitNetwork.Peer(id: "E5", name: "飞爪猫", endpoint: endpoint, version: 7, door: .open, clawAware: true),
        VisitNetwork.Peer(id: "F6", name: "老古董", endpoint: endpoint, version: 7, door: .open),
        VisitNetwork.Peer(id: "G7", name: "挤猫", endpoint: endpoint, version: 6, door: .open),
        VisitNetwork.Peer(id: "H8", name: "不合群", endpoint: endpoint, version: 7, door: .antisocial, clawAware: true)
    ]
    let real = k.network.peers[0]
    let old = k.network.peers[1]
    let known = k.network.peers[2]

    line("# K1 grab the real cat")
    line("blocker=" + opt(k.clawBlocker(for: k.network.peers[3])) + " " + opt(k.clawBlocker(for: real)))
    k.grab(real)
    let realLink = k.clawLink
    line("blocker=" + opt(k.clawBlocker(for: old)) + " visit=" + flag(k.visit(old)))
    clawState(k, "launching")
    clawFrames(k, 1.6)
    clawState(k, "fishing")
    k.clawLink?.deliver(.grabbed(profile: guestProfile("飞爪猫"), version: 7))
    clawFrames(k, 0.6)
    clawState(k, "caught, still fishing")
    clawFrames(k, 0.7)
    clawState(k, "delivering")
    clawFrames(k, 1.2)
    clawState(k, "released")
    clawFrames(k, 1.0)
    clawState(k, "delivered")
    line("# K2 caught cat's link drops")
    realLink?.remoteClose()
    clawState(k, "link dropped")
    k.sendEveryoneHome()
    flushLinks()

    line("# K3 old version stand-in")
    k.grab(old)
    clawFrames(k, 1.6)
    clawState(k, "fishing")
    clawFrames(k, 1.3)
    clawState(k, "delivering")
    clawFrames(k, 2.3)
    clawState(k, "delivered")
    k.sendEveryoneHome()
    flushLinks()

    line("# K4 stand-in from lookbook")
    k.grab(known)
    clawFrames(k, 2.9)
    clawState(k, "delivering")
    k.cancelClaw()
    clawState(k, "cancelled")
    k.sendEveryoneHome()
    flushLinks()

    line("# K5 busy reply")
    k.grab(real)
    clawFrames(k, 1.6)
    k.clawLink?.deliver(.busy(reason: "meeting"))
    clawState(k, "busy")
    clawFrames(k, 0.1)
    clawState(k, "missing")
    clawFrames(k, 2.4)
    clawState(k, "missed")

    line("# K6 escaped")
    k.grab(real)
    clawFrames(k, 1.6)
    k.clawLink?.remoteClose()
    clawFrames(k, 0.1)
    clawState(k, "escaped")
    clawFrames(k, 2.4)

    line("# K7 no answer")
    k.grab(real)
    clawFrames(k, 11)
    clawState(k, "no answer")
    clawFrames(k, 2.4)
    flushLinks()

    line("# K8 being grabbed")
    let inA = incoming(k, "inA")
    inA.deliver(.grab(profile: guestProfile("抓猫人"), from: "Z9"))
    clawState(k, "snatched")
    line("visit=" + flag(k.visit(old)))
    let inB = incoming(k, "inB")
    inB.deliver(.grab(profile: guestProfile("又一个"), from: "Y8"))
    flushLinks()
    k.snatchLifted(edge: .left)
    clawState(k, "lifted")
    inA.deliver(.fought(won: false, injuries: nil))
    inA.deliver(.bye(reply: nil))
    clawState(k, "home")

    line("# K9 refusals and timeout")
    busyNow = .meeting
    incoming(k, "inC").deliver(.grab(profile: guestProfile("开会时"), from: nil))
    busyNow = nil
    snatchBlockNow = .away
    incoming(k, "inD").deliver(.grab(profile: guestProfile("忙的时候"), from: nil))
    snatchBlockNow = nil
    flushLinks()
    let inE = incoming(k, "inE")
    inE.deliver(.grab(profile: guestProfile("拎一半"), from: "X7"))
    advance(5)
    k.tick(now: fakeNow)
    clawState(k, "waiting")
    advance(4)
    k.tick(now: fakeNow)
    flushLinks()
    clawState(k, "gave up")
    k.setEnabled(false, name: "小黑", door: .open)
    flushLinks()
}

/// Peer 要一个 NWEndpoint（假网络不连）
enum NWEndpointStub {
    static let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: 1)
}

run()
runClaw()
// 测试改了偏好设置（门的模式、名字……）：跑完清掉这个测试程序自己的偏好域
UserDefaults.standard.removePersistentDomain(forName: ProcessInfo.processInfo.processName)
