import AppKit
import CoreGraphics

// MARK: - Fight Preview

/// 调试用（`--render-fight-preview <目录>`）：打架效果图。fight-story.png 是对峙 → 扭打 → 挂彩三幕，
/// fight-injuries.png 是打输了可能落下的几种伤
enum FightPreview {
    private static let siamese = FightArt.Fighter(fur: CatRenderer.rgb(0xF3E9DC), dark: CatRenderer.rgb(0x4A3A33),
                                                  eye: CatRenderer.rgb(0x7FB8E8))
    private static let tabby = FightArt.Fighter(fur: CatRenderer.rgb(0xE9A15B), dark: CatRenderer.rgb(0xC0702F),
                                                eye: CatRenderer.rgb(0x7BC96F))

    /// 正在画英文版
    private static var english = false

    private static func say(_ chinese: String, _ inEnglish: String) -> String { english ? inEnglish : chinese }

    /// 调试用：中英两套效果图，外加跛行对比动画的帧（limp-zh-000.png / limp-en-000.png，拼 GIF 用）
    static func render(toDirectory dir: String) {
        renderReadme(toDirectory: dir)
        for (suffix, inEnglish) in [("zh", false), ("en", true)] {
            english = inEnglish
            for frame in 0..<limpFrames {
                ShowcaseArt.write(renderLimpFrame(frame), to: dir + String(format: "/limp-\(suffix)-%03d.png", frame))
            }
        }
        english = false
        let fight = VisitFight(visitorID: UUID(), start: 0, hostWins: true, injuries: [.bump, .blackEye],
                               hostFeet: CGPoint(x: 230, y: 0), guestFeet: CGPoint(x: 410, y: 0))
        let brawl = BrawlFX(seed: 7, duration: CGFloat(VisitFight.brawlTime))
        for frame in 0..<sequenceFrames {
            ShowcaseArt.write(renderSequenceFrame(frame, fight: fight, brawl: brawl),
                              to: dir + String(format: "/fight-seq-%03d.png", frame))
        }
        PetLibrary.shared.select(nil)
    }

    /// README 配图（`--render-readme-art` 也会画）：打架三幕、伤的图鉴，中英各一张
    static func renderReadme(toDirectory dir: String) {
        for (suffix, inEnglish) in [("", false), (".en", true)] {
            english = inEnglish
            ShowcaseArt.write(renderStory(), to: dir + "/fight\(suffix).png")
            ShowcaseArt.write(renderInjuries(), to: dir + "/fight-injuries\(suffix).png")
        }
        english = false
        PetLibrary.shared.select(nil)
    }

    /// 整场打架的预览帧率、帧数（对峙 → 扭打 → 结果，拼 GIF 用）
    private static let sequenceFPS: CGFloat = 20
    private static var sequenceFrames: Int {
        Int(CGFloat(VisitFight.faceOffTime + VisitFight.brawlTime + VisitFight.aftermathTime) * sequenceFPS)
    }

    /// 暹罗（自家猫）的名片：预览里用 RoamView 画，特效、伤和屏幕上一样
    private static let hostProfile = CatProfile(name: "", breed: "暹罗", coat: CatCoatTheme.siamese.rawValue,
                                                eye: EyeColorTheme.siameseBlue.rawValue, petID: nil,
                                                accessory: CatAccessory.none.rawValue)

