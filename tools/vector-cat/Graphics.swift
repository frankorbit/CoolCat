// Freestanding subset of CoreGraphics used by the shared rig. Path coordinates
// remain in local space until Canvas applies its window / DPI transform.
typealias CGFloat = Double
@_extern(c, "sin") func sin(_ v: Double) -> Double
@_extern(c, "cos") func cos(_ v: Double) -> Double
@_extern(c, "atan2") func atan2(_ y: Double, _ x: Double) -> Double
@_extern(c, "sqrt") func sqrt(_ v: Double) -> Double
@_extern(c, "hypot") func hypot(_ x: Double, _ y: Double) -> Double
@_extern(c, "exp") func exp(_ v: Double) -> Double
@_extern(c, "pow") func pow(_ x: Double, _ y: Double) -> Double
@_extern(c, "floor") func floor(_ v: Double) -> Double
@_extern(c, "round") func round(_ v: Double) -> Double

struct CGPoint: Equatable {
    var x, y: Double
    static let zero = CGPoint(x: 0, y: 0)
    func applying(_ m: CGAffineTransform) -> Self {
        .init(x: m.a*x + m.c*y + m.tx, y: m.b*x + m.d*y + m.ty)
    }
}
struct CGSize: Equatable {
    var width, height: Double
    static let zero = Self(width: 0, height: 0)
}
struct CGRect {
    let x, y, width, height: Double
    var minX: Double { x }
    var minY: Double { y }
    var maxX: Double { x+width }
    var maxY: Double { y+height }
    var midX: Double { x+width/2 }
    var midY: Double { y+height/2 }
    var values: [Double] { [x,y,width,height] }
    func offsetBy(dx: Double, dy: Double) -> Self { .init(x:x+dx,y:y+dy,width:width,height:height) }
}
struct CGAffineTransform {
    var a, b, c, d, tx, ty: Double
    static let identity = Self(a:1,b:0,c:0,d:1,tx:0,ty:0)
    func concat(_ m: Self) -> Self {
        .init(a:a*m.a+c*m.b,b:b*m.a+d*m.b,c:a*m.c+c*m.d,d:b*m.c+d*m.d,
              tx:a*m.tx+c*m.ty+tx,ty:b*m.tx+d*m.ty+ty)
    }
    func translatedBy(x: Double, y: Double) -> Self { concat(.init(translationX:x,y:y)) }
    func scaledBy(x: Double,y: Double) -> Self { concat(.init(a:x,b:0,c:0,d:y,tx:0,ty:0)) }
    func rotated(by r: Double) -> Self { concat(.init(a:cos(r),b:sin(r),c:-sin(r),d:cos(r),tx:0,ty:0)) }
}
extension CGAffineTransform {
    init(translationX x: Double,y: Double) { self.init(a:1,b:0,c:0,d:1,tx:x,ty:y) }
}

