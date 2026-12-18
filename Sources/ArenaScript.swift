import CoreGraphics
import Foundation

// MARK: - Arena Script

/// 八角笼约架的剧本：只由种子和谁赢算出来，两边屏幕各演各的、演的是同一场。
///
///     0.0  升台（剧本时间）          1.0  两只猫跳进笼子      2.2  亮相（名字、战斗力、VS）
///     3.4  对峙                  4.4  三个回合：第 1、3 回合一拳一拳对打，第 2 回合滚成一团烟尘
///     12.2 K.O.（输的被打飞）    13.8 结果（涨跌）        17.0 笼子升走          17.8 散场
///
/// 准备时间（prep，两边都认得围观时 30 秒）：亮相演完先定格在亮相上，倒数 prep 秒给同事们押注，之后整条时间线往后挪 prep 秒。
/// 剧本里的时间都按没有准备时间算：客户端先用 playbackTime 把开场时间换成剧本时间
///
/// 坐标：x 是笼子地面上的位置（−1 左边笼壁 … 1 右边笼壁，发起方在左），lift 是离地多高（笼子地面宽的一半为 1）
struct ArenaScript: Equatable {
    enum Side: Equatable {
        case challenger, challenged

        var other: Side { self == .challenger ? .challenged : .challenger }
    }

    enum Phase: Int, Comparable {
        case descend, entrance, intro, faceOff, rounds, knockout, result, lift, over

        static func < (lhs: Phase, rhs: Phase) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// 一拳
    struct Strike: Equatable {
        let time: Double
        let attacker: Side
        let damage: Int
        let heavy: Bool
        /// 在烟尘里打的（看不见出拳，只掉血）
        let inCloud: Bool
        let label: String
    }

    /// 猫身上冒什么
    enum Effect: Equatable {
        case hackles
        case anger(CGFloat)
        case stars(CGFloat)
        case victory
        case tear
    }

    /// 一只猫这一刻的样子
    struct Fighter: Equatable {
        var x: CGFloat
        var lift: CGFloat = 0
        var pose: RoamPose = .stand
        var facing: CGFloat
        var crouch: CGFloat = 0
        var shake: CGFloat = 0
        var effects: [Effect] = []
        var hidden = false
    }

    static let descendEnd = 1.0
    static let entranceEnd = 2.2
    static let introEnd = 3.4
    static let faceOffEnd = 4.4
    static let roundLength = 2.6
    static let roundCount = 3
    /// 每回合开头亮「第 N 回合」的时间
    static let bannerTime = 0.5
    static let roundsEnd = faceOffEnd + roundLength * Double(roundCount)
    static let knockoutEnd = roundsEnd + 1.6
    static let resultEnd = knockoutEnd + 3.2
    static let duration = resultEnd + 0.8
    /// 烟尘回合（第 2 回合）
    static let cloudRound = 1
    /// 站位：离笼子中间多远
    static let stance: CGFloat = 0.42
    /// 出拳冲到离中间多近
    static let reach: CGFloat = 0.12
    private static let labels = ["啪！", "砰！", "喵！", "嗷！", "嘭！", "咚！"]

    /// 押注的准备时间上限（对方发来的再长也只认这么多）
    static let maxPrep = 30.0

    let seed: Int
    let challengerWins: Bool
    /// 亮相后定格倒数多少秒（0 = 不停，旧版本对旧版本）
    let prep: Double
    private(set) var strikes: [Strike]

    var winner: Side { challengerWins ? .challenger : .challenged }
    var loser: Side { winner.other }

    init(seed: Int, challengerWins: Bool, prep: Double = 0) {
        self.seed = seed
        self.challengerWins = challengerWins
        self.prep = min(Self.maxPrep, max(0, prep.isFinite ? prep : 0))
        strikes = Self.makeStrikes(seed: seed, winner: challengerWins ? .challenger : .challenged)
    }

    private(set) var report: BattleReport?
    var fightEnd: Double { report?.events.last.map { Double($0.contactMs) / 1000 + 0.28 } ?? Self.roundsEnd }
    var isKO: Bool { report == nil || report?.endReason == "ko" }
    var verdictEnd: Double { fightEnd + (isKO ? 1.6 : 0) }
    var awardEnd: Double { verdictEnd + 3.2 }

