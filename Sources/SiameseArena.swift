import AppKit
import ArcadeArt

/// Choreography only. All events use the existing shared script clock and strike list.
/// Canonical coordinates are relative to the mat center, facing right, with y down.
struct SiameseArena {
    enum Move: String, CaseIterable {
        case dodge = "灵巧闪避"
        case claws = "幻影连爪"
        case moon = "月牙突袭"
        case counter = "极限反击"
        case finale = "星夜狂舞"

        var xiaoheiID: Int32 {
            switch self {
            case .dodge: return Int32(XHStep)
            case .claws: return Int32(XHShadows)
            case .moon: return Int32(XHPalm)
            case .counter: return Int32(XHBell)
            case .finale: return Int32(XHDragon)
            }
        }
    }

    struct Cue: Equatable {
        let move: Move
        let side: ArenaScript.Side
        let hit: Double
        let start: Double
        var end: Double
        var clip: VisitPack.Skill?
        var xiaohei = false
        var parts = 1
        var title: String { xiaohei ? String(cString: xhTitle(move.xiaoheiID)) : clip?.title ?? move.rawValue }
        var closeUp: Bool { !xiaohei && (clip == nil || clip?.closeUp == true) }
    }

    let cues: [Cue]

    init(_ match: ArenaMatch, packs: [String: VisitPack]? = nil, nativeEffects: Bool = true) {
        let left = match.leftCat ?? match.localCard
        let script = match.script
        var plan = [Cue]()
        if let report = script.report {
            let moves: [String: Move] = ["claws": .claws, "moon": .moon, "counter": .counter,
                                          "finale": .finale, "dodge": .dodge]
            for (index, event) in report.events.enumerated() {
                let key = event.miss ? "dodge" : event.actionId
                let actor = event.miss ? event.target : event.actor
                let side: ArenaScript.Side = actor == 0 ? .challenger : .challenged
                let card = side == match.mySide ? left : match.opponent
                guard let move = moves[key], let pet = ArenaLibrary.pet(card) else { continue }
                let native = nativeEffects && xhPet(pet) != 0
                let clip = native ? nil : packs?[pet]?.skills.first { $0.id == key }
                guard native || VectorCatSkin.supports(pet) || clip != nil else { continue }
                let hit = Double(event.contactMs) / 1000
                let next = index+1 < report.events.count ? Double(report.events[index+1].startMs)/1000 : script.fightEnd
                plan.append(Cue(move: move, side: side, hit: hit, start: Double(event.startMs)/1000,
                                end: min(next, hit + 0.35), clip: clip,
                                xiaohei: native, parts: event.parts.count))
            }
            cues = plan
            return
        }
        func append(_ cue: Cue, slot: VisitPack.Skill.Slot, index: Int) {
            let card = cue.side == match.mySide ? left : match.opponent
            guard let pet = card?.petSpec?.id ?? card?.petID else { return }
            if nativeEffects && xhPet(pet) != 0 {
                var native = cue
                native.xiaohei = true
                plan.append(native)
                return
            }
            // The exporter, offline preview and legacy duels use native artwork.
            guard let packs else {
                if VectorCatSkin.supports(pet) { plan.append(cue) }
                return
            }
            guard let pack = packs[pet] else {
                // A downloaded calico clip must participate in the same cast
                // plan as on older receivers. Native motion is the fallback.
                if nativeEffects && (pet == VectorCatSkin.calico.rawValue || pet == VectorCatSkin.tiger.rawValue) { plan.append(cue) }
                return
            }
            let choices = pack.skills.filter { $0.slot == slot }
            guard !choices.isEmpty else { return }
            // Preserve the original three-hit combo. Larger rotations and
            // additional openers/finishers use a seeded starting position.
            let rotate = choices.count > (slot == .attack ? 3 : 1)
            let start = rotate ? Int(UInt(bitPattern: script.seed) % UInt(choices.count)) : 0
            let clip = choices[(start + index) % choices.count]
            let roll = SplitMix.hash(script.seed, Int(cue.hit * 1000), cue.side == .challenger ? 0 : 1)
            guard clip.chance == 100 || roll * 100 < CGFloat(clip.chance) else { return }
            // Reaction templates drive the *other* fighter only. The artwork
            // is addressed by the manifest, even for IDs unknown to this build.
            let reaction: Move =
                slot == .opening
                ? .dodge
                : slot == .finish
                    ? .finale
                    : clip.counter == true ? .counter : (clip.closeUp == true && clip.id == "moon" ? .moon : .claws)
            plan.append(
                Cue(
                    move: reaction, side: cue.side, hit: cue.hit, start: cue.start,
                    end: cue.end, clip: clip))
        }
        for side: ArenaScript.Side in [.challenger, .challenged] {
            append(
                Cue(
                    move: .dodge, side: side, hit: ArenaScript.introEnd + 0.5,
                    start: ArenaScript.introEnd, end: ArenaScript.faceOffEnd), slot: .opening, index: 0)
            if !plan.isEmpty { break }
        }
        let visible = script.strikes.filter { !$0.inCloud }
        let rotation: [Move] = [.claws, .moon, .counter]
        for (i, strike) in visible.enumerated() {
            let count = visible.prefix(i).filter { $0.attacker == strike.attacker }.count
            let last = i == visible.count - 1
            let move = last ? Move.finale : rotation[count % rotation.count]
            let start =
                i == 0
                ? strike.time - 0.36
                : max(
                    strike.time - (last ? 0.46 : 0.34),
                    visible[i - 1].time + 0.22)
            let end = last ? ArenaScript.knockoutEnd : min(strike.time + 0.34, visible[i + 1].time - 0.30)
            append(
                Cue(move: move, side: strike.attacker, hit: strike.time, start: start, end: end),
                slot: last ? .finish : .attack, index: count)
        }
        // The finisher needs a longer wind-up. Only trim overlapping recovery frames.
        for i in plan.indices.dropFirst() where plan[i - 1].end > plan[i].start {
            plan[i - 1].end = plan[i].start
        }
        cues = plan
    }

