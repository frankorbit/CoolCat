import AppKit

extension CatRig {
    /// 访客按自己的名片决定步幅和转身方式。
    static func roamGait(for profile: CatProfile? = nil) -> RoamWorld.Gait {
        let blue = RoamWorld.Gait(walkStride: Gait.stride, pivotDuration: 0.81, seatedHeadHeight: seatedHeight)
        guard let profile else { return usesDesk ? blue : .init() }
        let coat = CatCoatTheme(rawValue: profile.coat) ?? .classicBlack
        let spec = resolve(profile, coat: coat)
        return spec?.style.baseCoat == coat && spec?.usesBreedRig == true ? blue : .init()
    }

    struct Step {
        let center: CGPoint
        let roll: CGFloat
        let flex: CGFloat
    }

    /// 在原稿的比例下定义骨点。原点 (245, 425) 对应漫游窗口的双脚锚点。
    struct Gait {
        static let stride: CGFloat = 72
        static let scale: CGFloat = 0.37
        let pose: CatRenderer.WalkerPose
        let profile: CGFloat
        let moving: CGFloat
        let running: CGFloat
        let bob: CGFloat
        let flight: CGFloat
        var jump = Jump()
        var rest: Rest?

        var breadth: CGFloat {
            Self.breadth(for: profile)
        }

        static func breadth(for profile: CGFloat) -> CGFloat {
            (0.67 * 0.67 + (1 - 0.67 * 0.67) * profile * profile).squareRoot()
        }

        /// 从侧面到正面为半个转身。正面之后绘制坐标镜像，左右脚接续对侧的轨迹。
        var turn: CGFloat {
            1 - min(1, abs(pose.turnScale ?? profile))
        }

        func ease(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
            let amount = min(1, max(0, (turn - start) / (end - start)))
            return amount * amount * (3 - 2 * amount)
        }

        /// 面向镜头时绘制坐标翻转。用局部行进方向让头和脚掌沿原方向穿过中点。
        var travel: CGFloat {
            guard let yaw = pose.turnScale else { return 0 }
            return (yaw < 0 ? -1 : 1) * pose.facing
        }

        /// 0 是入弯，1 是正面，2 是出弯。
        private var pivotTime: CGFloat {
            1 + travel * (1 - turn)
        }

        private func progress(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
            let fraction = min(1, max(0, (pivotTime - start) / (end - start)))
            return fraction * fraction * (3 - 2 * fraction)
        }

        var lean: CGFloat {
            travel * (1 - profile * profile)
        }

        var torsoOffset: CGFloat {
            -17 * lean
        }

        var compression: CGFloat {
            if let rest { return rest.drop }
            guard travel != 0 else { return 0 }
            return 9 * (progress(0, 0.36) - progress(0.36, 0.66))
                + 17 * (progress(0.55, 1.02) - progress(1.02, 1.83))
        }

        var head: CGPoint {
            let lead = 23 * travel * (progress(0.32, 1.10) - progress(1.10, 1.92))
            let reach = (110 + 12 * running) * profile + lead
            let nod = (rest == nil ? compression * 1.48 : 0) - 2 * sin(pose.phase * 2) * strideWeight
            return CGPoint(x: 245 + reach, y: 172 + 13 * running + nod)
        }

        var walking: CGFloat {
            moving * (1 - running)
        }

        var strideWeight: CGFloat {
            walking * (1 - ease(0, 0.55))
        }

        var sideView: CGFloat {
            1 - ease(0.12, 1)
        }

        /// 肩先转，胯后跟，保留正面时的重心偏移。
        func projectedX(side: CGFloat, frontalOffset: CGFloat, front: Bool) -> CGFloat {
            let swivel = front ? ease(0.10, 0.96) : ease(0.32, 1)
            return side + (245 + frontalOffset - side) * swivel + (front ? -18 : 13) * lean
        }

        /// 出弯时近前爪经过已落地的远前爪，两肩的投影在此处重叠。
        static let foreCrossing: CGFloat = 0.44

        /// 出弯时远肩完全藏入近肩后才换层，不在露出的前腿上移动胸口遮罩。
        var chestExposure: CGFloat {
            guard travel > 0 else { return ease(0.55, 0.72) }
            return turn > Self.foreCrossing ? 1 : 0
        }

        /// 远前腿随身体转动进入阴影，毛色明暗与绘制顺序分开计算。
        var forelegLight: CGFloat {
            travel > 0 ? ease(Self.foreCrossing - 0.035, Self.foreCrossing + 0.105) : chestExposure
        }

