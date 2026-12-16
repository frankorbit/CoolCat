import CoreGraphics
import Foundation

// 让 VisitProtocol.swift 脱离整个 App 单独编译的最小桩
struct PetSpec: Codable, Equatable {}

var failures = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        failures += 1
    }
}

func near(_ lhs: Double, _ rhs: Double, _ eps: Double = 1e-9) -> Bool { abs(lhs - rhs) < eps }

/// 每个用例一套干净的 UserDefaults，不碰真实数据
func scratchDefaults(_ name: String) -> UserDefaults {
    let suite = "coolcat.check.combat.\(name)"
    let defaults = UserDefaults(suiteName: suite) ?? .standard
    defaults.removePersistentDomain(forName: suite)
    return defaults
}

do {
    let store = scratchDefaults("account")
    let account = AccountCombat(defaults: store)
    let at = Date()
    let power = MyCombatPower(defaults: store, account: account)
    let stamina = MyStamina(defaults: store, now: at, account: account)
    power.record(.casual, won: true)
    stamina.spend(.casual, won: true, now: at)
    account.signIn(7)
    check(!account.ready && stamina.isTired, "no guest stats before first sync")
    account.receive(uid: 7, power: 42, stamina: 62, ack: [], fedToday: 2)
    power.record(.challenged, won: false)
    stamina.spend(.challenged, won: false, now: at)
    stamina.feed(now: at)
    stamina.tick(now: at + 600, resting: true)
    account.recordMeal()
    check(power.value == 42 && stamina.value == 62 && account.fedToday == 3, "server owns both values")
    let restarted = AccountCombat(defaults: store)
    restarted.restore()
    check(restarted.power == 42 && restarted.stamina == 62 && restarted.pending.count == 2, "offline restart")
    let refs = restarted.pending.map(\.event)
    check(refs == account.pending.map(\.event) && refs[0] != refs[1], "stable event IDs")
    restarted.signOut()
    restarted.signIn(8)
    restarted.receive(uid: 7, power: 1, stamina: 0, ack: refs)
    check(!restarted.ready && restarted.pending.isEmpty, "no cross-account events")
    restarted.signIn(7)
    restarted.receive(uid: 7, power: 42, stamina: 32, ack: [refs[0]], fedToday: 2)
    check(restarted.pending.count == 1 && restarted.fedToday == 3, "partial acknowledgement")
    restarted.receive(uid: 7, power: 42, stamina: 47, ack: refs, fedToday: 3)
    check(restarted.pending.isEmpty && restarted.fedToday == 3, "feed acknowledged once")
    account.signOut()
    check(power.value == 11 && stamina.value == 90, "guest save preserved")
}

// MARK: CombatPower

check(CombatPower.delta(.casual, won: true) == 1 && CombatPower.delta(.casual, won: false) == -1, "casual ±1")
check(CombatPower.delta(.friendly, won: true) == 0 && CombatPower.delta(.friendly, won: false) == 0,
      "claw friendlies don't move power")
check(CombatPower.delta(.challenger, won: true) == 4 && CombatPower.delta(.challenger, won: false) == -4,
      "even arena bout ±4")
check(CombatPower.delta(.challenged, won: true, chance: 0.9) == 1
      && CombatPower.delta(.challenged, won: false, chance: 0.9) == -7, "favourite: +1 / −7")
check(CombatPower.delta(.challenger, won: true, chance: 0.2) == 6
      && CombatPower.delta(.challenger, won: false, chance: 0.2) == -2, "underdog: +6 / −2")
