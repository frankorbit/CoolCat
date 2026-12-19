import Foundation
import simd

extension Jab {
    struct Vault {
        let f:Float
        // Piecewise cubic Hermite. Each knot stores the position and velocity
        // in mat pixels/frame, so planted toes can have zero velocity while
        // the thorax is still accelerating.
        func curve(_ keys:(Float,Float,Float)...) -> Float {
            var a=keys[0]
            if f<=a.0 {return a.1}
            for b in keys.dropFirst(){
                if f<=b.0 {
                    let dt=b.0-a.0, u=(f-a.0)/dt
                    return a.1 + (b.1-a.1)*u*u*(3-2*u) + dt*u*(1-u)*((1-u)*a.2-u*b.2)
                }
                a=b
            }
            return a.1
        }
        func g(_ a:Float,_ b:Float,_ c:Float,_ d:Float) -> Float{
            Jab.smooth(a,b,f)*(1-Jab.smooth(c,d,f))
        }
        var blend:Float{g(193,205,320,351)}
        var set:Float{g(194,211,212,222)}
        var whip:Float{g(214,226,228,239)}
        var tuck:Float{g(222,235,236,247)}
        var reach:Float{g(235,247,248,257)}
        var absorb:Float{g(250,258,259,271)}
        var spring:Float{g(258,272,273,294)}
        var shoulder:Float{curve((192,0,0),(211,-23,0),(223,94,17),(236,208,0),(251,51,-17),(258,-25,0),(271,10,0),(288,-4,0),(307,0,0))}
        var hip:Float{curve((192,0,0),(212,-25,0),(223,51,19),(236,182,0),(248,42,-19),(254,-26,0),(267,10,0),(282,-4,0),(304,0,0))}
        var chestX:Float{curve((192,25,0),(210,10,0),(219,52,8),(226,123,8),(239,173,0),(250,132,-4),(262,101,-1),(274,87,-2),(286,46,-3),(305,-10,0),(327,0,0))}
        var hipX:Float{curve((192,10,0),(211,-13,0),(222,12,4),(239,68,1),(249,75,0),(261,68,-1),(281,43,-2),(303,-3,0),(324,0,0))}
        var yaw:Float{g(218,235,238,254)}
        // Independent trajectories for the two hind paws, in far/near order.
        var hind:V{
            let farX=curve((221,0,0),(226,3,4),(236,67,5),(246,99,1),(250,103,0),(278,103,0),(292,0,0))
            let farY=curve((221,0,0),(226,68,21),(236,166,0),(246,69,-19),(250,0,0),(277,0,0),(284,24,0),(293,0,0))
            let nearX=curve((223,0,0),(228,-17,0),(235,20,5),(244,53,4),(248,61,0),(266,61,0),(280,0,0))
            let nearY=curve((223,0,0),(227,60,22),(236,165,0),(244,65,-23),(248,0,0),(265,0,0),(272,21,0),(281,0,0))
            return V(farX,farY,nearX,nearY)
        }
        var near:V{
            let x=curve((216,24,0),(222,69,6),(234,137,3),(242,164,3),(246,162,0),(252,112,0),(270,112,0),(285,34,0),(299,34,0),(310,0,0))
            let y=curve((216,0,0),(223,104,22),(235,225,0),(247,63,-17),(252,0,0),(269,0,0),(276,25,0),(286,0,0),(298,0,0),(304,12,0),(311,0,0))
            return V(x,y,-0.18*whip-0.24*tuck-0.11*reach,g(252,254,256,260))
        }
        var far:V{
            let x=curve((213,64,0),(218,66,2),(225,151,14),(236,239,0),(246,171,-13),(255,94,0),(260,101,0),(282,101,0),(299,0,0))
            let y=curve((213,0,0),(220,85,19),(233,211,0),(247,103,-16),(255,0,0),(281,0,0),(289,27,0),(300,0,0))
            return V(x,y,-0.27*whip-0.39*tuck+0.19*reach,g(255,257,258,263))
        }
        func pose(_ k:inout [V]) {
            if blend==0{return}
            let b=blend, breath=k[9].w*(1-g(196,214,269,305))
            func setPose(_ i:Int,_ v:V){ k[i]+=b*(v-k[i]) }
            let noseX=curve((192,44,0),(209,12,0),(218,30,6),(221,62,15),(229,179,9),(237,211,0),(250,142,-5),(261,91,-1),(271,84,-2),(288,23,-3),(303,-17,0),(331,0,0))
            let noseY=curve((192,-13,0),(210,-17,0),(219,25,12),(225,115,14),(235,178,0),(251,46,-15),(260,-20,0),(273,14,0),(293,-6,0),(318,0,0))
            let pitch:Float = -0.055*set+0.12*whip-0.135*tuck-0.094*reach-0.09*absorb+0.077*spring
            let swivel:Float = -0.095*set+0.13*whip-0.24*yaw-0.12*reach+0.074*spring
            setPose(1,V(chestX,-shoulder-4*breath,hipX,-hip-5*breath))
            setPose(3,V(noseX,-noseY-4*breath,pitch,swivel))
            k[4].z+=b*(0.1*set+0.33*whip+0.16*tuck-0.16*reach+0.22*absorb-0.11*spring-k[4].z)
            k[4].w+=b*(0.18*set+0.32*whip+0.27*tuck-0.12*reach+0.24*absorb-0.14*spring+0.16*g(285,295,296,308)-k[4].w)
            k[5].y+=b*(0.29*g(216,221,221,229)+0.63*g(253,257,257,262)+g(301,305,306,313)-k[5].y)
            k[5].w+=b*(0.24*set+0.12*whip+0.065*tuck+0.23*reach+0.24*absorb+0.21*spring-k[5].w)
            k[5].x *= 1-b
            k[5].z+=0.14*g(223,232,236,250)
            k[6].y-=8*g(216,230,238,255)
            k[6].z+=b*(-4*set-3*whip-4*tuck-4*spring-k[6].z)
            k[6].w+=b*(-3*set+6*whip+8*tuck+4*reach-k[6].w)
            setPose(8,far)
            k[9].y+=b*(0.72*set+0.46*whip+0.58*tuck+0.64*absorb-k[9].y)
            // Whiff carries the striking arm upward, then back. No impact hold.
            k[7].x+=9*g(216,221,222,232)
            k[7].y+=41*g(216,225,225,239)
            k[7].z-=0.19*g(218,225,226,234)
            k[2].z-=0.095*g(219,231,232,247)
        }
        func finish(_ k:inout [V]){
            let b=blend
            k[17].z+=b*(near.x-k[17].z); k[17].w+=b*(near.y-k[17].w)
            k[20] *= 1-b
            k[25].w *= 1-b
            k[26].x *= 1-b
            let lag=curve((195,0,0),(214,-0.24,0),(228,0.31,0),(241,0.03,-0.06),(251,-0.51,0),(263,-0.26,0.04),(276,0.13,0),(294,-0.095,0),(323,0,0))
            let flick:Float=0.34*set-0.55*whip-0.37*tuck+0.49*reach+0.32*absorb-0.24*spring
            k.append(hind) // 30
            k.append(V(near.z,near.w,yaw,b))
            k.append(V(lag,flick,whip,tuck))
            k.append(V(set,reach,absorb,spring))
            k.append(V(g(211,221,225,242),g(242,249,252,265),g(203,214,216,225),0))
            if f>200 {
                let track=g(208,230,247,283),zoom=0.023*g(204,217,221,235)
                let bump:Float=f<248 ? 0:exp(-(f-248)*0.23)*sin((f-248)*0.92)
                let lens=V(1+zoom+0.017*track,-24*track-9*g(224,242,262,305),19*track+3*bump,0)
                k[18]+=(lens-k[18])*Jab.smooth(200,211,f)
            }
        }
    }
}
