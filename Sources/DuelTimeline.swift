import AppKit
import ArcadeArt

/// Both rigs share one clock. The report owns every contact, including sub-hits.
/// Frames below are animator keys at 60 Hz, never wall-clock playback positions.
struct DuelTimeline {
    typealias Side = ArenaScript.Side
    typealias Move = SiameseArena.Move

    struct Take {
        let first: Double
        let contacts: [Double]
        let last: Double
        init(_ first: Double, _ contacts: [Double], _ last: Double) {
            self.first = first
            self.contacts = contacts
            self.last = last
        }

        static func choose(_ move: Move?, black: Bool, variant: Int) -> Take {
            switch (black, move) {
            case (true, .dodge): return Take(347, [374, 401, 439], 474)
            case (false, .dodge): return Take(196, [219], 258)
            case (true, .claws): return Take(475, [514, 527, 543], 583)
            case (false, .claws): return Take(584, [613, 634, 658], 692)
            case (true, .moon): return Take(694, [753], 793)
            case (false, .moon): return Take(260, [307], 345)
            case (true, .counter): return Take(905, [938, 966, 981], 1005)
            case (false, .counter): return Take(798, [854], 896)
            case (true, .finale): return Take(1144, [1223], 1307)
            case (false, .finale): return Take(1006, [1056, 1083, 1105], 1141)
            case (true, nil):
                // The quick cross is the damaging beat of the riposte.
                // Its high third sweep (219) passes under the Siamese vault.
                if variant == 1 { return Take(145, [165, 184], 255) }
                return Take(21, [63], 92)
            case (false, nil): return Take(87, [114], 144)
            }
        }
    }
    struct Cue {
        let side: Side
        let move: Move?
        let title: String?
        let start, hit, end: Double
        let take: Take
        let keys: [(time: Double, frame: Double)]
        let interrupted: Bool
        let carry: [Jab.V]?

        init(
            side: Side, black: Bool, move: Move?, variant: Int, start: Double,
            hit: Double, end: Double, parts: [Double], previous: Cue? = nil
        ) {
            // A block leaves just 90 ms before the reply. Keep its compressed
            // shoulders, supporting paw and gaze through the change of turns.
            interrupted = end - hit < 0.14
            if let previous, previous.interrupted {
                var contact = Jab.score(previous.frame(at: start) / 60)
                contact[18] = Jab.V(1, 0, 0, 0)
                carry = contact
            } else {
                carry = nil
            }
            self.side = side
            self.move = move
            self.start = start
            self.hit = hit
            self.end = end
            title = move.map { black ? String(cString: xhTitle($0.xiaoheiID)) : $0.rawValue }
            let shot = Take.choose(move, black: black, variant: variant)
            take = shot
            var map = [(start, shot.first)]
            // Only claws has multiple HP ticks. Other multi-beat moves have
            // visual feints and a single authoritative hit. Dodge clears mid-flight.
            let anchor = black && move == .dodge ? 401.0 : shot.contacts.last!
            let n = move == .claws ? min(shot.contacts.count, parts.count) : 1
            let firstTick = n > 1 ? parts[parts.count - n] : hit
            if n > 1 {
                for (t, f) in zip(parts.suffix(n), shot.contacts.suffix(n)) {
                    map.append((t, f))
                    if t < hit { map.append((t + min(0.021, (hit - t) * 0.2), f + 1)) }
                }
            } else {
                if anchor == 184 {
                    let tap = start + (hit - start) * 0.49
                    map.append((tap, 165))
                    map.append((tap + 0.024, 167))
                }
                map.append((hit, anchor))
            }
            if move != .dodge {
                let freeze = min((end - hit) * 0.24, move == .finale ? 0.072 : 0.044)
                let stop =
                    Jab.Finale.beats.first { Jab.Finale.time($0.key) == Int(anchor) }?.hold
                    ?? (anchor == 307 ? 6 : anchor == 114 ? 4 : anchor == 165 ? 2 : 3)
                map.append((hit + freeze, anchor + Double(stop)))
            }
            let release = interrupted ? min(shot.last, map.last!.1 + 6) : shot.last
            map.append((end, release))
            keys = map
            wind = min(carry == nil ? 0.118 : 0.132, max(0, (firstTick - start) * (carry == nil ? 0.38 : 0.6)))
        }
        let wind: Double

