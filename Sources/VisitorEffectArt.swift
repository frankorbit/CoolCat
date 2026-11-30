import AppKit

// MARK: - Look → Pose

extension CatRenderer.WalkerPose {
    /// 用互动的姿势盖掉漫游给的姿势（漫游这时是暂停的，它那边的偷看、打盹、跑动都不算）
    mutating func apply(_ look: VisitorLook) {
        pose = look.pose
        facing = look.facing
        phase = look.phase
        air = look.air
        shake = look.shake
        crouchProgress = look.crouch
        runBlend = 0
        moveBlend = look.pose == .walk ? 1 : 0
        landProgress = 0
        skidding = false
        turnScale = nil
        peekEdge = nil
        peekReveal = 0
        sink = 0
        curl = 0
        asleep = false
        hunting = false
        tap = 0
        signLines = []
    }
}

// MARK: - Effects

extension RoamView {
    /// 头大概在哪（画布坐标，y 朝下）：站着 / 走着头在前上方，坐着头在脚正上方，趴扁了头更低
    private var headPoint: CGPoint {
        let feet = CatRenderer.walkerFeet
        switch pose.pose {
        case .sit: return CGPoint(x: feet.x + pose.facing * 2, y: feet.y - 80)
        case .stalk, .crouch: return CGPoint(x: feet.x + pose.facing * 27, y: feet.y - 60)
        default: return CGPoint(x: feet.x + pose.facing * 27, y: feet.y - 68)
        }
    }

    /// 画互动特效。front = false 画在猫后面（木桩），true 画在猫前面（绳子、金星、怒气、小鱼干）
    func drawEffects(in ctx: CGContext, front: Bool) {
        for effect in effects {
            switch effect {
            case .leash(let offset, let taut):
                if front { drawRope(in: ctx, stakeX: CatRenderer.walkerFeet.x + offset, taut: taut) } else {
                    drawStake(in: ctx, centerX: CatRenderer.walkerFeet.x + offset)
                }
            case .stars(let progress) where front:
                drawStars(progress: progress)
            case .anger(let progress) where front:
                let bob = sin(progress * .pi * 6) * 1.5
                drawEmoji("💢", size: 17, center: CGPoint(x: headPoint.x + pose.facing * 26, y: headPoint.y - 40 + bob))
            case .fish(let progress) where front:
                drawFish(in: ctx, progress: progress)
            default:
                break
            }
        }
    }

    /// 钉在地上的小木桩
    private func drawStake(in ctx: CGContext, centerX: CGFloat) {
        let ground = CatRenderer.walkerFeet.y
        let post = CGRect(x: centerX - 3, y: ground - 18, width: 6, height: 19)
        ctx.saveGState()
        ctx.setFillColor(NSColor(calibratedRed: 0.55, green: 0.38, blue: 0.22, alpha: 1).cgColor)
        ctx.fill(post)
        ctx.setFillColor(NSColor(calibratedRed: 0.40, green: 0.27, blue: 0.15, alpha: 1).cgColor)
        ctx.fill(CGRect(x: post.minX, y: post.minY, width: post.width, height: 3))
        ctx.setStrokeColor(NSColor(calibratedWhite: 0.2, alpha: 0.6).cgColor)
        ctx.setLineWidth(0.8)
        ctx.stroke(post)
        ctx.restoreGState()
    }

    /// 木桩顶到脖子的绳子：拽紧了是直的，松着往下垂
    private func drawRope(in ctx: CGContext, stakeX: CGFloat, taut: Bool) {
        let ground = CatRenderer.walkerFeet.y
        let from = CGPoint(x: stakeX, y: ground - 16)
        let neck = CGPoint(x: headPoint.x - pose.facing * 10, y: headPoint.y + 26)
        let sag: CGFloat = taut ? 0 : 14
        let control = CGPoint(x: (from.x + neck.x) / 2, y: max(from.y, neck.y) + sag)
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setStrokeColor(NSColor(calibratedRed: 0.80, green: 0.25, blue: 0.22, alpha: 1).cgColor)
        ctx.setLineWidth(2.2)
        ctx.move(to: from)
        ctx.addQuadCurve(to: neck, control: control)
        ctx.strokePath()
        // 脖子上的绳圈
        ctx.setLineWidth(2.6)
        ctx.strokeEllipse(in: CGRect(x: neck.x - 4, y: neck.y - 3, width: 8, height: 6))
        ctx.restoreGState()
    }

    /// 头顶上绕圈的三颗小星星，快缓过来时淡掉
    private func drawStars(progress: CGFloat) {
        let center = CGPoint(x: headPoint.x, y: headPoint.y - 38)
        let fade = progress > 0.8 ? (1 - progress) / 0.2 : 1
        for index in 0..<3 {
            let angle = progress * .pi * 5 + CGFloat(index) * 2 * .pi / 3
            let point = CGPoint(x: center.x + cos(angle) * 20, y: center.y + sin(angle) * 6)
            drawEmoji("⭐️", size: 10 + sin(angle) * 2, center: point, alpha: fade)
        }
    }

