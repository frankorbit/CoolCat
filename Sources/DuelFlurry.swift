import Foundation
import simd

extension Effects {
    // Project a point on the painted toe. Old positions belong to actual
    // animation samples. On hit-stop only the wake moves beyond the toe.
    func tip(_ f:Float,_ j:Int)->P {
        let onset=Float(Jab.beats[j])
        if f>onset && j != 2{
            let t=f-onset
            let velocity=[P(13,-1),P(13,4),P(10,-21)][j]
            return tip(onset,j)+t*velocity+P(-0.78*t*t,0.29*t*t)
        }
        let k=Jab.score(Double(f)/60)
        if j==1{return P(461+k[17].x,681-k[17].y)+axis(k[24].x)*58}
        return P(650+k[7].x,679-k[7].y)+axis(k[7].z)*66
    }
    mutating func stream(_ f:Float,_ j:Int,_ tint:C,_ power:Float){
        var path=[P]()
        let duration:Float=j==1 ? 7:9
        let count=32
        for i in 0...count { path.append(tip(f-duration*Float(count-i)/Float(count),j)) }
        for lane in -1...1{
            let hue=lane==0 ? hot:tint
            var last=P(),side=P(),prev=C()
            for i in 0...count{
                let u=Float(i)/Float(count)
                let axis=simd_normalize(path[min(count,i+1)]-path[max(0,i-1)]+P(0.0001,0))
                let n=P(-axis.y,axis.x)
                let curve=sin(.pi*u)
                let offset=Float(lane)*(8+9*u)+curve*(j==1 ? -30:12)
                let p=path[i]+n*offset
                let intensity=power*pow(max(0,curve),0.62)*(0.32+u)
                let color=hue*(intensity*1.65)
                let radius=n*(0.4+max(0,curve)*(j==2 ? 7:4.3))
                if i>0{
                    for a:Float in [-1,1]{
                        let b=last+side*a, c=p+radius*a
                        v(last,prev);v(b,.zero);v(p,color)
                        v(b,.zero);v(c,.zero);v(p,color)
                    }
                }
                last=p;side=radius;prev=color
            }
        }
        flare(path[count-4],P(72,37),tint*power*0.34)
    }
    mutating func combo(_ k:[V]){
        let f=k[10].x
        let amber=C(1,0.57,0.046), cherry=C(1,0.067,0.205)
        scuff(P(205,693),f-151,-1,warm,0.72)
        scuff(P(838,695),f-177,-1,warm,0.45)
        scuff(P(325,689),f-207,-1,amber,0.88)
        scuff(P(783,692),f-241,1,amber,0.42)
        if f>=203 { vaultFX(k) }
        if f>=198 && f<220 {
            // Sparks gather at the planted paw during the held breath.
            let u=(f-198)/22
            let strength=sin(.pi*u)
            let toe=P(557,687)
            flare(toe,P(98,24),amber*strength*0.42)
            for i in 0..<14 {
                let a=axis(-.pi*random(i+211))
                let s=max(0,1-u*1.47+0.38*random(i+245))
                let pos=toe+a*P(116,81)*s
                streak(pos+a*15,pos,1.7,amber,strength*0.86)
            }
        }
        for j in 0...1{
            let d=f-Float(Jab.beats[j])
            if d < -10 || d>39 {continue}
            let center=[P(892,601),P(891,570),P(918,584)][j]
            let tint=[warm,cherry,amber][j]
            let amp=Jab.smooth(-10,-3,d)*(1-Jab.smooth(0,j==2 ? 10:6,d))
            if amp>0{stream(f,j,tint,amp)}
            if d<0{continue}
            let scale:Float=[0.69,0.87,1.13][j]
            let decay=exp(-d*(j==2 ? 0.29:0.42))
            let ring=1-Jab.smooth(1,12*scale,d)
            let w=(1-exp(-(d+1)*0.155))*scale
            let angle:Float=[-0.05,0.41,-0.98][j]
            if d<14{
                flare(center,P(140,110)*scale,tint*(0.52*decay))
                flare(center,P(44,46)*scale,hot*(0.83*decay))
                let line=axis(angle)
                blade(center-line*210*scale,center+line*233*scale,5,hot*decay*2.1)
                let n=[9,11,15][j]
                for i in 0..<n{
                    let dir=axis(angle+Float(i)*2*Float.pi/Float(n)+0.28*random(i+90))
                    let reach=(58+111*random(i+90))*scale*(0.7+w)
                    let end=dir*P(1,dir.y>0 ? 0.62:1)*reach
                    streak(center+end*0.01*d*d,center+end,7+11*random(i+9),tint,decay*1.18,0.18)
                }
                if j==0{
                    for t:Float in [-1.38,1.83] {
                        arc(center+P(d*5,0),16+60*w,28+124*w,t,2.42,4.2,hot*(1.59*ring),0.05)
                    }
                }else if j==1{
                    for i in 0...2{
                        let t=Float(i)*2.094+0.14*d
                        let q=center+P(d*5,d*1.8)
                        arc(q,24+100*w,22+81*w,t,1.83,12,cherry*(1.5*ring),0.54)
                        arc(q,24+100*w,22+81*w,t+0.33,1.42,3.4,hot*(1.6*ring),0.54)
                    }
                }else{
                    let q=center+P(4*d,-5*d)
                    for t:Float in [0.06,3.28]{
                        arc(q,23+118*w,21+97*w,t,2.82,15,warm*(1.12*ring),0.65)
                        arc(q,23+118*w,21+97*w,t,2.81,5.8,hot*(1.5*ring),0.65)
                        arc(q,43+129*w,32+108*w,t+0.33,2.3,2.8,amber*(1.36*ring),0.62)
                    }
                    let floor=P(900,703)
                    arc(floor,20+233*w,5+20*w,0,6.28,3.5,amber*ring*0.72,0.32)
                    flare(floor,P(300,27),warm*ring*0.34)
                }
            }
            let n=[20,27,53][j]
            for i in 0..<n{
                let r=141*j+i
                let age=d-3.5*random(r+2)
                let life=(9+random(r+95)*24)*scale
                if age<0 || age>=life{continue}
                let u=age/life
                let dir=axis(angle+(random(r+148)-0.5)*(i%4==0 ? 6.28:3.56))
                let vel=dir*(8+random(r+179)*16)*scale+P(1,-3)
                let point=center+vel*(1.7+age*(1-u*0.42))+P(0,0.28*age*age)
                let strength=(1-u*u)*(1-Jab.smooth(684,713,point.y))
                let tail=vel*(1-0.84*u)+P(0,0.56*age)
                streak(point-tail*(0.81+random(r+321)),point,2+random(r+240)*2.46,tint,strength*1.14,0.72)
                if i%5==0{flare(point,P(16,12),tint*strength*0.39)}
            }
        }
    }
}
