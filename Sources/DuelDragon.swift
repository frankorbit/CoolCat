import Foundation
import simd

extension Effects {
    // A travelling spine drives the belly plates, scales and dorsal spines.
    // Neck and jaw follow independent arcs. All coordinates are in ring space.
    mutating func dragon(_ m:Act,_ behind:Bool){
        let f=m.f,a=m.g(1096,1126,1177,1207)
        if a<=0{return}
        let wind=Jab.smooth(1096,1142,f),rush=Jab.smooth(1150,1178,f)
        let path=Jab.Vault(f:f)
        let x=path.curve((1096,213,0),(1129,512,5),(1144,653,0),(1154,552,0),(1172,853,24),(1188,1311,29),(1207,1898,11))
        let y=path.curve((1096,560,0),(1123,276,-1),(1141,238,0),(1154,291,5),(1172,398,2),(1186,289,-13),(1207,85,0))
        let head=P(x,y), size=0.52+0.51*wind+0.18*rush
        let angle=path.curve((1096,-1,0),(1129,-0.12,0),(1152,0.17,0),(1171,0.39,0),(1195,-0.32,0))
        let time=(f-1096)*0.147
        let fire=C(1,0.19,0.012),red=C(0.69,0.061,0.01),dark=C(0.24,0.023,0.035)
        if !behind {
            // Coiling sparks rise through the foreground. The dragon itself
            // remains behind the two cats, including on the hit frame.
            for i in 0..<72 {
                let h=Float(i)
                let u=(random(i)*4+0.017*(f-1096)).truncatingRemainder(dividingBy:1)
                let t=h*0.77+u*5+time*0.35
                let q=P(426+337*cos(t)+rush*1131*u,707-527*u+37*sin(t))
                let gain=a*sin(.pi*u)*0.9
                blade(q,q+P(14*sin(t)-rush*65,26),1+random(i+53)*3,hot*gain,0.27)
                if i%6==0{flare(q,P(11,9),fire*gain)}
            }
            let halo=m.g(1096,1122,1153,1174)
            for i in 0...2{
                let r=Float(213+i*53)
                arc(P(403,679),r,r*0.179,time+Float(i)*2,3.4,5,fire*halo,0.54)
            }
            return
        }
        let dir=axis(angle),up=ortho(dir)
        func local(_ x:Float,_ y:Float)->P{head+size*(dir*x+up*y)}
        func line(_ u:Float)->P{
            let v=sin(u*Float.pi)
            let phase=9.4*u-time
            let trail:Float=700+536*rush
            let dx:Float = -u*trail+v*(73*sin(phase*0.86))
            let dy:Float = -99*sin(4.96*u)+v*104*sin(phase)+205*u+112*u*(1-rush)
            return head+P(dx,dy)
        }
        func width(_ u:Float)->Float{(53+8*sin(u*12+time))*size*sqrt(max(0,1-u))}
        flare(head,P(303,233),fire*(a*0.46))
        for i in stride(from:91,through:0,by:-1) {
            let u=Float(i)/92,v=u+1/92
            let q=line(u),z=line(v)
            let b=simd_normalize(q-z),n=ortho(b)
            let w=width(u),r=width(v)
            let tip=q-n*w
            if i%2==0 {
                let end=tip-b*w*0.84-n*w*(0.54+0.22*cos(53*u+time))
                for p in [tip+b*10,tip-b*16,end]{fill(p,fire,a)}
                blade(tip,end,5,gold*a)
            }
            for j in 0...3{
                let l=Float(j)*0.5-1,h=l+0.54
                let colors=[gold,red,dark,C(0.85,0.15,0.016),C(1,0.64,0.058)]
                let p=[q+b*2+n*w*l,q+b*2+n*w*h,z-b*2+n*r*l,z-b*2+n*r*h]
                for j0 in [0,1,2,2,1,3]{fill(p[j0],colors[j+j0%2],a)}
            }
            if i%2==0{
                for j in -1...1{
                    let pos=q+n*w*(Float(j)*0.43)+b*(j==0 ? 5:0)
                    ribbon(pos-n*w*0.22,pos-b*19,pos+n*w*0.22,2.2,gold,0.91*a)
                }
                blade(q+n*w*0.59,q+n*w,1.9,silk*a)
            }
            for d:Float in [-1,1]{
                blade(q+n*w*d+b*7,z+n*r*d-b*7,6,gold*(0.76*a))
            }
        }
        func colorFace(_ pts:[P],_ tint:C,_ opacity:Float=1){
            for j in 2..<pts.count{
                for ix in [0,j-1,j] {fill(pts[ix],tint,opacity*a)}
            }
        }
        // Swept mane and bifurcated antlers.
        for i in 0..<13 {
            let y=Float(i-6)*8.5
            let length=129+71*random(i+19)
            let end=local(-length,y*1.75+17*sin(time+Float(i)))
            let mid=local(-99,y+27*cos(time+y*0.06))
            ribbon(local(14,y*0.54),mid,end,23,fire,a*1.38)
            ribbon(local(-17,y*0.7),mid,end,4,hot,a)
        }
        for i in 0...1{
            let x=Float(i)*47
            let pts=[local(x-38,-29),local(x-57,-70),local(x-111,-91),local(x-144,-129)]
            for j in 0..<3{
                let p=pts[j],q=pts[j+1],n=simd_normalize(ortho(q-p))
                let w=Float(11-j*3)
                colorFace([p+n*w,p-n*w,q-n*(w-3),q+n*(w-3)],gold)
                blade(p,q,w,hot*a)
            }
            blade(pts[1],local(x-77,-143),7,silk*a,0.26)
            blade(pts[2],local(x-177,-96),5,hot*a,0.37)
        }
        // Brow ridge, temple and curved chin share the same jaw hinge.
        disk(head,P(83,66)*size,dark,a,angle)
        flare(local(-8,-9),P(93,74)*size,fire*a)
        ribbon(local(-85,-12),local(-43,-101),local(19,-56),8,hot,a)
        for i in 0..<6 {
            let v=Float(i)*11
            let end=local(-113-v,-26+2*v+12*sin(time+v))
            let q=local(-55,6+v)
            colorFace([local(-18,-38+v),end,q,local(17,19)],i%2==0 ? red:dark,0.93)
            ribbon(local(19,12+v*0.61),q,end,6,gold,a)
        }
        let open:Float=13+19*m.g(1124,1137,1140,1154)+33*m.g(1157,1171,1173,1185)
        let jowl=local(79,36+open)
        colorFace([local(-12,24),local(110,5),jowl,local(22,65)],dark)
        colorFace([local(-8,32),local(27,51),jowl,local(81,48+open),local(12,73)],red)
        blade(local(13,65),jowl,8,gold*a)
        colorFace([local(-55,-12),local(-2,-54),local(41,-11),local(96,-19),local(116,-5),local(97,16),local(39,26),local(-10,48)],C(0.85,0.132,0.014))
        ribbon(local(-44,22),local(-9,93),local(80,47+open),9,gold,a)
        ribbon(local(6,51),local(51,55+open),jowl,5,silk,a)
        ribbon(local(-28,-48),local(53,7),local(97,-23),11,hot,a)
        ribbon(local(-46,41),local(7,28),local(57,15),13,fire,a)
        ribbon(local(29,20),local(112,26),local(112,-10),6,gold,a)
        for i in 0...4{
            let x=Float(i)*13+36
            colorFace([local(x,22),local(x+9,17),local(x+1,i==4 ? 47:34)],silk)
        }
        disk(local(94,-10),P(19,12)*size,gold,a,angle-0.18)
        disk(local(99,-13),P(7,4)*size,dark,a,angle)
        flare(local(97,-18),P(23,13)*size,hot*a)
        for i in 0..<3 {
            let dp=Float(i)*7
            ribbon(local(-112,-79-dp),local(-29,-74+dp),local(31,-6+dp*0.4),8+dp*0.4,gold,a)
        }
        ribbon(local(-76,-66),local(-20,-12),local(50,-5),17,gold,a)
        colorFace([local(-47,-30),local(23,-11),local(38,8),local(-17,5)],dark)
        blade(local(-28,-21),local(28,-4),11,silk*(2.51*a),0.63)
        star(local(7,-11),24,a,silk)
        for i in 0...3{
            let z=Float(i)*14
            blade(local(2,12+z*0.5),local(-93-z,34+z),9,gold*a,0.25)
        }
        for sign:Float in [-1,1]{
            let v=sign*15*sin(time*1.36)
            let start=local(83,5),mid=local(25,sign*81+v),end=local(-144,sign*75-v)
            ribbon(start,local(147,sign*149),mid,3.8,silk,a)
            ribbon(mid,local(-76,sign*29-v),end,2.6,silk,a)
        }
    }
}
