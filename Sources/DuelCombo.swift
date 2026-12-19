import Foundation
import simd

extension Jab {
    static let beats=[165,184,219]
    static let stops=[2,3,0]
    struct Combo {
        var f:Float
        func gate(_ a:Float,_ b:Float,_ c:Float,_ d:Float)->Float {
            Jab.smooth(a,b,f)*(1-Jab.smooth(c,d,f))
        }
        func arc(_ a:Float,_ b:Float,_ c:Float)->Float {gate(a,b,b,c)}
        var blend:Float{Jab.smooth(133,145,f)}
        var jab:Float{gate(144,158,159,170)}
        var cross:Float{gate(162,175,177,193)}
        var coil:Float{gate(178,192,195,206)}
        var end:Float{gate(193,207,210,237)}
        var rise:Float{arc(201,212,226)}
        var first:Float{gate(157.8,163,164,174)}
        var second:Float{gate(174.8,182,184,205)}
        var third:Float{gate(206.45,212.6,220,245)}
        var land:Float{arc(220,232,252)}
        var travel:Float{gate(151,172,219,257)}
        var farX:Float {
            -76*gate(110,132,146,157)+192*gate(147.7,160.6,160.6,170)
            + 97*gate(161,170,183,196)+32*gate(184,195,197,207)
            + 216*gate(197,209,209,224)+102*gate(214,226,232,254)
        }
        var farY:Float {
            38*gate(144,153,161,170)+25*gate(149,158,160,167)
            + 24*arc(181,190,198)+34*gate(193,204,219,229)
            + 73*gate(201,212,213,225)+26*arc(231,242,256)
        }
        var near:V {
            let shift=gate(141,152,241,258)
            let swing=gate(164,177,177,188)
            let height=gate(161,174,175,186)
            let x=91*shift+295*swing-24*arc(157,163,169)
            let y=21*arc(140,146,153)+91*height+12*arc(169,174,179)+24*arc(240,249,259)
            let curl:Float = -0.18*arc(160,170,177)+0.095*arc(171,178,186)
            return V(x,y,curl,gate(154,155.6,187,189))
        }
        var rear:V{
            let x=63*gate(161,173,218,234)
            let y=22*arc(160,167,174)+21*arc(217,225,235)
            let z=62*gate(152,160,236,254)
            let w=16*arc(151,156,161)+18*arc(235,244,255)
            return V(x,y,z,w)
        }
        var step:V{
            let x=24*gate(170,180,206,233)
            let y=14*arc(169,175,181)+29*arc(204,215,235)
            return V(near.x,near.y,x,y)
        }
        func body(_ k: inout [V], _ a:Float) {
            let b=blend
            if b<=0{return}
            let l=sin(2*a)*0.85+0.15*sin(4*a), r=sin(a+0.38*sin(2*a))
            func put(_ i:Int,_ v:V){k[i]+=b*(v-k[i])}
            let prime=arc(129,143,155)
            let base=gate(145,155,225,253)
            let follow=gate(157,169,175,190)
            let brake=arc(215,228,245)
            let reset=arc(247,262,284)
            let stretch=gate(186,196,200,215)
            let push=gate(211,225,247,277)
            let stagger=gate(158,166,183,203)
            let read=gate(134,150,157,166)
            let feint=gate(187,200,205,215)
            let sx:Float=72*base-38*prime+61*jab+106*cross-35*coil+94*end+15*brake
            let sy:Float=22*prime-28*jab-13*follow-24*cross+26*coil-25*end-28*rise+14*brake-4*l
            let hipX:Float=88*travel-31*prime+44*jab+38*cross-24*coil+51*end
            let hipY:Float=12*prime-17*jab-14*cross+26*coil-24*end-10*rise+9*brake-4*l
            put(0,V(sx,sy,hipX,hipY))
            let hx:Float=47*base-22*prime+50*jab+74*cross-32*coil+60*end-10*reset
            let hy:Float=11*prime-51*jab-24*follow-40*cross+16*coil-31*end-44*rise+12*brake-5*l
            let tilt:Float=0.06*prime-0.04*jab+0.12*cross+0.11*coil-0.104*rise+0.067*brake
            put(2,V(hx,hy,tilt,0.083*jab-0.143*cross+0.112*end))
            // The first strike checks the muzzle. The second pushes down,
            // the third lifts the chin before the chest and hindquarters follow.
            let body1=gate(159,167,167,179), body2=gate(177,185,188,208)
            let body3=gate(209,222,225,250)
            let sh:Float = -9*read+23*body1+32*body2+51*body3+11*push
            let sv:Float = 6*read-9*body1+14*body2-34*body3+33*land-4*r
            put(1,V(sh,sv,13*stagger+24*push,7*body2-14*body3+16*land-5*r))
            let ax:Float = -10*read+32*first+8*stagger+44*second+16*feint+81*third+24*push-7*reset
            let ay:Float = 7*read-16*first+15*second-7*feint-63*third+18*land-7*reset-4*r
            let az:Float = 0.081*first-0.142*second+0.24*third-0.14*land+0.046*reset
            put(3,V(ax,ay,az,0.12*first-0.138*second+0.19*third-0.065*land))
            let ear=arc(215,226,241)
            let xl:Float = -0.16*prime-0.22*jab-0.32*cross-0.28*coil-0.26*end+0.12*brake
            let xr:Float=0.15*jab-0.15*cross+0.16*stretch+0.22*rise-0.13*reset
            let sl:Float = -0.17*first+0.19*second-0.25*third+0.16*land
            let sr:Float=0.22*first+0.21*second+0.22*third-0.16*ear+0.13*arc(256,274,292)
            put(4,V(xl,xr,sl,sr))
            let squint:Float=0.85*gate(156,158,162,171)+gate(173,175,183,194)+gate(205,207,225,240)
            let focus:Float=0.16*prime+0.15*base+0.16*coil+0.06*cross
            put(5,V(gate(242,248,250,260),squint+0.28*arc(237,242,252),focus,0.13*read+0.22*feint+0.12*push))
            put(6,V(3*base,4*jab-3*cross+5*rise,-3*read+3*stagger,4*read-2*feint))
            let rot:Float=0.14*prime-0.123*jab+0.16*coil-0.31*rise
            put(7,V(farX,farY,rot*min(1,farY/22),arc(168,171,177)+arc(225,229,236)))
            let sx2:Float = -44*gate(116,130,145,156)+34*gate(160,168,176,187)+64*gate(178,189,246,264)
            let sy2:Float=17*arc(142,149,157)+21*arc(158,164,170)+23*arc(174,182,192)+47*arc(208,219,231)+19*arc(244,255,267)
            put(8,V(sx2,sy2,-0.19*third+0.11*second*min(1,sy2/20),arc(228,232,240)))
            put(9,V(0.62*prime+0.83*jab+cross+0.82*coil+end,body1+body2+body3,l,r))
            k[10].z += b*(0.58*prime+0.70*coil+0.25*end-0.25*brake-k[10].z)
        }
        var compression:Float{gate(157,158,159,162)+gate(174,175,176,179)+gate(206,207,208,212)}
    }
}
