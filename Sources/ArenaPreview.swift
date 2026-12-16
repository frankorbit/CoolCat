import AppKit
import CoreGraphics

// MARK: - Arena Preview

/// 调试用（`--render-arena-preview <目录>`）：八角笼约架整场按帧画出来（arena-000.png …，拼 GIF / 联系表用），
/// 两边各一套：发起方看到的（arena-c-）和被挑战方看到的（arena-d-，整场左右翻过来）
enum ArenaPreview {
    static let fps = 10.0

    /// A fixed local replay. Seed 52 gives the challenger three open attacks and the finish.
    static func siameseMatch() -> ArenaMatch {
        let cat = CatProfile(name:"暹罗", breed:"新版暹罗猫", coat:CatCoatTheme.siamese.rawValue,
                             eye:EyeColorTheme.siameseBlue.rawValue, petID:SiamesePet.id,
                             accessory:CatAccessory.none.rawValue, power:26, stamina:90)
        let opponent = CatProfile(name:"阿橘", breed:"橘猫", coat:CatCoatTheme.orangeWhite.rawValue,
                                  eye:EyeColorTheme.softAmber.rawValue, petID:nil,
                                  accessory:CatAccessory.none.rawValue, power:23, stamina:80)
        let chance = CombatPower.winChance(mine:26, theirs:23, myStamina:90, theirStamina:80)
        let mine = CombatPower.applying(.challenger,won:true,chance:chance,to:26)
        let other = CombatPower.applying(.challenged,won:false,chance:1-chance,to:23)
        return ArenaMatch(script:ArenaScript(seed:52, challengerWins:true), mySide:.challenger,
                          myName:cat.displayName,opponent:opponent,myPower:(26,mine),theirPower:(23,other),localCard:cat)
    }

    static func renderSiamese(toDirectory dir: String) {
        var match = siameseMatch()
        ArenaLibrary.shared.preloadBundled(SiamesePet.id)
        if !ArenaLibrary.shared.snapshot(match).isEmpty { match.playback = ArenaPlayback(host: match) }
        for i in 0..<Int(match.script.playbackDuration * 30) {
            autoreleasepool {
                let image = renderFrame(match,time:Double(i)/30)
                ShowcaseArt.write(image,to:dir + String(format:"/skill-%03d.png",i))
            }
        }
    }


    static func render(toDirectory dir: String) {
        let opponent = CatProfile(name: "煤球", breed: "橘猫", coat: CatCoatTheme.allCases.last?.rawValue ?? "",
                                  eye: EyeColorTheme.allCases.first?.rawValue ?? "", petID: nil,
                                  accessory: CatAccessory.none.rawValue, power: 23, stamina: 80)
        let script = ArenaScript(seed: 20_261_203, challengerWins: true)
        for (prefix, side) in [("c", ArenaScript.Side.challenger), ("d", .challenged)] {
            let won = script.winner == side
            let chance = CombatPower.winChance(mine: 15, theirs: 23, theirStamina: 80)
            let mine = side == .challenger
                ? (before: 15, after: CombatPower.applying(.challenger, won: won, chance: chance, to: 15))
                : (before: 15, after: CombatPower.applying(.challenged, won: won, chance: chance, to: 15))
            let theirs = side == .challenger
                ? (before: 23, after: CombatPower.applying(.challenged, won: !won, chance: 1 - chance, to: 23))
                : (before: 23, after: CombatPower.applying(.challenger, won: !won, chance: 1 - chance, to: 23))
            let match = ArenaMatch(script: script, mySide: side, myName: "小猫", opponent: opponent,
                                   myPower: mine, theirPower: theirs, localCard: CatProfile.mine)
            let frames = Int(script.playbackDuration * fps)
            for frame in 0...frames {
                let image = renderFrame(match, time: Double(frame) / fps)
                ShowcaseArt.write(image, to: dir + String(format: "/arena-\(prefix)-%03d.png", frame))
            }
        }
    }

