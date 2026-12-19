import Foundation
import simd

extension Jab {
    struct Step {
        let f:Float
        var path:Vault{Vault(f:f)}
        func g(_ a:Float,_ b:Float,_ c:Float,_ d:Float)->Float{path.g(a,b,c,d)}
        func bump(_ a:Float,_ b:Float,_ c:Float)->Float{g(a,b,b,c)}
        var blend:Float{g(346,358,501,535)}
        var first:Float{g(363,375,376,384)}
        var second:Float{g(388,399,400,410)}
        var third:Float{g(428,438,441,451)}
        var exit:Float{g(452,460,464,474)}
        var press:Float{bump(350,361,369)}
        var coil:Float{bump(377,386,394)}
        var set:Float{bump(405,415,426)}
        var spring:Float{bump(441,450,458)}
        var load:Float{bump(468,476,487)}
        var ready:Float{g(476,489,491,517)}
        var lure:Float{g(349,360,363,370)}
        var edge:Float{g(405,417,422,434)}
        var pivot:Float{g(369,379,384,395)}
        var turn:Float{g(432,442,451,464)}
        var read:Float{g(352,366,372,392)}
        var swipe:Float{g(363,375,376,391)}
        var low:Float{g(387,401,404,420)}
        var last:Float{g(426,440,442,463)}
        var stop:Float{bump(444,457,473)}
        var look:Float{g(464,481,488,513)}
        // Stances are on a staggered line in depth. The pelvis follows
        // through later than the sternum, and the neck counters each turn.
        var plane:V {
            let a=Jab.smooth(369,379,f),b=Jab.smooth(391,406,f)
            let c=Jab.smooth(432,445,f),d=Jab.smooth(455,471,f)
            let far=a-b, mid=b-c, near=c-d
            return V(-108*far-12*mid-91*near,-71*far-30*mid+45*near,
                     1-0.193*far-0.083*mid-0.03*near,1-0.157*far-0.065*mid+0.072*near)
        }
        func project(_ x:Float,_ y:Float)->SIMD2<Float> {
            let p=plane
            return SIMD2(410+p.x+(x-410)*p.z,698+p.y+(y-698)*p.w)
        }
        // A planted foot keeps the same floor coordinate. Transfers start
        // before the center crosses and finish one paw at a time.
        struct Foot {
            var x:Float=0, h:Float=0
            mutating func step(_ t:Float,_ a:Float,_ b:Float,_ dst:Float,_ lift:Float,_ peak:Float=0.5,_ fold:Float=0){
                if t<a{return}
                if t>=b{x=dst;h=0;return}
                let u=(t-a)/(b-a)
                x+=(dst-x)*Jab.smooth(0,1,u)
                let arc=u<peak ? u/peak:(1-u)/(1-peak)
                h=lift*arc*(2-arc)
                if u>peak { h *= 1-fold*(1-arc) }
            }
        }
        func foot(_ i:Int)->Foot{
            var v=Foot()
            switch i {
            case 0: // far front
                v.x = -72
                v.step(f,350,362,23,31)
                v.step(f,363,384,-83,99,0.53)
                v.step(f,388,410,12,173,0.49)
                v.step(f,428,449,-99,42)
                v.step(f,452,471,29,83)
                v.step(f,486,500,0,16)
            case 1: // near front crosses the leading wrist, then takes weight
                v.x = -49
                v.step(f,347,357,-12,18)
                v.step(f,362,380,58,84,0.52)
                v.step(f,389,407,56,153,0.59)
                v.step(f,414,425,112,30)
                v.step(f,429,445,38,38)
                v.step(f,453,474,65,76)
                v.step(f,478,494,0,22)
            case 2:
                v.x = -35
                v.step(f,349,361,2,23)
                v.step(f,367,379,-9,48)
                v.step(f,391,412,-26,87,0.42,0.57)
                v.step(f,432,447,4,32)
                v.step(f,455,475,-9,55,0.57)
                v.step(f,483,497,0,18)
            default:
                v.x = -45
                v.step(f,344,354,0,21)
                v.step(f,366,382,38,67)
                v.step(f,390,409,-12,115,0.46)
                v.step(f,431,446,9,51)
                v.step(f,454,473,41,60)
                v.step(f,490,504,0,18)
            }
            return v
        }
        // Read one ankle in stage coordinates for ripples and trails.
        func tip(_ i:Int)->SIMD2<Float>{
            let v=foot(i)
            let x:[Float]=[680,475,235,380],y:[Float]=[697,703,698,692]
            return project(x[i]+v.x,y[i]-v.h)
        }
        var run:V{
            let x:Float=19*lure-51*first-18*pivot+60*second+38*edge-49*third-19*turn+59*exit+18*load-9*ready
            let y:Float=24*press-63*first+22*coil-146*second+17*set-9*third+23*spring-64*exit+19*load-8*ready
            let dx:Float=12*press-14*first+18*pivot-23*second+12*set+17*third-12*turn-22*exit+22*load
            let dy:Float=10*press-46*first+16*coil-104*second+22*set-25*third+13*spring-48*exit+12*load-5*ready
            return V(x,y,dx,dy)
        }
        var head:V{
            let x:Float=33*lure-74*first-21*pivot+58*second+46*edge-52*third-26*turn+56*exit+13*load-18*ready
            let y:Float=17*press-58*first+11*coil-141*second+14*set+6*third+17*spring-60*exit+14*load-16*ready
            let tilt:Float=0.07*press-0.16*first+0.14*pivot-0.11*second+0.16*set+0.18*third-0.16*turn+0.09*exit-0.054*ready
            let yaw:Float=0.079*lure-0.23*first+0.17*pivot+0.16*second-0.074*edge-0.19*third+0.2*turn+0.09*exit
            return V(x,y,tilt,yaw)
        }
        var opponent:V{
            let reach:Float = -110+25*read-69*swipe-97*low-65*last+60*stop+87*look+110*Jab.smooth(489,507,f)
            let ret:Float=21*bump(351,365,373)+25*bump(377,388,396)+28*bump(411,424,433)
            let dy:Float = -17*read-44*swipe+14*low-82*last+25*stop-8*look
            let x:Float = -94+16*read-20*swipe-62*low-39*last+34*stop+77*look+94*Jab.smooth(490,507,f)
            return V(reach+ret,dy,x,8*read-22*swipe+7*low-35*last+16*stop-6*look)
        }
        var claw:V{
            let x=path.curve((344,-134,0),(361,-134,0),(366,-86,0),(375,-237,0),(387,-126,0),(393,-145,-7),(401,-283,0),(405,-268,6),(417,-102,0),(427,-109,0),(439,-251,0),(444,-228,12),(457,-54,0),(474,-54,0),(489,0,0))
            let y=path.curve((346,0,0),(360,0,0),(370,111,10),(374,131,0),(381,84,-10),(388,0,0),(392,0,0),(400,47,0),(406,31,0),(416,0,0),(424,0,0),(434,161,17),(438,198,0),(444,133,-20),(456,0,0),(473,0,0),(481,22,0),(490,0,0))
            let w:Float = -0.19*bump(360,366,372)+0.21*swipe-0.11*low+0.31*last
            return V(x,y,w*min(1,y/21),bump(388,390,394)+bump(416,418,421)+bump(456,458,462))
        }
        var fore:V {
            var v=Foot(x:-161)
            v.step(f,363,378,-134,25)
            v.step(f,383,397,-213,32)
            v.step(f,413,425,-108,29)
            v.step(f,429,449,-129,101)
            v.step(f,455,470,-15,25)
            v.step(f,490,503,0,17)
            return V(v.x,v.h,-0.26*last,bump(449,452,455))
        }
        var rear:V {
            var a=Foot(x:-127),b=Foot(x:-103)
            a.step(f,371,386,-88,20)
            a.step(f,391,405,-163,29)
            a.step(f,415,429,-89,19)
            a.step(f,435,450,-124,46)
            a.step(f,456,472,0,27)
            b.step(f,361,374,-82,26)
            b.step(f,380,397,-142,27)
            b.step(f,408,421,-112,26)
            b.step(f,428,445,-99,32)
            b.step(f,465,483,0,21)
            return V(a.x,a.h,b.x,b.h)
        }
        func pose(_ k:inout [V]){
            if blend==0{return}
            func put(_ i:Int,_ v:V){k[i]+=blend*(v-k[i])}
            put(0,run);put(2,head);put(1,opponent);put(8,claw)
            let dx:Float=opponent.x+8+23*swipe+37*low+24*last-13*stop-13*look
            let dy:Float=opponent.y-6*read-9*swipe+4*low+8*last-9*stop-17*look
            put(3,V(dx,dy,0.07*read+0.13*swipe-0.1*low+0.1*last-0.125*stop+0.04*look,-0.09*read+0.13*swipe-0.14*low+0.16*last+0.1*stop))
            let a:Float = -0.23*press-0.24*first+0.18*pivot-0.28*second-0.23*third+0.21*turn-0.19*exit+0.08*ready
            let b:Float=0.17*press-0.14*first+0.23*coil+0.18*second-0.14*edge+0.28*third-0.11*turn+0.23*exit-0.21*load
            let r:Float=0.27*read-0.17*swipe+0.14*low+0.24*last-0.17*stop+0.13*look
            put(4,V(a,b,r,-0.12*read+0.32*swipe+0.18*low+0.33*last+0.15*stop-0.14*look))
            let blink:Float=g(447,450,451,457)+g(491,495,496,502)
            let tense:Float=0.29*read+0.23*swipe+0.32*low+0.29*last+0.16*stop
            put(5,V(blink,0.84*g(449,455,458,468)+g(484,488,489,495),0.23*press+0.12*first+0.18*set+0.24*spring+0.1*ready,tense))
            put(6,V(4*first+3*pivot+5*second+4*third+4*turn,4*press+6*first+7*second-4*third-5*turn,-4*swipe-4*low-4*last,-5*first-6*second+5*turn))
            let toe=foot(0)
            put(7,V(toe.x,toe.h,(0.35*first-0.23*second+0.31*third-0.16*exit)*min(1,toe.h/20),bump(383,385,389)+bump(410,412,417)+bump(449,451,455)+bump(471,474,479)))
            k[9].x+=blend*(0.64*press+0.36*first+0.66*coil+0.58*set+0.49*spring+0.63*load-k[9].x)
            k[9].y+=blend*(0.63*read+0.71*swipe+0.85*low+0.68*last+0.79*stop-k[9].y)
            k[10].z+=blend*(0.74*press-0.31*pivot+0.44*set+0.88*third+0.32*load-k[10].z)
        }
        func finish(_ k:inout [V]){
            let wind=g(347,361,477,516)
            let flare=g(355,369,378,392)+g(386,399,406,419)+g(422,438,447,462)+0.67*g(452,461,469,485)
            k.append(plane)
            k.append(V(wind,flare,0,0))
            let whip:Float = 0.21*press+0.73*first+0.42*pivot-0.07*second+0.28*set+0.13*g(417,426,434,442)+0.45*third+0.58*turn+0.67*exit+0.17*load
            k.append(V(whip,g(365,374,386,397)+g(429,438,464,475),0.29*coil+0.54*set+0.74*spring,blend))
            if blend==0{return}
            func put(_ i:Int,_ v:V){k[i]+=blend*(v-k[i])}
            let v=foot(1),b=foot(2),c=foot(3)
            put(17,V(v.x,v.h,fore.x,fore.y))
            put(23,V(b.x,b.h,c.x,c.h))
            put(24,V((0.25*first-0.12*second+0.28*third-0.14*exit)*min(1,v.h/18),g(353,358,499,504),0,0))
            put(29,V(0.73,0.5,0,0))
            put(30,rear);put(31,V(fore.z,fore.w,0.25*read+0.31*low+0.25*stop,1))
            put(32,V(0.16*read+0.31*swipe-0.22*low+0.34*last-0.29*stop+0.11*look,-0.3*swipe+0.27*low-0.21*last+0.41*stop,swipe+0.63*last,0.26*low))
            put(33,V(read,low,stop,look))
            let z:Float=0.017*press+0.028*first+0.015*second+0.016*third+0.022*exit
            put(18,V(1+z,13*first+20*second+24*third+15*exit,7*first+11*second-8*third,0))
        }
    }
}