    init?(report: BattleReport) {
        guard report.valid else { return nil }
        seed = 0
        prep = 0
        challengerWins = report.winner == 0
        self.report = report
        strikes = report.events.map {
            Strike(time: Double($0.contactMs)/1000, attacker: $0.actor == 0 ? .challenger : .challenged,
                   damage: $0.damage, heavy: $0.crit || $0.actionId == "finale", inCloud: false, label: $0.label)
        }
    }

    func redistributingDamage(_ weights: [Int]) -> Self {
        guard report == nil, weights.count == strikes.count, weights.allSatisfy({ (25...400).contains($0) }) else { return self }
        var copy = self
        for side in [Side.challenger, .challenged] {
            let hits = strikes.indices.filter { strikes[$0].attacker == side }
            guard hits.contains(where: { weights[$0] != 100 }) else { continue }
            let budget = hits.reduce(0) { $0 + strikes[$1].damage }
            let total = hits.reduce(0) { $0 + strikes[$1].damage * weights[$1] }
            guard total > 0 else { continue }
            var cumulative = 0, given = 0
            for i in hits {
                let hit = strikes[i]
                cumulative += hit.damage * weights[i]
                let amount = budget * cumulative / total - given
                given += amount
                copy.strikes[i] = Strike(time: hit.time, attacker: side, damage: amount,
                                         heavy: hit.heavy, inCloud: hit.inCloud, label: hit.label)
            }
        }
        return copy
    }

    // MARK: Prep

    /// 整场多长（含准备时间）
    var totalDuration: Double { awardEnd + 0.8 + prep }
    /// 押注截止（rawTime）：准备时间倒数完，开始对峙
    var betsClose: Double { Self.introEnd + prep }

    /// rawTime 换成剧本时间：准备时间里定格在亮相的最后一刻，之后往回挪 prep 秒
    func scriptTime(_ rawTime: Double) -> Double {
        guard prep > 0, rawTime >= Self.introEnd - Self.prepHold else { return rawTime }
        if rawTime < betsClose - Self.prepHold { return Self.introEnd - Self.prepHold }
        return rawTime - prep
    }

    /// 准备时间还剩几秒（不在准备时间里 = nil）
    func prepRemaining(at rawTime: Double) -> Double? {
        guard prep > 0, rawTime >= Self.introEnd, rawTime < betsClose else { return nil }
        return betsClose - rawTime
    }

    /// 定格在亮相结束前这么一点（停在 intro 上：VS 还亮着、两只猫竖着毛对视）
    private static let prepHold = 0.001

    // Preserve the LAN wager deadline and the original 4.4 s combat clock.
    // If betting is still open at VS, loop just the lights and cheering crowd.
    static let openingEnd = 11.5
    private var hold: Double { max(0, betsClose - 7.7) }
    var playbackDuration: Double { awardEnd + 0.8 + Self.openingEnd - Self.faceOffEnd + hold }
    func openingTime(_ raw: Double) -> Double {
        if raw < 7.7 || raw >= 7.7 + hold { return raw < 7.7 ? raw : raw - hold }
        let u = (raw - 7.7) / hold
        return 7.7 + 0.38 * sin(4 * .pi * u)
    }
    func playbackTime(_ raw: Double) -> Double {
        let t = raw - (Self.openingEnd + hold)
        if t >= 0 { return Self.faceOffEnd + t }
        if raw <= 7.7 { return max(0, raw) * Self.introEnd / 7.7 }
        return Self.introEnd + max(0, raw - 7.7 - hold) / (Self.openingEnd - 7.7) * (Self.faceOffEnd - Self.introEnd)
    }

    // MARK: Timeline

    func phase(at time: Double) -> Phase {
        if time < Self.descendEnd { return .descend }
        if time < Self.entranceEnd { return .entrance }
        if time < Self.introEnd { return .intro }
        if time < Self.faceOffEnd { return .faceOff }
        if time < fightEnd { return .rounds }
        if time < verdictEnd { return .knockout }
        if time < awardEnd { return .result }
        if time < awardEnd + 0.8 { return .lift }
        return .over
    }

    static func roundStart(_ index: Int) -> Double { faceOffEnd + roundLength * Double(index) }

    /// 第几回合（0 起）、开打多久了
    func round(at time: Double) -> (index: Int, age: Double)? {
        guard phase(at: time) == .rounds else { return nil }
        if let events = report?.events {
            guard let event = events.last(where: { Double($0.startMs)/1000 <= time }),
                  let first = events.first(where: { $0.round == event.round }) else { return nil }
            return (event.round - 1, time - Double(first.startMs)/1000)
        }
        let index = min(Self.roundCount - 1, Int((time - Self.faceOffEnd) / Self.roundLength))
        return (index, time - Self.roundStart(index))
    }