    /// 调试用（`--render-ringside-preview <目录>`）：押注准备时间和围观小笼子的几张定格
    /// （fighter-prep：当事人看到的倒数；ringside-open / -closed / -result：围观的押注中、开打后、散场结果）
    static func renderRingside(toDirectory dir: String) {
        let red = CatProfile(name: "阿橘", breed: "橘猫", coat: CatCoatTheme.allCases.last?.rawValue ?? "",
                             eye: EyeColorTheme.allCases.first?.rawValue ?? "", petID: nil,
                             accessory: CatAccessory.none.rawValue, power: 18, stamina: 70)
        let blue = CatProfile(name: "煤球", breed: "黑猫", coat: CatCoatTheme.allCases.first?.rawValue ?? "",
                              eye: EyeColorTheme.allCases.last?.rawValue ?? "", petID: nil,
                              accessory: CatAccessory.none.rawValue, power: 31, stamina: 95)
        let chance = CombatPower.winChance(mine: 18, theirs: 31, myStamina: 70, theirStamina: 95)
        let script = ArenaScript(seed: 20_261_207, challengerWins: true, prep: VisitService.ringPrep)
        var fighter = ArenaMatch(script: script, mySide: .challenged, myName: "小猫", opponent: red,
                                 myPower: (31, 28), theirPower: (18, 21))
        fighter.localCard = CatProfile.mine
        fighter.prepCaption = "请了 3 位同事围观押注"
        ShowcaseArt.write(renderFrame(fighter, time: ArenaScript.introEnd + 2.6), to: dir + "/fighter-prep.png")

        var spectator = ArenaMatch(script: script, mySide: .challenger, myName: "阿橘", opponent: blue,
                                   myPower: (18, 21), theirPower: (31, 28))
        spectator.leftCat = red
        spectator.prepCaption = "押注中：点下面的筹码押小鱼干"
        let payout = Wager.payout(stake: 3, chance: chance)
        spectator.spectatorResult = SpectatorResult(title: "「阿橘」赢了！", good: true,
                                                    line: "🎰 押中了：3 条换回 \(payout) 条 🐟")
        let names = ("阿橘", "煤球"), chances = (chance, 1 - chance)
        var bar = RingsideBar(names: names, chances: chances, jar: 7,
                              bet: RingsideBar.Bet(side: .challenger, stake: 3), open: true,
                              status: "⏱ 6 秒 · 点筹码押 1 条，最多 5 条，只能押一边")
        let shots: [(String, Double, RingsideBar)] = {
            var closed = bar
            closed.open = false
            closed.status = "押了「阿橘」3 条 · 开打！"
            var result = closed
            result.jar = 7 + payout
            result.status = "🎰 「阿橘」赢了 · 3 条换回 \(payout) 条"
            return [("open", ArenaScript.introEnd + 4, bar),
                    ("closed", script.playbackDuration - ArenaScript.duration + ArenaScript.roundStart(0) + 1.2, closed),
                    ("result", script.playbackDuration - ArenaScript.duration + ArenaScript.knockoutEnd + 1, result)]
        }()
        for (name, time, state) in shots {
            ShowcaseArt.write(renderRingsideFrame(spectator, time: time, bar: state),
                              to: dir + "/ringside-\(name).png")
        }
        bar.jar = 0
        bar.bet = nil
        bar.status = "⏱ 6 秒 · 鱼干罐空了，明天补到 5 条"
        ShowcaseArt.write(renderRingsideFrame(spectator, time: ArenaScript.introEnd + 4, bar: bar),
                          to: dir + "/ringside-empty.png")
    }

    /// 围观小笼子一帧：上面笼子、下面押注栏（和屏幕上一样的比例，画大一倍好看清）
    static func renderRingsideFrame(_ match: ArenaMatch, time: Double, bar: RingsideBar) -> CGImage? {
        guard let cage = renderFrame(match, time: time) else { return nil }
        let size = CGSize(width: ArenaArt.canvas.width, height: ArenaArt.canvas.height + RingsideArt.size.height)
        guard let ctx = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CatRenderer.rgb(0xDCE3EC).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: size.width * 2, height: size.height * 2))
        ctx.draw(cage, in: CGRect(x: 0, y: RingsideArt.size.height * 2, width: ArenaArt.canvas.width * 2,
                                  height: ArenaArt.canvas.height * 2))
        // 押注栏按 y 朝下画：翻过来
        ctx.saveGState()
        ctx.translateBy(x: 0, y: RingsideArt.size.height * 2)
        ctx.scaleBy(x: 2, y: -2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        RingsideArt.draw(bar, unit: 1, in: ctx)
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
        return ctx.makeImage()
    }

    /// 一帧：笼子视图离屏画好，再贴在浅灰「桌面」上
    static func renderFrame(_ match: ArenaMatch, time: Double, unit: CGFloat = 1) -> CGImage? {
        let size = CGSize(width: ArenaArt.canvas.width * unit, height: ArenaArt.canvas.height * unit)
        let view = ArenaView(frame: CGRect(origin: .zero, size: size))
        view.update(match, time: time, unit: unit)
        // 一层一层合成（和屏幕上分层一样）：整个 cacheDisplay 会把 RoamView 的 clear 擦到底下的笼子上
        guard let ctx = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: 2, y: 2)
        ctx.setFillColor(CatRenderer.rgb(0xDCE3EC).cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        let layers = view.subviews.filter { !$0.isHidden }
        layers.forEach { $0.isHidden = true }
        composite(view, frame: view.bounds, canvas: size, into: ctx)
        for layer in layers {
            layer.isHidden = false
            composite(layer, frame: layer.frame, canvas: size, into: ctx)
        }
        return ctx.makeImage()
    }

    /// 把一个视图单独画成位图，贴到它在笼子里的位置（父视图 y 朝下，这里的上下文 y 朝上）
    private static func composite(_ view: NSView, frame: CGRect, canvas: CGSize, into ctx: CGContext) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let image = rep.cgImage else { return }
        ctx.draw(image, in: CGRect(x: frame.minX, y: canvas.height - frame.maxY, width: frame.width,
                                   height: frame.height))
    }
}