        /// 从侧面开始逐步收住大腿。远肩换层时，近胯仍在腹线后。
        var hipOcclusion: CGFloat {
            let covered: CGFloat = travel > 0 ? Self.foreCrossing - 0.01 : 0.55
            return min(1, turn / covered)
        }

        /// 近后爪先从前爪后露出，胯仍被腹线挡住，毛色明暗跟随朝向。
        var hindShadow: CGFloat {
            travel > 0 ? ease(0.20, 0.82) : hipOcclusion
        }

        /// 出弯半程的落地时刻。turn 从正面 1 递减到侧面 0。
        private var foreContact: CGFloat {
            0.72
        }

        private var hindContact: CGFloat {
            0.60
        }

        /// 先朝镜头踏一小步，再由另一只前爪接住重量。出弯时内侧前爪才能横跨。
        private func swingProgress(front: Bool, near: Bool) -> CGFloat {
            if travel > 0 {
                if front { return near ? ease(0.20, foreContact) : ease(foreContact, 1) }
                return near ? ease(0.30, hindContact - 0.01) : ease(hindContact, 1)
            }
            if front {
                // 步相决定哪只前爪先落地，不改变它所属的肩膀。
                let nearFirst = sideStep(front: true, near: true).center.x < sideStep(front: true, near: false).center
                    .x
                return near == nearFirst ? ease(0.06, 0.48) : ease(0.48, 0.88)
            }
            return near ? ease(0.70, 1) : ease(0.25, 0.70)
        }

        /// 先抬高收进腹部的后爪，出弯时同一只爪只需在旁边补一步。
        private func hindLift(incoming: Bool, supporting: Bool) -> CGFloat {
            if incoming { return 45 }
            return supporting ? 3 : 21
        }

        /// 跨过正面仍承重的后爪落在近侧。入弯先收进腹下，移到前爪后方才下落。
        private func hindDepth(supporting: Bool) -> CGFloat {
            guard supporting else { return 31 }
            return 2 + 34 * (1 - progress(0.53, 0.70))
        }

        /// 远后爪入弯先屈起再向前收，出弯在腹下先摆过支撑脚，露出后减速落地。
        private func hindReach(_ progress: CGFloat) -> CGFloat {
            if travel < 0 { return ease(0.31, 0.66) }
            guard travel > 0 else { return progress }
            // 两端的修正量和时间导数都为零，保留正面换边时的速度和落点。
            return progress - 2.55 * progress * progress * progress * (1 - progress)
        }

        func step(front: Bool, near: Bool) -> Step {
            let foot = sideStep(front: front, near: near)
            let step = jump.adjust(foot, front: front, near: near, profile: profile)
            guard turn > 0 else { return step }
            let progress = swingProgress(front: front, near: near)
            // 正面朝向镜头时，局部左侧是近侧。前后爪一起换边，不能按步幅重排。
            let target = 245 + (near ? -35 : 35) - travel * 22
            let incoming = travel < 0 && !near
            let reach = !front && !near ? hindReach(progress) : progress
            var ankle = step.center.x + (target - step.center.x) * reach
            // 近前爪离地先向前探，交错时放缓。两端偏移为零，支撑脚的落点不变。
            if travel > 0, near {
                let offset: CGFloat = front ? 36 * progress - 4 : -4
                ankle += offset * 4 * progress * (1 - progress)
            }
            let supporting = !front && travel != 0 && near == (travel > 0)
            let floor = 425 + bob - (front ? 0 : hindDepth(supporting: supporting))
            var lift = sin(.pi * progress)
            if travel != 0, near == (travel < 0) {
                // 正面时内侧前脚刚提起，后脚仍在向前收。两段轨迹在换边处共用切线。
                let start: CGFloat = front ? 0.88 : 0.70
                let end = 2 - (front ? foreContact : hindContact)
                let fraction = min(1, max(0, (pivotTime - start) / (end - start)))
                if !front || fraction > 0 { lift = sin(.pi * fraction) }
                let span = travel < 0 ? 1 - start : end - 1
                let blend = max(0, 1 - (1 - turn) / span)
                // 前脚往新方向探，后脚则沿原方向向前收。
                let velocity: CGFloat = front ? 95 : -320
                ankle += velocity * span * blend * blend * (1 - blend)
            }
            let foreLift: CGFloat = travel > 0 && near ? 10 : 29
            let rise = front ? foreLift : hindLift(incoming: incoming, supporting: supporting)
            let depthWeight = supporting && travel > 0 ? progress * progress : progress
            let height = step.center.y + (floor - step.center.y) * depthWeight - lift * rise
            let folded = step.flex * (1 - progress) + lift * 0.44
            return Step(center: CGPoint(x: ankle, y: height),
                        roll: step.roll * (1 - progress) + 0.14 * lift * profile, flex: folded)
        }

