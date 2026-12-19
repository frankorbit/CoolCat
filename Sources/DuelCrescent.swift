import Foundation
import simd

extension Effects {
    // The outer rim passes through the contact point. A second, offset
    // profile carves the concave inner edge and stays open at the tips.
    mutating func crescent(_ f:Float) {
        let age=f-Jab.moonHit, t=Jab.Vault(f:f)
        let energy=t.g(300,307,314,326)
        if energy==0{return}
        let spread=Jab.smooth(305,320,f)
        let start:Float=1.41+1.85*Jab.smooth(311,327,f)
        let end:Float=1.55+1.25*Jab.smooth(300,309,f)+1.61*Jab.smooth(305,316,f)
        let center=P(940-101*spread,460-58*spread)
        let radii=P(258+29*spread,223+9*spread)
        let ice=C(0.30,0.93,1), blue=C(0.028,0.29,1), pearl=C(0.79,1,1)
        var prev=[P](), bright=[C]()
        let widths:[Float]=[-35,-9,-3,0,4,12,22,33,49]
        let shades:[C]=[.zero,blue*0.53,ice*0.8,pearl*1.75,ice*1.34,C(0.105,0.51,1),blue*0.8,C(0.21,0.16,0.56),.zero]
        for j in 0...84 {
            let u=Float(j)/84
            let dir=axis(start+u*(end-start))
            let point=center+radii*dir
            let height=pow(max(0,sin(.pi*u)),0.89)
            let unit=simd_normalize(dir/radii)
            let w=height*(0.46+0.54*Jab.smooth(301,310,f))
            var row=[P](),color=[C]()
            for i in widths.indices {
                row.append(point-unit*widths[i]*w)
                color.append(shades[i]*energy*pow(height,0.28))
                if j==0 || i==0 {continue}
                v(prev[i-1],bright[i-1]);v(prev[i],bright[i]);v(row[i],color[i])
                v(prev[i-1],bright[i-1]);v(row[i-1],color[i-1]);v(row[i],color[i])
            }
            prev=row;bright=color
        }
        for i in 0..<3 {
            let m=Float(i), offset=m==2 ? -49:16+13*m
            let a=start+0.08+0.12*m, span=max(0,end-a-0.06-0.11*m)
            if span>0 {
                arc(center,radii.x+offset,radii.y+offset,a,span,4.5-m,blue*energy*1.68,0)
                arc(center,radii.x+offset,radii.y+offset,a,span,1.9,ice*energy*1.35,0)
            }
        }
        let tip=center+axis(end)*radii
        flare(tip,P(36,39),ice*energy*0.4)
        if age>0 {
            for i in 0..<26 {
                let u=(age-random(i+654)*9)/16
                if u<0 || u>=1 {continue}
                let a=1.72+2.6*random(i+961)+0.91*u
                let q=center+axis(a)*(radii+P(repeating:12+u*67))
                let size=3+random(i+14)*7
                blade(q-axis(a+1.57)*size*2.1,q+axis(a+1.57)*size,size*0.41,ice*energy*(1-u)*1.7)
            }
        }
    }
    mutating func moon(_ k:[V]){
        let f=k[10].x, t=Jab.Vault(f:f)
        let ice=C(0.24,0.91,1), blue=C(0.038,0.43,1), pearl=C(0.82,1,1)
        let charge=k[35].y
        if charge>0{
            let origin=P(1034,689)
            flare(origin,P(147,22),blue*charge*0.64)
            for i in 0...2 {
                let a=(f-272)*0.138+Float(i)*2.094
                arc(origin,92,14,a,1.74,4,ice*charge,0.48)
                arc(origin,124,20,a+0.3,1.17,1.8,cold*charge*1.43,0.48)
            }
            for i in 0..<28{
                let phase=(f-260)/18+random(i+154)
                let u=phase-floor(phase)
                let a=Float.pi*(1.0+0.48*random(i+731))+0.21*u
                let off=P(158,69)*axis(a)
                let q=origin+off*(1-u)+P(0,-11)
                blade(q+off*0.14,q,2.9,ice*charge*sin(.pi*u)*1.35,0.84)
            }
            let glint=t.g(274,280,281,287)
            blade(origin-P(107,-9),origin+P(167,-14),4,pearl*glint*1.6)
            blade(origin-P(4,46),origin+P(4,25),3.5,ice*glint*1.4)
        }
        let slip=t.g(280,291,297,310)
        if slip>0 {
            let base=P(1195+k[1].x,520+k[1].y)
            for j in 0..<16 {
                let m=Float(j)
                let u=sin(m*3.43+f*0.29)
                let p=base+P(14+u*94,-113+16*m)
                let d=P(207+random(j+6)*275,u*10+22)
                let amp=slip*(0.21+random(j+81)*0.39)
                blade(p,p+d,j%4==0 ? 6:2.3,blue*amp*1.7,0.29)
                blade(p,p+d*0.8,1.7,ice*amp,0.28)
            }
            for i in 0...2 {
                let h=Float(i)*9
                ribbon(P(1575,692-h),P(1307,705-h),P(917+k[1].x,686-h),4.7,cold,slip*0.88)
            }
        }
        scuff(P(1503,697),f-282,1,blue,0.97)
        scuff(P(1264,688),f-299,1,cold,0.92)
        scuff(P(1428,697),f-301,1,ice,1.1)
        let sweep=t.g(294,303,307,312)
        if sweep>0 {
            let toe=P(964+k[8].x,677-k[8].y)-axis(k[8].z)*62
            for i in -1...1{
                let z=Float(i)*11
                let dst=toe+P(3*z/5,z)
                ribbon(P(1190,674+z),P(873,692+z),dst,11,blue,sweep*0.6)
                ribbon(P(1190,674+z),P(873,692+z),dst,3.5,ice,sweep*1.24)
            }
        }
        crescent(f)
        let d=f-Jab.moonHit
        if d<0{return}
        let core=P(k[27].x,k[27].y)
        if d<18 {
            let burst=exp(-d*0.48),u=1-exp(-(d+1)*0.19)
            flare(core,P(221,167),blue*burst*0.74)
            flare(core,P(83,76),pearl*burst*1.4)
            for i in 0..<13 {
                let v0=axis(Float(i)*0.483-0.61+random(i+108)*0.14)
                let size:Float=i%3==0 ? 191:95
                let v=v0*(size+random(i+43)*39)*(0.75+0.44*u)
                let end=core+v*P(1,v.y>0 ? 0.57:1)
                streak(core+v*u*u*0.44,end,i%3==0 ? 17:9,i%4==1 ? warm:ice,burst*1.09,0.11)
            }
            let amp=1-Jab.smooth(0,16,d)
            for a:Float in [-1.79,1.39]{
                arc(core,14+126*u,20+151*u,a,2.72,13,blue*amp*1.19,0.36)
                arc(core,14+126*u,20+151*u,a,2.72,3.2,pearl*amp*1.54,0.36)
            }
            let edge=axis(-0.43)
            blade(core-edge*344,core+edge*245,5,pearl*burst*2.8)
            flare(P(732,705),P(327,22),blue*amp*0.48)
        }
        if d<42 {
            for j in 0..<56 {
                let age=d-5*random(j+63)
                let u=age/(13+24*random(j+116))
                if u<0 || u>=1{continue}
                let angle = -2.65+2.86*(random(j+31)-0.5)
                let dir=axis(angle)
                let velocity=dir*(9+random(j+111)*18)
                let p=core+velocity*(1+age*(1-0.45*u))+P(0,0.27*age*age)
                let v=velocity*(1-u)+P(0,0.54*age)
                let color=j%4==0 ? warm:ice
                let strength=(1-u*u)*(1-Jab.smooth(676,706,p.y))
                blade(p-v*1.42,p+v*0.22,2.5+random(j+29)*3.3,color*strength*1.84,0.71)
                if j%6==0 {flare(p,P(15,15),color*strength*0.4)}
            }
        }
        scuff(P(218,697),f-330,-1,warm,0.75)
        scuff(P(606,696),f-335,-1,warm,0.58)
        scuff(P(995,700),f-330,1,cold,0.87)
        scuff(P(799,695),f-333,-1,cold,0.65)
        scuff(P(1356,697),f-340,1,blue,0.43)
    }
}
