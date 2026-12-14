import AppKit
import CoreGraphics

/// Pure CoreGraphics key-pose animation, traced from the existing cat atlas.
/// The generated paths are compiled into the app; PNG files are never read here.
enum XiaoheiVector {
    static let petID = "xiaohei-vector"
    static let fur = XiaoheiKeyframes.colors[1]
    static let outline = XiaoheiKeyframes.colors[0]
    static let deskScale: CGFloat = 0.55
    static let frontHeadAnchor = CGPoint(x:121,y:90)
    static let headAnchors:[CGPoint] = [
        CGPoint(x:204,y:86),CGPoint(x:211,y:83),CGPoint(x:207,y:83),CGPoint(x:211,y:88),
        CGPoint(x:213,y:82),CGPoint(x:208,y:77),CGPoint(x:216,y:80),CGPoint(x:211,y:80),
        CGPoint(x:121,y:90),CGPoint(x:113,y:79),CGPoint(x:203,y:85),CGPoint(x:213,y:85)
    ]
    private static func clamp(_ v:CGFloat)->CGFloat { max(0,min(1,v)) }
    private static func paintLayers(in ctx:CGContext, index:Int, tailWave:CGFloat=0) {
        for (path,color) in zip(XiaoheiKeyframes.frames[index].layers,XiaoheiKeyframes.colors) {
            let animated = tailWave == 0 ? path : XiaoheiArtwork.map(path) {p in
                let weight=max(0,min(1,(p.x-165)/75))*max(0,min(1,(p.y-187)/15))
                return CGPoint(x:p.x,y:p.y+tailWave*weight)
            }
            ctx.addPath(animated);ctx.setFillColor(color);ctx.drawPath(using:.eoFill)
        }
    }
    static func head(in ctx:CGContext,at center:CGPoint,scale:CGFloat,
                     yaw:CGFloat=0,pitch:CGFloat=0,tilt:CGFloat=0,
                     time:CGFloat=0,blink:CGFloat=0,happy:CGFloat=0,
                     mouth:CGFloat=0,earFold:CGFloat=0,gaze:CGPoint = .zero) {
        XiaoheiVolume.head(in:ctx,center:center,scale:scale,yaw:yaw*0.85,pitch:pitch*0.35,
            roll:tilt,blink:blink,happy:happy,mouth:mouth,earFold:earFold,gaze:gaze)
    }
    static func deskHeadCenter(_ physics:CatPhysics)->CGPoint {
        let lean=deskLean(physics)
        return CGPoint(x:CatPhysics.seatAnchor.x+physics.bodyShiftX.value+lean.x+physics.bodyTilt.value*20+physics.headYaw.value*4,
            y:151.1+lean.y*0.6+physics.headOffsetY.value*0.75+physics.headPitch.value*4.8+sin(physics.time*2.1)*1.76-(1-CatRenderer.headSize)*40)
    }
    static func eyes(in ctx:CGContext,index:Int,blink:CGFloat,happy:CGFloat=0) {
        let b=clamp(blink);guard b>0.01 || happy>0.1 else {return}
        for path in XiaoheiKeyframes.frames[index].eyes {
            let r=path.boundingBoxOfPath
            ctx.saveGState();ctx.addPath(path);ctx.clip()
            ctx.setFillColor(fur);ctx.setStrokeColor(outline);ctx.setLineWidth(3.5);ctx.setLineCap(.round)
            if b>0.97 || happy>0.1 {
                ctx.fill(r)
                let y=r.midY+r.height*0.08
                ctx.move(to:CGPoint(x:r.minX+r.width*0.16,y:y))
                ctx.addQuadCurve(to:CGPoint(x:r.maxX-r.width*0.16,y:y),control:CGPoint(x:r.midX,y:y+r.height*(happy>0.1 ? -0.20:0.18)));ctx.strokePath()
            } else {
                let y=r.minY+r.height*b*1.1,curve=r.height*b*0.15
                let lid=CGMutablePath();lid.move(to:CGPoint(x:r.minX,y:r.minY-2));lid.addLine(to:CGPoint(x:r.maxX,y:r.minY-2));lid.addLine(to:CGPoint(x:r.maxX,y:y))
                lid.addQuadCurve(to:CGPoint(x:r.minX,y:y),control:CGPoint(x:r.midX,y:y+curve));lid.closeSubpath()
                ctx.addPath(lid);ctx.fillPath();ctx.move(to:CGPoint(x:r.minX,y:y))
                ctx.addQuadCurve(to:CGPoint(x:r.maxX,y:y),control:CGPoint(x:r.midX,y:y+curve));ctx.strokePath()
            }
            ctx.restoreGState()
        }
    }
    static func pose(_ index:Int,in ctx:CGContext,feet:CGPoint,scale:CGFloat,blink:Bool,happy:CGFloat) {
        XiaoheiKeyframes.draw(index,in:ctx,feet:feet,scale:scale)
        let f=XiaoheiKeyframes.frames[index]
        ctx.saveGState();defer {ctx.restoreGState()}
        ctx.translateBy(x:feet.x-f.origin.x*scale,y:feet.y-f.origin.y*scale);ctx.scaleBy(x:scale,y:scale)
        eyes(in:ctx,index:index,blink:blink ? 1:0,happy:happy)
    }
    /// Rounded paw and upper limb share one outline, without a visible wrist seam.
    static func arm(in ctx:CGContext,from root:CGPoint,to paw:CGPoint,width:CGFloat=15,bend:CGFloat=1) {
        let dx=paw.x-root.x,dy=paw.y-root.y,d=max(1,hypot(dx,dy))
        let c=CGPoint(x:(root.x+paw.x)/2-dy/d*9*bend,y:(root.y+paw.y)/2+dx/d*9*bend)
        var l:[CGPoint]=[],r:[CGPoint]=[]
        for i in 0...20 {
            let t=CGFloat(i)/20,q=1-t
            let p=CGPoint(x:q*q*root.x+2*q*t*c.x+t*t*paw.x,y:q*q*root.y+2*q*t*c.y+t*t*paw.y)
            let tx=q*(c.x-root.x)+t*(paw.x-c.x),ty=q*(c.y-root.y)+t*(paw.y-c.y)
            let len=max(0.01,hypot(tx,ty)),w=(width*(1-t)+11*t)/2
            l.append(CGPoint(x:p.x-ty/len*w,y:p.y+tx/len*w));r.append(CGPoint(x:p.x+ty/len*w,y:p.y-tx/len*w))
        }
        let limb=CGMutablePath();limb.addLines(between:l);for p in r.reversed() {limb.addLine(to:p)};limb.closeSubpath()
        let pad=CGPath(ellipseIn:CGRect(x:paw.x-7.5,y:paw.y-6,width:15,height:12),transform:nil)
        ctx.saveGState();defer {ctx.restoreGState()}
        ctx.setFillColor(fur);ctx.addPath(limb);ctx.fillPath();ctx.addPath(pad);ctx.fillPath()
        ctx.setStrokeColor(outline);ctx.setLineWidth(1.55);ctx.setLineCap(.round)
        func outside(_ path:CGPath) {
            let mask=CGMutablePath();mask.addRect(CGRect(x:-1000,y:-1000,width:2000,height:2000));mask.addPath(path);ctx.addPath(mask);ctx.clip(using:.evenOdd)
        }
        ctx.saveGState();outside(pad)
        ctx.addLines(between:Array(l.dropFirst(4)));ctx.strokePath();ctx.addLines(between:Array(r.dropFirst(4)));ctx.strokePath();ctx.restoreGState()
        ctx.saveGState();outside(limb);ctx.addPath(pad);ctx.strokePath();ctx.restoreGState()
    }
}