        /// 前脚落地后再过 0.78 个周期，同侧后脚踏到它的足印上。
        private func sideStep(front: Bool, near: Bool) -> Step {
            let lag: CGFloat = 0.78
            let pivot = travel < 0 ? pose.pivot : nil
            let phaseAngle = pivot?.phase ?? pose.phase
            let phase = phaseAngle / (2 * .pi) + (near ? 0 : 0.5) - (front ? 0 : lag)
            let cycle = phase - floor(phase)
            let stance: CGFloat = 0.62
            let swing = max(0, (cycle - stance) / (1 - stance))
            let lift = sin(.pi * swing)
            // 支撑期抵消窗口的前移。摆动期的平滑插值使脚掌在触地时相对地面静止。
            let progress = swing * swing * (3 - 2 * swing)
            let distance = Self.stride / Self.scale
            let travel = (stance * 0.5 - cycle + progress) * distance
            let reach = front ? 302 : 302 - lag * distance
            let walkX = reach + travel + (near ? -4 : 4)
            let runPhase = phaseAngle + (front ? 0 : .pi) + (near ? 0 : 0.55)
            let runX = 47 * sin(runPhase) + (front ? 12 : -12)
            let rest: CGFloat = front ? (near ? 327 : 278) : (near ? 168 : 112)
            let pace = 1 - ease(0, 0.28)
            let walk = pivot.map { $0.moving * (1 - $0.running) } ?? (walking * (1 - ease(0, 0.42)))
            let run = pivot.map { $0.moving * $0.running } ?? (moving * running * pace)
            let side = rest + (walkX - rest) * walk + runX * run
            var rise = (front ? 35 : 31) * lift * lift * walking + max(0, cos(runPhase)) * 28 * moving * running
            rise *= pace
            if front, near, pose.injuries.contains(.limp) { rise = 24 - 17 * pow(max(0, sin(pose.phase)), 6) }
            let depth: CGFloat = near ? 0 : 7
            let footY = 425 + bob - rise - depth
            let flex = lift * walking * profile * pace
            // 蹬地后趾尖随跗关节向后下方转，避免水平脚掌与斜向小腿硬折。
            let push = front ? 0 : max(0, -sin(runPhase)) * running * moving * profile * pace
            let roll = flex * (0.25 + 0.41 * cos(.pi * swing)) + push * 0.94
            return Step(center: CGPoint(x: side, y: footY - 11 * push), roll: roll, flex: flex)
        }
    }
}

extension CatRig.Gait {
    func legRoot(front: Bool, near: Bool, foot: CatRig.Step) -> (CGPoint, CGPoint) {
        let weight = strideWeight
        let reach = (foot.center.x - (front ? 302 : 150)) / 62
        let side: CGFloat = front ? (near ? 302 : 329) : (near ? 132 : 163)
        let pivot = (front ? 307 : 135) + (near ? 0 : 11) + reach * (front ? 13 : 6)
        let root = side + (pivot - side) * weight
        let height = (front ? 299 : 293) + (near ? 2 : -21) + (front ? 1 : -1) * cos(pose.phase) * 4
        let width: CGFloat = front ? 39 : 45
        let startY: CGFloat = front ? 316 : 294
        let endY: CGFloat = !near && front ? 256 : (front ? 306 : 319)
        var back = CGPoint(x: root - width, y: startY)
        if front {
            back.y += (height - startY) * weight
        } else {
            back.x += ((near ? 87 : 109) - back.x) * weight
            back.y += ((near ? 299 : 288) - back.y) * weight
        }
        let end = CGPoint(x: root + width + 2 * (1 - weight) + (front ? 0 : 16 * reach * weight),
                          y: endY + (height + (front ? 5 : 21) - endY) * weight)
        func project(_ sidePoint: CGPoint, _ horizontal: CGFloat, _ vertical: CGFloat) -> CGPoint {
            let shoulder: CGFloat = near ? -40 : 40
            return CGPoint(x: projectedX(side: sidePoint.x, frontalOffset: shoulder + horizontal, front: front),
                           y: vertical + (sidePoint.y - vertical) * sideView + compression)
        }
        back = project(back, -31, 307)
        let tip = project(end, 31, 307)
        if front { return foreRoot(near: near, foot: foot, back: back, tip: tip) }
        return hindRoot(near: near, foot: foot, back: back, tip: tip)
    }