// 约架是零和的：一边涨多少，另一边就跌多少
for step in 1...19 {
    let chance = Double(step) / 20
    check(CombatPower.delta(.challenger, won: true, chance: chance)
          == -CombatPower.delta(.challenged, won: false, chance: 1 - chance), "arena is zero-sum at \(chance)")
}
// 长期期望接近 0：挑软柿子刷不了分（只剩「至少 1 分」带来的一点零头）
for step in 1...19 {
    let chance = Double(step) / 20
    let expected = chance * Double(CombatPower.delta(.challenger, won: true, chance: chance))
        + (1 - chance) * Double(CombatPower.delta(.challenger, won: false, chance: chance))
    check(abs(expected) <= 0.6, "arena expectation stays near zero at \(chance)")
}
check(Stamina.cost(.friendly, won: false) == 20, "claw friendlies still tire the grabber")
check(CombatPower.applying(.challenger, won: true, to: 98) == 100, "power caps at 100")
check(CombatPower.applying(.challenger, won: false, to: 4) == 1, "power floors at 1")
check(CombatPower.applying(.casual, won: true, to: 10) == 11, "casual win from 10 is 11")
check(near(CombatPower.winChance(mine: 10, theirs: 10), 0.5), "equal power is a coin flip")
check(near(CombatPower.winChance(mine: 10, theirs: 10, homeEdge: true), 0.7), "home edge at equal power is 70%")
check(near(CombatPower.winChance(mine: 30, theirs: 10), 0.75), "30 vs 10 wins 75%")
check(near(CombatPower.winChance(mine: 100, theirs: 1), CombatPower.maxChance), "odds cap at 95%")
check(near(CombatPower.winChance(mine: 1, theirs: 100), CombatPower.minChance), "odds floor at 5%")
check(CombatPower.winChance(mine: 40, theirs: 20) > CombatPower.winChance(mine: 30, theirs: 20), "stronger wins more")
check(near(CombatPower.effective(power: 20, stamina: 0), 10), "empty stamina halves power")
check(near(CombatPower.winChance(mine: 20, theirs: 20, myStamina: 100, theirStamina: 0), 2.0 / 3),
      "a tired opponent is easier")
check(CombatPower.describe(delta: 5) == "+5" && CombatPower.describe(delta: -10) == "−10"
      && CombatPower.describe(delta: 0) == "±0", "delta wording")

// MARK: Stamina

check(Stamina.cost(.casual, won: true) == 10 && Stamina.cost(.casual, won: false) == 20, "casual stamina cost")
check(Stamina.cost(.challenger, won: true) == 20 && Stamina.cost(.challenged, won: false) == 30, "arena stamina cost")
check(Stamina.isTired(14) && !Stamina.isTired(15), "tired below 15")

let startDate = Date(timeIntervalSince1970: 1_800_000_000)
let staminaStore = scratchDefaults("stamina")
let stamina = MyStamina(defaults: staminaStore, now: startDate)
check(stamina.value == 100, "stamina starts full")
check(stamina.spend(.casual, won: false, now: startDate) == (100, 80), "losing a casual fight costs 20")
stamina.tick(now: startDate + 10 * 60, resting: true)
check(stamina.value == 90, "resting 10 minutes gives back 10 (got \(stamina.value))")
stamina.tick(now: startDate + 20 * 60, resting: false)
check(stamina.value == 94, "roaming 10 minutes gives back 4 (got \(stamina.value))")
_ = stamina.spend(.challenger, won: false, now: startDate + 20 * 60)
_ = stamina.spend(.challenger, won: false, now: startDate + 20 * 60)
_ = stamina.spend(.challenger, won: false, now: startDate + 20 * 60)
check(stamina.value == 4 && stamina.isTired, "three lost arena fights leave the cat tired (got \(stamina.value))")
stamina.feed(now: startDate + 20 * 60)
check(stamina.value == 19 && !stamina.isTired, "a fish gives 15 (got \(stamina.value))")
_ = stamina.spend(.casual, won: false, now: startDate + 20 * 60)
check(stamina.value == 0, "stamina floors at 0")
// App 关着的半小时算歇着
let reopened = MyStamina(defaults: staminaStore, now: startDate + 50 * 60)
check(reopened.value == 30, "offline time counts as rest (got \(reopened.value))")
let later = MyStamina(defaults: staminaStore, now: startDate + 50 * 3600)
check(later.value == 100, "stamina caps at 100")

// MARK: MyCombatPower

