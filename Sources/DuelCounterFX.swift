import Foundation
import simd

extension Effects {
    // Sample the leading pad on the animated wrist. Past samples are in
    // character time. Once the paw stops, the trailing air keeps climbing.
    func claw(_ frame:Float)->P {
        if frame>114 {
            let u=frame-114
            return claw(114)+P(-12.3*u+1.05*u*u,-16.0*u)
        }
        let paw=Jab.score(Double(frame)/60)[8]
        return P(964+paw.x,677-paw.y)-axis(paw.z)*65+axis(paw.z+1.5707963)*7
    }
    mutating func ribbon(_ frame:Float, _ lane:Float, _ width:Float, _ col:C, _ amp:Float){
        let head=min(124,frame)
        let time=9.2-abs(lane)*1.3
        var last=P(), lastN=P(), lastC=C()
        for j in 0...32{
            let u=Float(j)/32
            let f=head-(1-u)*time-abs(lane)*0.54
            let n=simd_normalize(claw(f+0.12)-claw(f-0.12)+P(-0.001,0))
            let ortho=P(-n.y,n.x)
            let p=claw(f)+ortho*(lane*(11+8*u))
            let w=pow(max(0,sin(.pi*u)),0.58)
            let radius=ortho*(0.3+w*width*(0.58+0.72*u))
            let c=col*amp*(w*u*1.34)
            if j>0 {
                for s:Float in [-1,1]{
                    let edge=p+radius*s, prior=last+lastN*s
                    v(prior,.zero);v(last,lastC);v(p,c)
                    v(prior,.zero);v(p,c);v(edge,.zero)
                }
            }
            lastN=radius;last=p;lastC=c
        }
    }
    mutating func counter(_ f:Float){
        let d=f-114
        let blue=C(0.035,0.39,1), ice=C(0.28,0.97,1), white=C(0.91,1,1)
        let hit=P(717,596)
        scuff(P(1486,694),f-101,1,cold,0.75)
        scuff(P(1080,701),f-113,1,cold,0.56)
        scuff(P(569,696),f-139,-1,warm,0.72)
        scuff(P(420,700),f-146,-1,warm,0.55)
        scuff(P(919,695),f-144,-1,cold,0.4)
        if f>=103 && f<125 {
            let flow=Jab.smooth(103,111,f)*(1-Jab.smooth(114,125,f))
            ribbon(f,0,21,blue,flow*0.62)
            for i in -1...1 {
                let s=Float(i)
                ribbon(f,s,6.7-abs(s)*1.3,cold,flow*1.5)
                ribbon(f,s,2.6-abs(s)*0.84,white,flow*1.2)
            }
            let tip=claw(f)
            flare(tip,P(42,39),cold*(0.33*flow))
            arc(tip+P(27,-3),36,28,1.56,2.27,3.4,ice*(1.31*flow),0.14)
        }
        if d<0 || d>38 {return}
        let q=exp(-d*0.315)
        let wave=1-Jab.smooth(1,16,d)
        let r=1-exp(-(d+0.8)*0.135)
        flare(hit,P(165,139),blue*(0.49*q))
        flare(hit,P(46,52),ice*(0.84*q))
        // Asymmetric vertical star, with two long leading points.
        if d<11 {
            let degrees:[Float]=[-171,-142,-123,-106,-91,-68,-37,-24,7,34,58,91,119,155]
            let lengths:[Float]=[88,203,127,251,85,139,66,165,92,152,96,63,101,93]
            for i in degrees.indices {
                let dir=axis(degrees[i]*Float.pi/180)
                let len=lengths[i]*(0.62+0.85*r)
                let start=hit+dir*(len*d*d*0.006)
                let end=hit+dir*len
                let w:Float=6+random(54+i)*11
                blade(start,end,w*2.3,blue*(0.48*q),0.23)
                blade(start,end,w,ice*(1.93*q),0.18)
                blade(start,end,w*0.37,white*(1.78*q),0.25)
            }
            blade(hit-P(144,99),hit+P(135,93),4.1,white*1.04*q)
            blade(hit-P(18,184),hit+P(7,79),3.1,ice*1.42*q,0.7)
        }
        if d<16 {
            let center=hit-P(2.8*d,3.6*d)
            let rx=23+106*r,ry=18+85*r
            for i in 0...2 {
                let angle=Float(i)*2.0944-2.83+0.081*d
                arc(center,rx,ry,angle,1.92,13,blue*(0.76*wave),-0.44)
                arc(center,rx,ry,angle,1.79,4.4,ice*(1.86*wave),-0.44)
                arc(center,rx+14,ry+12,angle+0.59,1.42,1.7,white*(0.98*wave),-0.44)
            }
        }
        // Flecks in a fan aligned with the incoming paw. The small tips
        // curve under gravity and each fades before the next foot plants.
        for i in 0..<46 {
            let age=d-random(i+437)*4
            let life=10+random(i+338)*25
            if age<0 || age>life{continue}
            let u=age/life
            let dir=axis(-2.36+(random(i+605)-0.5)*(i%4==0 ? 6.28:3.4))
            let speed=7+random(199+i)*19
            let vel=dir*speed
            let pos=hit+vel*(1.45+age*(1-0.41*u))+P(0,0.29*age*age)
            let vector=vel*(1-u*0.82)+P(0,0.58*age)
            let gain=(1-u*u)*(1-Jab.smooth(681,722,pos.y))
            let shade=i%6==1 ? hot:ice
            let tip=pos-vector*(0.6+1.24*random(i+199))
            let width=1.75+3.1*random(i+77)
            blade(tip,pos,width*2.8,blue*0.5*gain,0.68)
            blade(tip,pos,width,shade*2.24*gain,0.67)
            if i%5==0 {
                let rad=10*(1-u)
                blade(pos-P(0,rad),pos+P(0,rad),2,white*gain)
                blade(pos-P(rad,0),pos+P(rad,0),2,white*gain)
            }
        }
    }
}
