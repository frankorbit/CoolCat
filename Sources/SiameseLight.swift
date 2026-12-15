import CoreGraphics
import Foundation

/// Local light in the cat's coordinate system. Apply within the coat clip.
/// Only the placement follows the skeleton. The key light stays above the
/// left cheek when the body rotates through the flip.
struct SiameseLight {
    let g: CGContext
    let rotation: CGFloat
    init(_ g: CGContext, rotation: CGFloat = 0) {
        self.g = g
        self.rotation = rotation
    }

    private static func falloff(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGGradient {
        let colors = [1.0, 0.84, 0.30, 0.0].map { CGColor(red: r, green: g, blue: b, alpha: CGFloat($0)) }
        return CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray,
            locations: [0, 0.23, 0.67, 1])!
    }
    private static let cream: CGGradient = {
        let colors = [1.0, 0.98, 0.73, 0.25, 0.0].map { CGColor(red: 1, green: 0.841, blue: 0.671, alpha: CGFloat($0)) }
        return CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray,
            locations: [0, 0.47, 0.62, 0.83, 1])!
    }()
    private static let key = falloff(1, 0.94, 0.80)
    private static let bounce = falloff(0.97, 0.63, 0.44)
    private static let shade = falloff(0.29, 0.12, 0.20)

    private func spot(
        _ ramp: CGGradient, _ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat,
        _ power: CGFloat, _ angle: CGFloat = 0
    ) {
        guard power > 0, rx > 0, ry > 0 else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: x, y: y)
        g.rotate(by: angle)
        g.scaleBy(x: rx, y: ry)
        g.setAlpha(min(1, power))
        g.drawRadialGradient(ramp, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
    }

    func shadow(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ power: CGFloat) {
        spot(Self.shade, x, y, rx, ry, power)
    }

    func blendCoat(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        spot(Self.cream, x, y, r, r, 0.94)
    }

    func round(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ power: CGFloat = 1) {
        let phase = 1.01 - rotation
        let u = cos(phase) * rx
        let v = sin(phase) * ry
        spot(Self.shade, x + u * 0.83, y + v * 0.83, rx * 1.17, ry * 0.95, 0.29 * power)
        spot(Self.key, x - u * 0.52, y - v * 0.52, rx * 0.94, ry * 0.73, 0.46 * power)
        spot(Self.bounce, x + u * 1.13, y + v * 1.13, rx * 0.72, ry * 0.42, 0.33 * power)
    }

    /// Cylindrical shading down a flexing forearm or hock. As the segment
    /// foreshortens the light shrinks to its round cap, without a normal flip.
    func limb(_ a: CGPoint, _ b: CGPoint, radius: CGFloat, power: CGFloat) {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let length = hypot(dx, dy)
        let angle = atan2(dy, dx)
        let side = sin(1.01 - rotation - angle) * min(1, length / radius)
        let x = (a.x + b.x) / 2
        let y = (a.y + b.y) / 2
        let u = -sin(angle) * radius * side
        let v = cos(angle) * radius * side
        let half = length * 0.58 + radius
        spot(Self.shade, x + u, y + v, half, radius, 0.33 * power, angle)
        spot(Self.key, x - 0.56 * u, y - 0.56 * v, half, radius * 0.66, 0.36 * power, angle)
    }
}