let powerStore = scratchDefaults("power")
let power = MyCombatPower(defaults: powerStore)
check(power.value == 10, "power starts at 10")
check(power.record(.challenger, won: true) == (10, 14), "even challenger win +4")
check(power.record(.challenged, won: false, chance: 0.9) == (14, 7), "favourite loss −7")
check(power.record(.friendly, won: false) == (7, 7), "friendly loss costs nothing")
check(MyCombatPower(defaults: powerStore).value == 7, "power is saved")

// MARK: Profile & messages

let oldProfile = Data(#"{"name":"a","breed":"b","coat":"c","eye":"d","accessory":"e"}"#.utf8)
if let decoded = try? JSONDecoder().decode(CatProfile.self, from: oldProfile) {
    check(decoded.power == nil && CombatPower.of(decoded) == 10, "old profiles count as power 10")
    check(decoded.stamina == nil && Stamina.of(decoded) == 100, "old profiles count as full stamina")
} else {
    check(false, "old profile decodes")
}
let wild = Data(#"{"name":"a","breed":"b","coat":"c","eye":"d","accessory":"e","power":999,"stamina":-5}"#.utf8)
let clamped = try? JSONDecoder().decode(CatProfile.self, from: wild)
check(clamped?.power == 100 && clamped?.stamina == 0, "out-of-range power / stamina are clamped")
let junk = Data(#"{"name":"a","breed":"b","coat":"c","eye":"d","accessory":"e","power":"lots"}"#.utf8)
check((try? JSONDecoder().decode(CatProfile.self, from: junk))?.power == nil, "junk power is ignored")

let myCard = CatProfile(name: "咪", breed: "暹罗", coat: "siamese", eye: "blue", petID: nil, accessory: "none",
                    power: 37, stamina: 64)
var buffer = Data()
for message in [VisitMessage.challenge(profile: myCard, from: "peer-1"),
                .duel(profile: myCard, seed: 123_456, challengerWins: false, injuries: ["bump"])] {
    if let line = message.encodedLine() { buffer.append(line) }
}
let decoded = VisitMessage.drain(&buffer)
check(decoded.count == 2, "challenge / duel round-trip")
if case let .challenge(profile, from, ring)? = decoded.first {
    check(profile.power == 37 && profile.stamina == 64 && from == "peer-1" && ring == nil,
          "challenge keeps profile and sender")
} else {
    check(false, "first message is a challenge")
}
if decoded.count > 1, case let .duel(_, seed, challengerWins, injuries, prep, _) = decoded[1] {
    check(seed == 123_456 && !challengerWins && injuries == ["bump"] && prep == nil,
          "duel keeps seed, winner and injuries")
} else {
    check(false, "second message is a duel")
}

// 围观：新加的字段不写时 JSON 内容不变（旧版本照样解得开）；新消息来回一趟不丢东西
let oldChallenge = VisitMessage.challenge(profile: myCard, from: "peer-1").encodedLine()
let ringChallenge = VisitMessage.challenge(profile: myCard, from: "peer-1", ring: nil).encodedLine()
// JSON object key order is not stable across JSONEncoder instances.
func challengeFields(_ data: Data?) -> NSDictionary? {
    guard let data else { return nil }
    return (try? JSONSerialization.jsonObject(with: data) as? NSDictionary)?["challenge"] as? NSDictionary
}
let oldFields = challengeFields(oldChallenge)
check(oldFields != nil && oldFields == challengeFields(ringChallenge) && oldFields?["ring"] == nil,
      "challenge without ring encodes like before")
let ringJSON = VisitMessage.challenge(profile: myCard, from: "peer-1", ring: true).encodedLine()
    .flatMap { String(data: $0, encoding: .utf8) } ?? ""
check(ringJSON.contains(#""ring":true"#), "challenge carries ring")
buffer = Data()
let opponentCard = CatProfile(name: "煤球", breed: "橘猫", coat: "orange", eye: "amber", petID: nil, accessory: "none",
                              power: 12, stamina: 90)
for message in [VisitMessage.challenge(profile: myCard, from: "peer-1", ring: true),
                .duel(profile: myCard, seed: 9, challengerWins: true, prep: 10),
                .ringside(challenger: myCard, challenged: opponentCard, chance: 0.75, prep: 10),
                .ringResult(seed: 9, challengerWins: true)] {
    if let line = message.encodedLine() { buffer.append(line) }
}
let ringMessages = VisitMessage.drain(&buffer)
check(ringMessages.count == 4, "ringside messages round-trip")
if case let .challenge(_, _, ring)? = ringMessages.first { check(ring == true, "ring survives") }
if ringMessages.count > 1, case let .duel(_, _, _, _, prep, _) = ringMessages[1] { check(prep == 10, "prep survives") }
if ringMessages.count > 2, case let .ringside(challenger, challenged, chance, prep, _) = ringMessages[2] {
    check(challenger.power == 37 && challenged.displayName == "煤球" && chance == 0.75 && prep == 10,
          "ringside keeps both cards, chance and prep")
} else {
    check(false, "third message is ringside")
}
if ringMessages.count > 3, case let .ringResult(seed, challengerWins, _) = ringMessages[3] {
    check(seed == 9 && challengerWins, "ringResult keeps seed and winner")
} else {
    check(false, "fourth message is ringResult")
}

// MARK: Wager & Fish Jar

check(Wager.payout(stake: 2, chance: 0.5) == 4, "even odds: 2 → 4")
check(Wager.payout(stake: 1, chance: 0.25) == 4, "underdog: 1 → 4")
check(Wager.payout(stake: 5, chance: 0.95) == 5, "heavy favourite: stake back only")
check(Wager.payout(stake: 3, chance: 0.6) == 5, "60%: 3 → 5 (floored)")
check(Wager.payout(stake: 1, chance: 0.01) == 20, "chance is clamped to 5%")
check(Wager.payout(stake: 0, chance: 0.5) == 0, "no stake, no payout")
check(Wager.describe(chance: 0.5) == "×2.0" && Wager.describe(chance: 0.25) == "×4.0", "odds label")
for chance in stride(from: 0.05, through: 0.95, by: 0.05) {
    for stake in 1...Wager.maxStake {
        let expected = chance * Double(Wager.payout(stake: stake, chance: chance)) - Double(stake)
        check(expected <= 0.000_001 && expected > -1, "wager never pays more than fair at \(chance) × \(stake)")
    }
}
let jarStore = UserDefaults(suiteName: "coolcat-check-fishjar") ?? .standard
jarStore.removePersistentDomain(forName: "coolcat-check-fishjar")
let jar = MyFishJar(defaults: jarStore, today: "2026-12-07")
check(jar.value == MyFishJar.initial, "jar starts with 10")
check(jar.take(4, today: "2026-12-07") && jar.value == 6, "take 4")
check(!jar.take(7, today: "2026-12-07") && jar.value == 6, "can't take more than there is")
check(jar.take(6, today: "2026-12-07") && jar.value == 0, "empty the jar")
check(!jar.take(1, today: "2026-12-07"), "empty jar refuses")
check(MyFishJar(defaults: jarStore, today: "2026-12-07").value == 0, "jar is saved, no refill the same day")
let tomorrow = MyFishJar(defaults: jarStore, today: "2026-12-08")
check(tomorrow.value == MyFishJar.allowance, "next day tops up to 5")
tomorrow.add(20)
tomorrow.refill(today: "2026-12-09")
check(tomorrow.value == 25, "a full jar isn't topped up")
check(MyFishJar.today(Date(timeIntervalSince1970: 0), calendar: Calendar(identifier: .gregorian)).count == 10,
      "today key is yyyy-MM-dd")
jarStore.removePersistentDomain(forName: "coolcat-check-fishjar")
check(VisitService.protocolVersion >= VisitService.arenaSince, "arena ships in this protocol version")

// MARK: ArenaScript

/// 剧本指纹：每一拳「时间(毫秒)/谁打的/伤害/重拳/烟尘」。Windows 版用同一套种子比对，必须一模一样
func fingerprint(_ script: ArenaScript) -> String {
    script.strikes.map { strike in
        "\(Int((strike.time * 1000).rounded()))\(strike.attacker == .challenger ? "c" : "d")\(strike.damage)"
            + "\(strike.heavy ? "!" : "")\(strike.inCloud ? "~" : "")"
    }.joined(separator: " ")
}

let seeds = [1, 42, 20_261_203, 2_147_483_000]
if CommandLine.arguments.contains("--fingerprints") {
    for seed in seeds {
        for challengerWins in [true, false] {
            print("\(seed) \(challengerWins): \(fingerprint(ArenaScript(seed: seed, challengerWins: challengerWins)))")
        }
    }
}

/// 定死的指纹：改了出拳的排法（随机数的取用顺序、伤害分配）这里就会红，记得 Windows 版一起改
let goldenFingerprints = [
    "1 true": "5239c15 5917c14 6503d33! 7850c8~ 8300d17~ 8750c12~ 9200c8~ 10403c10 11092c7 11755c26!",
    "1 false": "5239d15 5917d14 6503c33! 7850d8~ 8300c17~ 8750d12~ 9200d8~ 10403d10 11092d7 11755d26!",
    "42 true": "5169d16 5833c8 6491d18 7850c17~ 8300c8~ 8750c13~ 9200c13~ 10355d12 11104c10 11676c31!",
    "42 false": "5169c16 5833d8 6491c18 7850d17~ 8300d8~ 8750d13~ 9200d13~ 10355c12 11104d10 11676d31!",
    "20261203 true": "5269c14 5869c12 6500d23! 7850c22!~ 8300d22!~ 8750c12~ 9200c9~ 10393d21 11073d16 11679c31!",
    "20261203 false": "5269d14 5869d12 6500c23! 7850d22!~ 8300c22!~ 8750d12~ 9200d9~ 10393c21 11073c16 11679d31!",
    "2147483000 true": "5174d12 5869d9 6522c20 7850c13~ 8300d15~ 8750c12~ 9200d15~ 10362c20 11096d13 11659c35!",
    "2147483000 false": "5174c12 5869c9 6522d20 7850d13~ 8300c15~ 8750d12~ 9200c15~ 10362d20 11096c13 11659d35!"
]
for (key, expected) in goldenFingerprints {
    let parts = key.split(separator: " ")
    guard parts.count == 2, let seed = Int(parts[0]) else { continue }
    let actual = fingerprint(ArenaScript(seed: seed, challengerWins: parts[1] == "true"))
    check(actual == expected, "fingerprint \(key): \(actual)")
}

for seed in seeds + Array(100..<160) {
    for challengerWins in [true, false] {
        let script = ArenaScript(seed: seed, challengerWins: challengerWins)
        let tag = "seed \(seed) \(challengerWins ? "challenger" : "challenged") wins"
        check(script == ArenaScript(seed: seed, challengerWins: challengerWins), "\(tag): deterministic")
        check(script.strikes.count == 10, "\(tag): ten strikes")
        check(script.strikes.filter(\.inCloud).count == 4, "\(tag): four strikes in the cloud")
        check(script.strikes.last?.attacker == script.winner, "\(tag): the winner lands the last blow")
        check(script.strikes.last?.heavy == true, "\(tag): the last blow is heavy")
        check(zip(script.strikes, script.strikes.dropFirst()).allSatisfy { $0.time < $1.time },
              "\(tag): strikes in order")
        check(script.strikes.allSatisfy { $0.time > ArenaScript.faceOffEnd && $0.time < ArenaScript.roundsEnd },
              "\(tag): strikes land inside the rounds")
        check(script.strikes.allSatisfy { $0.damage >= 0 }, "\(tag): no negative damage")
        let end = ArenaScript.roundsEnd
        check(script.health(of: script.loser, at: end) == 0, "\(tag): the loser is out of health")
        let winnerLeft = script.health(of: script.winner, at: end)
        check(winnerLeft >= 15 && winnerLeft <= 100, "\(tag): the winner keeps 15…100 health (\(winnerLeft))")
        check(script.health(of: .challenger, at: 0) == 100, "\(tag): full health at the start")
    }
}

// MARK: Prep (押注准备时间)

let prepped = ArenaScript(seed: 20_261_203, challengerWins: false, prep: 10)
check(prepped.strikes == ArenaScript(seed: 20_261_203, challengerWins: false).strikes, "prep doesn't change strikes")
check(prepped.totalDuration == ArenaScript.duration + 10 && prepped.betsClose == ArenaScript.introEnd + 10,
      "prep adds ten seconds before the face-off")
check(prepped.scriptTime(1.5) == 1.5, "before the intro ends nothing moves")
let frozen = prepped.scriptTime(ArenaScript.introEnd + 5)
check(frozen < ArenaScript.introEnd && frozen > ArenaScript.introEnd - 0.01
      && prepped.phase(at: frozen) == .intro, "prep freezes on the intro")
check(abs(prepped.scriptTime(prepped.betsClose + 1) - (ArenaScript.introEnd + 1)) < 0.000_001,
      "after prep the timeline shifts back")
check(prepped.prepRemaining(at: ArenaScript.introEnd + 3).map { abs($0 - 7) < 0.000_001 } == true, "countdown")
check(prepped.prepRemaining(at: 1) == nil && prepped.prepRemaining(at: prepped.betsClose) == nil,
      "no countdown outside")
check(ArenaScript(seed: 1, challengerWins: true).scriptTime(5) == 5
      && ArenaScript(seed: 1, challengerWins: true).prepRemaining(at: 4) == nil, "no prep, no freeze")
check(ArenaScript(seed: 1, challengerWins: true, prep: 999).prep == ArenaScript.maxPrep
      && ArenaScript(seed: 1, challengerWins: true, prep: -3).prep == 0
      && ArenaScript(seed: 1, challengerWins: true, prep: .nan).prep == 0, "prep is clamped")
var last = -1.0
for step in 0...Int(prepped.totalDuration * 20) {
    let mapped = prepped.scriptTime(Double(step) / 20)
    check(mapped >= last - 0.000_001, "script time never runs backwards (\(step))")
    last = mapped
}

let sample = ArenaScript(seed: 7, challengerWins: true)
for (battle, intro) in [(sample, 11.5), (prepped, 17.2)] {
    check(abs(battle.playbackTime(intro) - 4.4) < 1e-6, "first round after opening")
    check(abs(battle.playbackTime(battle.playbackDuration) - ArenaScript.duration) < 1e-6, "full exit")
    for tick in 0..<Int(intro*60) {
        let t = battle.playbackTime(Double(tick)/60)
        check(t < 4.4 && battle.health(of:.challenger, at:t) == 100 && battle.health(of:.challenged, at:t) == 100,
              "no damage before FIGHT")
    }
}
check(sample.phase(at: 0) == .descend && sample.phase(at: ArenaScript.duration) == .over, "phase bounds")
check(sample.phase(at: ArenaScript.faceOffEnd) == .rounds, "rounds start after the face-off")
check(sample.fighter(.challenger, at: 0.5).hidden, "fighters are hidden while the cage drops")
check(sample.fighter(.challenger, at: ArenaScript.introEnd).x < 0
      && sample.fighter(.challenged, at: ArenaScript.introEnd).x > 0, "challenger on the left")
let cloudMid = ArenaScript.roundStart(ArenaScript.cloudRound) + ArenaScript.bannerTime + 1
check(sample.cloudTime(at: cloudMid) != nil && sample.fighter(.challenged, at: cloudMid).hidden,
      "fighters vanish into the dust cloud")
check(sample.round(at: ArenaScript.roundStart(2) + 0.1)?.index == 2, "third round index")
check(sample.fighter(.challenged, at: ArenaScript.resultEnd - 0.1).effects == [.tear], "the loser cries")
check(sample.fighter(.challenger, at: ArenaScript.resultEnd - 0.1).effects == [.victory], "the winner celebrates")

if failures > 0 {
    fputs("\(failures) combat check(s) failed\n", stderr)
    exit(1)
}
print("combat checks: PASS")
