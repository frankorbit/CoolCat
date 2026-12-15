import CoreGraphics
import Foundation

/// Silhouette between two round joints in screen space. A foreshortened
/// limb retains its diameter even when the wrist passes over the elbow.
struct LimbSpan {
    let start: CGPoint
    let end: CGPoint
    let length: CGFloat
    let path: CGPath

    init(_ a: CGPoint, _ r: CGFloat, _ b: CGPoint, _ s: CGFloat, bend: CGFloat = 0) {
        start = a
        end = b
        length = hypot(b.x - a.x, b.y - a.y)
        guard length > abs(r - s) else {
            let center = r >= s ? a : b
            let radius = max(r, s)
            path = CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                           width: 2 * radius, height: 2 * radius), transform: nil)
            return
        }
        // Turn the cap tangents equally in opposite directions. Ease the
        // curvature away as the circles approach internal tangency.
        let axis = atan2(b.y - a.y, b.x - a.x)
        let turn = bend * min(1, (length - abs(r - s)) / (r + s))
        let spread = acos((r - s) * cos(turn) / length)
        let p = CGMutablePath()
        func edge(to center: CGPoint, radius: CGFloat, angle: CGFloat, turn: CGFloat) {
            let v = p.currentPoint
            let w = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            let k = tan(turn)
            let mid = CGPoint(x: (v.x + w.x - k * (w.y - v.y)) / 2,
                              y: (v.y + w.y + k * (w.x - v.x)) / 2)
            p.addQuadCurve(to: w, control: mid)
        }
        p.addArc(center: b, radius: s, startAngle: axis - spread - turn,
                 endAngle: axis + spread - turn, clockwise: false)
        edge(to: a, radius: r, angle: axis + spread + turn, turn: -turn)
        p.addArc(center: a, radius: r, startAngle: axis + spread + turn,
                 endAngle: axis + 2 * .pi - spread + turn, clockwise: false)
        edge(to: b, radius: s, angle: axis - spread - turn, turn: turn)
        p.closeSubpath()
        path = p
    }

    /// Orient local artwork down the limb, clipping it to the silhouette.
    func paint(in ctx: CGContext, _ body: () -> Void) {
        guard length > 0 else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.addPath(path)
        ctx.clip()
        ctx.translateBy(x: start.x, y: start.y)
        ctx.rotate(by: atan2(start.x - end.x, end.y - start.y))
        body()
    }
}
