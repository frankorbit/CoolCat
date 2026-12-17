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
    print("Desktop pond passed: saved catches, duplicates, star tails and oldest-first rotation")
}
try run(.open)
try run(.open)
precondition(storage.profile.balance == 12)
reject(.balance) { try run(.buy(.cushion)) }
let reel = HomeProfile.Action.reel(.shallow, speciesRoll: 0, tailRoll: 99)
try run(reel)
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
precondition(storage.profile.balance == 8)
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
precondition(storage.profile.balance == 18 && storage.profile.rewarded == 4)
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
precondition(storage.profile.balance == 30 && storage.profile.inventory[.grass] == 1)
for _ in 0..<6 { try run(.mouse(caught: false, discardOverflow: false), nextDay) }
reject(.full) { try run(.mouse(caught: true, discardOverflow: false), nextDay) }
try run(.mouse(caught: true, discardOverflow: true), nextDay)
try run(.fold, nextDay)
precondition(storage.profile.balance == 48 && storage.profile.inventory[.board] == 5)
let careFirst = try HomeProfile().applying(.care, now: now).applying(.open, now: now)
precondition(careFirst.balance == 24 && careFirst.rewarded == 1)
let corrupt = Data("not a home".utf8)
try corrupt.write(to: storage.url)
do {
    _ = try HomeStore(directory: base)
    fatalError("bad save accepted")
} catch {}
let preserved = try Data(contentsOf: storage.url)
precondition(preserved == corrupt)
print("Home tests passed: casting, care, economy, restart, collection, pity, overflow, trips, corrupt save")
