import AppKit

/// A small skinned solid, reconstructed from the original character's contours.
/// All pixels come from 3D triangles and a depth buffer; there are no image textures.
enum XiaoheiBodyMesh {
    struct Vertex { var p:XHPoint; var shade:CGFloat; var seam:CGFloat;var u:CGFloat;var v:CGFloat }
    struct Mesh { var vertices:[Vertex]=[]; var triangles:[(Int,Int,Int)]=[]; var part:Int }
    struct Slice {var y:CGFloat;var lo:CGFloat;var hi:CGFloat}
    // Original side artwork coordinates. Rounded cross sections supply the hidden volume.
    static let torso:[Slice] = slices([
        (105,119,127),(112,110,151),(122,98,173),(135,87,194),(149,80,214),
        (162,76,219),(175,73,204),(185,70,180),(194,78,151),(201,84,112),(204,92,98)])
    // Cross sections from the crown of the rump to the underside of the
    // chest. A low rear contour is only needed when folded into a sit.
    static let standing:[Slice] = slices([
        (116,105,130),(118,91,170),(120,85,191),(126,78,205),(136,73,216),
        (151,72,222),(164,78,221),(176,91,215),(184,148,207),(189,164,198),(191,176,188)])
    static func slices(_ values:[(CGFloat,CGFloat,CGFloat)])->[Slice] {values.map{Slice(y:$0.0,lo:$0.1,hi:$0.2)}}
    static func restLimb(front:Bool,side:CGFloat)->XiaoheiRig.Limb {
        // Symmetric attachments in one model space. No view-specific rear-leg offset.
        let x:CGFloat=side*(front ? 21.6:11)
        let z:CGFloat=front ? 14.0:-26.0
        return XiaoheiRig.solve(root:XHPoint(x,front ? -33:-30,z),
            paw:XHPoint(front ? x : side*4,-2,z),front:front,side:side)
    }
    static func cross(_ a:XHPoint,_ b:XHPoint)->XHPoint {XHPoint(a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x)}
    static func normalize(_ p:XHPoint)->XHPoint {p*(1/max(0.00001,p.length))}
    static func rotate(_ q:XHPoint,from a:XHPoint,to b:XHPoint)->XHPoint {
        let u=normalize(a),v=normalize(b),axis=cross(u,v),c=max(-1,min(1,u.dot(v)))
        if c>0.999999{return q}
        return q*c+cross(axis,q)+axis*(axis.dot(q)/max(0.00001,1+c))
    }
    static func tube(_ slices:[Slice],lateral:CGFloat,ratio:CGFloat,part:Int,
                     transform:(XHPoint)->XHPoint)->Mesh {
        var mesh=Mesh(part:part)
        // Interpolate slices smoothly, then give every section a real X/Z radius.
        var rings:[Slice]=[]
        for i in 0..<(slices.count-1) {
            let a=slices[max(0,i-1)],b=slices[i],c=slices[i+1],d=slices[min(slices.count-1,i+2)]
            func cubic(_ a:CGFloat,_ b:CGFloat,_ c:CGFloat,_ d:CGFloat,_ t:CGFloat)->CGFloat {
                0.5*((2*b)+(-a+c)*t+(2*a-5*b+4*c-d)*t*t+(-a+3*b-3*c+d)*t*t*t)
            }
            for j in 0..<3 {
                let t=CGFloat(j)/3
                rings.append(Slice(y:b.y+(c.y-b.y)*t,lo:cubic(a.lo,b.lo,c.lo,d.lo,t),hi:cubic(a.hi,b.hi,c.hi,d.hi,t)))
            }
        }
        rings.append(slices.last!)
        let count=24,ref:CGFloat=0.98
        for r in rings {
            let radius=max(0.15,(r.hi-r.lo)*0.25),x=(r.lo+r.hi-290)*0.25
            let z=(x-lateral*cos(ref))/sin(ref)
            let rz=radius/sqrt(ratio*ratio*cos(ref)*cos(ref)+sin(ref)*sin(ref)),rx=rz*ratio
            let y=(r.y-237)*0.5-(z*cos(ref)-lateral*sin(ref))*0.10
            for j in 0..<count {
                let theta=CGFloat(j)*2 * .pi/CGFloat(count)
                var q=XHPoint(lateral+rx*cos(theta),y,z+rz*sin(theta))
                // Reconstruct the reference contour exactly in its camera plane while retaining
                // an entire closed elliptical ring in depth, not a flattened billboard.
                q.y -= ((q.z-z)*cos(ref)-(q.x-lateral)*sin(ref))*0.10
                mesh.vertices.append(Vertex(p:transform(q),shade:0.5+0.5*cos(theta+0.8),seam:part>=2 && part<=5 ? XiaoheiVolume.ease((r.y-183)/20):0,u:theta,v:r.y))
            }
        }
        for i in 0..<(rings.count-1) {for j in 0..<count {
            let a=i*count+j,b=i*count+(j+1)%count,c=b+count,d=a+count
            mesh.triangles.append((a,b,c));mesh.triangles.append((a,c,d))
        }}
        for j in 1..<(count-1) {
            mesh.triangles.append((0,j+1,j))
            let k=(rings.count-1)*count;mesh.triangles.append((k,k+j,k+j+1))
        }
        return mesh
    }
    static func meshes(_ state:XiaoheiRig.State,pose:CatRenderer.WalkerPose)->[Mesh] {
        let s=state
        func bodyTransform(_ q:XHPoint)->XHPoint {
            let raw=q-XHPoint(0,-36,-3),angle=s.pitch
            let v=XHPoint(raw.x*s.radii.x/20,raw.y*s.radii.y/20,raw.z*s.radii.z/34)
            // Let the high point travel from the hips toward the shoulders.
            let spine = max(0, 1 - pow(v.z / 39, 2))
            let waist = max(0,1-pow((v.z+9)/25,2)) * XiaoheiVolume.ease((v.y+3)/16)
            let lift = (s.arch+6*s.gather)*spine + s.hipRise*XiaoheiVolume.ease((16-v.z)/40)
                     + 4*waist*s.support
            return s.body+XHPoint(v.x,v.y*cos(angle)-v.z*sin(angle)-lift,v.z*cos(angle)+v.y*sin(angle))
        }
        let support = s.support
        let profile = zip(torso, standing).map { folded, high in
            Slice(y:XiaoheiVolume.mix(folded.y,high.y,support),
                  lo:XiaoheiVolume.mix(folded.lo,high.lo,support),
                  hi:XiaoheiVolume.mix(folded.hi,high.hi,support))
        }
        var meshes=[tube(profile,lateral:0,ratio:0.60,part:1,transform:bodyTransform)]
        // Round the iliac crest into the haunch, with its top on the back line.
        let round = (1-s.seat)*(1-s.curl)
        if round > 0.001 {
            let pelvis = bodyTransform(XHPoint(0,-35,-24))
            meshes.append(ellipsoid(pelvis,XHPoint(20,22,22)*round,part:1))
        }
        // Fold the rear legs beside the chest as the pelvis settles.
        if s.seat > 0.01 {
            for side: CGFloat in [-1, 1] {
                let haunch = s.body + XHPoint(side*16, 9, -3)*s.seat
                meshes.append(ellipsoid(haunch,XHPoint(14,17,17)*s.seat,part:1))
            }
        }
        if s.curl > 0 {
            let r = s.curl
            meshes.append(ellipsoid(s.body + XHPoint(0,-3,12*r),
                                    XHPoint(34*r,36*r,44*r),part:1))
        }
        let headBase=XiaoheiArtwork.facePoint(CGPoint(x:0,y:72),center:s.headCenter,scale:s.headScale,
            yaw:s.headYaw,pitch:s.headPitch,roll:s.headRoll)
        let d=s.camera.depth(s.head)-8,x=headBase.x-s.camera.origin.x,y=headBase.y-s.camera.origin.y
        let neck=XHPoint(x*cos(s.camera.yaw)-d*sin(s.camera.yaw),y-d*s.camera.elevation,
            x*sin(s.camera.yaw)+d*cos(s.camera.yaw))
        // Overlap the jaw instead of bridging to the bottom of the chin.
        let shoulder = bodyTransform(XHPoint(0,-43,17))
        let neckEnd = neck*(1-s.support) + (neck*0.45+s.head*0.55)*s.support
        meshes.append(bridge(shoulder,neckEnd,width:10+5*s.support,part:1))
        for (i,l) in s.limbs.enumerated() {
            // Root the upper limb inside the moving rib cage or pelvis.
            let anchor = bodyTransform(XHPoint(l.side*(l.front ? 12:9),-39,(l.front ? 13:-20)*(1-s.curl)))
            let wave = l.front && l.side*pose.facing < 0 ? s.performance.wave : 0
            meshes.append(walkingLeg(l,anchor:anchor,camera:s.camera,part:i+2,wave:wave,weight:(1-s.seat)*(1-s.curl)))
            if wave > 0 {
                var pad = ellipsoid(l.paw, XHPoint(10,10,9)*wave, part:i+2)
                for j in pad.vertices.indices { pad.vertices[j].seam = 1; pad.vertices[j].v = 0 }
                meshes.append(pad)
            }
        }
        meshes.append(sweptTail(s.tail))
        return meshes
    }

