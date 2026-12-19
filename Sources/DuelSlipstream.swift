import Foundation
import simd

extension Effects {
    // A short curved wake. Fade both ends, leaving the center line sharp.
    mutating func ribbon(_ start:P,_ control:P,_ end:P,_ w:Float,_ tint:C,_ power:Float) {
        if power<=0{return}
        var last=P(),prev=P(),lum=C()
        for i in 0...36 {
            let u=Float(i)/36, s=1-u
            let pos=start*(s*s)+control*(2*u*s)+end*(u*u)
            let v0=(control-start)*s+(end-control)*u
            let normal=simd_normalize(P(-v0.y,v0.x)+P(0.0001,0))
            let h=pow(max(0,sin(.pi*u)),0.79)
            let edge=normal*(w*h+0.32)
            let col=tint*(power*sqrt(h)*(0.49+u))
            if i>0 {
                for sign:Float in [-1,1]{
                    let a=last+sign*prev,b=pos+sign*edge
                    v(last,lum);v(a,.zero);v(pos,col)
                    v(a,.zero);v(pos,col);v(b,.zero)
                }
            }
            last=pos;prev=edge;lum=col
        }
    }
    mutating func vaultFX(_ k:[V]){
        let f=k[10].x, cue=Jab.Vault(f:f)
        let frost=C(0.29,0.92,1), blue=C(0.045,0.429,1), white=C(0.76,1,1)
        let flash=cue.g(205,212,213,219)
        if flash>0 {
            let eye=P(981+k[3].x-3,566+k[3].y-81*k[3].z)
            flare(eye,P(42,21),blue*flash*0.4)
            blade(eye-P(48,-9),eye+P(46,-9),2.8,white*flash*1.4)
            blade(eye-P(4,18),eye+P(4,18),3.2,frost*flash)
        }
        let swing=cue.g(209,216,221,231)
        if swing>0 {
            if f<=222 {stream(f,2,warm,swing*0.94*(1-Jab.smooth(219,223,f)))}
            let d=f-219, u=Jab.smooth(216,231,f)
            let cut=cue.g(216,221,222,232)
            for j in 0...2 {
                let s=Float(j)
                let root=P(677+18*s+u*248,684-12*s-u*121)
                let ctrl=P(937+18*s-50*u,637-16*s-u*174)
                let tip=P(942-10*s-69*u*u,549-16*d+14*s)
                ribbon(root,ctrl,tip,11,warm,cut*0.54)
                ribbon(root,ctrl,tip,2.9,hot,cut*1.62)
            }
        }
        // Vapor sheds directly from the planted paws.
        scuff(P(1467,695),f-222,-1,blue,1.12)
        scuff(P(1275,691),f-220,-1,cold,0.67)
        scuff(P(1525,696),f-248,1,cold,0.92)
        scuff(P(1266,702),f-252,-1,cold,0.56)
        scuff(P(1030,695),f-255,-1,cold,0.42)
        for (base,t,amp) in [(P(1417,697),Float(221),Float(1)),(P(1504,697),248,0.67),(P(1267,701),252,0.45)] {
            let age=f-t
            if age<0 || age>19 {continue}
            let u=age/19, weight=amp*(1-u)*(1-u)
            let radius=amp*(36+245*(1-exp(-0.18*age)))
            flare(base,P(260,21),blue*weight*0.88)
            for a:Float in [0.18,3.45] {
                arc(base,radius,radius*0.092,a,2.74,5,cold*weight*1.1,0.2)
                arc(base,radius,radius*0.092,a,2.74,2,white*weight*1.6,0.2)
            }
            for i in 0..<19 {
                let sign:Float=i%2==0 ? -1:1
                let v=P(sign*(4+random(i+71)*13),-3-10*random(i+94))*amp
                let pt=base+v*(age+1)+P(0,0.59*age*age)
                if pt.y>699 {continue}
                blade(pt-v*0.72,pt+v*0.35,1.8+random(i+8)*2.3,white*weight*1.6)
            }
        }
        if f<217 || f>259 {return}
        let t=f-222, lift=cue.g(218,225,229,242)
        if lift>0 {
            for j in 0...4 {
                let s=Float(j)
                let cut=Jab.smooth(228,242,f)
                let x:Float=980+s*83
                let base=P(x-38+cut*142,693-s*11-cut*171)
                let tip=P(x+105+s*14+t*5,625-cue.shoulder-s*8)
                let control=P(x+5+cut*115,tip.y+45)
                let strength=lift*(j==2 ? 0.45:0.85)
                ribbon(base,control,tip,14,blue,strength*0.44)
                ribbon(base,control,tip,3.1,frost,strength*1.24)
            }
        }
        let land=cue.g(239,246,248,254)
        if land>0 {
            for j in 1..<4{
                let x=Float(j)*121
                let p=P(1178+x,328+x*0.18+16*(f-245))
                let end=P(1086+x,675-cue.near.y-x*0.09)
                ribbon(p,p+P(-37,184),end,3.1,cold,land*0.91)
            }
        }
        for j in 0..<51 {
            let age=f-219-10*random(j+98)
            let u=age/(13+18*random(j+254))
            if u<=0 || u>=1 {continue}
            let start=P(948+random(j+82)*531,626+random(j+459)*68)
            let velocity=P(4+random(j+40)*8,-6-random(j+137)*17)
            let pos=start+velocity*(age*(1-u*0.43))+P(0,age*age*0.093)
            let power=sin(.pi*u)*(0.69+0.22*cos(age*0.85))
            let v0=velocity*(1-u)
            blade(pos-v0*1.5,pos+v0*0.15,2.9,frost*power*1.8)
            if j%5==0{
                flare(pos,P(14,14),cold*power*0.57)
                blade(pos-P(11,0),pos+P(11,0),2.1,white*power*1.4)
            }
        }
    }
}
