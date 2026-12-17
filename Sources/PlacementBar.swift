import AppKit

/// A temporary strip on the pet's existing panel. Only the two controls
/// capture clicks, so empty desktop space stays usable during placement.
struct PlacementBar {
    let frame: R
    var undo: R { R(x: frame.maxX - 108, y: frame.minY + 5, width: 50, height: 26) }
    var done: R { R(x: frame.maxX - 55, y: frame.minY + 5, width: 50, height: 26) }

    func draw(_ layout: FurnitureLayout, hover: PondView.Target?) {
        let ink = A.color(0x543a32)
        let green = A.color(0x207564)
        A.round(frame, 18, A.color(0xfff8e9), true, A.color(0x674438))
        let icon = oval(frame.minX + 17, frame.midY, 7, 7)
        let label = R(x: frame.minX + 28, y: frame.minY, width: 48, height: 36)
        if layout.hasError {
            A.symbol("exclamationmark.triangle.fill", icon, A.color(0xba4324))
            A.text("未保存", label, 11, .bold, ink)
        } else {
            A.symbol("arrow.up.and.down.and.arrow.left.and.right", icon, green)
            A.text(layout.moving?.title ?? "摆放中", label, 11, .bold, ink)
        }
        if hover == .undoPlacement && layout.canUndo {
            A.round(undo, 13, A.color(0xf5e6ce))
        }
        let color = layout.canUndo ? ink : A.color(0xad9e90)
        A.symbol("arrow.uturn.backward", oval(undo.minX + 10, undo.midY, 5.5, 5.5), color)
        A.text("撤销", undo.offsetBy(dx: 7, dy: 0), 11, .semibold, color)
        A.round(done, 13, hover == .finishPlacement ? A.color(0x145749) : green)
        A.text("完成", done, 12, .bold, .white)
    }
}

extension PondView {
    var placementBar: PlacementBar {
        let width: CGFloat = 188
        var x = feetX - width / 2
        if let window, let screen = window.screen {
            let visible = screen.visibleFrame.offsetBy(dx: -window.frame.minX, dy: 0)
            x = max(visible.minX + 6, min(x, visible.maxX - width - 6))
        }
        return PlacementBar(frame: R(x: max(0, x), y: 66, width: width, height: 36))
    }
}