    /// A rounded, tapering limb. The cap follows the planted paw in
    /// screen space so rotating the knee cannot pull toes off the floor.
    static func walkingLeg(_ limb: XiaoheiRig.Limb, anchor: XHPoint, camera: XHCamera, part: Int, wave: CGFloat = 0, weight: CGFloat = 1) -> Mesh {
        let slope = abs(limb.paw.z-limb.root.z)/max(1,limb.paw.y-limb.root.y)
        let reaching = XiaoheiVolume.ease((slope-0.85)/1.5)
        let forward = normalize(limb.paw-limb.root)
        let dir = normalize(XHPoint(limb.side*wave,1-wave,0)*(1-reaching)+forward*reaching)
        let end = limb.paw - dir*(4.5-3*reaching)
        let root = anchor*0.47 + limb.root*0.53
        let lift = XiaoheiVolume.ease((camera.origin.y-camera.project(limb.paw).y-2)/11)
        let bend: CGFloat = 0.16 + 0.29*lift
        let knee = limb.knee*bend + (root+end)*((1-bend)*0.5)
        let joint = root*0.15 + anchor*0.85
        // Through the stifle the hind limb runs forward, then back to the
        // hock, then forward to the pad. A front wrist folds back in swing.
        let amount = weight*(1-wave)*(1-reaching)*XiaoheiVolume.ease((end.y-root.y+5)/17)
        let upper = root*0.68 + anchor*0.32
        let flex: CGFloat = limb.front ? -1.9 : 4.0
        let elbow = upper*0.64 + end*0.36 + XHPoint(0,0,flex*(1+0.76*lift))
        let wrist = upper*0.25 + end*0.75 + XHPoint(0,-1,limb.front ? -0.9+4.8*lift : -2.5-1.6*lift)
        func curve(_ a:XHPoint,_ b:XHPoint,_ c:XHPoint,_ v:CGFloat) -> XHPoint {
            let w = 1-v
            return a*(w*w) + b*(2*v*w) + c*(v*v)
        }
        func leg(_ t: CGFloat) -> XHPoint {
            if t < 0.30 { return curve(joint,upper,(upper+elbow)*0.5,t/0.30) }
            if t < 0.60 { return curve((upper+elbow)*0.5,elbow,(elbow+wrist)*0.5,(t-0.30)/0.30) }
            if t < 0.86 { return curve((elbow+wrist)*0.5,wrist,(wrist+end)*0.5,(t-0.60)/0.26) }
            return curve((wrist+end)*0.5,end-XHPoint(0,1.5,1),end,(t-0.86)/0.14)
        }
        let rows = 24, cols = 24
        var mesh = Mesh(part:part)
        mesh.vertices.reserveCapacity((rows+1)*cols)
        mesh.triangles.reserveCapacity(rows*cols*2)
        let paw = camera.project(limb.paw)
        let outward = normalize(end-root)
        // The last few rings round off into a paw with a flat contact patch.
        for row in 0...rows {
            let t = min(1, CGFloat(row)/18), u = 1-t
            let cap = max(0,CGFloat(row-18)/6) * .pi/2
            let top = min(1, t*2.6)
            let width = (limb.front ? 11.4 : 11.6) - (limb.front ? 2.5 : 3.1)*XiaoheiVolume.ease(t)
            let taper = XiaoheiVolume.ease((t-0.30)/0.43)
            let toe = XiaoheiVolume.ease((t-0.76)/0.24)
            let skin = XiaoheiVolume.mix(limb.front ? 11.8:15.0,8.9,taper)+0.3*toe
            let radius = XiaoheiVolume.mix(width,skin,amount)*pow(max(0,cos(cap)),0.74)*sqrt(top*(2-top))
            let base = joint*(u*u*u) + root*(3*t*u*u) + knee*(3*t*t*u) + end*(t*t*t)
            let center = base*(1-amount) + leg(t)*amount + dir*(6.4*sin(cap))
            let original = normalize(outward*(1-t)+dir*(t+0.01))
            let tangent = normalize(leg(min(1,t+0.04))-leg(max(0,t-0.04)))
            let turn = amount*0.60*(1-toe)
            let axis = normalize(original*(1-turn)+tangent*turn)
            for j in 0..<cols {
                let angle = CGFloat(j)*2 * .pi/CGFloat(cols)
                let pad = 1 + 0.04*amount*toe
                var offset = rotate(XHPoint(radius*cos(angle),0,radius*sin(angle)*pad),from:XHPoint(0,1,0),to:axis)
                offset.y -= camera.depth(offset)*camera.elevation*t
                let point = center + offset
                let q = camera.project(point)
                // A subdued warm reflected tone separates the far limbs in overlap.
                let far = (1 + limb.side*sin(camera.yaw))*0.5
                let tone = 0.5 - weight*far*2.7*XiaoheiVolume.ease(t*1.65)
                mesh.vertices.append(Vertex(p:point,shade:tone,seam:t,u:q.x-paw.x,v:q.y-paw.y))
                if row>0 {
                    let i = (row-1)*cols+j, k = (row-1)*cols+(j+1)%cols
                    mesh.triangles.append((i,k,k+cols)); mesh.triangles.append((i,k+cols,i+cols))
                }
            }
        }
        return mesh
    }

