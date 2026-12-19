import Foundation
import simd

extension Effects {
    var jade:C {C(0.04,0.94,0.76)}
    var pearl:C {C(0.58,1,0.97)}
    var reef:C {C(0.016,0.51,0.69)}
    // The center stays in world space when the cat changes lanes.
    mutating func pool(_ center:P,_ t:Float,_ power:Float,_ hand:Float,_ key:Int) {
        guard t>=0 && t<39 else{return}
        let u=t/39, a=power*pow(1-u,1.4)
        let size=sqrt(power)
        let r=(17+193*(1-(1-u)*(1-u)))*size
        let h=r*0.173
        flare(center,P(r*1.23,h*1.85),reef*(0.41*a))
        for j in 0..<2 {
            let b=Float.pi*Float(j)+hand*(0.23+0.78*u)
            arc(center,r,h,b,3.45,7,reef*(0.41*a),-0.25)
            arc(center,r,h,b,3.29,1.25,jade*(1.13*a),-0.25)
            arc(center,r+7,h+2,b+0.7,1.48,0.64,pearl*(0.78*a),-0.25)
            arc(center,r*0.66,h*0.67,b-1,3.18,1.62,pearl*(0.65*a),0)
            arc(center,r*0.41,h*0.4,b-1.7,2.97,0.6,jade*(0.54*a),0.31)
        }
        if t<8 {
            let l=(1-t/8)*power
            flare(center,P(78,18),jade*(0.7*l))
            flare(center,P(51,3),hot*(1.7*l))
        }
        // Two breaking crests, the higher one on the outside of the turn.
        for side:Float in [-1,1]{
            let g=min(1,t/17), w=side==hand ? 1:Float(0.56)
            let z=sin(g*Float.pi)*w*size
            if z<0.001 {continue}
            let start=center+P(side*(10+28*g),2)
            let lip=center+P(side*(39+93*g)*size,-58*z)
            let control=start+P(side*43,-4)
            ribbon(start,control,lip,14,reef,a*z)
            ribbon(start,control,lip,2.4,pearl,1.28*a*z)
            ribbon(start+P(0,4),control+P(side*24,0),lip+P(side*16,16*z),1.7,jade,a*z)
            arc(lip+P(side*10*z,4*z),11*z,7*z,side>0 ? -2.7:-0.44,side*4.8,1.6,pearl*(a*z),-0.38*side)
        }
        for j in 0..<19{
            let seed=key*53+j, v=(t-4*random(seed+76))/(9+14*random(seed+97))
            if v<0 || v>1{continue}
            let side:Float=j%2==0 ? 1:-1
            let x=side*(14+(38+116*random(seed))*v)
            let high=(24+86*random(seed+31))*(side==hand ? 1:0.65)
            let q=center+size*P(x,-4*high*v*(1-v)+9*random(seed+51))
            let s=(1.35+random(seed+45)*2.6)*size
            let l=a*sin(.pi*v)
            let c=j%5==0 ? hot:pearl
            flare(q,P(s*3,s*3),jade*(0.25*l))
            flare(q,P(s,s*1.3),c*(1.5*l))
            blade(q-P(0.062*x,(v-0.5)*24),q+P(0.52*side,1),s*0.92,c*l,0.82)
        }
    }
    // Bezier fit through recent foot positions, resampled on each exposure.
    mutating func stream(_ f:Float,_ i:Int,_ start:Float,_ end:Float,_ a:Float) {
        guard f>start && f<end+10 else{return}
        let l=Jab.smooth(start,start+5,f)*(1-Jab.smooth(end-1,end+10,f))*a
        let u=max(start,f-16),v=min(f,end)
        let x=Jab.Step(f:u).tip(i),z=Jab.Step(f:v).tip(i)
        let mid=Jab.Step(f:(u+v)/2).tip(i)
        let y=mid*2-(x+z)*0.5
        let d:Float=z.x<x.x ? 1:-1
        ribbon(x,y,z,14,reef,l*0.66)
        ribbon(x,y,z,2.4,pearl,l*0.82)
        ribbon(x+P(0,6),y+P(21*d,12),z,1.35,jade,l)
        for j in 0..<13{
            let t=f-Float(j)*1.38
            if t<start || t>end{continue}
            let q=Jab.Step(f:t).tip(i)+P(d*random(j)*19,-Float(j)*random(j+66)*2.4)
            let h=1.2+2*random(j+35)
            flare(q,P(h,h),j%3==0 ? hot*l:pearl*l)
        }
    }
    mutating func water(_ k:[V],behind:Bool=false) {
        let f=k[10].x
        if f>514 {return}
        let taps:[(Float,Int,Float,Float)]=[(357,1,0.37,-1),(362,0,1.12,1),(379,2,0.48,-1),(380,1,1.1,-1),(384,0,0.59,1),(391,2,0.69,-1),(407,1,1.19,-1),(410,0,0.71,1),(425,1,0.65,1),(432,2,0.55,1),(445,1,1.19,-1),(449,0,0.77,1),(455,2,0.54,-1),(471,0,1.04,1),(474,1,0.65,-1)]
        for (t,i,p,d) in taps where f>=t && f<t+39{
            let pt=Jab.Step(f:t).tip(i)
            if behind {
                pool(pt,f-t,p,d,Int(t))
            } else {
                let u=(f-t)/39
                let r=(17+193*(1-(1-u)*(1-u)))*sqrt(p)
                let g=pow(1-u,2)*p
                flare(pt+P(0,2),P(49,5),jade*(g*0.8))
                arc(pt,r,r*0.173,0.18,2.78,0.86,pearl*g*0.81,-0.25)
                if f-t<12 {
                    for j in 0..<9 {
                        let v=(f-t)/12
                        let q=pt+P((random(j+Int(t))-0.5)*(50+104*v),-sin(v*Float.pi)*(6+27*random(j+94)))
                        flare(q,P(1.5,2.2),pearl*g)
                    }
                }
            }
        }
        let phases:[(Float,Float,Float)]=[(363,384,374),(388,410,401),(428,449,439),(452,471,465)]
        for (j,beat) in phases.enumerated(){
            let (start,end,miss)=beat
            if f<start || f>end+10 {continue}
            if behind {
            stream(f,0,start,end,0.84)
            stream(f,2,start+3,end-1,0.55)
            continue
            }
            let t=f-miss
            if j==3 || t < -9 || t>10 {continue}
            let strength=Jab.smooth(-9,-1,t)*(1-Jab.smooth(0,10,t))
            let claw=k[8]
            let tip=P(964+claw.x,677-claw.y)-axis(claw.z)*64
            let rise:Float=[61,14,135][j]
            for n in 0..<3 {
                let dist=Float(n-1)
                let origin=tip+P(180-15*dist,rise+23*dist)
                let sweep:Float=j==1 ? 97*strength:0
                let to=tip+P(-13+3*dist-sweep,10*dist+max(t,0)*4)
                let control=tip+P(44,rise*0.17+21*dist-23)
                ribbon(origin,control,to,6,cold,0.47*strength)
                ribbon(origin,control,to,1.6,C(0.57,0.84,1),strength)
            }
            // Flecks shed by the false image, without a hit flash.
            for n in 0..<22 {
                let u=(t+2-random(23+n)*5)/11
                if u<=0 || u>=1{continue}
                let q=tip+P(-u*(98+78*random(n)),(random(n+60)-0.5)*(27+123*u))
                blade(q,q+P(8+11*random(n+10),5),1.8,pearl*(1-u))
            }
        }
    }
}