    /// 嘴边的小鱼干：一口一口变短（从头那边裁掉），吃完冒个小心心往上飘
    private func drawFish(in ctx: CGContext, progress: CGFloat) {
        let mouth = CGPoint(x: headPoint.x + pose.facing * 20, y: headPoint.y + 18)
        let eaten = min(1, progress / 0.8)
        if eaten < 1 {
            let size: CGFloat = 18
            let rect = CGRect(x: mouth.x - size / 2, y: mouth.y - size / 2, width: size, height: size)
            ctx.saveGState()
            // 鱼头朝猫嘴：🐟 默认朝左，猫朝左时翻过来
            ctx.translateBy(x: mouth.x, y: 0)
            ctx.scaleBy(x: pose.facing < 0 ? -1 : 1, y: 1)
            ctx.translateBy(x: -mouth.x, y: 0)
            // 吃掉的部分（靠猫嘴那一头）不画
            let left = rect.width * eaten
            ctx.clip(to: CGRect(x: rect.minX + left, y: rect.minY, width: rect.width - left, height: rect.height))
            drawEmoji("🐟", size: size * 0.9, center: mouth)
            ctx.restoreGState()
        }
        if progress > 0.75 {
            let rise = (progress - 0.75) / 0.25
            let heart = CGPoint(x: headPoint.x, y: headPoint.y - 30 - rise * 18)
            drawEmoji("❤️", size: 11, center: heart, alpha: 1 - rise * 0.6)
        }
    }

    private func drawEmoji(_ emoji: String, size: CGFloat, center: CGPoint, alpha: CGFloat = 1) {
        let text = NSAttributedString(string: emoji, attributes: [
            .font: NSFont.systemFont(ofSize: size),
            .foregroundColor: NSColor.black.withAlphaComponent(alpha)
        ])
        let box = text.size()
        NSGraphicsContext.current?.cgContext.setAlpha(alpha)
        text.draw(at: CGPoint(x: center.x - box.width / 2, y: center.y - box.height / 2))
        NSGraphicsContext.current?.cgContext.setAlpha(1)
    }
}

// MARK: - Preview

/// 调试用（`--render-visitor-looks <out.png>`）：不开窗口，把揍、揪尾巴、喂鱼、拴住几个瞬间画成一张图，对照看特效位置
enum VisitorLookPreview {
    private struct PreviewCell {
        let event: VisitEvent?
        let moment: CFTimeInterval
        let leashed: Bool
        let time: CGFloat
        let facing: CGFloat

        init(_ event: VisitEvent?, at moment: CFTimeInterval = 0, leashed: Bool = false, time: CGFloat = 0,
             facing: CGFloat = 1) {
            self.event = event
            self.moment = moment
            self.leashed = leashed
            self.time = time
            self.facing = facing
        }
    }

    static func render(to path: String) {
        let pet = PetLibrary.shared.pet(id: "orange-tabby")
        let profile = CatProfile(name: "阿橘", breed: pet?.name ?? "大橘",
                                 coat: (pet?.style.baseCoat ?? .orangeWhite).rawValue,
                                 eye: EyeColorTheme.warmAmber.rawValue, petID: pet?.id,
                                 accessory: CatAccessory.scarf.rawValue)
        let leash = VisitorLeash(stake: .zero, surfaceID: 0, until: 600, unit: 1)
        // 每格：反应（哪种、演到多少秒）、拴没拴、挣扎到第几秒、朝向
        let cells: [PreviewCell] = [
            .init(.hit, at: 0.3), .init(.hit, at: 1.0, facing: -1), .init(.bully, at: 0.28),
            .init(.bully, at: 1.0, facing: -1), .init(.feed, at: 0.4), .init(.feed, at: 1.8, facing: -1),
            .init(.feed, at: 3.2), .init(nil, leashed: true, time: 0.2), .init(nil, leashed: true, time: 1.0),
            .init(nil, leashed: true, time: 2.2), .init(nil, leashed: true, time: 3.0),
            .init(.hit, at: 0.6, leashed: true)
        ]
        let side: CGFloat = 190
        let columns = 4
        let rows = (cells.count + columns - 1) / columns
        let sheet = NSImage(size: NSSize(width: side * CGFloat(columns), height: side * CGFloat(rows)))
        sheet.lockFocus()
        NSColor(calibratedWhite: 0.93, alpha: 1).setFill()
        NSRect(origin: .zero, size: sheet.size).fill()
        for (index, cell) in cells.enumerated() {
            let reaction = cell.event.map { VisitorReaction(event: $0, start: 0) }
            let tied = cell.leashed ? leash : nil
            guard let look = VisitorLook.make(reaction: reaction, leash: tied, facing: cell.facing, now: cell.moment,
                                              time: cell.time) else { continue }
            let view = RoamView(frame: NSRect(x: 0, y: 0, width: side, height: side))
            view.visitor = profile
            view.nameTag = profile.displayName + (cell.leashed ? " · 拴着 9:32" : "")
            // 第一格顺便看「能点了」的名字牌提示
            view.clickHint = index == 0
            view.effects = look.effects
            var pose = CatRenderer.WalkerPose(pose: .stand, phase: 0, facing: 1, air: 0, time: cell.time,
                                              blink: false)
            pose.apply(look)
            view.pose = pose
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            let image = NSImage(size: view.bounds.size)
            image.addRepresentation(rep)
            let origin = NSPoint(x: side * CGFloat(index % columns), y: side * CGFloat(rows - 1 - index / columns))
            image.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
        }
        sheet.unlockFocus()
        guard let tiff = sheet.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return }
        do {
            try png.write(to: URL(fileURLWithPath: path))
        } catch {
            print("写不出预览图：\(error.localizedDescription)")
        }
    }
}
