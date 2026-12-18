import Foundation

let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: base) }
let now = Date(timeIntervalSince1970: 1_790_000_000)
let nextDay = now.addingTimeInterval(86400)
let storage = try HomeStore(directory: base)
func run(_ command: HomeProfile.Action, _ date: Date = now) throws {
    try storage.apply(command, revision: storage.profile.revision, now: date)
}
func reject(_ failure: HomeProfile.Failure, _ body: () throws -> Void) {
    let before = storage.profile
    do {
        try body()
        fatalError("Expected rejection")
    } catch { precondition(error as? HomeProfile.Failure == failure, "\(error)") }
    precondition(before == storage.profile)
}
// Cover every outcome without depending on random bite timing or a particular frame rate.
for roll in 0..<100 {
    for (beginner, retry) in [(false, false), (true, false), (false, true)] {
        var cast = HomeCast(start: 10, beginner: beginner, retry: retry, escapeRoll: roll)
        cast.pull(at: 10)
        precondition(cast.phase == .waiting)
        for tap in cast.nibbles {
            cast.pull(at: cast.start + tap + 0.1)
            precondition(cast.phase == .nibble)
        }
        cast.advance(to: cast.biteAt)
        precondition(cast.phase == .bite)
        let late = cast.biteAt + 600
        cast.pull(at: late)
        cast.pull(at: late + 0.1)
        precondition(cast.phase == .reeling)
        cast.advance(to: late + 0.7)
        let expected: HomeCast.Phase = (!beginner && !retry && roll < 10) ? .escaped : .landed
        precondition(cast.phase == expected)
        cast.pull(at: late + 1)
        precondition(cast.phase == expected)
    }
}
print("300 fishing cases passed, including open-ended bites, random escapes and protected retries")
do {
    let directory = base.appendingPathComponent("pond")
    let pond = try HomeStore(directory: directory)
    try pond.apply(.open, revision: 0, now: now)
    for (i, zone) in [HomeProfile.Zone.deep, .shallow, .night, .shallow, .night].enumerated() {
        let revision = pond.profile.revision
        let previous = pond.profile.fish
        let expected = pond.profile.nextSpecies(in: zone, roll: 0).index
        try pond.apply(.stockPond(zone, speciesRoll: 0, tailRoll: i == 3 ? 0 : 99), revision: revision, now: now)
        let saved = try HomeStore(directory: directory).profile
        precondition(saved == pond.profile && saved.revision == revision + 1)
        precondition(saved.pending == nil && Array(saved.fish.dropLast()) == previous)
        precondition(saved.fish.last?.species == expected && saved.fish.last?.special == (i == 3))
        precondition(saved.residents == Array(saved.fish.suffix(3)))
    }
    precondition(pond.profile.fish.map(\.species) == [2, 0, 4, 0, 4])
    precondition(Set(pond.profile.tank).count == 3)
    let before = pond.profile
    try pond.apply(.makeFeed(before.spareCatch!.id),revision:before.revision,now:now)
    precondition(pond.profile.inventory[.feed] == 1 && pond.profile.species == before.species)
    precondition(pond.profile.residents == before.residents && pond.profile.balance == before.balance)
    print("Desktop pond passed: saved catches, duplicates, star tails and oldest-first rotation")
}
try run(.open)
try run(.open)
precondition(storage.profile.balance == 12)
reject(.balance) { try run(.buy(.cushion)) }
let reel = HomeProfile.Action.reel(.shallow, speciesRoll: 0, tailRoll: 99)
try run(reel)
precondition(storage.profile.balance == 18)
try run(.care)
let fish = storage.profile.fish[0]
precondition(fish.species == 0 && storage.profile.balance == 24)
try run(.display(fish.id, replacing: nil))
try run(.buy(.cushion))
try run(.buy(.cushion))
let restored = try HomeStore(directory: base)
precondition(restored.profile == storage.profile && restored.profile.balance == 0)
precondition(restored.profile.residents == [fish] && restored.profile.placed == [.cushion])
reject(.invalid) { try storage.apply(reel, revision: 0) }
try run(.care)
try run(.care)
precondition(storage.profile.balance == 0)
for _ in 0..<3 {
    try run(reel)
    let id = storage.profile.pending!.id
    reject(.invalid) { try run(reel) }
    try run(.resolve(id, .release))
    reject(.invalid) { try run(.resolve(id, .keep)) }
}
try run(reel)
precondition(storage.profile.species == [0, 1])
for i in 6...10 {
    try run(reel)
    let item = storage.profile.pending!
    precondition(item.special == (i == 10))
    try run(.resolve(item.id, .feed))
}
precondition(storage.profile.balance == 2 && storage.profile.wallet.earned == 14)
for zone in [HomeProfile.Zone.deep, .night] {
    for roll in [0, 1] { try run(.reel(zone, speciesRoll: roll, tailRoll: 0)) }
}
precondition(storage.profile.species.count == 6)
let items = storage.profile.fish
for i in [1, 2] { try run(.display(items[i].id, replacing: nil)) }
reject(.invalid) { try run(.display(items[3].id, replacing: nil)) }
try run(.display(items[3].id, replacing: fish.id))
precondition(storage.profile.tank == [items[3].id, items[1].id, items[2].id])
try run(.depart(.grass))
let trip = storage.profile.trip!
reject(.invalid) { try run(.depart(.grass)) }
let claim = HomeProfile.Action.returnFromTrip(trip.id, discardOverflow: false)
reject(.early) { try run(claim) }
try run(claim, nextDay)
reject(.invalid) { try run(claim, nextDay) }
precondition(storage.profile.balance == 6 && storage.profile.inventory[.grass] == 1)
for _ in 0..<6 { try run(.mouse(caught: false, discardOverflow: false), nextDay) }
reject(.full) { try run(.mouse(caught: true, discardOverflow: false), nextDay) }
try run(.mouse(caught: true, discardOverflow: true), nextDay)
try run(.fold, nextDay)
precondition(storage.profile.balance == 16 && storage.profile.inventory[.board] == 5)
let careFirst = try HomeProfile().applying(.care, now: now).applying(.open, now: now)
precondition(careFirst.balance == 18 && careFirst.wallet.earned == 6)
// First-day cap, independent stamp, no double credit, and durable account outbox.
do {
    let dir = base.appendingPathComponent("v2")
    let shop = try HomeStore(directory: dir)
    for d in 0..<5 {
        for action in [HomeProfile.Action.open,.care,.care,.play,.tend,.mouse(caught:true,discardOverflow:true),
                       .stockPond(.night,speciesRoll:0,tailRoll:20),.stockPond(.night,speciesRoll:0,tailRoll:20)] {
            try shop.apply(action, revision:shop.profile.revision,now:now.addingTimeInterval(Double(d)*86400))
        }
        precondition(shop.profile.wallet.earned == 24)
    }
    precondition(shop.profile.balance == 152 && shop.profile.wallet.stamps == 0)
    for action in [HomeProfile.Action.wish("yarn"),.purchase("yarn"),.purchase("yarn")] {
        try shop.apply(action,revision:shop.profile.revision,now:now)
    }
    precondition(shop.profile.balance == 128 && shop.profile.wallet.wish == nil)
    let online = base.appendingPathComponent("account")
    let account = try HomeStore(directory:online,account:7)
    try account.apply(.open,revision:0,now:now)
    try account.apply(.care,revision:account.profile.revision,now:now)
    let saved = try HomeStore(directory:online,account:7)
    precondition(saved.profile.wallet.pending.map(\.kind) == ["open","care"] && saved.profile.balance == 0)
    try saved.sync(balance:12,earned:0,stamps:0,items:["garden"],ack:saved.profile.wallet.pending.first?.id)
    precondition(saved.profile.balance == 12 && saved.profile.wallet.items.contains("garden") && saved.profile.wallet.pending.count == 1)
    var legacy = try JSONSerialization.jsonObject(with:Data(contentsOf:shop.url)) as! [String:Any]
    legacy.removeValue(forKey:"economy")
    try JSONSerialization.data(withJSONObject:legacy).write(to:shop.url)
    try Data("{}".utf8).write(to:dir.appendingPathComponent("layout-v1.json"))
    let migrated = try HomeStore(directory:dir)
    precondition(migrated.profile.wallet.items.count == 8 && migrated.profile.balance == 128)
    let imported = try HomeStore.accountHome(directory:dir,uid:77,trial:nil)
    precondition(imported.profile.wallet.items.count == 8 && imported.profile.balance == 0)
    precondition(FileManager.default.fileExists(atPath:dir.appendingPathComponent("home-before-wallet.json").path))
    precondition(FileManager.default.fileExists(atPath:dir.appendingPathComponent("accounts/77/layout-v1.json").path))
    let fresh = try HomeStore.accountHome(directory:dir,uid:78,trial:nil)
    precondition(fresh.profile.wallet.account == 78 && fresh.profile.wallet.pending.isEmpty)
    print("Wallet tests passed: 5 days, stamp, purchases, cloud queue and legacy migration")
}
do {
    let file = base.appendingPathComponent("upgrade")
    var game = HomeProfile()
    func play(_ action:HomeProfile.Action,_ d:Int=120) throws {
        game = try game.applying(action,now:now.addingTimeInterval(86400*Double(d)))
    }
    try play(.open,0)
    do { try play(.purchase("up.tree"),0); fatalError("Missing base") }
    catch HomeProfile.Failure.invalid {}
    do { try play(.style("theme.night",base:nil),0); fatalError("Unpaid theme") }
    catch HomeProfile.Failure.invalid {}
    for d in 0..<120 {
        for a in [HomeProfile.Action.care,.play,.tend,.mouse(caught:true,discardOverflow:true),
                  .stockPond(.deep,speciesRoll:0,tailRoll:80)] { try play(a,d) }
    }
    precondition(game.balance == 3372 && game.tankCapacity == 3)
    for item in HomeProfile.goods where item.key != "shelf" { try play(.purchase(item.key)) }
    precondition(game.balance == 2484)
    for part in HomeProfile.upgrades { try play(.purchase(part.key)); try play(.purchase(part.key)) }
    precondition(game.balance == 1524 && game.tankCapacity == 5)
    for theme in HomeProfile.themes { try play(.purchase(theme.key)) }
    try play(.buy(.cushion)); try play(.buy(.tunnel))
    precondition(game.balance == 0)
    try play(.style("theme.night",base:nil))
    try play(.style("theme.cream",base:"bed"))
    try play(.style(nil,base:"box"))
    try play(.muteLights(true))
    precondition(game.style("bed") == "theme.cream" && game.style("tank") == "theme.night" && game.style("box") == nil)
    for _ in 0..<3 { try play(.stockPond(.deep,speciesRoll:1,tailRoll:6)) }
    let ids = game.tank
    precondition(ids.count == 5 && ids == game.fish.suffix(5).map(\.id))
    try play(.serve(ids[4],firstHunger:now))
    try FileManager.default.createDirectory(at:file,withIntermediateDirectories:true)
    try JSONEncoder().encode(game).write(to:file.appendingPathComponent("home-v1.json"))
    let restored = try HomeStore(directory:file)
    precondition(restored.profile == game && restored.profile.validMeals)
    try restored.apply(.takeBack(ids[4]),revision:game.revision,now:now)
    precondition(restored.profile.tank == ids)
    print("Growth passed: 120 days, 3372 coins, 12 upgrades, themes, feeding and five saved fish")
}
do {
    var p = HomeProfile()
    func act(_ a: HomeProfile.Action, _ date: Date = now) throws {
        p = try p.applying(a,now:date)
    }
    for d in -4...0 {
        let day = now.addingTimeInterval(Double(d)*86400)
        for a in [HomeProfile.Action.open,.care,.play,.tend,.mouse(caught:true,discardOverflow:true),
                  .stockPond(.deep,speciesRoll:1,tailRoll:7)] { try act(a,day) }
    }
    try act(.purchase("garden"))
    try act(.depart(.grass))
    try act(.returnFromTrip(p.trip!.id,discardOverflow:false),now.addingTimeInterval(601))
    try act(.buy(.cushion))
    try act(.windowStyle(.cushion,true))
    precondition(p.wallet.windowStyles?.contains(.cushion) == true)
    try act(.windowStyle(.cushion,false))
    reject(.invalid) { try act(.windowStyle(.tunnel,true)) }
    let start = p.balance
    try act(.localOrder("paper"))
    reject(.invalid) { try act(.localOrder("paper")) }
    try act(.trigger(.paper))
    reject(.invalid) { try act(.trigger(.paper)) }
    try act(.localOrder("bouquet"))
    try act(.trigger(.bouquet))
    for _ in 0..<2 {
        try act(.stockPond(.deep,speciesRoll:1,tailRoll:30))
        try act(.makeFeed(p.spareCatch!.id))
        try act(.localOrder("bubbles"))
    }
    precondition(p.wallet.bubblesUntil == now.addingTimeInterval(3600))
    try act(.capture("照片"))
    let key = p.photos.first!.id
    try act(.localOrder(key))
    reject(.invalid) { try act(.discardPhoto(key)) }
    reject(.invalid) { try act(.localOrder(key)) }
    precondition(p.balance == start-29 && p.photos.first!.framed)
    let dir = base.appendingPathComponent("outbox")
    let a = try HomeStore(directory:dir,account:81)
    try a.apply(.open,revision:0,now:now)
    try a.sync(balance:12,earned:0,stamps:0,items:[])
    a.interaction(.mouse(caught:false,discardOverflow:false))
    a.interaction(.localOrder("paper"))
    let restored = try HomeStore(directory:dir,account:81)
    let id = restored.profile.wallet.order!.id
    precondition(restored.profile.availableMaterial(.board) == 0)
    try restored.finishOrder(id,wallet:nil)
    precondition(restored.profile.availableMaterial(.board) == 1)
    restored.interaction(.localOrder("paper"))
    let next = restored.profile.wallet.order!.id
    for _ in 0..<2 { try restored.finishOrder(next,wallet:(9,0,0,[])) }
    precondition(restored.profile.balance == 9 && restored.profile.wallet.paperReady == true && restored.profile.inventory[.board] == 0)
    print("Effects passed: local orders, photo permanence, material reservation and restart")
}
let corrupt = Data("not a home".utf8)
try corrupt.write(to: storage.url)
do {
    _ = try HomeStore(directory: base)
    fatalError("bad save accepted")
} catch {}
let preserved = try Data(contentsOf: storage.url)
precondition(preserved == corrupt)
print("Home tests passed: casting, care, economy, restart, collection, pity, overflow, trips, corrupt save")