    /// 整场打架的一帧：两只猫按打架的姿势画，中间的闪电 / 烟尘 / 散场照屏幕上那套画
    private static func renderSequenceFrame(_ frame: Int, fight: VisitFight, brawl: BrawlFX) -> CGImage? {
        let width: CGFloat = 640, height: CGFloat = 360
        guard let ctx = ShowcaseArt.makeContext(width: width, height: height) else { return nil }
        ctx.setFillColor(CatRenderer.rgb(0xFAFAFC).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let floorY: CGFloat = 310, unit: CGFloat = 0.9
        ctx.setStrokeColor(NSColor(calibratedWhite: 0, alpha: 0.12).cgColor)
        ctx.setLineWidth(1.5)
        ctx.move(to: CGPoint(x: 30, y: floorY))
        ctx.addLine(to: CGPoint(x: width - 30, y: floorY))
        ctx.strokePath()
        let now = CGFloat(frame) / sequenceFPS
        let host = CGPoint(x: 230, y: floorY), guest = CGPoint(x: 410, y: floorY)
        for (isHost, feet) in [(true, host), (false, guest)] {
            let look = VisitCompanion.look(in: fight, now: CFTimeInterval(now), isHost: isHost)
            guard !look.hidden else { continue }
            var pose = ShowcaseArt.walkerPose(.stand, facing: 1, time: now)
            pose.apply(look)
            let lost = fight.hostWins != isHost && fight.phase(at: CFTimeInterval(now)) >= .aftermath
            if lost { pose.injuries = Set(fight.injuries) }
            ShowcaseArt.drawGuest(pose, feet: feet, scale: unit,
                                  look: ShowcaseArt.GuestLook(effects: look.effects,
                                                              profile: isHost ? hostProfile : nil), in: ctx)
        }
        let stage = FightArt.BrawlStage(center: CGPoint(x: (host.x + guest.x) / 2, y: floorY - 48 * unit),
                                        radius: 72 * unit, fighters: (siamese, tabby))
        let brawlStart = CGFloat(VisitFight.faceOffTime), brawlEnd = brawlStart + CGFloat(VisitFight.brawlTime)
        if now < brawlStart {
            FightArt.drawTension(time: now, from: CGPoint(x: host.x + 30 * unit, y: floorY - 72 * unit),
                                 to: CGPoint(x: guest.x - 30 * unit, y: floorY - 72 * unit), in: ctx)
            let versus = CGPoint(x: stage.center.x, y: floorY - 72 * unit - stage.radius * 0.5)
            FightFlourish.drawVersus(time: now, at: versus, size: stage.radius * 0.55, in: ctx)
        } else if now < brawlEnd {
            let shake = FightFlourish.shake(brawl, time: now - brawlStart, radius: stage.radius)
            ctx.saveGState()
            ctx.translateBy(x: shake.x, y: shake.y)
            FightArt.drawBrawl(brawl, time: now - brawlStart, stage: stage, in: ctx)
            FightFlourish.drawBrawlExtras(brawl, time: now - brawlStart, center: stage.center, radius: stage.radius,
                                          in: ctx)
            ctx.restoreGState()
        } else {
            let since = now - brawlEnd
            if since < 0.6 { FightArt.drawSettling(progress: since / 0.6, stage: stage, in: ctx) }
            let hostHead = CGPoint(x: host.x + 24 * unit, y: floorY - 72 * unit)
            let guestHead = CGPoint(x: guest.x - 24 * unit, y: floorY - 72 * unit)
            FightFlourish.drawKnockout(time: since, loserHead: fight.hostWins ? guestHead : hostHead,
                                       winnerHead: fight.hostWins ? hostHead : guestHead, size: stage.radius * 0.7,
                                       in: ctx)
        }
        return ctx.makeImage()
    }

    /// 跛行对比动画的帧数（一个步态周期，拼 GIF 用）
    private static let limpFrames = 24

    /// 上面正常走、下面腿瘸了一瘸一拐地走（原地踏步，一个周期）
    private static func renderLimpFrame(_ frame: Int) -> CGImage? {
        let width: CGFloat = 560, height: CGFloat = 400
        guard let ctx = ShowcaseArt.makeContext(width: width, height: height) else { return nil }
        ctx.setFillColor(CatRenderer.rgb(0xFAFAFC).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let phase = CGFloat(frame) / CGFloat(limpFrames) * 2 * .pi
        let rows: [(label: String, injuries: Set<FightInjury>)] = [(say("正常走路", "Walking normally"), []),
                                                                   (say("腿瘸了：一瘸一拐", "Hurt leg: a limp"),
                                                                    [.limp, .headBandage])]
        for (index, row) in rows.enumerated() {
            let floorY: CGFloat = index == 0 ? 170 : 360
            ctx.setStrokeColor(NSColor(calibratedWhite: 0, alpha: 0.12).cgColor)
            ctx.setLineWidth(1.5)
            ctx.move(to: CGPoint(x: 30, y: floorY))
            ctx.addLine(to: CGPoint(x: width - 30, y: floorY))
            ctx.strokePath()
            var pose = ShowcaseArt.walkerPose(.walk, facing: 1, time: CGFloat(frame) * 0.05, phase: phase)
            pose.injuries = row.injuries
            drawGuest(pose, feet: CGPoint(x: 330, y: floorY), scale: 0.9, tag: nil, in: ctx)
            ShowcaseArt.text(row.label, at: CGPoint(x: 34, y: floorY - 40), size: 16, weight: .bold,
                             color: CatRenderer.rgb(0x4A4D57), in: ctx)
        }
        return ctx.makeImage()
    }

    /// 在这只猫的画布坐标里画（伤、炸毛、眼泪都按画布坐标写的）
    private static func onCat(feet: CGPoint, scale: CGFloat, ctx: CGContext, _ body: () -> Void) {
        ctx.saveGState()
        ctx.translateBy(x: feet.x - CatRenderer.walkerFeet.x * scale, y: feet.y - CatRenderer.walkerFeet.y * scale)
        ctx.scaleBy(x: scale, y: scale)
        body()
        ctx.restoreGState()
    }

    private static func drawHost(_ pose: CatRenderer.WalkerPose, feet: CGPoint, scale: CGFloat, in ctx: CGContext) {
        ShowcaseArt.useHostSiamese()
        ShowcaseArt.drawWalker(pose, feet: feet, k: scale, alpha: 1, in: ctx)
    }

    private static func drawGuest(_ pose: CatRenderer.WalkerPose, feet: CGPoint, scale: CGFloat, tag: String?,
                                  in ctx: CGContext) {
        ShowcaseArt.drawGuest(pose, feet: feet, scale: scale, look: ShowcaseArt.GuestLook(tag: tag), in: ctx)
    }

    /// 漫画对白：白底圆角框、粗字
    private static func drawShout(_ string: String, at center: CGPoint, size: CGFloat, in ctx: CGContext) {
        let font = NSFont.systemFont(ofSize: size, weight: .heavy)
        let box = PaperArt.attributed(string: string, attributes: [.font: font]).size()
        let rect = CGRect(x: center.x - box.width / 2 - 10, y: center.y - box.height / 2 - 5, width: box.width + 20,
                          height: box.height + 10)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2,
                           transform: nil))
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2,
                           transform: nil))
        ctx.setStrokeColor(NSColor(calibratedWhite: 0.2, alpha: 1).cgColor)
        ctx.setLineWidth(2)
        ctx.strokePath()
        ShowcaseArt.text(string, at: CGPoint(x: rect.minX + 10, y: rect.minY + 5), size: size, weight: .heavy,
                         color: CatRenderer.rgb(0x2A2A30), in: ctx)
    }

    // MARK: Story

    private static func renderStory() -> CGImage? {
        guard let ctx = ShowcaseArt.beginCanvas() else { return nil }
        let panels = [
            ShowcaseArt.VisitPanel(rect: CGRect(x: 40, y: 40, width: 388, height: 380),
                                   title: say("① 对峙", "① Face-off"),
                                   subtitle: say("串门时偶尔看不顺眼：压低身子、背毛竖起来，嘶——",
                                                 "Now and then they don't get along: crouch, hackles up, hiss"),
                                   colors: (CatRenderer.rgb(0xFFF1E0), CatRenderer.rgb(0xFFE7E7))),
            ShowcaseArt.VisitPanel(rect: CGRect(x: 446, y: 40, width: 388, height: 380),
                                   title: say("② 扭打成一团", "② The brawl"),
                                   subtitle: say("滚成一团烟尘，爪子尾巴乱飞，啪！砰！毛一撮撮往外飞",
                                                 "A rolling dust cloud of paws and tails, fur flying everywhere"),
                                   colors: (CatRenderer.rgb(0xFFF6D6), CatRenderer.rgb(0xFFE3D0))),
            ShowcaseArt.VisitPanel(rect: CGRect(x: 852, y: 40, width: 388, height: 380),
                                   title: say("③ 输的那只挂彩", "③ The loser gets hurt"),
                                   subtitle: say("赢的一甩尾巴；输的缠纱布、熊猫眼、拄着小拐杖回家",
                                                 "The winner struts off; the loser goes home bandaged and limping"),
                                   colors: (CatRenderer.rgb(0xEAF2FF), CatRenderer.rgb(0xF3EAFF)))
        ]
        ShowcaseArt.drawVisitPanels(panels, in: ctx)
        drawFaceOff(in: panels[0].rect, ctx: ctx)
        let brawl = panels[1].rect
        let script = BrawlFX(seed: 7, duration: CGFloat(VisitFight.brawlTime))
        let stage = FightArt.BrawlStage(center: CGPoint(x: brawl.midX, y: brawl.minY + 238), radius: 92,
                                        fighters: (siamese, tabby))
        FightArt.drawBrawl(script, time: (script.hits.first { $0.heavy }?.time ?? 0.5) + 0.12, stage: stage, in: ctx)
        drawAftermath(in: panels[2].rect, ctx: ctx)
        return ctx.makeImage()
    }

    /// 两只猫压低身子对着，背毛竖起，中间一道闪电
    private static func drawFaceOff(in panel: CGRect, ctx: CGContext) {
        let floorY = panel.maxY - 30
        let scale: CGFloat = 0.82
        let left = CGPoint(x: panel.minX + 105, y: floorY)
        let right = CGPoint(x: panel.maxX - 105, y: floorY)
        drawHost(ShowcaseArt.walkerPose(.stalk, facing: 1, time: 0.3), feet: left, scale: scale, in: ctx)
        onCat(feet: left, scale: scale, ctx: ctx) { FightArt.drawHackles(facing: 1, in: ctx) }
        drawGuest(ShowcaseArt.walkerPose(.stalk, facing: -1, time: 0.8), feet: right, scale: scale, tag: nil, in: ctx)
        onCat(feet: right, scale: scale, ctx: ctx) { FightArt.drawHackles(facing: -1, in: ctx) }
        // 两双眼睛之间劈一道闪电
        let eyeY = floorY - 82 * scale
        let bolt = [CGPoint(x: panel.midX - 34, y: eyeY - 4), CGPoint(x: panel.midX - 8, y: eyeY - 12),
                    CGPoint(x: panel.midX - 2, y: eyeY + 2), CGPoint(x: panel.midX + 14, y: eyeY - 8),
                    CGPoint(x: panel.midX + 34, y: eyeY + 4)]
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        for (width, color) in [(7, CatRenderer.rgb(0xE08A00)), (4, CatRenderer.rgb(0xFFE14D))] as [(CGFloat, NSColor)] {
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(width)
            ctx.addLines(between: bolt)
            ctx.strokePath()
        }
        drawShout(say("嘶——", "Hsss!"), at: CGPoint(x: left.x + 10, y: floorY - 150), size: 15, in: ctx)
        drawShout(say("哈——！", "Hiss!"), at: CGPoint(x: right.x - 10, y: floorY - 160), size: 15, in: ctx)
        ShowcaseArt.text("💢", at: CGPoint(x: left.x - 30, y: floorY - 130), size: 22, weight: .regular,
                         color: .black, in: ctx)
        ShowcaseArt.text("💢", at: CGPoint(x: right.x + 12, y: floorY - 138), size: 22, weight: .regular,
                         color: .black, in: ctx)
    }

    /// 赢的站得笔直冒小星星，输的缠着纱布、熊猫眼、脸肿、拄着拐，掉眼泪
    private static func drawAftermath(in panel: CGRect, ctx: CGContext) {
        let floorY = panel.maxY - 30
        let scale: CGFloat = 0.82
        let winner = CGPoint(x: panel.minX + 100, y: floorY)
        let loser = CGPoint(x: panel.maxX - 115, y: floorY)
        drawHost(ShowcaseArt.walkerPose(.stand, facing: 1, time: 0.3), feet: winner, scale: scale, in: ctx)
        FightArt.drawStar(at: CGPoint(x: winner.x - 40, y: floorY - 120), radius: 7, in: ctx)
        FightArt.drawStar(at: CGPoint(x: winner.x + 44, y: floorY - 132), radius: 5, in: ctx)
        drawShout(say("哼！", "Hmph!"), at: CGPoint(x: winner.x + 4, y: floorY - 168), size: 15, in: ctx)
        var hurt = ShowcaseArt.walkerPose(.stand, facing: -1, time: 0.9)
        hurt.injuries = [.headBandage, .blackEye, .swollenFace, .limp]
        drawGuest(hurt, feet: loser, scale: scale, tag: nil, in: ctx)
        onCat(feet: loser, scale: scale, ctx: ctx) { FightArt.drawTear(facing: -1, in: ctx) }
        drawShout(say("呜……", "Sob…"), at: CGPoint(x: loser.x + 8, y: floorY - 168), size: 15, in: ctx)
    }

    // MARK: Injuries

    private static func renderInjuries() -> CGImage? {
        guard let ctx = ShowcaseArt.beginCanvas() else { return nil }
        let panel = CGRect(x: 40, y: 40, width: 1200, height: 380)
        ShowcaseArt.drawVisitPanels([
            ShowcaseArt.VisitPanel(rect: panel, title: say("打输了会挂彩", "Losing leaves marks"),
                                   subtitle: say("随机落下一两处伤，跟着猫回家：主人那边也看得到它鼻青脸肿地溜达，过一阵慢慢消肿、拆绷带",
                                                 "One or two injuries that follow the cat home and heal after a while"),
                                   colors: (CatRenderer.rgb(0xFFF4E8), CatRenderer.rgb(0xF0F2FF)))
        ], in: ctx)
        let cells: [([FightInjury], String)] = [
            ([.bump], say("🤕 头上肿个大包", "🤕 A big bump")),
            ([.swollenFace], say("😖 脸肿了，贴创可贴", "😖 Swollen cheek")),
            ([.blackEye], say("🐼 熊猫眼", "🐼 Black eye")),
            ([.tornEar], say("👂 耳朵破了缠纱布", "👂 Bandaged ear")),
            ([.bodyWound], say("🩹 身上挂彩", "🩹 Scratched up")),
            ([.limp], say("🩼 腿瘸了拄拐", "🩼 Limping")),
            ([.headBandage, .blackEye, .bodyWound], say("🤕 全套：缠头 + 乌眼", "🤕 The works"))
        ]
        let floorY = panel.maxY - 50
        let step = (panel.width - 40) / CGFloat(cells.count)
        let scale: CGFloat = 1.12
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        for (index, cell) in cells.enumerated() {
            let centerX = panel.minX + 20 + step * (CGFloat(index) + 0.5)
            let feet = CGPoint(x: centerX - 4, y: floorY)
            let facing: CGFloat = index.isMultiple(of: 2) ? 1 : -1
            var pose = ShowcaseArt.walkerPose(.stand, facing: facing, time: CGFloat(index) * 0.4)
            pose.injuries = Set(cell.0)
            drawGuest(pose, feet: feet, scale: scale, tag: nil, in: ctx)
            let width = PaperArt.attributed(string: cell.1, attributes: [.font: font]).size().width
            ShowcaseArt.text(cell.1, at: CGPoint(x: centerX - width / 2, y: floorY + 12), size: 13, weight: .semibold,
                             color: CatRenderer.rgb(0x4A4D57), in: ctx)
        }
        return ctx.makeImage()
    }
}
