import AppKit
import CoreGraphics

// MARK: - Pranks & Cats Showcase

/// README 配图：逗客人猫（点击逗它 → 揍 / 揪 / 喂 / 拴）、全部猫咪和自定义猫（共用 ShowcaseArtVisits 里的面板和客人猫画法）
extension ShowcaseArt {
    // MARK: Pranks

    /// 逗客人猫配图：左边鼠标停一下名字牌变成「点击逗它」、弹出菜单；右边揍 / 揪 / 喂 / 拴四格
    static func renderPranks(english: Bool) -> CGImage? {
        guard let ctx = beginCanvas() else { return nil }
        let panels = [
            VisitPanel(rect: CGRect(x: 40, y: 40, width: 420, height: 380),
                       title: english ? "Hover, then click" : "鼠标停一下，点击逗它",
                       subtitle: english ? "It sits still and its tag lights up; or use 🏠 串门 → 🐱 in the menu bar"
                        : "它会原地坐好、名字牌变橘色；也能从菜单栏「🏠 串门 → 🐱 逗逗」进",
                       colors: (rgb(0xFFF1E0), rgb(0xFFF8EC))),
            VisitPanel(rect: CGRect(x: 480, y: 40, width: 760, height: 380),
                       title: english ? "Bop, tug, feed or tie it up" : "揍一拳、揪尾巴、喂小鱼干、拴起来",
                       subtitle: english
                        ? "Its owner gets a bubble for each — and cats remember who fed them and who bopped them"
                        : "同事那边每件事都冒气泡；小猫还会记仇记恩：挨过揍的家不爱去，吃过鱼的家更爱去",
                       colors: (rgb(0xEAF2FF), rgb(0xF5EAFF)))
        ]
        drawVisitPanels(panels, in: ctx)
        let left = panels[0].rect
        let catFeet = CGPoint(x: left.minX + 120, y: left.maxY - 30)
        drawGuest(walkerPose(.sit, facing: 1, time: 0.2), feet: catFeet, scale: 0.95,
                  look: GuestLook(tag: "阿橘", hint: true), in: ctx)
        drawActionMenu(at: CGPoint(x: left.minX + 214, y: left.minY + 112), english: english, in: ctx)
        // 光标点在猫身上（别挡住脸）
        drawMacCursor(in: ctx, at: CGPoint(x: catFeet.x + 22, y: catFeet.y - 36), clicking: true)
        drawReactions(in: panels[1].rect, english: english, ctx: ctx)
        return ctx.makeImage()
    }

    /// 右边四格：眼冒金星、炸毛跳起来、坐下啃鱼干、拴着（木桩 + 倒计时名字牌）
    private static func drawReactions(in panel: CGRect, english: Bool, ctx: CGContext) {
        let floorY = panel.maxY - 30
        let leash = VisitorLeash(stake: .zero, surfaceID: 0, until: 600, unit: 1)
        let looks: [(VisitorLook?, String)] = [
            (VisitorLook.make(reaction: VisitorReaction(event: .hit, start: 0), leash: nil, facing: 1, now: 0.6,
                              time: 0), english ? "👊 sees stars" : "👊 眼冒金星"),
            (VisitorLook.make(reaction: VisitorReaction(event: .bully, start: 0), leash: nil, facing: -1, now: 0.28,
                              time: 0), english ? "😈 puffs up" : "😈 炸毛跳起来"),
            (VisitorLook.make(reaction: VisitorReaction(event: .feed, start: 0), leash: nil, facing: 1, now: 1.4,
                              time: 0), english ? "🐟 nom nom" : "🐟 坐下啃鱼干"),
            (VisitorLook.make(reaction: nil, leash: leash, facing: 1, now: 0, time: 0.2),
             english ? "🪢 up to 10 min" : "🪢 最多拴 10 分钟")
        ]
        let step = (panel.width - 40) / CGFloat(looks.count)
        let cellScale: CGFloat = 0.92
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        for (index, cell) in looks.enumerated() {
            guard let look = cell.0 else { continue }
            var pose = walkerPose(.stand, facing: 1, time: 0.4)
            pose.apply(look)
            let centerX = panel.minX + 20 + step * (CGFloat(index) + 0.5)
            let feet = CGPoint(x: centerX + look.offset.x * cellScale * 0.5, y: floorY - look.offset.y * cellScale)
            let tag = index == 3 ? "阿橘 · " + (english ? "tied 9:32" : "拴着 9:32") : "阿橘"
            drawGuest(pose, feet: feet, scale: cellScale, look: GuestLook(tag: tag, effects: look.effects), in: ctx)
            let labelWidth = PaperArt.attributed(string: cell.1, attributes: [.font: font]).size().width
            text(cell.1, at: CGPoint(x: centerX - labelWidth / 2, y: floorY + 6), size: 13, weight: .semibold,
                 color: rgb(0x4A4D57), in: ctx)
        }
    }