    /// Transport a circular section along the four rig controls. A rounded
    /// cap closes the tip; the other end is buried inside the pelvis.
    static func sweptTail(_ points: [XHPoint]) -> Mesh {
        let a = points[0], b = points[1], c = points[2], d = points[3]
        let rows = 32, cols = 20, capRows = 7
        var mesh = Mesh(part:6)
        mesh.vertices.reserveCapacity((rows+capRows+1)*cols)
        mesh.triangles.reserveCapacity((rows+capRows)*cols*2)
        var tangent = normalize(b-a)
        var normal = normalize(cross(tangent, XHPoint(0,1,0)))
        for row in 0...(rows+capRows) {
            let t = min(1, CGFloat(row)/CGFloat(rows)), u = 1-t
            let next = normalize((b-a)*(u*u) + (c-b)*(2*u*t) + (d-c)*(t*t))
            normal = normalize(rotate(normal,from:tangent,to:next))
            tangent = next
            let binormal = cross(normal,tangent)
            let cap = CGFloat(max(0,row-rows)) / CGFloat(capRows) * .pi/2
            let radius = 7.6 - 1.7*t + 0.95*t*t
            let center = a*(u*u*u) + b*(3*u*u*t) + c*(3*u*t*t) + d*(t*t*t) + tangent*(sin(cap)*radius)
            for j in 0..<cols {
                let theta = CGFloat(j)*2 * .pi/CGFloat(cols)
                let p = center + (normal*cos(theta) + binormal*sin(theta))*(radius*cos(cap))
                mesh.vertices.append(Vertex(p:p,shade:0.5,seam:t,u:theta,v:0))
                if row > 0 {
                    let i = (row-1)*cols+j, k = (row-1)*cols+(j+1)%cols
                    mesh.triangles.append((i,k,k+cols))
                    mesh.triangles.append((i,k+cols,i+cols))
                }
            }
        }
        return mesh
    }

