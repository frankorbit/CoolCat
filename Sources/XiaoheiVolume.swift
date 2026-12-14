import AppKit

/// Small orthographic/perspective rig, drawn with CoreGraphics, never sprite textures.
struct XHPoint {
    var x: CGFloat; var y: CGFloat; var z: CGFloat
    init(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) { self.x=x;self.y=y;self.z=z }
    static func + (a: Self,b: Self)->Self { Self(a.x+b.x,a.y+b.y,a.z+b.z) }
    static func - (a: Self,b: Self)->Self { Self(a.x-b.x,a.y-b.y,a.z-b.z) }
    static func * (a: Self,b: CGFloat)->Self { Self(a.x*b,a.y*b,a.z*b) }
    var length: CGFloat { sqrt(x*x+y*y+z*z) }
    func dot(_ p: Self)->CGFloat { x*p.x+y*p.y+z*p.z }
}
struct XHCamera {
    var yaw: CGFloat
    var elevation: CGFloat = 0.10
    var origin: CGPoint = .zero
    func depth(_ p:XHPoint)->CGFloat { p.z*cos(yaw)-p.x*sin(yaw) }
    func project(_ p:XHPoint)->CGPoint {
        let d=depth(p),k:CGFloat=1 // Orthographic body camera keeps planted-foot speed invariant.
        return CGPoint(x:origin.x+(p.x*cos(yaw)+p.z*sin(yaw))*k,
                       y:origin.y+p.y*k+d*elevation)
    }
}

enum XiaoheiVolume {
    static let ink=NSColor(srgbRed:0.25,green:0.17,blue:0.13,alpha:1).cgColor
    static let black=NSColor(srgbRed:0.033,green:0.038,blue:0.043,alpha:1).cgColor
    static let cream=NSColor(srgbRed:0.97,green:0.93,blue:0.85,alpha:1).cgColor
    static func clamp(_ x:CGFloat)->CGFloat { max(0,min(1,x)) }
    static func ease(_ x:CGFloat)->CGFloat { let t=clamp(x);return t*t*(3-2*t) }
    static func mix(_ a:CGFloat,_ b:CGFloat,_ t:CGFloat)->CGFloat { a+(b-a)*t }
    static func color(_ gray:CGFloat)->CGColor { NSColor(srgbRed:gray*0.94,green:gray,blue:gray*1.06,alpha:1).cgColor }
    static func fill(_ path:CGPath,in ctx:CGContext,near:CGFloat=1,outline:CGFloat=1.5) {
        ctx.saveGState();defer {ctx.restoreGState()}
        ctx.addPath(path);ctx.clip()
        let r=path.boundingBoxOfPath
        let colors=[color(0.105+near*0.025),black,color(0.025)] as CFArray
        if let gradient=CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),colors:colors,locations:[0,0.48,1]) {
            ctx.drawRadialGradient(gradient,startCenter:CGPoint(x:r.midX-r.width*0.2,y:r.minY+r.height*0.25),startRadius:0,
                endCenter:CGPoint(x:r.midX,y:r.midY),endRadius:max(r.width,r.height)*0.8,options:[.drawsAfterEndLocation])
        }
        ctx.restoreGState();ctx.saveGState()
        ctx.addPath(path);ctx.setStrokeColor(ink);ctx.setLineWidth(outline);ctx.setLineJoin(.round);ctx.strokePath()
    }
    static func ellipse(_ center:CGPoint,rx:CGFloat,ry:CGFloat,angle:CGFloat=0)->CGPath {
        var transform=CGAffineTransform(translationX:center.x,y:center.y).rotated(by:angle)
        return CGPath(ellipseIn:CGRect(x:-rx,y:-ry,width:rx*2,height:ry*2),transform:&transform)
    }
    static func facePoint(_ point:CGPoint,center:CGPoint,scale:CGFloat,yaw:CGFloat,pitch:CGFloat,roll:CGFloat)->CGPoint {
        XiaoheiArtwork.facePoint(point,center:center,scale:scale,yaw:yaw,pitch:pitch,roll:roll)
    }
    static func head(in ctx:CGContext,center:CGPoint,scale:CGFloat,yaw:CGFloat,pitch:CGFloat,
                     roll:CGFloat,blink:CGFloat,happy:CGFloat=0,mouth:CGFloat=0,earFold:CGFloat=0,gaze:CGPoint = .zero) {
        XiaoheiArtwork.head(in:ctx,center:center,scale:scale,yaw:yaw,pitch:pitch,roll:roll,
            blink:blink,happy:happy,mouth:mouth,earFold:earFold,gaze:gaze)
    }
    static func limb(in ctx:CGContext,root:CGPoint,knee:CGPoint,paw:CGPoint,width:CGFloat,near:CGFloat=1,snow:CGFloat=0) {
        let p=CGMutablePath();p.move(to:root);p.addQuadCurve(to:paw,control:knee)
        let shape=p.copy(strokingWithWidth:width,lineCap:.round,lineJoin:.round,miterLimit:10)
        fill(shape,in:ctx,near:near,outline:1.5)
        let pad=ellipse(paw,rx:width*0.61,ry:width*0.39)
        ctx.addPath(pad);ctx.setFillColor(black);ctx.fillPath()
        if snow>0.01 {ctx.addPath(pad);ctx.setFillColor(NSColor(white:0.94,alpha:snow*0.8).cgColor);ctx.fillPath()}
    }
}