extension XiaoheiVector {
    /// The workstation fits the character's reach; input/key mapping stays unchanged.
    static let deskLayout = CGAffineTransform(a:0.68,b:0,c:0,d:0.68,
        tx:184*(1-0.68),ty:238*(1-0.68)-14)
    struct DeskState {
        var camera:XHCamera
        var limbs:[XiaoheiRig.Limb]
        var lean:CGPoint
        var time:CGFloat
        var tailPhase:CGFloat
        var tailAmplitude:CGFloat
        var neck:XHPoint
    }
    static func deskTarget(_ target:CGPoint,rest:CGPoint,side:Int,seat:CGPoint)->CGPoint {
        let t=XiaoheiVolume.ease(hypot(target.x-rest.x,target.y-rest.y)/16)
        let base=CGPoint(x:seat.x+(side==0 ? -11:11),y:seat.y+7)
        let mapped=target.applying(deskLayout)
        let keyboardWeight=target.x<105 ? CGFloat(1):XiaoheiVolume.ease((target.y-200)/24)
        var goal=CGPoint(x:target.x+(mapped.x-target.x)*keyboardWeight,
            y:target.y+(mapped.y-target.y)*keyboardWeight)
        // Keep the mouse adjacent to the compact keyboard, within the same reach envelope.
        if target.x<100 {goal.x += 8}
        return CGPoint(x:base.x+(goal.x-base.x)*t,y:base.y+(goal.y-base.y)*t)
    }
    static func deskLean(_ physics:CatPhysics)->CGPoint {
        let seat=CGPoint(x:CatPhysics.seatAnchor.x+physics.bodyShiftX.value,y:CatPhysics.seatAnchor.y)
        let targets=[physics.leftPaw.point,physics.rightPaw.point]
        let rests=[CatPhysics.leftPawRest,CatPhysics.rightPawRest]
        var sum:CGFloat=0,weight:CGFloat=0,reach:CGFloat=0
        for side in 0..<2 {
            let amount=XiaoheiVolume.ease(hypot(targets[side].x-rests[side].x,targets[side].y-rests[side].y)/24)
            let p=deskTarget(targets[side],rest:rests[side],side:side,seat:seat)
            sum += (p.x-seat.x)*amount;weight += amount;reach=max(reach,amount)
        }
        return CGPoint(x:max(-16,min(16,sum/max(1,weight)*0.24)),y:reach*8)
    }
    static func deskState(_ physics:CatPhysics)->DeskState {
        let seat=CGPoint(x:CatPhysics.seatAnchor.x+physics.bodyShiftX.value,y:CatPhysics.seatAnchor.y)
        let targets=[physics.leftPaw.point,physics.rightPaw.point]
        let rests=[CatPhysics.leftPawRest,CatPhysics.rightPawRest]
        let tips=(0..<2).map {deskTarget(targets[$0],rest:rests[$0],side:$0,seat:seat)}
        var hind=physics.hindFoot.point.applying(deskLayout)
        hind.x -= seat.x;hind.y -= seat.y
        let headCenter=deskHeadCenter(physics)
        let headBase=XiaoheiArtwork.facePoint(CGPoint(x:0,y:74),center:headCenter,scale:deskScale,
            yaw:physics.headYaw.value*0.85,pitch:physics.headPitch.value*0.35,roll:physics.headTilt.value)
        return seatedState(seat:seat,tips:tips,lean:deskLean(physics),hind:hind,
            hindAmount:XiaoheiVolume.clamp(physics.hindFootActive.value),time:physics.time,
            tilt:physics.bodyTilt.value,tailPhase:physics.tailPhase,tailAmplitude:physics.tailAmplitude,headBase:headBase)
    }
    static func seatedState(seat:CGPoint,tips:[CGPoint]?=nil,lean:CGPoint = .zero,
                            hind:CGPoint = .zero,hindAmount:CGFloat=0,time:CGFloat,tilt:CGFloat=0,
                            tailPhase:CGFloat?=nil,tailAmplitude:CGFloat=1,headBase:CGPoint?=nil)->DeskState {
        let camera=XHCamera(yaw:tilt*0.35,elevation:0.12,origin:seat)
        var limbs:[XiaoheiRig.Limb]=[]
        func unproject(_ screen:CGPoint,depth:CGFloat)->XHPoint {
            let x=screen.x-seat.x,y=screen.y-seat.y
            return XHPoint(x*cos(camera.yaw)-depth*sin(camera.yaw),y-depth*camera.elevation,
                x*sin(camera.yaw)+depth*cos(camera.yaw))
        }
        for front in [false,true] {for side:CGFloat in [-1,1] {
            let index=side<0 ? 0:1
            let root=XHPoint(side*(front ? 11:18)+(front ? lean.x:0),
                (front ? -15+lean.y:-9),front ? 9:-5)
            var tip=CGPoint(x:seat.x+side*(front ? 11:21),y:seat.y+(front ? 7:0))
            if front,let tips {tip=tips[index]}
            if !front && side>0 {
                tip.x += (seat.x+hind.x-tip.x)*hindAmount
                tip.y += (seat.y+hind.y-tip.y)*hindAmount
            }
            let paw=unproject(tip,depth:front ? 18:0)
            limbs.append(XiaoheiRig.solve(root:root,paw:paw,front:front,side:side,
                upper:front ? 27:23,lower:front ? 28:24,bendHint:XHPoint(front ? side*0.03:0,0,front ? 1:-1)))
        }}
        return DeskState(camera:camera,limbs:limbs,lean:lean,time:time,
            tailPhase:tailPhase ?? time*2.2,tailAmplitude:tailAmplitude,
            neck:headBase.map{unproject($0,depth:-2)} ?? XHPoint(lean.x,-37+lean.y*0.6,-2))
    }
    static func deskPaw(_ physics:CatPhysics,side:Int)->CGPoint {
        let s=deskState(physics)
        return s.camera.project(s.limbs[side+2].paw)
    }
    static func deskMeshes(_ s:DeskState)->[XiaoheiBodyMesh.Mesh] {
        let volume=XiaoheiBodyMesh.self
        var meshes:[XiaoheiBodyMesh.Mesh]=[]
        // A real closed torso. The pelvis stays planted while shoulders lean toward input.
        meshes.append(volume.ellipsoid(XHPoint(0,-17,-5),XHPoint(21,21,14),part:1) {q in
            let w=XiaoheiVolume.ease((-q.y-4)/30)
            return q+XHPoint(s.lean.x*w,s.lean.y*w,0)
        })
        meshes.append(volume.bridge(XHPoint(s.lean.x*0.8,-26+s.lean.y*0.8,-4),s.neck,width:11,part:1))
        // Four independently owned limbs, including the hind foot used by the third key.
        for (i,l) in s.limbs.enumerated() {
            meshes += volume.articulated(l,part:i+2,width:l.front ? 10.5:9.4)
        }
        // One tapered tail surface, rooted inside the pelvis. Two overlapping
        // ellipsoids produced a moving waist where their separate contours met.
        let wave=sin(s.tailPhase)*s.tailAmplitude
        var tail=volume.Mesh(part:6)
        let rows=32,cols=24
        for i in 0...rows {
            let t=CGFloat(i)/CGFloat(rows),w=XiaoheiVolume.ease(t)
            let center=XHPoint(12+57*t,-3+wave*1.5*w,-10-3*sin(t * .pi))
            let radius=11*pow(max(0,sin(.pi*pow(t,1.4))),0.55)
            for j in 0..<cols {
                let u=CGFloat(j)/CGFloat(cols)*2 * .pi
                tail.vertices.append(volume.Vertex(p:center+XHPoint(0,radius*cos(u),radius*1.1*sin(u)),
                    shade:0.5+0.5*cos(u+0.8),seam:0,u:u,v:0))
            }
        }
        for i in 0..<rows {for j in 0..<cols {
            let a=i*cols+j,b=i*cols+(j+1)%cols,c=b+cols,d=a+cols
            tail.triangles.append((a,b,c));tail.triangles.append((a,c,d))
        }}
        meshes.append(tail)
        return meshes
    }
    static func drawDesk(_ s:DeskState,in ctx:CGContext,foregroundOnly:Bool=false) {
        var raised:[Int:CGFloat]=[:]
        for i in 2..<4 {
            let paw=s.camera.project(s.limbs[i].paw)
            raised[i+2]=XiaoheiVolume.ease((s.camera.origin.y-18-paw.y)/16)
        }
        // In the common resting/typing pose the second pass is transparent.
        if foregroundOnly && !raised.values.contains(where: { $0 > 0 }) { return }
        let raster=XiaoheiBodyMesh.raster(deskMeshes(s),camera:s.camera,scale:3,
            rect:CGRect(x:s.camera.origin.x-100,y:s.camera.origin.y-110,width:200,height:150),
            visibleParts:foregroundOnly ? [4,5]:nil,partOpacity:raised)
        ctx.saveGState();defer {ctx.restoreGState()}
        // No horizontal crop: cutting the forearm at a fixed screen Y left a
        // detached paw on the face during waving/conducting gestures.
        ctx.translateBy(x:raster.rect.minX,y:raster.rect.maxY);ctx.scaleBy(x:1,y:-1)
        ctx.interpolationQuality = .high
        ctx.draw(raster.image,in:CGRect(origin:.zero,size:raster.rect.size))
    }
}