    func moment(at time: Double) -> Moment? {
        guard let cue = cues.first(where: { $0.start <= time && time < $0.end }) else { return nil }
        return Moment(cue: cue, time: time)
    }

    struct Moment {
        let cue: Cue
        let time: Double
        var age: CGFloat { CGFloat(time - cue.hit) }
        var move: Move { cue.move }
        var wind: CGFloat { CGFloat(cue.hit - cue.start) }
        var recovery: CGFloat { CGFloat(cue.end - cue.hit) }
        var u: CGFloat { age < 0 ? age / wind : age / recovery }
        var visible: CGFloat {
            if !cue.closeUp { return ease(-1, -0.7, u) * (1 - ease(0.62, 1, u)) }
            return ease(-0.92, -0.68, u) * (1 - ease(move == .finale ? 0.29 : 0.52, move == .finale ? 0.54 : 0.9, u))
        }
        var hidePlates: CGFloat { bump(-1, -0.88, move == .finale ? 0.54 : 0.89, move == .finale ? 0.7 : 1) }
        var night: CGFloat { move == .finale ? ease(-1, -0.32, u) * (1 - ease(0.40, 0.94, u)) : 0 }
        func ease(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
            let v = min(1, max(0, (x - a) / (b - a)))
            return v * v * (3 - 2 * v)
        }
        func bump(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            ease(a, b, u) * (1 - ease(c, d, u))
        }

        // The opponent makes a short approach before the dodge or riposte.
        private func standardOpponent(_ base: ArenaScript.Fighter) -> ArenaScript.Fighter {
            var target = base
            let side: CGFloat = cue.side == .challenger ? 1 : -1
            if move == .dodge {
                let rush = bump(-0.68, -0.03, 0.20, 0.92)
                target.x = side * (ArenaScript.stance - 0.40 * rush)
                target.lift = 0.09 * sin(.pi * rush)
                target.pose = rush > 0.32 ? .air : .stalk
                target.effects = []
            } else if move == .counter {
                let rush = bump(-0.98, -0.33, -0.18, 0.53)
                target.x -= side * 0.18 * rush
                if u < 0 { target.pose = .stalk }
                target.lift += 0.12 * bump(0, 0.28, 0.36, 0.92)
            } else if move == .finale && age > 0 && cue.end == ArenaScript.knockoutEnd {
                // One continuous flight across the round/KO boundary.
                let t = min(1, age / CGFloat(ArenaScript.roundsEnd + 0.55 - cue.hit))
                target.x = side * (ArenaScript.stance + 0.36 * (1 - pow(1 - t, 2)))
                // Keep the unscaled defender below the live health strip.
                target.lift = (cue.xiaohei ? 0.16 : 0.43) * 4 * t * (1 - t)
                if t < 1 { target.pose = .air }
            }
            return target
        }

