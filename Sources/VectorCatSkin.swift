import CoreGraphics
import Foundation

/// Select the drawing family by identity, never by the fallback PetSpec style.
/// Passed by value, so a guest, a thumbnail and the local cat can share a frame.
enum VectorCatSkin: String {
    case siamese = "siamese-v2"
    case calico = "calico-v2"
    case tiger = "tiger-v2"

    init?(petID: String?) {
        guard let petID else { return nil }
        self.init(rawValue: petID)
    }

    static func supports(_ id: String?) -> Bool { Self(petID: id) != nil }

    // Keep the hand-tuned point gradients in the original pose's coordinate space.
    enum Region { case coat, farLeg, foldedLeg, ginger, charcoal, tail, iris, nose }
    var bib: Region { self == .tiger ? .foldedLeg : .coat }
    func ramp(_ region: Region, _ original: [Int]) -> [Int] {
        if self == .tiger {
            switch region {
            case .coat: return [0xffdb96, 0xffb267, 0xf58b47, 0xc35f44]
            case .farLeg: return [0xd1774b, 0xab5343, 0xe58a51, 0xffddb4]
            case .foldedLeg: return [0xfffdf4, 0xfff6df, 0xffead4, 0xf4d9c6, 0xd8a9a4]
            case .ginger, .charcoal: return [0x5c3734, 0x38232b, 0x211822]
            case .tail: return [0xffc47a, 0xffa358, 0xf58949, 0xbe5941]
            case .iris: return [0x363163, 0x425fa8, 0x51b8ed, 0x98f7ff]
            case .nose: return [0xffc0a3, 0xf38a79, 0x99434a]
            }
        }
        guard self == .calico else { return original }
        switch region {
        case .coat: return [0xfffefa, 0xfffcf6, 0xf8f0e9, 0xe3d3d1]
        case .farLeg: return [0xe3cebf, 0xbfa7a6, 0xe6d6cf, 0xd9c8c6]
        case .foldedLeg: return [0xcba8a4, 0xf7e3d6, 0xfff9ed, 0xfffaf1, 0xedd3c5]
        case .ginger: return [0xffc05e, 0xe98838, 0xb44e2e]
        case .charcoal: return [0x605565, 0x393344, 0x292133]
        case .tail: return [0x393344, 0x514556, 0x322839, 0x42364a]
        case .iris: return [0x552733, 0xad5421, 0xf4af36, 0xffeb82]
        case .nose: return [0xffb8a1, 0xdd7974, 0x99444c]
        }
    }