        func frame(at time: Double) -> Double {
            for (a, b) in zip(keys, keys.dropFirst()) where time <= b.time {
                let u = min(1, max(0, (time - a.time) / max(0.00001, b.time - a.time)))
                return a.frame + (b.frame - a.frame) * u
            }
            return take.last
        }

        func time(at frame: Double) -> Double {
            for (a, b) in zip(keys, keys.dropFirst()) where frame <= b.frame {
                return a.time + (b.time - a.time) * (frame - a.frame) / (b.frame - a.frame)
            }
            return end
        }
    }

    struct Sound {
        let at: Double
        let file: Int
        let volume: Float
    }
    let cues: [Cue]
    let sounds: [Sound]
    let mirrored: Bool
    let blackSide: Side
    let script: ArenaScript

    static func orientation(_ match: ArenaMatch) -> Bool? {
        let left = ArenaLibrary.pet(match.leftCat ?? match.localCard) ?? ""
        let right = ArenaLibrary.pet(match.opponent) ?? ""
        if xhPet(left) != 0 && right == SiamesePet.id {
            return false
        } else if xhPet(right) != 0 && left == SiamesePet.id {
            return true
        } else {
            return nil
        }
    }

    init?(_ match: ArenaMatch) {
        guard let reversed = Self.orientation(match) else { return nil }
        mirrored = reversed
        let black = mirrored ? match.mySide.other : match.mySide
        blackSide = black
        let script = match.script
        self.script = script
        let native = SiameseArena(match)
        var plan = [Cue]()
        var basic = 0
        if script.report == nil, let opener = native.cues.first, opener.move == .dodge {
            plan.append(
                Cue(
                    side: opener.side, black: opener.side == black, move: .dodge, variant: 0,
                    start: 4.04, hit: 4.23, end: 4.4, parts: []))
        }
        let strikes = script.strikes
        var starts = [Double]()
        for (i, s) in strikes.enumerated() {
            if let e = script.report?.events[i] {
                starts.append(Double(e.startMs) / 1000)
            } else {
                let previous = i == 0 ? ArenaScript.faceOffEnd : strikes[i - 1].time + 0.17
                starts.append(max(previous, s.time - (i == strikes.count - 1 ? 0.51 : 0.42)))
            }
        }
        for (i, s) in strikes.enumerated() {
            let event = script.report?.events[i]
            let cast = native.cues.first { $0.hit == s.time }
            let actor = cast?.side ?? s.attacker
            let parts = event?.parts.map { Double($0.ms) / 1000 } ?? [s.time]
            let end = i + 1 < strikes.count ? starts[i + 1] : s.time + (script.isKO ? 0.68 : 0.35)
            guard starts[i] < s.time, s.time < end, parts.allSatisfy({ $0 > starts[i] }) else { return nil }
            let reply = i > 0 && strikes[i - 1].attacker != actor && strikes[i - 1].damage > 0
            let combo = (reply || s.heavy || basic % 2 == 1) && end - s.time >= 0.28 && event?.actionId != "decider"
            plan.append(
                Cue(
                    side: actor, black: actor == black, move: cast?.move, variant: combo ? 1 : 0,
                    start: starts[i], hit: s.time, end: end, parts: parts, previous: plan.last))
            if actor == black && cast == nil { basic += 1 }
        }
        cues = plan
        var sounds = [Sound]()
        for cue in plan {
            if cue.move == .dodge {
                sounds.append(Sound(at: cue.start + 0.02, file: cue.side == black ? 374 : 219, volume: 0.78))
            } else {
                let frame = Int(cue.take.contacts.last!)
                if [307, 753, 1105, 1223].contains(frame) {
                    sounds.append(Sound(at: cue.start + 0.03, file: -frame, volume: 0.66))
                }
                if frame == 184 {
                    sounds.append(Sound(at: cue.time(at: 216), file: 219, volume: 0.38))
                }
                for f in cue.take.contacts {
                    let gain: Float = f == cue.take.contacts.last ? 0.94 : 0.55
                    sounds.append(Sound(at: cue.time(at: f), file: Int(f), volume: gain))
                }
            }
        }
        self.sounds = sounds
    }

