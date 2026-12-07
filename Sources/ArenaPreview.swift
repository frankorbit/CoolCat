import AppKit
import CoreGraphics

// MARK: - Arena Preview

/// 调试用（`--render-arena-preview <目录>`）：八角笼约架整场按帧画出来（arena-000.png …，拼 GIF / 联系表用），
/// 两边各一套：发起方看到的（arena-c-）和被挑战方看到的（arena-d-，整场左右翻过来）
enum ArenaPreview {
    static let fps = 10.0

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
                                   myPower: mine, theirPower: theirs)
            let frames = Int(ArenaScript.duration * fps)
            for frame in 0...frames {
                let image = renderFrame(match, time: Double(frame) / fps)
                ShowcaseArt.write(image, to: dir + String(format: "/arena-\(prefix)-%03d.png", frame))
            }
        }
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