    // Each curve describes the boundary between two fur colours. Keep the
    // strands in local coordinates so even the tips stay put during a turn.
    private func fur(in g: CGContext, rgb: Int, edge: [(CGFloat, CGFloat)],
                     flow: CGPoint, project: (CGFloat, CGFloat) -> CGPoint) {
        let lengths: [CGFloat] = [0.20, 0.92, 0.29, 0.51, 0.11, 0.30, 1, 0.33, 0.57, 0.39, 0.14]
        g.saveGState()
        defer { g.restoreGState() }
        // A translucent fringe and a denser undercoat share the same contour.
        for layer in 0...1 {
            let shape = CGMutablePath()
            shape.move(to: project(edge[0].0, edge[0].1))
            for i in 1..<(edge.count - 1) {
                let (x, y) = edge[i]
                let (ax, ay) = edge[i - 1], (bx, by) = edge[i + 1]
                // Adjacent quadratic spans meet halfway between control points.
                func point(_ t: CGFloat, _ offset: CGFloat) -> CGPoint {
                    let a = (1 - t) * (1 - t) * 0.5, b = t * t * 0.5
                    return project(x + (ax - x) * a + (bx - x) * b + flow.x * offset,
                                   y + (ay - y) * a + (by - y) * b + flow.y * offset)
                }
                for j in 0..<5 {
                    let k = (i * 5 + j + layer * 3) % lengths.count
                    let base: CGFloat = layer == 0 ? 0.20 : -0.18
                    let tip = lengths[k] * (layer == 0 ? 1.10 : 0.76)
                    let t = CGFloat(j) / 5
                    shape.addQuadCurve(to: point(t + 0.08, base + tip), control: point(t + 0.08, base))
                    shape.addQuadCurve(to: point(t + 0.20, base), control: point(t + 0.14, base + 0.15 * tip))
                }
            }
            shape.addLine(to: project(edge[edge.count - 1].0, edge[edge.count - 1].1))
            shape.closeSubpath()
            g.setFillColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: layer == 0 ? 0.32 : 0.79)
            g.addPath(shape)
            g.fillPath()
        }
    }

    func face(in g: CGContext, left: CGPoint, right: CGPoint, mirrored: Bool = false,
              project: (CGPoint) -> CGPoint = { $0 }) {
        guard self != .siamese else { return }
        let dx = (right.x - left.x) / 200, dy = (right.y - left.y) / 200
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let u = (mirrored ? -x : x) + 100
            return project(.init(x: left.x + u * dx - y * dy, y: left.y + u * dy + y * dx))
        }
        if self == .tiger { TigerInk.face(g, point); return }
        fur(in: g, rgb: 0xec9946, edge: [
            (-350, -240), (-350, -39), (-216, 1), (-164, 26), (-117, 21),
            (-96, -9), (-84, -36), (-36, -45), (-10, -87), (-26, -124),
            (37, -170), (38, -275)
        ], flow: .init(x: -9, y: 9), project: point)
        fur(in: g, rgb: 0x433a45, edge: [
            (96, -260), (65, -156), (83, -114), (65, -92), (89, -56),
            (137, -36), (142, 3), (172, 25), (210, 19), (350, 5), (350, -260)
        ], flow: .init(x: 9, y: 9), project: point)
    }

    /// Keep the shoulder white. The orange and black meet along the spine
    /// and wrap into the root of the tail, independent of the leg contours.
    func flank(in g: CGContext, shoulder: CGPoint, hip: CGPoint, depth: CGFloat) {
        guard self != .siamese else { return }
        let dx = hip.x - shoulder.x, dy = hip.y - shoulder.y
        let length = hypot(dx, dy)
        guard length > 1 else { return }
        let scale = depth / (140 * length)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            .init(x: shoulder.x + dx * x / 400 - dy * y * scale,
                  y: shoulder.y + dy * x / 400 + dx * y * scale)
        }
        if self == .tiger { TigerInk.flank(g, point); return }
        fur(in: g, rgb: 0xe58832, edge: [
            (84, -300), (157, -126), (134, -75), (171, -28), (205, -41),
            (239, -9), (225, 12), (271, 38), (313, 8), (298, -33),
            (312, -87), (387, -104), (373, -305)
        ], flow: .init(x: 10, y: 13), project: point)
        fur(in: g, rgb: 0x392f3c, edge: [
            (226, -300), (260, -146), (304, -67), (356, -90), (342, -46),
            (373, -15), (395, -38), (444, -27), (465, -53), (548, -12),
            (649, -30), (655, -300)
        ], flow: .init(x: 12, y: 11), project: point)
    }
}

// Tiger markings use the existing eye line, spine and tail as their local axes.
// No frame data or global skin selection is needed.
private enum TigerInk {
    static let soot = 0x48242c
    static let milk = 0xffefd9
    typealias Map = (CGFloat, CGFloat) -> CGPoint

