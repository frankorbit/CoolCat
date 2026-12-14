import AppKit

/// Original artwork contours, animated by continuous transforms. No replacement character design.
enum XiaoheiArtwork {
    struct Morph {
        let front:[CGPoint],right:[CGPoint],left:[CGPoint]
        init(front:String,right:String,left:String) {
            func points(_ s:String)->[CGPoint] {s.split(separator:" ").map {let xy=$0.split(separator:",");return CGPoint(x:Double(xy[0])!,y:Double(xy[1])!)}}
            self.front=points(front);self.right=points(right);self.left=points(left)
        }
        func points(_ yaw:CGFloat)->[CGPoint] {
            let angle=min(0.7644,abs(yaw)),side=yaw>=0 ? right:left
            let t=(1-cos(angle))/(1-cos(0.7644))
            return zip(front,side).map {a,b in
                let depth=(b.x-a.x*cos(0.7644))/sin(0.7644)
                return CGPoint(x:a.x*cos(angle)+depth*sin(angle),y:a.y+(b.y-a.y)*t)
            }
        }
    }
    static func map(_ path:CGPath,_ fn:(CGPoint)->CGPoint)->CGPath {
        let p=CGMutablePath()
        path.applyWithBlock {value in
            let e=value.pointee
            switch e.type {
            case .moveToPoint:p.move(to:fn(e.points[0]))
            case .addLineToPoint:p.addLine(to:fn(e.points[0]))
            case .addQuadCurveToPoint:p.addQuadCurve(to:fn(e.points[1]),control:fn(e.points[0]))
            case .addCurveToPoint:p.addCurve(to:fn(e.points[2]),control1:fn(e.points[0]),control2:fn(e.points[1]))
            case .closeSubpath:p.closeSubpath()
            @unknown default:break
            }
        };return p
    }
    static func path(_ points:[CGPoint])->CGPath {
        let p=CGMutablePath();p.addLines(between:points);p.closeSubpath();return p
    }
    static func localProjection(_ p:CGPoint,pitch:CGFloat,earFold:CGFloat=0)->CGPoint {
        let depth=48*sqrt(max(0,1-pow(p.x/125,2)-pow(p.y/112,2)))
        let ear=max(0,min(1,(-p.y-35)/45))*earFold
        return CGPoint(x:p.x*(1-ear*0.04),y:p.y*cos(pitch)+depth*sin(pitch)+ear*14)
    }
    static func facePoint(_ p:CGPoint,center:CGPoint,scale:CGFloat,yaw:CGFloat,pitch:CGFloat,roll:CGFloat)->CGPoint {
        let t=min(1,abs(yaw)/0.7644)
        let q=localProjection(CGPoint(x:p.x+(yaw<0 ? -5:5)*t,y:p.y),pitch:pitch)
        return CGPoint(x:center.x+(q.x*cos(roll)-q.y*sin(roll))*scale,y:center.y+(q.x*sin(roll)+q.y*cos(roll))*scale)
    }
    static func head(in ctx:CGContext,center:CGPoint,scale:CGFloat,yaw:CGFloat,pitch:CGFloat,roll:CGFloat,
                     blink:CGFloat,happy:CGFloat,mouth:CGFloat,earFold:CGFloat,gaze:CGPoint,profile:CGFloat=0) {
        ctx.saveGState();defer {ctx.restoreGState()}
        ctx.translateBy(x:center.x,y:center.y);ctx.rotate(by:roll);ctx.scaleBy(x:scale,y:scale)
        // Continuous foreshortening on the rounded cheek. Use the same
        // projection for the ink, iris and closing lids.
        let direction = yaw / 0.7644
        let shift = 15 * direction * abs(direction) * profile
        func project(_ p:CGPoint)->CGPoint {
            let offset = shift*max(0,1-pow(p.x/82,2))
            let facingDown = 5*abs(direction)*profile
            return localProjection(CGPoint(x:p.x+offset,y:p.y+facingDown*(1-min(1,abs(p.y)/83))),pitch:pitch,earFold:earFold)
        }
        for (layer,shapes) in XiaoheiArtworkData.head.enumerated() {
            let full=CGMutablePath()
            for (index,shape) in shapes.enumerated() {
                var points=shape.points(yaw)
                // Bridge the small inward notch left by tracing the ear
                // and cheek separately. Only the outside ink contour moves.
                if layer == 0 && abs(yaw) > 0 && points.count > 6 {
                    let side: CGFloat = yaw > 0 ? -1 : 1
                    for i in points.indices where abs(points[i].y + 5) < 5 && points[i].x * side > 80 {
                        let cheek = points[(i + points.count - 3) % points.count]
                        let ear = points[(i + 3) % points.count]
                        let span = ear.y - cheek.y
                        if abs(span) > 0.01 {
                            let t = XiaoheiVolume.clamp((points[i].y-cheek.y)/span)
                            let x = XiaoheiVolume.mix(cheek.x, ear.x, t)
                            points[i].x = side * max(points[i].x * side, x * side)
                        }
                    }
                }
                if (layer==1 && (index==3 || index==4)) || (layer==3 && index>=2) {
                    points=points.map {CGPoint(x:$0.x+gaze.x*3,y:$0.y+gaze.y*3)}
                }
                full.addPath(path(points.map(project)))
            }
            ctx.addPath(full);ctx.setFillColor(XiaoheiKeyframes.colors[layer]);ctx.drawPath(using:.eoFill)
        }
        let closure=max(XiaoheiVolume.clamp(blink),happy>0.1 ? 1:0)
        if closure>0.005 {
            for index in 0..<2 {
                let points=XiaoheiArtworkData.head[3][index].points(yaw),r=path(points).boundingBoxOfPath
                let expanded=points.map {CGPoint(x:r.midX+($0.x-r.midX)*1.17,y:r.midY+($0.y-r.midY)*1.12)}
                ctx.saveGState();ctx.addPath(path(expanded.map(project)));ctx.clip()
                ctx.setFillColor(XiaoheiKeyframes.colors[1]);ctx.fill(CGRect(x:-160,y:-150,width:320,height:320))
                let opening=max(0.015,1-closure),fade=XiaoheiVolume.ease((closure-0.76)/0.16)
                func lid(_ p:CGPoint)->CGPoint {project(CGPoint(x:p.x,y:r.midY+(p.y-r.midY)*opening+closure*6))}
                if fade<1 {
                    ctx.saveGState();ctx.setAlpha(1-fade)
                    let outer=path(points.map(lid));ctx.addPath(outer);ctx.setFillColor(XiaoheiKeyframes.colors[3]);ctx.fillPath()
                    ctx.addPath(outer);ctx.setStrokeColor(XiaoheiKeyframes.colors[0]);ctx.setLineWidth(3);ctx.strokePath()
                    let pupil=XiaoheiArtworkData.head[3][index+2].points(yaw).map {CGPoint(x:$0.x+gaze.x*3,y:$0.y+gaze.y*3)}
                    // The lids close over the iris. Compressing both into
                    // the same thin ellipse made a blink look like a squint.
                    ctx.addPath(outer);ctx.clip()
                    ctx.addPath(path(pupil.map(project)));ctx.setFillColor(XiaoheiKeyframes.colors[1]);ctx.fillPath();ctx.restoreGState()
                }
                if fade>0 {
                    ctx.setAlpha(fade);ctx.setStrokeColor(XiaoheiKeyframes.colors[0]);ctx.setLineWidth(6);ctx.setLineCap(.round)
                    ctx.move(to:project(CGPoint(x:r.minX+r.width*0.16,y:r.midY+12)))
                    ctx.addQuadCurve(to:project(CGPoint(x:r.maxX-r.width*0.16,y:r.midY+12)),
                        control:project(CGPoint(x:r.midX,y:r.midY+(happy>0.1 ? -9:31))));ctx.strokePath()
                }
                ctx.restoreGState()
            }
        }
        if mouth>0.025 {
            let t=min(1,abs(yaw)/0.7644),c=project(CGPoint(x:(yaw<0 ? -5:5)*t,y:65))
            ctx.setFillColor(NSColor(srgbRed:0.20,green:0.10,blue:0.08,alpha:1).cgColor)
            ctx.fillEllipse(in:CGRect(x:c.x-4-mouth*3,y:c.y-mouth*9,width:8+mouth*6,height:mouth*18+2))
        }
    }

