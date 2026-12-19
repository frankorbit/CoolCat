import Foundation
import simd

// Triangles with linearly interpolated, premultiplied additive emission.
// Each shape has a bright core and a much wider low-energy falloff.
struct Effects {
    typealias P=SIMD2<Float>
    typealias C=SIMD3<Float>
    typealias V=SIMD4<Float>
    var points=[V]()
    let warm=C(1,0.29,0.046), hot=C(1,0.82,0.42), cold=C(0.095,0.63,1)
    func axis(_ angle:Float)->P{ P(cos(angle),sin(angle)) }
    func random(_ i:Int)->Float{
        var u=UInt32(i+10) &* 747796405 &+ 2891336453
        u=((u >> ((u>>28)+4)) ^ u) &* 277803737
        return Float((u>>22)^u)/4294967296
    }
    mutating func v(_ p:P,_ c:C){
        points.append(V(p.x,p.y,c.x,c.y));points.append(V(c.z,0,0,0))
    }
    mutating func flare(_ p:P,_ size:P,_ col:C,_ tilt:Float=0){
        var a=p+P(size.x,0)
        for i in 1...36 {
            let u=axis(Float(i)*Float.pi/18)
            let b=p+P(size.x*u.x+tilt*size.y*u.y,size.y*u.y)
            v(a,.zero);v(b,.zero);v(p,col)
            a=b
        }
    }
    mutating func blade(_ a:P,_ b:P,_ width:Float,_ tint:C,_ bias:Float=0.45){
        let d=b-a, n=simd_normalize(P(-d.y,d.x))*width
        let c=a+d*bias
        let s=[a,c+n,b,c-n,a]
        for i in 0..<4 {v(s[i],.zero);v(c,tint);v(s[i+1],.zero)}
    }
    mutating func streak(_ a:P,_ b:P,_ width:Float,_ tint:C,_ bright:Float,_ bias:Float=0.45) {
        blade(a,b,width*2.6,tint*(bright*0.33),bias)
        blade(a,b,width,tint*(bright*1.54),bias)
        blade(a,b,max(1.2,width*0.42),hot*(0.86*bright),bias)
    }
    mutating func arc(_ center:P,_ rx:Float,_ ry:Float,_ start:Float,_ amount:Float,_ width:Float,_ col:C,_ shear:Float) {
        var a=P(),b=P(),c=P(),last=C()
        for j in 0...42 {
            let u=Float(j)/42, d=axis(start+u*amount)
            let p=center+P(rx*d.x+shear*ry*d.y,ry*d.y)
            let r=simd_normalize(P(d.x*ry,d.y*rx-shear*d.x*ry))
            let env=max(0,sin(u*Float.pi))
            let edge=r*(width*env+0.6)
            let tint=col*sqrt(env)
            if j>0 {
                for (q,o) in [(p+edge,a),(p-edge,c)]{
                    v(o,.zero);v(p,tint);v(q,.zero)
                    v(o,.zero);v(b,last);v(p,tint)
                }
            }
            a=p+edge;b=p;c=p-edge;last=tint
        }
    }
    mutating func scuff(_ p:P,_ age:Float,_ sign:Float,_ tint:C,_ intensity:Float) {
        if age<0 || age>=19 {return}
        let u=age/19, strength=(1-u)*(1-u)*intensity
        let q=p+P(sign*(15+76*u),-5-8*u)
        flare(q,P(55+65*u,7+17*u),tint*(0.36*strength))
        for j in 0..<11 {
            let a=random(j+11), h=random(j+37)
            let pos=q+P(sign*(75*a*u-18+30*h),-h*39*sin(u*3.2))
            streak(pos,pos+P(sign*(10+a*45),-3-h*8+14*u),1+a*2,tint,strength*(0.3+h))
        }
    }
    mutating func make(_ k:[V]){
        let f=k[10].x, d=f-63
        if f>474 {finishing(k,false)}
        if f>=348 { water(k) }
        if f>=260 { moon(k);return }
        if f>=148 {combo(k)}
        if f>=98 {counter(f)}
        let hit=P(881,588)
        scuff(P(215,694),f-49,-1,warm,0.91)
        scuff(P(531,700),f-60,-1,warm,0.56)
        scuff(P(1025,694),f-87,1,cold,0.8)
        scuff(P(1210,699),f-94,1,cold,0.54)
        scuff(P(704,695),f-91,1,warm,0.41)
        if f>=54 && d<8 {
            let amp=Jab.smooth(54,60,f)*(1-Jab.smooth(62,71,f))
            let front=P(710+k[7].x,681-k[7].y+54*sin(k[7].z))
            let bias=min(1,(f-54)/8)
            let delta=max(0,d)
            let end=front-P(6,0)
            for j in 0...4{
                let a=Float(j)-2
                let v=end+P(-abs(a)*8,11*a)
                let path=P(114+random(j)*113,-24+8*a)*bias
                let start=v-path+P(8*delta,2*a*delta)
                streak(start,v, j==1 ? 5.2:2.3,j==4 ? hot:warm,amp*(j==2 ? 0.44:0.83),0.77)
            }
            arc(end-P(37,0),46,32,-1.74,2.79,3.5,hot*amp*1.38,0.35)
            flare(end-P(37,0),P(95,44),warm*amp*0.21)
        }
        if d<0 || d>38{return}
        let core=exp(-d*0.345)
        let wave=1-Jab.smooth(1,14,d)
        let r=1-exp(-(d+1)*0.13)
        flare(hit,P(141,123),warm*(0.44*core))
        flare(hit,P(68,69),hot*(0.71*core))
        flare(hit,P(282,8+core*9),warm*0.59*core)
        flare(hit,P(101,3),hot*1.2*core)
        if d<10 {
            let angles:[Float]=[-3.04,-2.7,-2.27,-1.81,-1.32,-0.86,-0.39,-0.23,0.16,0.67,1.2,1.73,2.14,2.55,2.87]
            for (j,ang) in angles.enumerated(){
                let dir=axis(ang)
                let reach:Float=([1,4,7,12].contains(j) ? 175:52)+random(j+14)*86
                let h=reach*(0.51+0.71*r)
                let extent=dir*P(h,h*(ang>0 ? 0.65:1))
                let start=hit+extent*(0.004*d*d)
                let end=hit+extent
                streak(start,end,5+random(j+41)*10,j%4==2 ? hot:warm,0.98*core,0.14)
            }
            for j in 0..<8{
                let u=axis(Float(j)*0.7854-0.16)
                blade(hit-u*4,hit+u*68,12,hot*1.35*core,0.23)
            }
        }
        if d<15 {
            let rx=19+71*r,ry=21+145*r
            let q=hit+P(5*d,-d)
            for (s,h) in [(Float(-1.9),Float(2.81)),(1.4,2.63)]{
                arc(q,rx,ry,s+0.025*d,h,12,warm*(0.57*wave),0.32)
                arc(q,rx,ry,s+0.025*d,h,4.3,hot*(1.58*wave),0.32)
                arc(q,rx+14,ry+19,s+0.66,h*0.59,2.5,cold*(1.21*wave),0.32)
            }
        }
        // Sparks leave the collision cone, decelerate and fall. Shorter
        // lifetimes on the lower fan keep the tips clear of the spectators.
        for j in 0..<47{
            let age=d-4*random(j+80)
            let angle=random(j+234)*6.283-3.14159
            let life=8+random(j+150)*(angle>0 ? 14:26)
            if age<0 || age>life {continue}
            let u=age/life, v=axis(angle)
            let velocity=v*P(1,angle>0 ? 0.54:1)*(7+random(j+121)*19)+P(4,-4)
            let z=hit+velocity*(age*(1-0.42*u)+1.5)+P(0,0.21*age*age)
            let tip=velocity*(1-0.84*u)+P(0,0.42*age)
            let amp=(1-u*u)*(0.75+0.25*cos(age*0.97))
            let tint=j%4==0 ? cold:warm
            streak(z-tip*(0.73+1.3*random(j+600)),z,1.8+random(j+341)*3.9,tint,1.37*amp,0.75)
            flare(z,P(13,10),tint*(0.375*amp))
        }
    }
}
