import Foundation
import simd
extension Effects {
    typealias Act=Jab.Finale
    var gold:C{C(1,0.54,0.06)}
    var silk:C{C(1,0.9,0.52)}
    var violet:C{C(0.51,0.29,1)}
    func ortho(_ a:P)->P{P(-a.y,a.x)}
    mutating func fill(_ p:P,_ c:C,_ a:Float){
        let v=c*a
        points.append(V(p.x,p.y,v.x,v.y));points.append(V(v.z,a,0,0))
    }
    mutating func disk(_ p:P,_ r:P,_ c:C,_ a:Float,_ angle:Float=0){
        let t=axis(angle)
        var last=p+t*r.x
        for i in 1...52 {
            let q=axis(Float(i)*0.12083048)*r
            let next=p+t*q.x+ortho(t)*q.y
            fill(last,c,a);fill(p,c,a);fill(next,c,a);last=next
        }
    }
    mutating func star(_ p:P,_ r:Float,_ a:Float,_ c:C,_ angle:Float=0) {
        let v=axis(angle)*r,w=ortho(v)*0.7
        flare(p,P(r*1.28,r*1.28),c*(a*0.41))
        blade(p-v,p+v,r*0.115+0.6,c*(a*2))
        blade(p-w,p+w,r*0.134+0.4,C(repeating:1.35)*a)
        flare(p,P(r*0.18,r*0.18),C(repeating:a))
    }
    mutating func circle(_ q:P,_ r:Float,_ h:Float,_ width:Float,_ c:C,_ spin:Float=0){
        for j in 0..<4 {arc(q,r,h,spin+Float(j)*1.570796,2.4,width,c,0)}
    }
    // Pressed petals of the golden paw seal. Its outer ring anticipates
    // the descending paw by a quarter turn, then flattens on contact.
    mutating func seal(_ m:Act,_ under:Bool) {
        let f=m.f, a=m.g(681,704,740,759)
        if a<=0{return}
        let d=m.clock-753, t=Jab.smooth(720,737,f)
        let q=P(931+103*t,219+84*t)
        let r=(62+83*m.g(682,715,740,758))*(1-0.08*sin(.pi*t))
        let spin=(f-698)*0.055
        if under {
            flare(q,P(365,294),gold*(0.36*a))
            for j in 0..<20{
                let dir=axis(Float(j)*0.314159+spin*0.43)
                let start=q+dir*r
                blade(start,q+dir*(r+113+53*sin(Float(j)*2+spin)),13,gold*(0.38*a))
                let mid=q+dir*(r+29)
                let side=ortho(dir)*23
                ribbon(mid+side,mid+dir*69,mid-side,2.2,gold,a)
            }
            for j in 0..<12 {
                let x=q.x+(random(j)*2-1)*r
                let y=q.y-240*random(j+5)
                blade(P(x,y-90),P(x,q.y+26),4.6,gold*(t*a),0.78)
            }
            circle(P(1104,695),277*a,31*a,2.1,gold*a,spin)
            return
        }
        let fade=d<0 ? 1:exp(-d*0.146)
        let amount=a*fade
        disk(q,P(r,r),C(0.19,0.043,0.014),0.55*amount)
        circle(q,r,r,7,gold*amount,spin)
        circle(q,r*0.93,r*0.93,1.2,silk*amount,spin)
        for j in 0..<32 {
            let dir=axis(spin+Float(j)*0.19635)
            blade(q+dir*r*0.98,q+dir*r*(j%4==0 ? 1.21:1.08),3.1,silk*amount)
        }
        let tilt=0.23-0.46*t
        func pos(_ x:Float,_ y:Float)->P {q+r*(axis(tilt)*x+axis(tilt+1.5708)*y)}
        for i in 0..<4 {
            let x=Float(i)-1.5
            let pad=pos(x*0.354,abs(x)*0.23-0.76)
            disk(pad,P(0.143,0.218)*r,gold,amount,x*0.28+tilt)
            flare(pad,P(0.16,0.19)*r,silk*amount)
        }
        let center=pos(0,0.315)
        func padPoint(_ theta:Float)->P{
            let v=axis(theta)
            let scallop=1+0.161*sin(3*theta)
            return pos(0.52*v.x*scallop,0.315+0.377*v.y*scallop)
        }
        var last=padPoint(0)
        for i in 1...108{
            let b=padPoint(Float(i)*0.05817764)
            fill(last,gold,amount);fill(b,gold,amount);fill(center,silk,amount)
            last=b
        }
        flare(center,P(0.54,0.42)*r,hot*amount*0.47)
        if d>=0 && d<24{
            let u=d/24
            for i in 0...2{
                let radius=Float(35+i*29)+470*sqrt(u)
                circle(P(1088,696),radius,radius*0.14,6*(1-u),gold*(1-u),spin)
            }
        }
    }
    mutating func bell(_ m:Act,_ behind:Bool) {
        let f=m.f, a=m.g(871,897,943,958)
        if a<=0{return}
        let age=max(0,m.clock-938)
        let dt=max(0,m.clock-966)
        let ring=sin(age*1.52)*exp(-age*0.113)+sin(dt*1.13)*exp(-dt*0.084)
        let rise=Jab.smooth(871,899,f)
        let pulse=Jab.smooth(938,949,f)
        let base=P(462+7*ring,694)
        let half:Float=395+11*ring+101*pulse
        let h:Float=485*rise+20
        func side(_ u:Float)->P{
            let x=half*(0.87+0.13*pow(u,5))*sqrt(max(0,1-pow(1-u,7)))
            return P(x,h*(u-1))
        }
        if behind {
            for j in 0..<84{
                let u=Float(j)/84, l=side(u), r=side(u+1.0/84)
                let fillColor=gold*(0.19+0.23*pow(u,3)+0.071*cos(u*27))
                let v=[base+l,base+r,base+P(-l.x,l.y),base+P(-r.x,r.y)]
                for i in [0,1,2,2,1,3]{fill(v[i],fillColor,0.45*a)}
            }
            flare(base-P(0,h*0.58),P(512,409),gold*(a*0.26))
            for i in 0...2 {circle(base,half+Float(i)*18,42+Float(i)*5,3,gold*a)}
            return
        }
        let crown=base-P(0,h)
        circle(crown-P(0,20),26,29,6,gold*a)
        star(crown,32,a,silk)
        for dir:Float in [-1,1] {
            for j in 0..<70 {
                let x=side(Float(j)/70),y=side(Float(j+1)/70)
                let start=base+x*P(dir,1),end=base+y*P(dir,1)
                let n=simd_normalize(end-start)
                blade(start-n*7,end+n*7,14,gold*(0.44*a))
                blade(start-n*4,end+n*4,3.6,silk*a)
                let z=P(12*dir,0)
                blade(start-z-n*5,end-z+n*5,1.5,gold*a)
            }
        }
        for u:Float in [0.117,0.16,0.237,0.868,0.943,1]{
            let v=side(u)
            arc(base+P(0,v.y),v.x,24,0,.pi,3.7,gold*(a*1.24),0)
            arc(base+P(0,v.y+5),v.x,24,0,.pi,1.5,silk*a,0)
        }
        for i in 0..<19 {
            let t=Float(i)*0.161+0.124
            let x=base+P(half*0.844*cos(t),-0.096*h+24*sin(t))
            star(x,8+2*cos(t*4),a,silk,0.785)
        }
        for d in [age,dt] where d>0 && d<22 {
            let r=half+10*d
            arc(base-P(0,90),r,403+6*d,-1.1,1.32,6,gold*(1-d/22),0.04)
        }
    }
    mutating func night(_ m:Act,_ behind:Bool) {
        let f=m.f, a=m.g(962,990,1061,1096)
        if a<=0{return}
        let t=(f-992)*0.061
        if behind {
            for i in 0...135{
                let seed=i*23
                let p=P(53+1554*random(seed),113+561*random(seed+2)-43*sin(t+Float(i)))
                let power=0.49+0.48*sin(t*2.1+Float(i))
                let tint=i%3==0 ? violet:cold
                star(p,2+18*pow(random(seed+9),6),a*power,tint,t*0.43)
            }
            for i in 0..<3 {
                let q=P(843,468),r=Float(i)*48+385
                let phase=t*1.7+Float(i)*2.094
                let h=Float(213-i*32),s=Float(i-1)*0.87
                let c=i==0 ? C(1,0.32,0.68):(i==1 ? cold:violet)
                arc(q,r,h,phase-2.58,2.58,16,c*(a*0.44),s)
                arc(q,r,h,phase-2.3,2.31,2,c*a,s)
                star(q+P(r*cos(phase)+s*h*sin(phase),h*sin(phase)),34,a,c,phase)
            }
        } else {
            for (j,key) in [Float(1015),1040,1060].enumerated(){
                let t=(f-key+16)/16
                if t<0 || t>1.55{continue}
                let target=Act.beats[11+j].point
                let c=Act.colors[Act.beats[11+j].hue]
                let from=P([1340,1190,844][j],[207,656,127][j])
                let ctrl=P([907,919,563][j],[129,303,344][j])
                let s=min(t,1),b=(1-s)*(1-s)
                let pos=from*b+ctrl*(2*s*(1-s))+target*s*s
                let power=a*min(1,t*3,max(0,(1.55-t)*1.81))
                let bend=from+(ctrl-from)*s
                ribbon(from,bend,pos,21,c,power*0.38)
                ribbon(from,bend,pos,2.7,c,power*1.3)
                star(pos,35,power,c,t)
            }
        }
    }
    mutating func finishing(_ k:[V],_ behind:Bool){
        let m=Act(k[10].x), f=m.f
        if f>=1256{return}
        if f<575 {
            let e=m.g(478,496,535,554)
            if behind && e>0 {
                for d:Float in [-1,1] {
                    let z=Jab.smooth(483,522,f)
                    let q=P(286+580*z,461+d*(110+44*sin(z*4)))
                    for j in 0...8{
                        let h=Float(j)*5
                        let x=P(106+h,680-h*1.4)
                        let y=P(290,442+d*251+h*2)
                        ribbon(x,y,q+P(0,h),j==2 ? 23:1.83,d<0 ? violet:cold,e*(0.31+0.38*sin(h)))
                    }
                }
            }
        }
        if f>=677 && f<=760 {seal(m,behind)}
        if f>863 && f<964 {bell(m,behind)}
        if f>962 && f<1096{night(m,behind)}
        if f>1090 {dragon(m,behind)}
        if behind{return}
        // Synced scratch wakes: one curve per digit of the striking paw.
        for (j,b) in Act.beats.enumerated() {
            let t=m.clock-Act.times[j]
            if t < -16 || t>37 {continue}
            let col=Act.colors[b.hue], q=b.point
            let a=axis(b.angle), n=ortho(a)
            if j != 6 && j != 10 {
                let strike=Jab.smooth(-14,-1,t)*(1-Jab.smooth(0,Float(b.hold)+8,t))
                let reach=Jab.smooth(-12,0,t)
                let side:Float=j%2==0 ? -1:1
                let bend:Float=j==7 ? -97:(j==14 ? 113:side*68)
                var end=q
                if t<0 && j>=2 {
                    let left=j==2 || j==14
                    let claw=k[left ? 7:8]
                    let x:Float=left ? 650:964
                    let tip=P(x+claw.x,677-claw.y)+axis(claw.z)*(left ? Float(62):-61)
                    end=tip+(q-tip)*Jab.smooth(-3,0,t)
                } else if t<0 {end=q-a*(164*(1-reach))}
                if j==7 {
                    let lift=Jab.smooth(-10,4,t)
                    let start=P(984,696), h=P(694,691), dest=P(831-83*lift,686-254*lift)
                    ribbon(start,h,dest,29,jade,0.56*strike)
                    ribbon(start,h,dest,5,pearl,strike*1.26)
                    arc(P(896,518),188,178,0.81,2.81*lift,4,jade*strike,-0.37)
                }
                for i in -1...1{
                    let h=Float(i)
                    let start=q-a*(155+53*b.power+20*h)+n*(bend+35*h)
                    let mid=q-a*119-n*(bend*0.74-26*h)
                    let dest=end+n*12*h+a*max(0,t-Float(b.hold))*6
                    ribbon(start,mid,dest,13,col,strike*0.38)
                    ribbon(start,mid,dest,3.8,col,strike*1.07)
                    ribbon(start,mid,dest,1.23,C(repeating:0.93),strike)
                }
            }
            if t<0 {continue}
            let u=t/(18+11*b.power)
            let flame=b.power*exp(-0.19*t)
            flare(q,P(190,126),col*(flame*0.72))
            flare(q,P(42,39),C(repeating:1.35)*flame)
            star(q,91*b.power,flame,silk,b.angle-0.41)
            if u<1 {
                let rad=(39+181*sqrt(u))*b.power
                for d:Float in [-1,1]{
                    let angle=b.angle+d*(0.23+u*0.43)
                    arc(q,rad,rad*0.8,angle,2.54*d,6.8*(1-u),col*(1.48*(1-u)),0.31*d)
                    arc(q,rad+9,rad*0.8+5,angle,1.89*d,2.1,silk*(1-u),0.31*d)
                }
            }
            for i in 0..<Int(41*b.power+9) {
                let seed=i+j*193
                let age=t-random(seed+23)*4
                let ttl=9+22*random(seed+14)
                if age<0 || age>ttl{continue}
                let frac=age/ttl
                let velocity=axis(b.angle+(random(seed)-0.5)*(i%3==0 ? 6.28:2.42))*(8+21*random(seed+9))*b.power
                let pos=q+velocity*(1+age*(1-0.48*frac))+P(0,0.26*age*age)
                let dir=velocity*(1-0.78*frac)+P(0,0.52*age)
                let lum=(1-frac)*b.power
                streak(pos-dir*(0.65+1.49*random(seed+3)),pos,1.7+3*random(seed+7),col,lum)
                if i%7==0 {star(pos,9,lum,col,frac)}
            }
        }
        // Delay ground contact until after the air strike. The opposing
        // side gets a second, softer splash when the back foot catches up.
        for (i,key) in [553,565,661,668,740,747,856,858,964,1024,1069,1193,1209].enumerated(){
            let dt=m.clock-Float(Act.time(key))
            if dt<0 || dt>=19{continue}
            let x:[Float]=[821,990,833,613,818,1245,821,416,966,1045,788,630,1215]
            let c=key<590 ? violet:(key<680 ? cold:(key<770 ? gold:(key<970 ? jade:(key<1100 ? violet:gold))))
            scuff(P(x[i],698),dt,i%2==0 ? -1:1,c,0.74)
        }
    }
}