struct CGColorSpace {
    static let sRGB = 0
    init?(name: Int) {}
}
func CGColorSpaceCreateDeviceRGB() -> CGColorSpace { .init(name:0)! }
struct CGColor {
    let rgba: [Double]
    init(red: Double, green: Double, blue: Double, alpha: Double) { rgba = [red,green,blue,alpha] }
    init(gray: Double, alpha: Double) { rgba = [gray,gray,gray,alpha] }
    init?(colorSpace: CGColorSpace, components: [Double]) { rgba = components }
}
typealias CFArray = [CGColor]
struct CGGradient {
    var stops = [Double]()
    init?(colorsSpace: CGColorSpace, colors: CFArray, locations: [Double]?) {
        for (i, color) in colors.enumerated() {
            stops.append(locations?[i] ?? Double(i)/Double(colors.count-1))
            stops += color.rgba
        }
    }
}
struct Options: OptionSet {
    let rawValue: Int
    static let drawsBeforeStartLocation = Self(rawValue:1)
    static let drawsAfterEndLocation = Self(rawValue:2)
}
enum Cap: Int { case butt, round, square }
enum Join: Int { case miter, round, bevel }
enum Rule: Int { case winding, evenOdd }
typealias CGMutablePath = CGPath
final class CGPath {
    enum Kind: Int { case moveToPoint, addLineToPoint, addQuadCurveToPoint, addCurveToPoint, closeSubpath }
    struct Element { let type: Kind; let points: [CGPoint] }
    // Each record contains the verb and space for three points.
    var data = [Double]()
    var stroke = 0.0
    init() {}
    func record(_ k: Kind, _ p: CGPoint = .zero, _ q: CGPoint = .zero, _ r: CGPoint = .zero) {
        data += [Double(k.rawValue),p.x,p.y,q.x,q.y,r.x,r.y]
    }
    func move(to p: CGPoint) { record(.moveToPoint,p) }
    func addLine(to p: CGPoint) { record(.addLineToPoint,p) }
    func addLines(between points: [CGPoint]) {
        for p in points { if data.isEmpty { move(to:p) } else { addLine(to:p) } }
    }
    func addQuadCurve(to p: CGPoint, control: CGPoint) { record(.addQuadCurveToPoint,control,p) }
    func addCurve(to p: CGPoint, control1: CGPoint, control2: CGPoint) { record(.addCurveToPoint,control1,control2,p) }
    func closeSubpath() { record(.closeSubpath) }
    func addPath(_ p: CGPath) { data += p.data }
    func addRect(_ r: CGRect) {
        move(to:.init(x:r.minX,y:r.minY))
        addLine(to:.init(x:r.maxX,y:r.minY))
        addLine(to:.init(x:r.maxX,y:r.maxY))
        addLine(to:.init(x:r.minX,y:r.maxY))
        closeSubpath()
    }
    convenience init(rect: CGRect, transform: CGAffineTransform?) { self.init(); addRect(rect) }
    convenience init(ellipseIn r: CGRect, transform: CGAffineTransform?) {
        self.init()
        var m = CGAffineTransform(translationX:r.midX,y:r.midY).scaledBy(x:r.width/2,y:r.height/2)
        addArc(center:.zero,radius:1,startAngle:0,endAngle:2 * .pi,clockwise:false)
        closeSubpath()
        data = copy(using:&m)!.data
    }
    convenience init(roundedRect r: CGRect, cornerWidth w: Double, cornerHeight h: Double, transform: CGAffineTransform?) {
        self.init()
        data = [5] + r.values + [w,h]
    }
    func addArc(tangent1End a: CGPoint,tangent2End b: CGPoint,radius: Double) {
        data += [6,a.x,a.y,b.x,b.y,radius,0]
    }
    func addArc(center c: CGPoint,radius r: Double,startAngle a: Double,endAngle b: Double,clockwise: Bool) {
        var delta = b-a
        if clockwise && delta > 0 { delta -= 2 * .pi }
        if !clockwise && delta < 0 { delta += 2 * .pi }
        let n = max(1,Int((abs(delta)/(.pi/2)).rounded(.up)))
        let step = delta/Double(n)
        let h = 4/3 * sin(step/4)/cos(step/4)
        func pt(_ t:Double,_ offset:Double = 0) -> CGPoint {
            .init(x:c.x+r*(cos(t)-offset*sin(t)),y:c.y+r*(sin(t)+offset*cos(t)))
        }
        if data.isEmpty { move(to:pt(a)) } else { addLine(to:pt(a)) }
        for i in 0..<n {
            let t = a+Double(i)*step
            addCurve(to:pt(t+step),control1:pt(t,h),control2:pt(t+step,-h))
        }
    }
    func applyWithBlock(_ visit: (Element)->Void) {
        for i in stride(from:0,to:data.count,by:7) {
            let kind = Kind(rawValue:Int(data[i]))!
            let count = [1,1,2,3,0][kind.rawValue]
            visit(.init(type:kind,points:(0..<count).map { CGPoint(x:data[i+1+2*$0],y:data[i+2+2*$0]) }))
        }
    }
    func copy(using m: inout CGAffineTransform) -> CGPath? {
        let path = CGPath()
        path.data = data
        for i in stride(from:0,to:data.count,by:7) {
            for j in [i+1,i+3,i+5] {
                let p = CGPoint(x:data[j],y:data[j+1]).applying(m)
                path.data[j] = p.x
                path.data[j+1] = p.y
            }
        }
        return path
    }
    func copy(strokingWithWidth width:Double,lineCap:Cap,lineJoin:Join,miterLimit:Double) -> CGPath {
        let path = CGPath()
        path.data = data
        path.stroke = width
        return path
    }
    var boundingBox: CGRect {
        var l = Double.infinity, t = l, r = -l, b = -l
        applyWithBlock { e in
            for p in e.points { l = min(l,p.x); t = min(t,p.y); r = max(r,p.x); b = max(b,p.y) }
        }
        return .init(x:l,y:t,width:r-l,height:b-t)
    }
    func contains(_ p: CGPoint) -> Bool {
        var odd = false, previous = CGPoint.zero, first = CGPoint.zero
        func line(_ q: CGPoint) {
            if (q.y > p.y) != (previous.y > p.y) &&
                p.x < q.x+(previous.x-q.x)*(p.y-q.y)/(previous.y-q.y) { odd.toggle() }
            previous = q
        }
        // Keyboard hit regions are straight edges joined by small tangent arcs.
        for i in stride(from:0,to:data.count,by:7) {
            let point = CGPoint(x:data[i+1],y:data[i+2])
            switch Int(data[i]) {
            case 0: previous = point; first = point
            case 4: line(first)
            case 2: line(.init(x:data[i+3],y:data[i+4]))
            case 3: line(.init(x:data[i+5],y:data[i+6]))
            default: line(point)
            }
        }
        return odd
    }
}

// Synchronous: the receiver borrows the coordinates only during this call.
@_extern(c, "vc_canvas") func emit(_ canvas: UnsafeMutableRawPointer,_ op: Int32,
                                      _ data: UnsafePointer<Double>?,_ count: Int32)