    // Model sheet coordinates. The eye on the far cheek disappears behind
    // the silhouette as the face turns. The near ear rotates toward the brow.
    static let coat = NSColor(srgbRed:0.20,green:0.178,blue:0.155,alpha:1).cgColor
    static let crease = NSColor(srgbRed:0.32,green:0.285,blue:0.25,alpha:1).cgColor
    static let sage = NSColor(srgbRed:0.68,green:0.73,blue:0.54,alpha:1).cgColor
    static let ivory = NSColor(srgbRed:1,green:0.946,blue:0.815,alpha:1).cgColor
    static let lid = NSColor(srgbRed:0.60,green:0.53,blue:0.45,alpha:1).cgColor

    private static func earBase(near: Bool, profile: CGFloat) -> CGPoint {
        CGPoint(x:near ? -62-5*profile : 62-55*profile, y:-48+(near ? -2 : 49)*profile)
    }

    // Same ear transform as the face. Keep the bow on the left ear until
    // the skull hides it, then reveal it on the visible side in profile.
    static func drawEarBow(in c: CGContext, yaw: CGFloat, fold: CGFloat) {
        let turn = min(1,abs(yaw)/0.7644)
        let profile = XiaoheiVolume.ease((turn-0.32)/0.68)
        let near = yaw >= 0 || turn > 0.61
        let base = earBase(near:near,profile:profile)
        let opacity = yaw >= 0 ? 1 : XiaoheiVolume.ease(abs(turn-0.61)/0.18)
        let angle = fold*(near ? 1 : 0.77)*0.82 - (near ? 0.04 : 0.48)*profile
        let x = base.x + (near ? -1 : 1)*(16*cos(angle)+26*sin(angle))
        let y = base.y + 16*sin(angle)-26*cos(angle)
        c.saveGState()
        defer { c.restoreGState() }
        c.setAlpha(opacity)
        c.translateBy(x:(yaw < 0 ? -x : x)/2,y:y/2)
        let bow = NSAttributedString(string:"🎀",attributes:[.font:NSFont.systemFont(ofSize:13)])
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:c,flipped:true)
        bow.draw(at:CGPoint(x:-bow.size().width/2,y:-bow.size().height/2))
        NSGraphicsContext.restoreGraphicsState()
    }

    static func felineHead(in c: CGContext, center: CGPoint, scale: CGFloat, yaw: CGFloat,
                           pitch: CGFloat, roll: CGFloat, blink: CGFloat, wink: CGFloat = 0,
                           happy: CGFloat = 0, mouth: CGFloat = 0, earFold: CGFloat = 0,
                           gaze: CGPoint = .zero) {
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x:center.x,y:center.y)
        c.rotate(by:roll)
        let sign: CGFloat = yaw < 0 ? -1 : 1
        let turn = min(1,abs(yaw)/0.7644)
        let profile = XiaoheiVolume.ease((turn-0.32)/0.68)
        c.scaleBy(x:scale*sign,y:scale)
        c.setLineCap(.round)
        c.setLineJoin(.round)

        func ear(_ side: CGFloat) {
            let near = side < 0
            let fold = earFold*(near ? 1 : 0.77)
            c.saveGState()
            defer { c.restoreGState() }
            // The far ear recedes behind the skull in profile.
            let anchor = earBase(near:near,profile:profile)
            c.translateBy(x:anchor.x,y:anchor.y)
            c.scaleBy(x:side,y:1)
            c.rotate(by:fold*0.82 - (near ? 0.04 : 0.48)*profile)
            let shape = CGMutablePath()
            shape.move(to:CGPoint(x:-43,y:-18))
            shape.addCurve(to:CGPoint(x:33,y:-56),control1:CGPoint(x:-22,y:-39),control2:CGPoint(x:16,y:-58))
            shape.addCurve(to:CGPoint(x:43,y:-47),control1:CGPoint(x:39,y:-56),control2:CGPoint(x:42,y:-53))
            shape.addCurve(to:CGPoint(x:21,y:43),control1:CGPoint(x:49,y:-22),control2:CGPoint(x:39,y:15))
            shape.closeSubpath()
            c.setFillColor(coat)
            c.addPath(shape)
            c.fillPath()
            c.translateBy(x:3,y:1)
            c.scaleBy(x:0.83,y:0.86)
            c.setFillColor(sage)
            c.addPath(shape)
            c.fillPath()
        }
        ear(1)
        ear(-1)
        let face = CGRect(x:-96,y:-90,width:192,height:180)
        c.setFillColor(coat)
        c.fillEllipse(in:face)
        c.setStrokeColor(crease)
        c.setLineWidth(1.35)
        c.strokeEllipse(in:face.insetBy(dx:0.68,dy:0.68))

        c.addEllipse(in:face.insetBy(dx:3,dy:3))
        c.clip()

        func eye(_ side:CGFloat) {
            let near = side < 0
            let visibility = near ? 1 : 1-XiaoheiVolume.ease((turn-0.60)/0.31)
            guard visibility > 0.001 else { return }
            let x = near ? -41 + 89*turn + 10*turn*profile : 41 + 76*turn
            let y = -12 + 33*pitch - 5*profile
            let width = near ? 39-4*profile : (39-10*turn)*visibility
            let height = 53+9*profile
            let close = min(1,max(blink,happy*1.5,side*sign > 0 ? wink : 0))
            let reach = height*(1-close)
            c.saveGState()
            defer { c.restoreGState() }
            c.translateBy(x:x,y:y)
            c.rotate(by:-0.38*profile + 0.045*side*(1-profile))
            if reach > 0.1 && close < 0.91 {
                c.saveGState()
                let aperture = CGRect(x:-width,y:-reach+9*close,width:2*width,height:2*reach)
                c.setFillColor(ivory)
                c.fillEllipse(in:aperture)
                c.addEllipse(in:aperture)
                c.clip()
                let dx = width*(0.21*turn + 0.25*sign*gaze.x - 0.09*side)
                let dy = height*max(-0.31,min(0.31,-0.095 - 0.12*profile + 0.31*gaze.y + 0.34*pitch))
                c.setFillColor(coat)
                c.fillEllipse(in:CGRect(x:dx-0.655*width,y:dy-0.665*height,width:1.31*width,height:1.33*height))
                c.restoreGState()
            }
            if close > 0.66 {
                c.setAlpha(XiaoheiVolume.ease((close-0.66)/0.34))
                c.setStrokeColor(lid)
                c.setLineWidth(5.3)
                c.move(to:CGPoint(x:-0.82*width,y:8))
                c.addQuadCurve(to:CGPoint(x:0.82*width,y:8),control:CGPoint(x:0,y:happy>0.1 || wink>0.1 ? -13:27))
                c.strokePath()
            }
        }
        eye(1)
        eye(-1)
        if mouth > 0.02 {
            c.setFillColor(lid)
            c.fillEllipse(in:CGRect(x:turn*5-6,y:61-mouth*8,width:12,height:mouth*16))
        }
    }

    static func body(_ s:XiaoheiRig.State,pose p:CatRenderer.WalkerPose,in ctx:CGContext,foregroundOnly:Bool=false) {
        if !foregroundOnly && p.pose != .air && p.pose != .climb && s.performance.height == 0 {
            ctx.setFillColor(NSColor(white:0,alpha:0.11).cgColor)
            ctx.fillEllipse(in:CGRect(x:CatRenderer.walkerFeet.x-48,y:CatRenderer.walkerFeet.y-3,width:96,height:7))
        }
        XiaoheiBodyMesh.draw(s,pose:p,in:ctx,foregroundOnly:foregroundOnly)
    }
    static func seated(_ s:XiaoheiRig.State,pose p:CatRenderer.WalkerPose,in ctx:CGContext,foregroundOnly:Bool=false) {
        let feet=CatRenderer.walkerFeet
        ctx.saveGState();defer {ctx.restoreGState()}
        ctx.translateBy(x:feet.x,y:feet.y);ctx.scaleBy(x:0.5/0.55,y:0.5/0.55)
        let seat=CGPoint(x:0,y:-15)
        var tips=[CGPoint(x:-10.5,y:-8),CGPoint(x:10.5,y:-8)]
        if p.pose == .sign {tips[p.facing>=0 ? 1:0]=CGPoint(x:(p.facing>=0 ? 40:-40)*1.1,y:-49*1.1)}
        let state=XiaoheiVector.seatedState(seat:seat,tips:tips,time:p.time)
        XiaoheiVector.drawDesk(state,in:ctx,foregroundOnly:foregroundOnly)
    }
}