    func cue(at time: Double) -> Cue? { cues.first { $0.start <= time && time < $0.end } }

    // Rival turns, a miss or a new round break a chain. A claw burst counts
    // its actual landed parts, never every strike since the opening bell.
    func chain(at time: Double) -> Int32 {
        var count: Int32 = 0
        var last: Side?
        var round = -1
        for (i, strike) in script.strikes.enumerated() {
            let e = script.report?.events[i]
            let number = e?.round ?? script.round(at: strike.time)?.index ?? 0
            let parts = e?.parts.filter { Double($0.ms) / 1000 <= time }.count ?? (strike.time <= time ? 1 : 0)
            if parts == 0 { break }
            if last != strike.attacker || number != round || e?.miss == true { count = 0 }
            if e?.miss != true { count += Int32(parts) }
            last = strike.attacker
            round = number
        }
        return count
    }

    func pose(at time: Double) -> [Jab.V] {
        // Use a shared breathing pose between uninterrupted exchanges. Blend the joints, never
        // crossfade two rasterized cats. Use the short arc for the tail.
        let phase = Float(time * 3.1)
        var idle = Jab.score(Double(9 + 8 * sin(phase)) / 60)
        idle[10].y = phase * 0.51
        if time >= script.fightEnd, script.isKO {
            let age = Float(time - script.fightEnd)
            let down = Jab.smooth(0, 0.42, age)
            let loser = script.loser == blackSide ? 0 : 1
            let sign: Float = loser == 0 ? 1 : -1
            let sink = down * (1 + 0.09 * sin(16 * age) * exp(-2 * age))
            idle[loser] += Jab.V(-20 * sign, 26, -9 * sign, 14) * sink
            idle[2 + loser] += Jab.V(-18 * sign, loser == 0 ? 34 : 39, 0.097 * sign, -0.03) * sink
            idle[5][loser] = down
            idle[4][2 * loser] -= 0.36 * down
            idle[4][2 * loser + 1] += 0.21 * down
            idle[11 + loser * 3] += Jab.V(-20 * sign, 26, 0, 0) * sink
            idle[12 + loser * 3] += Jab.V(-10 * sign, 14, 0, 0) * sink
            idle[3 - loser].y -= 18 * down
        }
        guard let cue = cue(at: time) else { return idle }
        var rig = Jab.score(cue.frame(at: time) / 60)
        let age = Float(time - cue.start)
        let remaining = Float(cue.end - time)
        let release = cue.take.last == 255 ? 0.105 : 0.25
        let settle = Jab.smooth(0, Float(min(release, 0.79 * (cue.end - cue.hit))), remaining)
        let approach = Jab.smooth(0, Float(cue.wind), age)
        if let carry = cue.carry, approach < 1 {
            idle = carry
        }
        let weight = approach * (cue.interrupted ? 1 : settle)
        if cue.interrupted {
            // Keep the body in recoil but let the lens settle for the reply.
            let lens = Jab.V(1, 0, 0, 0)
            rig[18] = lens + settle * (rig[18] - lens)
        }
        if weight < 1 {
            let angle = rig[10].y - idle[10].y
            rig[10].y = idle[10].y + atan2(sin(angle), cos(angle))
            let clock = rig[10].x
            for i in 0...38 where i != 27 && i != 28 {
                rig[i] = idle[i] + weight * (rig[i] - idle[i])
            }
            rig[10].x = clock
            rig[40].w = idle[40].w + weight * (rig[40].w - idle[40].w)
        }
        return rig
    }
}