    static func fill(_ g: CGContext, _ path: CGPath, _ rgb: Int, _ alpha: CGFloat = 1) {
        g.setFillColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                       blue: CGFloat(rgb & 255) / 255, alpha: alpha)
        g.addPath(path)
        g.fillPath()
    }

    // Two curved sides taper independently. Project control points as well as
    // endpoints so the far cheek foreshortens along with the eye beneath it.
    static func stripe(_ g: CGContext, _ p: Map, _ rgb: Int,
                       _ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat),
                       _ c: (CGFloat, CGFloat), _ d: (CGFloat, CGFloat),
                       _ e: (CGFloat, CGFloat), _ f: (CGFloat, CGFloat),
                       _ alpha: CGFloat = 1) {
        let s = CGMutablePath()
        s.move(to: p(a.0, a.1))
        s.addCurve(to: p(d.0, d.1), control1: p(b.0, b.1), control2: p(c.0, c.1))
        s.addCurve(to: p(a.0, a.1), control1: p(e.0, e.1), control2: p(f.0, f.1))
        fill(g, s, rgb, alpha)
    }

    static func face(_ g: CGContext, _ point: Map) {
        g.saveGState()
        defer { g.restoreGState() }
        for side: CGFloat in [-1, 1] {
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { point(x * side, y) }
            let cheek = CGMutablePath()
            cheek.move(to: p(-6, 57))
            cheek.addCurve(to: p(97, 49), control1: p(29, 43), control2: p(58, 64))
            cheek.addQuadCurve(to: p(176, 10), control: p(153, 40))
            cheek.addQuadCurve(to: p(294, -35), control: p(227, 0))
            cheek.addLine(to: p(310, 246))
            cheek.addLine(to: p(-6, 246))
            fill(g, cheek, milk)
            // The light around the eyes is fur, with a soft lower edge.
            stripe(g, p, milk, (38,-18), (59,-91), (115,-86), (150,-32), (103,-57), (77,-40), 0.78)
            stripe(g, p, soot, (194,-13), (182,24), (134,49), (79,55), (140,62), (187,39))
            stripe(g, p, soot, (188,46), (169,65), (131,70), (103,74), (142,89), (181,71))
            stripe(g, p, soot, (10,-133), (37,-137), (77,-114), (102,-83), (66,-107), (30,-108))
            stripe(g, p, soot, (20,-106), (33,-100), (43,-82), (44,-65), (35,-80), (22,-84))
        }
        stripe(g, point, soot, (0,-139), (-16,-133), (-8,-106), (0,-78), (6,-107), (14,-132))
    }

    static func flank(_ g: CGContext, _ p: Map) {
        g.saveGState()
        defer { g.restoreGState() }
        // Irregular alternating marks. Long stripes curve towards the belly.
        for (x, lean, end, width): (CGFloat, CGFloat, CGFloat, CGFloat) in [
            (29, 35, -14, 43), (118, 16, 34, 44), (210, -26, -30, 36),
            (300, -52, 25, 51), (395, -52, -8, 46), (488, -39, 34, 35)
        ] {
            let s = CGMutablePath()
            s.move(to: p(x-width, -260))
            s.addCurve(to: p(x+lean, end), control1: p(x-width*0.37,-88), control2: p(x+lean-width*0.85,end-44))
            s.addCurve(to: p(x+width,-260), control1: p(x+lean-11,end-58), control2: p(x+width,-60))
            fill(g, s, soot, 0.94)
        }
        stripe(g, p, soot, (542,15), (482,48), (449,20), (394,73), (447,50), (509,94), 0.9)
    }
}

extension VectorCatSkin {
    /// The ears inherit their pose, swivel and accessory transform from the rig.
    func tigerEar(_ g: CGContext, center: CGPoint, radius: CGFloat, angle: CGFloat,
                  detail: ((CGContext, CGPath) -> Void)? = nil) {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let c = cos(angle), s = sin(angle)
            return .init(x: center.x + radius * (x*c-y*s), y: center.y + radius * (x*s+y*c))
        }
        func oval(_ w: CGFloat, _ h: CGFloat, _ dy: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.move(to: point(-w,dy))
            path.addCurve(to: point(0,dy-h), control1: point(-w,dy-h*0.6), control2: point(-w*0.62,dy-h))
            path.addCurve(to: point(w,dy), control1: point(w*0.62,dy-h), control2: point(w,dy-h*0.6))
            path.addQuadCurve(to: point(0,dy+h), control: point(w,dy+h*0.91))
            path.addQuadCurve(to: point(-w,dy), control: point(-w,dy+h*0.91))
            return path
        }
        let outer = oval(1,1.10,0)
        g.saveGState()
        TigerInk.fill(g, outer, TigerInk.soot)
        TigerInk.fill(g, oval(0.93,0.99,0.055), 0x68343b)
        TigerInk.fill(g, oval(0.80,0.80,0.20), 0x4c2232)
        TigerInk.fill(g, oval(0.71,0.72,0.18), 0xb46664)
        TigerInk.fill(g, oval(0.65,0.58,0.19), 0xe59f88)
        let tuft = CGMutablePath()
        tuft.move(to: point(-0.62,0.33))
        tuft.addQuadCurve(to: point(-0.23,-0.33), control: point(-0.56,0.09))
        tuft.addQuadCurve(to: point(-0.29,-0.08), control: point(-0.32,0))
        tuft.addQuadCurve(to: point(0.36,-0.26), control: point(0.03,-0.33))
        tuft.addQuadCurve(to: point(0.09,0.15), control: point(0.15,0.01))
        tuft.addQuadCurve(to: point(0.62,0.30), control: point(0.44,0.10))
        tuft.addQuadCurve(to: point(-0.14,0.67), control: point(0.12,0.41))
        TigerInk.fill(g, tuft, 0xffe9cc)
        TigerInk.stripe(g, point, 0xffdda0, (-0.81,-0.46),(-0.67,-0.82),(-0.31,-1.09),(0.25,-0.98),(-0.10,-0.97),(-0.50,-0.80))
        g.restoreGState()
        detail?(g, outer)
    }
}