    /// 点客人猫弹出的菜单（照着 App 里的样子画），第一项高亮
    private static func drawActionMenu(at origin: CGPoint, english: Bool, in ctx: CGContext) {
        let rows = english
            ? ["「阿橘」", "-", "👊 Bop", "😈 Tug its tail", "🐟 Fish snack", "-", "🪢 Tie it up (10 min max)", "-",
               "💬 Send a reply back…"]
            : ["「阿橘」", "-", "👊 揍一拳", "😈 揪尾巴", "🐟 喂小鱼干", "-", "🪢 拴起来（最多 10 分钟）", "-",
               "💬 让它带句话回去…"]
        let rowHeight: CGFloat = 22
        let menu = CGRect(x: origin.x, y: origin.y, width: 190,
                          height: rows.reduce(CGFloat(10)) { $0 + ($1 == "-" ? 9 : rowHeight) })
        ctx.saveGState()
        let shadow = NSColor(calibratedWhite: 0, alpha: 0.2).cgColor
        ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 18, color: shadow)
        ctx.addPath(CGPath(roundedRect: menu, cornerWidth: 9, cornerHeight: 9, transform: nil))
        ctx.setFillColor(NSColor(calibratedWhite: 0.98, alpha: 0.97).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        var rowTop = menu.minY + 5
        for (index, row) in rows.enumerated() {
            if row == "-" {
                ctx.setFillColor(NSColor(calibratedWhite: 0, alpha: 0.1).cgColor)
                ctx.fill(CGRect(x: menu.minX + 10, y: rowTop + 4, width: menu.width - 20, height: 1))
                rowTop += 9
                continue
            }
            if index == 2 {
                let highlight = CGRect(x: menu.minX + 5, y: rowTop, width: menu.width - 10, height: rowHeight)
                ctx.addPath(CGPath(roundedRect: highlight, cornerWidth: 5, cornerHeight: 5, transform: nil))
                ctx.setFillColor(rgb(0x3B82F6).cgColor)
                ctx.fillPath()
            }
            let color: NSColor = index == 0 ? rgb(0x9A9CA5) : (index == 2 ? .white : rgb(0x1D1D24))
            text(row, at: CGPoint(x: menu.minX + 14, y: rowTop + 3), size: 12.5, weight: .regular, color: color,
                 in: ctx)
            rowTop += rowHeight
        }
    }

    // MARK: Cats

    /// 全部猫咪和自定义猫配图：两排侧身小猫 + 命令行写一份 JSON 就多一只
    static func renderCats(english: Bool) -> CGImage? {
        guard let ctx = beginCanvas() else { return nil }
        let newer = PetLibrary.builtIns.count
        let panels = [
            VisitPanel(rect: CGRect(x: 40, y: 40, width: 820, height: 380),
                       title: english ? "\(4 + newer) cats to pick from" : "\(4 + newer) 只猫咪随便挑",
                       subtitle: english
                        ? "Four classics plus \(newer) newer ones; pick a thumbnail under Settings → Appearance"
                        : "经典 4 只加上 \(newer) 只新猫，在「设置 → 外观」里点缩略图切换",
                       colors: (rgb(0xFFF4E8), rgb(0xEEF4FF))),
            VisitPanel(rect: CGRect(x: 880, y: 40, width: 360, height: 380),
                       title: english ? "…or draw your own" : "也能自己画一只",
                       subtitle: english ? "Describe a cat in JSON and `CoolCat ctl` adds it live"
                        : "写一份 JSON，`CoolCat ctl` 一条命令就多一只",
                       colors: (rgb(0x23262F), rgb(0x2F3442)))
        ]
        drawVisitPanels(panels, in: ctx)
        drawCatLineup(in: panels[0].rect, ctx: ctx)
        drawTerminal(in: panels[1].rect, ctx: ctx)
        return ctx.makeImage()
    }

    /// 经典 4 只 + 内置新猫，排成两排：上排站着，下排在走
    private static func drawCatLineup(in panel: CGRect, ctx: CGContext) {
        let classics: [CatCoatTheme] = [.classicBlack, .siamese, .shorthair, .orangeWhite]
        let pets = PetLibrary.builtIns
        let total = classics.count + pets.count
        let perRow = (total + 1) / 2
        let step = (panel.width - 60) / CGFloat(perRow)
        for index in 0..<total {
            if index < classics.count {
                PetLibrary.shared.select(nil)
                CatSettings.shared.coatTheme = classics[index]
                CatSettings.shared.eyeTheme = classics[index].signatureEye
            } else {
                PetLibrary.shared.select(pets[index - classics.count])
            }
            let row = index / perRow
            let feet = CGPoint(x: panel.minX + 30 + step * (CGFloat(index % perRow) + 0.5),
                               y: row == 0 ? panel.minY + 210 : panel.maxY - 30)
            let pose = walkerPose(row == 0 ? .stand : .walk, facing: 1, time: CGFloat(index) * 0.37,
                                  phase: CGFloat(index))
            drawWalker(pose, feet: feet, k: 0.5, alpha: 1, in: ctx)
        }
        PetLibrary.shared.select(nil)
    }

    /// 深色终端：几条 `CoolCat ctl` 命令和输出
    private static func drawTerminal(in panel: CGRect, ctx: CGContext) {
        let command = rgb(0x9BE29B), output = rgb(0xC9CDD8)
        let lines = [
            ("$ CoolCat ctl pet schema", command),
            ("$ CoolCat ctl pet preview \\", command),
            ("    my-cat.json /tmp/my-cat.png", command),
            ("$ CoolCat ctl pet save \\", command),
            ("    my-cat.json --select", command),
            ("{ \"ok\": true, \"selected\": \"my-cat\" }", output),
            ("$ CoolCat ctl status", command),
            ("{ \"pose\": \"walk\", \"catName\": \"阿橘\" … }", output)
        ]
        for (index, line) in lines.enumerated() {
            text(line.0, at: CGPoint(x: panel.minX + 24, y: panel.minY + 110 + CGFloat(index) * 26), size: 13,
                 weight: .medium, color: line.1, in: ctx)
        }
    }
}
