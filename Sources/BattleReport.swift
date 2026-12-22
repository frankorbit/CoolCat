import Foundation

/// Only the authenticated server can supply a ranked report. It is never decoded from VisitMessage.
struct PawWallet: Decodable, Equatable {
    let balance, stamps, earned, bought, bets, price, limit, day, seq: Int
    var craftVersion: Int?
    let opened: Bool
    let items: [String]
}
struct FishLottery: Decodable, Equatable {
    struct Letter: Decodable, Equatable, Identifiable {
        let day, hits, prize, seen: Int
        let number, draw: String
        var id: Int { day }
    }
    struct Page: Decodable {
        let letters: [Letter]
        let more: Bool
    }
    let day, unread: Int
    let sales, more: Bool
    let ticket, previous: String?
    let letters: [Letter]
}

struct BattleState: Decodable {
    var randomStyles: Bool?
    var lottery: FishLottery?
    var wallet: PawWallet?
    let power, xp, need, stamina, style, wins, losses, fish: Int
    let atk200, def200, speed, crit, evade: Int
    let now: Double
    let last: String?
    let matches: [BattleTicket]
    // Missing on servers predating the public standings.
    var conductVersion, punchesToday, abusiveToday, conductPenalty: Int?
    var conductWords: [String]?
    var conductUntil: Double?
    var conductReason: String {
        if (abusiveToday ?? 0) > 0 { return (punchesToday ?? 0) >= 2 ? "揍猫和不文明带话" : "不文明带话" }
        return "今日揍猫 \(punchesToday ?? 0) 拳"
    }
    var conductNotice: String? {
        guard let end = conductUntil, end > now else { return nil }
        if let amount = conductPenalty, amount > 0 {
            return "\(conductReason) · 正式赛战力 −\(amount) · 北京时间零点恢复"
        }
        return punchesToday == 1 ? "今日已揍 1 拳，再揍会降低今天的正式赛胜率" : nil
    }
    var fedToday: Int?
    var effortAck: [String]?
    var roamLease: Int?
    var reuseStandings: Bool?
    var weekStart: Int?
    var medals: [Medal]?
    struct Medal: Decodable, Equatable, Identifiable {
        let weekStart, wins, losses: Int
        var id: Int { weekStart }
    }
    var leaders: [Standing]?
    var myRank: Int?
    var betBoard: BetBoard?
    struct BetBoard: Decodable {
        struct Entry: Decodable {
            let rank, profit: Int
            let name: String
            let mine: Bool
        }
        let rows: [Entry]
        let total, myRank, myProfit: Int
    }
    var championPeer: Int?
    var bulletins: [Bulletin]?
    struct Standing: Decodable {
        let name: String
        let wins, losses: Int
        let mine: Bool
    }
    struct Bulletin: Decodable {
        let key, winner, loser, champion: String
        let crowned, ko: Bool
        let at: Double
    }
}

struct BattleResponse: Decodable {
    let match: BattleTicket
    let now: Double
}

struct BattleTicket: Decodable {
    struct Award: Decodable { let power, stamina, xp: Int }
    struct Fighter: Decodable {
        let uid, power, stamina, winXP, loseXP, style: Int
        let name, breed, coat, eye, petID, accessory: String
        // Ignore an unrecognized cosmetic extension without losing the battle report.
        struct Cosmetic: Decodable {
            let spec: PetSpec?
            init(from decoder: Decoder) throws { spec = try? PetSpec(from: decoder) }
        }
        var petSpec: Cosmetic?
        var siameseSanta: Bool?
        var injuries: [String]?
        var card: CatProfile {
            var p = CatProfile(name: name, breed: breed, coat: coat, eye: eye,
                               petID: petID.isEmpty ? nil : petID, accessory: accessory, petSpec: petSpec?.spec,
                               injuries: injuries, power: power, stamina: stamina)
            p.siameseSanta = siameseSanta
            return p
        }
    }
    let id, phase: String
    let rulesVersion, odds: Int
    let deadline: Double
    let playAt: Double?
    var endsAt: Double?
    struct Support: Decodable { let redFans, blueFans, redFish, blueFish: Int }
    var support: Support?
    var winnerSide: Int?
    var pawEligible: Bool?
    var pawReward: Int?
    var watchDraw, watchJoined: Bool?
    var watchFish: Int?
    let fighters: [Fighter]
    let side: Int?
    let stake, payout: Int
    let report: BattleReport?
    let awards: [Award]?
    var supported: Bool { rulesVersion == 2 && fighters.count == 2 && (1..<10000).contains(odds) }
}

struct BattleReport: Decodable, Equatable {
    struct Part: Decodable, Equatable { let ms, damage: Int }
    struct Event: Decodable, Equatable {
        let seq, round, actor, target, startMs, contactMs, damage: Int
        let hp, rage: [Int]
        let actionId: String
        let miss, crit, parry: Bool
        let parts: [Part]
        var label: String { label(skill: nil) }
        func label(skill: String?) -> String {
            if miss { return "闪避" }
            if parry { return "格挡" }
            let name = skill ?? ["claws":"幻影连爪", "moon":"月牙突袭", "counter":"极限反击",
                        "finale":"星夜狂舞", "decider":"抢先命中"][actionId] ?? ""
            return (crit ? "暴击 " : "") + name + " −\(damage)"
        }
    }
    let winner: Int
    let endReason: String
    let events: [Event]

    var valid: Bool {
        guard (0...1).contains(winner), (1...13).contains(events.count),
              ["ko","points","decider"].contains(endReason) else { return false }
        var hp = [100,100], last = 4399
        for (i,e) in events.enumerated() {
            guard e.seq == i, (0...1).contains(e.actor), e.target == 1-e.actor,
                  (1...6).contains(e.round), e.startMs > last, (4400...20000).contains(e.contactMs),
                  (1...3).contains(e.parts.count), e.parts.last?.ms == e.contactMs,
                  e.rage.count == 2, e.rage.allSatisfy({ (0...100).contains($0) }),
                  hp.min()! > 0, (0...hp[e.target]).contains(e.damage), e.miss == (e.damage == 0) else { return false }
            last = e.startMs
            var amount = 0
            for part in e.parts {
                guard part.ms > last, (0...100).contains(part.damage) else { return false }
                amount += part.damage
                last = part.ms
            }
            hp[e.target] -= amount
            guard amount == e.damage, hp == e.hp else { return false }
        }
        return hp[winner] > hp[1-winner] && (endReason != "ko" || hp[1-winner] == 0)
    }
}