    static func ellipsoid(_ center:XHPoint,_ radii:XHPoint,part:Int,toes:Bool=false,
                          transform:(XHPoint)->XHPoint = {$0})->Mesh {
        var m=Mesh(part:part)
        let rows=16,cols=24
        for i in 0...rows {for j in 0..<cols {
            let v=CGFloat(i)/CGFloat(rows)*CGFloat.pi,u=CGFloat(j)/CGFloat(cols)*2*CGFloat.pi
            let p=center+XHPoint(radii.x*sin(v)*cos(u),-radii.y*cos(v),radii.z*sin(v)*sin(u))
            m.vertices.append(Vertex(p:transform(p),shade:0.5+0.5*cos(u+0.8),seam:part>=2 && part<=5 ? 1:0,u:u,v:toes ? 210+CGFloat(i)/CGFloat(rows)*26:0))
        }}
        for i in 0..<rows {for j in 0..<cols {
            let a=i*cols+j,b=i*cols+(j+1)%cols,c=b+cols,d=a+cols
            m.triangles.append((a,b,c));m.triangles.append((a,c,d))
        }}
        return m
    }
    /// An overlapping neck volume whose endpoints stay inside the trunk and
    /// lower head, including when the head spring tilts/lifts independently.
    static func bridge(_ from:XHPoint,_ to:XHPoint,width:CGFloat,part:Int)->Mesh {
        let delta=to-from,center=(from+to)*0.5
        if delta.length<0.001 {return ellipsoid(center,XHPoint(width,width,width),part:part)}
        return ellipsoid(XHPoint(0,0,0),XHPoint(width,delta.length*0.5+7,width),part:part) {q in
            center+rotate(q,from:XHPoint(0,1,0),to:delta)
        }
    }
    /// One continuous surface, including elbow and paw. A rounded elbow curve
    /// replaces the separate knee ball; parallel transport keeps rings from
    /// flipping their orientation as the limb bends through camera space.
    static func articulated(_ l:XiaoheiRig.Limb,part:Int,width:CGFloat)->[Mesh] {
        var mesh=Mesh(part:part)
        let rows=36,cols=24
        let upper=l.knee-l.root
        // A tucked hind knee is behind the hip. Suppress its lateral
        // bulge at rest, then reveal the actual joint for a third key.
        let tuck = l.front ? 0 : 1-XiaoheiVolume.ease(((l.paw-l.root).length-12)/18)
        let folded = XHPoint(l.side*21, -6, l.knee.z)
        let bend = l.knee*(1-tuck) + folded*tuck
        let enter = bend*0.72 + l.root*0.28, leave = bend*0.72 + l.paw*0.28
        func center(_ t:CGFloat)->XHPoint {
            if t<0.36 {return l.root+(enter-l.root)*(t/0.36)}
            if t<0.64 {
                let u=(t-0.36)/0.28,v=1-u
                return enter*(v*v)+bend*(2*u*v)+leave*(u*u)
            }
            return leave+(l.paw-leave)*((t-0.64)/0.36)
        }
        var lastDir=normalize(upper)
        var axis=cross(lastDir,XHPoint(1,0,0))
        if axis.length<0.01 {axis=cross(lastDir,XHPoint(0,0,1))}
        axis=normalize(axis)
        for i in 0...rows {
            let t=CGFloat(i)/CGFloat(rows)
            // Last six rings close the same surface over the rounded paw tip.
            let pathT=min(1,t/0.84),cap=max(0,(t-0.84)/0.16)
            let dir=normalize(center(min(1,pathT+0.001))-center(max(0,pathT-0.001)))
            axis=normalize(rotate(axis,from:lastDir,to:dir));lastDir=dir
            let other=normalize(cross(axis,dir))
            let pawBulge=0.15*XiaoheiVolume.ease((pathT-0.70)/0.30)
            let radius=width*(1-0.16*pathT+pawBulge)*cos(cap * .pi/2)
            let q=center(pathT)+dir*(width*0.75*sin(cap * .pi/2))
            for j in 0..<cols {
                let u=CGFloat(j)/CGFloat(cols)*2*CGFloat.pi
                mesh.vertices.append(Vertex(p:q+axis*(radius*cos(u))+other*(radius*sin(u)),shade:0.5+0.5*cos(u+0.8),seam:pathT,u:u,v:0))
            }
        }
        for i in 0..<rows {for j in 0..<cols {
            let a=i*cols+j,b=i*cols+(j+1)%cols,c=b+cols,d=a+cols
            mesh.triangles.append((a,b,c));mesh.triangles.append((a,c,d))
        }}
        for j in 1..<(cols-1) {mesh.triangles.append((0,j+1,j))}
        return [mesh]
    }
    struct Raster {
        let image:CGImage
        let ids:[UInt8]
        let depth:[Float]
        let width:Int
        let height:Int
        let rect:CGRect
    }
    /// Depth-tested rasterization also makes the actual rendered limbs available to regression tests.
    static func raster(_ meshes:[Mesh],camera:XHCamera,scale:CGFloat=2,rect:CGRect=CGRect(x:0,y:36,width:200,height:159),visibleParts:Set<Int>?=nil,partOpacity:[Int:CGFloat]=[:],feline:Bool=false)->Raster {
        let w=Int(rect.width*scale),h=Int(rect.height*scale)
        var depths=[Float](repeating:-Float.infinity,count:w*h),ids=[UInt8](repeating:0,count:w*h)
        var texU=[Float](repeating:0,count:w*h),texV=[Float](repeating:0,count:w*h)
        var shades=[Float](repeating:0,count:w*h),seams=[Float](repeating:0,count:w*h)
        struct Projected {let x:Float;let y:Float;let z:Float;let shade:Float;let seam:Float;let u:Float;let v:Float}
        for mesh in meshes {
            let points=mesh.vertices.map {v -> Projected in
                let p=camera.project(v.p)
                return Projected(x:Float((p.x-rect.minX)*scale),y:Float((p.y-rect.minY)*scale),z:Float(camera.depth(v.p)),shade:Float(v.shade),seam:Float(v.seam),u:Float(v.u),v:Float(v.v))
            }
            for (ia,ib,ic) in mesh.triangles {
                let a=points[ia],b=points[ib],c=points[ic]
                let determinant=(b.y-c.y)*(a.x-c.x)+(c.x-b.x)*(a.y-c.y)
                if abs(determinant)<0.00001 {continue}
                let minX=max(0,Int(floor(min(a.x,b.x,c.x)))),maxX=min(w-1,Int(ceil(max(a.x,b.x,c.x))))
                let minY=max(0,Int(floor(min(a.y,b.y,c.y)))),maxY=min(h-1,Int(ceil(max(a.y,b.y,c.y))))
                if minX>maxX || minY>maxY {continue}
                for y in minY...maxY {for x in minX...maxX {
                    let px=Float(x)+0.5,py=Float(y)+0.5
                    let u=((b.y-c.y)*(px-c.x)+(c.x-b.x)*(py-c.y))/determinant
                    let v=((c.y-a.y)*(px-c.x)+(a.x-c.x)*(py-c.y))/determinant
                    let t=1-u-v
                    if u < -0.0001 || v < -0.0001 || t < -0.0001 {continue}
                    let z=a.z*u+b.z*v+c.z*t,index=y*w+x
                    if z>depths[index] {depths[index]=z;ids[index]=UInt8(mesh.part);shades[index]=a.shade*u+b.shade*v+c.shade*t;seams[index]=a.seam*u+b.seam*v+c.seam*t;texU[index]=a.u*u+b.u*v+c.u*t;texV[index]=a.v*u+b.v*v+c.v*t}
                }}
            }
        }
        var bytes=[UInt8](repeating:0,count:w*h*4)
        let radius=max(1,Int((scale*(feline ? 0.78 : 2.15)).rounded()))
        let diagonal = Int((CGFloat(radius) * 0.7071).rounded())
        let offsets = [(radius,0),(-radius,0),(0,radius),(0,-radius),
                       (diagonal,diagonal),(diagonal,-diagonal),(-diagonal,diagonal),(-diagonal,-diagonal)]
        for y in 0..<h {for x in 0..<w {
            let index=y*w+x,id=ids[index]
            if id==0 {continue}
            var edge=false
            for (dx,dy) in offsets {
                let xx=x+dx,yy=y+dy
                if xx<0 || xx>=w || yy<0 || yy>=h {edge=true;break}
                let other=yy*w+xx
                // Only the foreground surface draws a contact edge; no outlined hidden limb.
                if (!feline && ids[other]==0) || (ids[other] != id && depths[index]-depths[other]>5 && seams[index]>0.38) {edge=true;break}
            }
            let i=index*4
            // Two curved toe creases, in projected canvas points relative
            // to the pad. Desk arms use the original tube parameterization.
            let padY = texV[index]
            let groove = abs(texU[index] - 0.04*padY*padY)
            let toes = id>=2 && id<=5 && seams[index]>0.9 && padY >= -3.6 && padY < 0
                && abs(groove-2.35) < 0.87
            if feline {
                let tone = Int(4*shades[index])
                bytes[i] = edge ? 81 : UInt8(49+tone)
                bytes[i+1] = edge ? 72 : UInt8(43+tone)
                bytes[i+2] = edge ? 63 : UInt8(38+tone)
            } else if edge || toes {bytes[i]=64;bytes[i+1]=40;bytes[i+2]=27}
            else {
                let light=UInt8(max(0,min(13,shades[index]*3)))
                bytes[i]=11+light;bytes[i+1]=9+light;bytes[i+2]=8+light
            }
            bytes[i+3]=255
            // Foreground gestures reuse visibility and contours of the COMPLETE
            // body. Isolating the leg before rasterization drew a false outline
            // all the way around its shoulder and even exposed hidden limbs.
            if let visibleParts {
                // Upper arm stays behind the neck/head layer. Forearm visibility
                // follows the bone's skin weights, not a rectangular screen crop.
                // Reveal skin along the limb as it lifts, keeping the visible
                // hand opaque. Fading the entire hand let scarf colors show
                // through solid fur and made the joint look pasted together.
                let lift=Float(partOpacity[Int(id)] ?? 1)
                let cutoff=1.05-0.85*lift
                let t=visibleParts.contains(Int(id)) ? max(0,min(1,(seams[index]-cutoff)/0.04)):0
                let alpha=t*t*(3-2*t)
                for channel in 0..<4 {bytes[i+channel]=UInt8((Float(bytes[i+channel])*alpha).rounded())}
            }
        }}
        let data=Data(bytes) as CFData
        let image=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,
            space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),
            provider:CGDataProvider(data:data)!,decode:nil,shouldInterpolate:true,intent:.defaultIntent)!
        return Raster(image:image,ids:ids,depth:depths,width:w,height:h,rect:rect)
    }
    static func draw(_ s:XiaoheiRig.State,pose p:CatRenderer.WalkerPose,in ctx:CGContext,foregroundOnly:Bool) {
        let near=p.facing>=0 ? 4:5,paw=s.camera.project(s.limbs[near-2].paw)
        let raised=max(s.curl,XiaoheiVolume.ease((CatRenderer.walkerFeet.y-8-paw.y)/10))
        if foregroundOnly && raised == 0 { return }
        let parts=meshes(s,pose:p)
        let visible:Set<Int> = p.pose == .kick || p.pose == .curl || s.performance.hop>0 ? [4,5] : [near]
        let result=raster(parts,camera:s.camera,scale:3,rect:CGRect(x:0,y:36,width:190,height:154),
            visibleParts:foregroundOnly ? visible:nil,partOpacity:[4:raised,5:raised],feline:true)
        ctx.saveGState()
        ctx.translateBy(x:result.rect.minX,y:result.rect.maxY);ctx.scaleBy(x:1,y:-1)
        ctx.interpolationQuality = .high
        ctx.draw(result.image,in:CGRect(origin:.zero,size:result.rect.size))
        ctx.restoreGState()
    }
}