        var focus: CGFloat { bump(-1, -0.38, move == .finale ? 0.26 : 0.32, 1) }
        var recoil: CGFloat { ease(0, 0.13, age) * (1 - ease(0.5, 1, u)) }
        var swat: CGFloat { bump(-0.79, -0.06, 0.12, 0.76) }

        // A defender with a custom skin keeps its own renderer. Move it clear of the blade.
        func opponent(_ base: ArenaScript.Fighter) -> ArenaScript.Fighter {
            guard cue.closeUp else { return standardOpponent(base) }
            var target = base
            let side: CGFloat = cue.side == .challenger ? 1 : -1
            let distance: CGFloat
            switch move {
            case .dodge: distance = 133 - 42 * swat
            case .claws: distance = 162 + 20 * recoil
            case .moon: distance = 177 + 17 * recoil
            case .counter: distance = 156 - 41 * swat + 21 * recoil
            case .finale: distance = 165 + 34 * recoil
            }
            target.x += (side * distance / 250 - target.x) * focus
            let lift = flight + (move == .counter ? 0.12 * recoil : 0)
            target.lift += (lift - target.lift) * focus
            if focus > 0.45 {
                target.effects = []
                if lift > 0.03 {
                    target.pose = .air
                } else if age < 0 || move == .dodge {
                    target.pose = .stalk
                } else {
                    target.pose = .crouch
                }
            }
            return target
        }
        var flight: CGFloat {
            guard move == .finale else { return 0 }
            let t = min(1, max(0, age / 0.62))
            return 1.14 * t * (1 - t)
        }

        struct Pose {
            var rig: SiameseActionFrame
            var x: CGFloat
            var y: CGFloat
            var scale: CGFloat
            func point(_ p: CGPoint) -> CGPoint {
                let a = p.applying(rig.transform)
                return CGPoint(x: x - a.x * scale, y: y + (a.y - 470) * scale)
            }
            var paw: CGPoint { point(rig.front.toe) }
        }

        // A flash belongs to the impact location. The paw itself is free
        // to recoil as soon as the contact has been registered.
        var contact: CGPoint {
            let hit = Moment(cue: cue, time: cue.hit).pose
            switch move {
            case .counter: return hit.paw.shifted(9, -1)
            case .claws: return hit.point(hit.rig.farFront.toe).shifted(76, 0)
            case .moon: return hit.point(hit.rig.farFront.toe).shifted(39, 8)
            case .finale: return hit.paw
            case .dodge: return hit.point(hit.rig.hip)
            }
        }