enum Op: Int32 {
    case save, restore, matrix, fill, stroke, width, cap, join, alpha, add, outline
    case paint, trace, clip, clipRect, ellipse, begin, end, linear, radial, shadow
    case legend, fish, cup, trinket, plaster, mouth, head
}
final class CGContext {
    let handle: UnsafeMutableRawPointer
    init(_ handle: UnsafeMutableRawPointer) { self.handle = handle }
    var transform = CGAffineTransform.identity
    var stack = [CGAffineTransform]()
    func send(_ op:Op,_ values:[Double] = []) {
        values.withUnsafeBufferPointer { emit(handle,op.rawValue,$0.baseAddress,Int32($0.count)) }
    }
    func saveGState() { stack.append(transform); send(.save) }
    func restoreGState() { transform = stack.removeLast(); send(.restore) }
    func concatenate(_ m:CGAffineTransform) {
        transform = transform.concat(m)
        send(.matrix,[m.a,m.b,m.c,m.d,m.tx,m.ty])
    }
    func translateBy(x:Double,y:Double) { concatenate(.init(translationX:x,y:y)) }
    func scaleBy(x:Double,y:Double) { concatenate(.identity.scaledBy(x:x,y:y)) }
    func rotate(by angle:Double) { concatenate(.identity.rotated(by:angle)) }
    func convertToDeviceSpace(_ p:CGPoint) -> CGPoint { p.applying(transform) }
    func convertToUserSpace(_ p:CGPoint) -> CGPoint {
        let m = transform, x = p.x-m.tx, y = p.y-m.ty
        let det = m.a*m.d-m.b*m.c
        return .init(x:(x*m.d-y*m.c)/det,y:(y*m.a-x*m.b)/det)
    }
    // Equivalent to the Mac echo's 50% blue source-atop overlay.
    // Tint the colour stops before rasterization, preserving coverage and alpha.
    var icyEcho = false
    private func paint(_ input:[Double], gradient:Bool = false) -> [Double] {
        guard icyEcho else { return input }
        var result = input
        var i = gradient ? 1 : 0
        while i+3 < result.count {
            result[i] = 0.5 * (result[i] + 71.0/255)
            result[i+1] = 0.5 * (result[i+1] + 159.0/255)
            result[i+2] = 0.5 * (result[i+2] + 1)
            i += 5
        }
        return result
    }
    func setFillColor(_ c:CGColor) { send(.fill,paint(c.rgba)) }
    func setStrokeColor(_ c:CGColor) { send(.stroke,paint(c.rgba)) }
    func setLineWidth(_ w:Double) { send(.width,[w]) }
    func setLineCap(_ c:Cap) { send(.cap,[Double(c.rawValue)]) }
    func setLineJoin(_ j:Join) { send(.join,[Double(j.rawValue)]) }
    func setAlpha(_ a:Double) { send(.alpha,[a]) }
    func addPath(_ p:CGPath) {
        if p.stroke > 0 { send(.outline,[p.stroke]) }
        send(.add,p.data)
    }
    func replacePathWithStrokedPath() { send(.outline) }
    func fillPath(using rule:Rule = .winding) { send(.paint,[Double(rule.rawValue)]) }
    func strokePath() { send(.trace) }
    func clip(using rule:Rule = .winding) { send(.clip,[Double(rule.rawValue)]) }
    func clip(to rect:CGRect) { send(.clipRect,rect.values) }
    func fillEllipse(in rect:CGRect) { send(.ellipse,rect.values) }
    func beginTransparencyLayer(auxiliaryInfo:Int?) { send(.begin) }
    func endTransparencyLayer() { send(.end) }
    func drawLinearGradient(_ ramp:CGGradient,start a:CGPoint,end b:CGPoint,options:Options) {
        send(.linear,[Double(options.rawValue),a.x,a.y,b.x,b.y] + paint(ramp.stops, gradient:true))
    }
    func drawRadialGradient(_ ramp:CGGradient,startCenter a:CGPoint,startRadius r:Double,
                            endCenter b:CGPoint,endRadius s:Double,options:Options) {
        send(.radial,[Double(options.rawValue),a.x,a.y,r,b.x,b.y,s] + paint(ramp.stops, gradient:true))
    }
    func setShadow(offset:CGSize,blur:Double,color:CGColor) { send(.shadow,[blur] + color.rgba) }
}
extension CGPath {
    func mutableCopy() -> CGPath? {
        let copy = CGPath()
        copy.data = data
        copy.stroke = stroke
        return copy
    }
    var currentPoint: CGPoint {
        let i = data.count-7
        let j = i+1+2*max(0,Int(data[i])-1)
        return .init(x:data[j],y:data[j+1])
    }
}
extension CGContext {
    func setFillColor(red:Double,green:Double,blue:Double,alpha:Double) {
        send(.fill,paint([red,green,blue,alpha]))
    }
}
@_extern(c, "acos") func acos(_ v: Double) -> Double
@_extern(c, "tan") func tan(_ v: Double) -> Double