    private func foreRoot(near: Bool, foot: CatRig.Step, back: CGPoint, tip: CGPoint) -> (CGPoint, CGPoint) {
        var back = back
        var tip = tip
        if near, travel < 0 {
            // 转身前仍在承重的前脚可能伸得很远，肩部跟随一小段，避免小臂横穿胸口。
            let support = max(0, foot.center.x - (back.x + tip.x) / 2)
            let shift = min(39, support * 0.42) * ease(0.08, 0.48) * (1 - ease(0.48, 0.94))
            back.x += shift
            tip.x += shift
        }
        if !near {
            let narrow = ease(0.12, 0.54) * (1 - ease(0.54, 0.93))
            back.x -= 22 * narrow
            tip.x -= 24 * narrow
            tip.x = min(245 + torsoOffset + breadth * 147, max(tip.x, back.x + 56))
            tip.y += (308 + compression - tip.y) * ease(0.20, 0.37)
        } else {
            let swing = ease(0.08, 0.48) * (1 - ease(0.48, 0.88))
            tip.x -= (travel > 0 ? 4 : 32) * swing
            back.x = min(back.x, tip.x - 57)
        }
        if travel > 0, !near {
            // 远肩收进正在前摆的近肩内侧，腕和脚掌仍固定在原落点。
            let align = ease(0.30, Self.foreCrossing) * (1 - ease(Self.foreCrossing, 0.64))
            let center = foot.center.x - 17
            back.x += (center - 19 - back.x) * align
            tip.x += (center + 19 - tip.x) * align
            back.y += (324 + compression - back.y) * align
            tip.y += (324 + compression - tip.y) * align
        }
        return (back, tip)
    }

    /// 出弯时远侧腿随跨步展开，腿根必须留在臀部轮廓内。
    private func hindRoot(near: Bool, foot: CatRig.Step, back: CGPoint, tip: CGPoint) -> (CGPoint, CGPoint) {
        var back = back
        var tip = tip
        let outline = 245 - 158 * breadth + torsoOffset
        let frontal = ease(0.43, 0.71)
        if near {
            let inset: CGFloat = travel > 0 ? 6 * ease(0.43, 0.51) : 0
            back.x = max(outline + inset, outline + (back.x - outline) * frontal)
        } else {
            back.x = max(outline + 10, back.x)
        }
        tip.x = max(tip.x, back.x + 49)
        if travel > 0, !near {
            // 远后爪绕过支撑脚时，腿根留在骨盆远侧，不能跟着脚掌越过近胯。
            let follow = 1 - 0.40 * ease(0.25, 0.58)
            let sweep = ease(0.05, 0.48) * (1 - ease(0.48, 1)) * follow
            back.x += (max(outline + 12, foot.center.x - 19) - back.x) * sweep
            tip.x += (foot.center.x + 61 - tip.x) * sweep
        }
        return (back, tip)
    }
}

extension CatRig {
    /// 以站姿骨点为基准，只改变关节和躯干角度。离地与触地两端均不改变爪位。
    struct Jump {
        var lift: CGFloat = 0
        var pitch: CGFloat = 0
        var sweep: CGFloat = 0
        private var push: CGFloat = 0
        private var tuck: CGFloat = 0
        private var reach: CGFloat = 0

        init() {}

        init(pose: CatRenderer.WalkerPose) {
            guard pose.pose == .air else { return }
            let time = min(1, max(0, pose.air))
            func ease(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
                let value = min(1, max(0, (time - start) / (end - start)))
                return value * value * (3 - 2 * value)
            }
            // 后腿蹬伸，过最高点时屈腕收腿，落地前前爪先探向地面。
            push = ease(0, 0.27) * (1 - ease(0.27, 0.67))
            tuck = ease(0.19, 0.56) * (1 - ease(0.56, 1))
            reach = ease(0.49, 0.80) * (1 - ease(0.80, 1))
            lift = -9 * (1 - ease(0, 0.26)) + 3 * push
            pitch = -0.14 * push + 0.12 * reach
            sweep = ease(0, 0.47) * (1 - ease(0.57, 1))
        }

        func adjust(_ foot: Step, front: Bool, near: Bool, profile: CGFloat) -> Step {
            guard sweep > 0 else { return foot }
            let stride: CGFloat = (near ? 1 : 0.84) * profile
            let offset = front ? 51 * push - 22 * tuck + 47 * reach : -56 * push + 19 * tuck
            let rise = front ? 20 * push + 30 * tuck : 22 * push + 30 * tuck + 10 * reach
            let roll = front ? -0.15 * push + 0.46 * tuck - 0.18 * reach : 0.62 * push + 0.21 * tuck
            let center = CGPoint(x: foot.center.x + offset * stride, y: foot.center.y - rise * stride)
            return Step(center: center, roll: foot.roll + roll * stride, flex: foot.flex + tuck * stride)
        }
    }
}