        var pose: Pose {
            var f = SiameseActionFrame(action: .stalk, time: CGFloat(time))
            var x: CGFloat = -105
            var y: CGFloat = 0
            let base = VectorCatRig.walkerScale / SiameseRun.units
            var scale = base + (0.435 - base) * focus
            let compress = bump(-1, -0.73, -0.61, -0.17)
            f.spine(
                compress, .init(x: -144, y: 292), .init(x: -78, y: 350),
                .init(x: 12, y: 316), .init(x: 106, y: 274), -0.08)
            f.front.toward(.init(-25, 397, -57, 444, -80, 455), compress)
            f.rear.toward(.init(57, 343, 152, 407, 112, 455), compress)
            f.glance = 1
            x -= 13 * compress
            switch move {
            case .claws:
                // Rear feet carry the weight. The near paw folds to the chest
                // while the far paw rakes down, wrist leading the three trails.
                let rise = bump(-0.78, -0.08, 0.20, 0.95)
                let sweep = ease(-0.29, 0.37, u)
                x += 23 * rise
                f.spine(
                    rise, .init(x: -116, y: 134), .init(x: -83, y: 207),
                    .init(x: 6, y: 269), .init(x: 99, y: 327), 0.13)
                let dy = 97 * sweep + 34
                f.farFront.toward(
                    .init(-159, 186 + dy * 0.46, -264, 108 + dy, -309, 87 + dy), bump(-0.56, -0.10, 0.34, 0.89))
                f.front.toward(.init(-17, 270, -91, 281, -146, 276), rise)
                f.rear.toward(.init(83, 366, 175, 411, 162, 455), rise)
                f.farRear.toward(.init(10, 367, 50, 422, 6, 451), rise)
                f.tail(rise, .init(x: 287, y: 365), .init(x: 76, y: 8), .init(x: 324, y: 117))
            case .counter:
                // Keep the supporting forefoot planted below the shoulder.
                let brace = bump(-0.86, -0.22, 0.26, 0.98)
                let reach = bump(-0.52, -0.01, 0.17, 0.76)
                let arc = 44 * sin(.pi * reach)
                x += 24 * brace
                f.spine(
                    brace, .init(x: -129, y: 282 - 56 * reach), .init(x: -89, y: 324 - 32 * reach),
                    .init(x: 4, y: 312), .init(x: 113, y: 260), 0.17)
                f.front.toward(.init(-142, 244 + arc, -260, 146 + arc, -296, 113 + arc), reach)
                f.farFront.toward(.init(-40, 365, -48, 439, -74, 451), brace)
                f.rear.toward(.init(110, 328, 198, 414, 194, 455), brace)
                f.farRear.toward(.init(36, 345, 97, 399, 55, 451), brace)
                f.tail(brace, .init(x: 328, y: 303), .init(x: 326, y: 41), .init(x: 226, y: 71))
            case .moon:
                let flight = bump(-0.69, -0.045, 0.20, 0.92)
                x += 47 * flight + 16 * flight * sin(.pi * u)
                y -= 44 * flight + 8 * flight * sin(-u * .pi)
                f.extendForFlight(flight)
            case .dodge:
                let jump = bump(-0.81, -0.02, 0.04, 0.88)
                x -= (33 - 41 * sin(u * .pi)) * jump
                y -= 119 * jump
                f.tuckForVault(jump)
                f.rotation = (0.25 - 0.82 * sin(u * .pi)) * jump
                f.blink = bump(-0.42, -0.12, 0.04, 0.45)
            case .finale:
                // Trace a single loop. Echoes sample this exact same trajectory.
                let fly = bump(-0.95, -0.62, -0.29, -0.01)
                let land = bump(-0.29, 0, 0.31, 0.87)
                let t = ease(-0.93, 0, u)
                x += 66 * t * (1 - ease(0.26, 0.89, u)) - 38 * sin(2 * .pi * t)
                y -= 134 * sin(t * .pi)
                scale -= 0.119 * fly
                f.extendForFlight(fly)
                f.rotation = fly * (0.39 - 1.39 * ease(0.34, 0.85, t))
                let bounce = 32 * exp(-max(age, 0) * 8) * sin(max(age, 0) * 21)
                f.spine(
                    land, .init(x: -167, y: 231 + bounce), .init(x: -91, y: 305 + bounce),
                    .init(x: 2, y: 302), .init(x: 110, y: 233), 0.22)
                f.front.toward(.init(-117, 392, -175, 443, -199, 455), land)
                f.farFront.toward(.init(-190, 375, -258, 437, -292, 451), land)
                f.rear.toward(.init(105, 313, 169, 404, 166, 455), land)
                f.farRear.toward(.init(38, 326, 72, 412, 37, 451), land)
                f.tail(land, .init(x: 226, y: 290), .init(x: 205, y: -95), .init(x: 356, y: 88))
            }
            f.tip.y += 16 * sin(CGFloat(time) * 9)
            return Pose(rig: f, x: x, y: y, scale: scale)
        }
    }
}

extension SiameseActionFrame {
    mutating func extendForFlight(_ a: CGFloat) {
        spine(a, .init(x: -166, y: 222), .init(x: -95, y: 285), .init(x: 11, y: 300), .init(x: 119, y: 284), 0.08)
        front.toward(.init(-153, 336, -275, 320, -322, 307), a)
        farFront.toward(.init(-187, 295, -289, 279, -340, 270), a)
        rear.toward(.init(155, 332, 255, 327, 323, 341), a)
        farRear.toward(.init(157, 311, 261, 285, 297, 293), a)
        tail(a, .init(x: 210, y: 265), .init(x: 287, y: 137), .init(x: 395, y: 213))
    }
    mutating func tuckForVault(_ a: CGFloat) {
        spine(a, .init(x: -135, y: 264), .init(x: -71, y: 286), .init(x: 17, y: 230), .init(x: 109, y: 256), -0.24)
        front.toward(.init(-44, 328, -89, 376, -135, 387), a)
        farFront.toward(.init(-111, 311, -154, 346, -192, 354), a)
        rear.toward(.init(43, 301, 130, 354, 25, 389), a)
        farRear.toward(.init(8, 301, 57, 341, -36, 379), a)
        tail(a, .init(x: 264, y: 207), .init(x: 345, y: 387), .init(x: 211, y: 408))
    }
}