    /// 烟尘回合演到第几秒（不在烟尘里打 = nil）
    func cloudTime(at time: Double) -> Double? {
        guard report == nil else { return nil }
        let start = Self.roundStart(Self.cloudRound) + Self.bannerTime
        let end = Self.roundStart(Self.cloudRound + 1)
        return time >= start && time < end ? time - start : nil
    }

    static var cloudDuration: Double { roundLength - bannerTime }

    /// 血量 0…100：挨一拳 0.25 秒内掉下去
    func health(of side: Side, at time: Double) -> Double {
        if let report {
            let index = side == .challenger ? 0 : 1
            var hp = 100
            for event in report.events {
                if Double(event.contactMs) / 1000 <= time { hp = event.hp[index]; continue }
                if event.target == index {
                    for part in event.parts where Double(part.ms) / 1000 <= time { hp -= part.damage }
                }
                break
            }
            return Double(hp)
        }
        var health = 100.0
        for strike in strikes where strike.attacker != side && strike.time <= time {
            health -= Double(strike.damage) * min(1, (time - strike.time) / 0.25)
        }
        return max(0, health)
    }

    /// 最近 0.42 秒内看得见的命中（画爆炸星用）：哪一拳、过去多久了
    func impacts(at time: Double) -> [(strike: Strike, age: Double)] {
        strikes.compactMap { strike in
            let age = time - strike.time
            return !strike.inCloud && age >= 0 && age < 0.42 ? (strike, age) : nil
        }
    }

    /// 打到现在一共几拳（连击数）
    func strikeCount(at time: Double) -> Int { strikes.filter { $0.time <= time }.count }

    // MARK: Fighters

    /// 这只猫这一刻在哪、什么姿势。发起方在左边（x < 0），朝右
    func fighter(_ side: Side, at time: Double) -> Fighter {
        let dir: CGFloat = side == .challenger ? -1 : 1
        let facing = -dir
        var fighter = Fighter(x: dir * Self.stance, facing: facing)
        switch phase(at: time) {
        case .descend:
            fighter.hidden = true
        case .entrance:
            // 从笼子外面一跃而入：跳起来的弧线，落地压一下
            let progress = CGFloat((time - Self.descendEnd) / (Self.entranceEnd - Self.descendEnd))
            let jump = min(1, progress / 0.8)
            fighter.x = dir * (1.35 - (1.35 - Self.stance) * jump)
            fighter.lift = 0.55 * 4 * jump * (1 - jump)
            fighter.pose = jump < 1 ? .air : .land
            if jump >= 1 { fighter.crouch = 1 - (progress - 0.8) / 0.2 }
        case .intro:
            fighter.pose = .stand
            fighter.effects = [.anger(CGFloat(min(1, (time - Self.entranceEnd) / 0.6)))]
        case .faceOff:
            fighter.pose = time - Self.introEnd < 0.6 ? .stalk : .wiggle
            fighter.effects = [.hackles]
        case .rounds:
            fighter = roundFighter(side, base: fighter, at: time)
        case .knockout:
            fighter = knockoutFighter(side, base: fighter, at: time)
        case .result, .lift, .over:
            let won = side == winner
            fighter.pose = won ? .stand : .crouch
            fighter.crouch = won ? 0 : 0.6
            fighter.x = won || !isKO ? dir * Self.stance : dir * 0.78
            fighter.effects = [won ? .victory : .tear]
        }
        return fighter
    }