extension VectorCatSkin {
    // Sample the same cubic centreline that drives the tail silhouette.
    // Arc-length fractions keep rings evenly spaced through curls and flicks.
    func tailRings(_ g: CGContext, line: CGPath, radius: CGFloat, bow: CGFloat = 0) {
        guard self == .tiger else { return }
        var points = [CGPoint]()
        var distances = [CGFloat]()
        line.applyWithBlock { element in
            let e = element.pointee
            if e.type == .moveToPoint {
                points.append(e.points[0])
                distances.append(0)
            } else if e.type == .addCurveToPoint, let a = points.last {
                let b = e.points[0], c = e.points[1], d = e.points[2]
                for n in 1...20 {
                    let t = CGFloat(n) / 20, u = 1 - t
                    func blend(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                        u*u*u*a + 3*u*u*t*b + 3*u*t*t*c + t*t*t*d
                    }
                    let p = CGPoint(x: blend(a.x,b.x,c.x,d.x), y: blend(a.y,b.y,c.y,d.y))
                    let prev = points.last!
                    distances.append(distances.last! + hypot(p.x-prev.x, p.y-prev.y))
                    points.append(p)
                }
            }
        }
        guard let length = distances.last, length > 1 else { return }
        g.saveGState()
        defer { g.restoreGState() }
        var index = 1
        // Join cross-sections instead of stamping circles onto adjacent loops.
        for (lo, hi): (CGFloat, CGFloat) in [(0.14,0.21),(0.33,0.40),(0.51,0.58),(0.69,0.76),(0.87,1)] {
            var outside = [CGPoint]()
            var startEdge = CGPoint.zero, endEdge = CGPoint.zero
            let band = CGMutablePath()
            for n in 0...8 {
                let f = lo + (hi-lo) * CGFloat(n)/8
                let distance = length * f
                while index + 1 < points.count && distances[index] < distance { index += 1 }
                let a = points[index-1], b = points[index]
                let size = max(0.001, distances[index]-distances[index-1])
                let dx = (b.x-a.x)/size, dy = (b.y-a.y)/size
                let advance = distance - distances[index-1] + (hi == 1 && n == 8 ? radius*1.3 : 0)
                let x = a.x + advance*dx, y = a.y + advance*dy
                let inner = CGPoint(x: x-dy*radius, y: y+dx*radius)
                let outer = CGPoint(x: x+dy*radius, y: y-dx*radius)
                endEdge = inner
                if n == 0 { startEdge = inner; band.move(to: inner) } else { band.addLine(to: inner) }
                outside.append(outer)
            }
            if bow > 0, let first = outside.first, let last = outside.last {
                let a = endEdge
                band.addQuadCurve(to: last, control: .init(x: (a.x+last.x)/2+(a.y-last.y)*bow/radius,
                                                           y: (a.y+last.y)/2-(a.x-last.x)*bow/radius))
                for p in outside.reversed().dropFirst() { band.addLine(to: p) }
                let b = startEdge
                band.addQuadCurve(to: b, control: .init(x: (b.x+first.x)/2+(b.y-first.y)*bow/radius,
                                                        y: (b.y+first.y)/2-(b.x-first.x)*bow/radius))
            } else {
                for p in outside.reversed() { band.addLine(to: p) }
            }
            TigerInk.fill(g, band, TigerInk.soot, 0.94)
        }
    }
}