    /// 回合里：站位压低身子，出拳的冲过去、挨打的往后一缩
    private func roundFighter(_ side: Side, base: Fighter, at time: Double) -> Fighter {
        var fighter = base
        let dir: CGFloat = side == .challenger ? -1 : 1
        fighter.pose = .stalk
        fighter.crouch = 0.3
        if cloudTime(at: time) != nil {
            fighter.hidden = true
            return fighter
        }
        for strike in strikes where !strike.inCloud {
            let delta = time - strike.time
            guard delta > -0.3, delta < 0.6 else { continue }
            if strike.attacker == side {
                if delta < -0.12 {
                    // 蓄力：往后一缩、扭屁股
                    fighter.pose = .wiggle
                    fighter.x = dir * (Self.stance + 0.04)
                } else if delta < 0 {
                    // 扑出去
                    let leap = CGFloat((delta + 0.12) / 0.12)
                    fighter.pose = .air
                    fighter.x = dir * (Self.stance - (Self.stance - Self.reach) * leap)
                    fighter.lift = 0.18 * sin(leap * .pi * 0.9)
                } else if delta < 0.35 {
                    // 打中了，弹回站位
                    let back = CGFloat(delta / 0.35)
                    fighter.pose = back < 0.5 ? .land : .stalk
                    fighter.x = dir * (Self.reach + (Self.stance - Self.reach) * back)
                }
            } else if strike.damage == 0 && delta > -0.14 && delta < 0.25 {
                fighter.pose = .air
                fighter.lift = 0.16 * sin(CGFloat((delta + 0.14) / 0.39) * .pi)
            } else if delta >= 0 && strike.damage > 0 {
                // 挨打：往后一滑、抖一下，重的冒金星
                let hurt = CGFloat(min(1, delta / 0.3))
                fighter.x = dir * (Self.stance + 0.1 * sin(hurt * .pi * 0.5))
                fighter.shake = delta < 0.3 ? 1 - hurt : 0
                fighter.pose = .crouch
                fighter.crouch = 0.8 * (1 - hurt) + 0.3
                if strike.heavy { fighter.effects = [.stars(CGFloat(min(1, delta / 0.6)))] }
            }
        }
        return fighter
    }

    /// K.O.：输的被打飞、摔在笼边冒金星；赢的站着喘气
    private func knockoutFighter(_ side: Side, base: Fighter, at time: Double) -> Fighter {
        var fighter = base
        let dir: CGFloat = side == .challenger ? -1 : 1
        let age = time - fightEnd
        if side == winner {
            fighter.pose = .stand
            fighter.effects = [.anger(1)]
            return fighter
        }
        let flight = CGFloat(min(1, age / 0.55))
        fighter.x = dir * (Self.stance + (0.78 - Self.stance) * flight)
        if flight < 1 {
            fighter.pose = .air
            fighter.lift = 0.35 * 4 * flight * (1 - flight)
        } else {
            fighter.pose = .crouch
            fighter.crouch = 1
            fighter.effects = [.stars(CGFloat(min(1, (age - 0.55) / 0.8)))]
        }
        return fighter
    }

    // MARK: Strikes

    /// 排出一场的十拳：第 1、3 回合各三拳（看得见），烟尘回合四拳（只掉血）；最后一拳一定是赢家打的，打空输家的血
    private static func makeStrikes(seed: Int, winner: Side) -> [Strike] {
        var rng = SplitMix(seed: UInt64(truncatingIfNeeded: seed))
        var plan: [(time: Double, inCloud: Bool)] = []
        for round in 0..<roundCount {
            let start = roundStart(round)
            if round == cloudRound {
                for offset in [0.35, 0.8, 1.25, 1.7] { plan.append((start + bannerTime + offset, true)) }
            } else {
                for offset in [0.75, 1.4, 2.05] { plan.append((start + offset + Double(rng.next()) * 0.12, false)) }
            }
        }
        // 谁出的拳：赢家多一些（六成），最后一拳归赢家
        var attackers = plan.indices.map { _ in rng.next() < 0.6 ? winner : winner.other }
        attackers[attackers.count - 1] = winner
        // 输家的 100 血分给赢家打的那几拳（最后一拳分量加重）；赢家剩 15…64 血，分给输家打的那几拳
        let weights = plan.indices.map { _ in 0.6 + Double(rng.next()) * 0.8 }
        let winnerLeft = attackers.contains(winner.other) ? 15 + Int(rng.next() * 50) : 100
        var damage = Array(repeating: 0, count: plan.count)
        for side in [winner, winner.other] {
            let total = side == winner ? 100 : 100 - winnerLeft
            let hits = plan.indices.filter { attackers[$0] == side }
            guard let last = hits.last else { continue }
            let shares = hits.map { $0 == plan.count - 1 ? weights[$0] * 1.8 : weights[$0] }
            let sum = shares.reduce(0, +)
            var given = 0
            for (offset, index) in hits.enumerated() where index != last {
                damage[index] = Int(Double(total) * shares[offset] / sum)
                given += damage[index]
            }
            damage[last] = total - given
        }
        return plan.indices.map { index in
            Strike(time: plan[index].time, attacker: attackers[index], damage: damage[index],
                   heavy: damage[index] >= 22 || index == plan.count - 1, inCloud: plan[index].inCloud,
                   label: labels[Int(rng.next() * CGFloat(labels.count)) % labels.count])
        }
    }
}
