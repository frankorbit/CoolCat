import Foundation
import simd

extension Jab {
    static let moonHit:Float=307
    static let freeze:Float=6
    struct Moon {
        let clock:Float
        var f:Float {clock-min(Jab.freeze,max(0,clock-Jab.moonHit))}
        var path:Vault{ Vault(f:f) }
        var mix:Float{path.g(258,267,408,439)}
        var load:Float{path.g(262,279,281,297)}
        var run:Float{path.g(278,293,296,305)}
        var flight:Float{path.g(294,307,311,324)}
        var hook:Float{path.g(300,309,312,326)}
        var tuck:Float{path.g(303,316,317,327)}
        var land:Float{path.g(320,332,333,349)}
        var watch:Float{path.g(263,280,291,306)}
        var hit:Float{path.g(306,310,312,334)}
        var recoil:Float{path.g(307,315,317,331)}
        var caught:Float{path.g(322,334,335,348)}
        var breath:Float{path.g(340,353,354,374)}
        var reset:Float{path.g(365,386,387,412)}
        var body:V{
            let x=path.curve((258,104,-1),(270,92,0),(280,119,0),(291,29,-11),(299,-53,-11),(307,-126,-8),(316,-156,0),(328,-139,1),(342,-121,1),(360,-75,4),(384,6,0),(402,-6,0),(421,0,0))
            let y=path.curve((258,25,0),(268,11,0),(281,26,0),(290,13,0),(295,20,0),(301,-30,-16),(307,-116,-10),(313,-148,0),(325,-21,17),(331,29,0),(342,-12,0),(356,6,0),(377,-9,0),(393,5,0),(413,0,0))
            let z=path.curve((258,71,-1),(268,62,0),(280,85,0),(296,-6,-8),(307,-73,-6),(321,-149,0),(336,-106,2),(353,-78,2),(373,-5,1),(388,6,0),(410,0,0))
            let w=path.curve((258,18,-3),(266,3,0),(281,29,0),(291,-18,0),(296,-8,0),(305,-66,-12),(315,-132,0),(329,-29,15),(335,21,0),(349,-8,0),(367,6,0),(384,-6,0),(406,0,0))
            return V(x,y,z,w)
        }
        var face:V {
            let x=path.curve((258,96,-2),(269,78,0),(280,99,0),(293,4,-11),(299,-51,-6),(307,-87,-4),(318,-133,0),(333,-125,1),(349,-85,1),(362,-69,3),(382,12,0),(398,-9,0),(424,0,0))
            let y=path.curve((258,19,2),(268,-3,0),(281,23,0),(289,8,0),(296,15,0),(302,-47,-15),(307,-115,-10),(314,-151,0),(326,-28,16),(334,21,0),(347,-15,0),(360,4,0),(381,-10,0),(396,4,0),(422,0,0))
            let pitch:Float = -0.08*load+0.074*run+0.093*flight-0.205*tuck-0.112*land+0.055*breath
            let yaw:Float = -0.13*load-0.08*run+0.152*hook-0.09*land+0.07*reset
            return V(x,y,pitch,yaw)
        }
        var strike:V{
            let x=path.curve((260,101,0),(280,101,0),(290,36,-11),(295,-44,0),(300,-27,0),(304,-106,-32),(307,-193,-13),(310,-211,0),(320,-147,3),(327,-134,0),(342,-134,0),(357,-40,0),(376,-40,0),(391,0,0))
            let h=path.curve((262,0,0),(279,0,0),(285,21,0),(292,0,0),(295,0,0),(301,47,6),(303,54,6),(307,115,24),(312,205,0),(320,105,-17),(327,0,0),(341,0,0),(349,25,0),(358,0,0),(375,0,0),(383,19,0),(392,0,0))
            let r:Float = -0.14*path.g(279,285,285,292)-0.25*path.g(295,301,301,306)+0.31*hook-0.25*path.g(312,320,321,327)
            return V(x,h,r,path.g(306,307,308,312)+path.g(327,329,330,335))
        }
        var paw:V{
            let x=path.curve((259,112,0),(285,112,0),(296,-4,0),(299,-4,0),(307,-93,-8),(314,-167,-5),(324,-161,0),(351,-161,0),(370,-48,0),(388,-48,0),(403,0,0))
            let h=path.curve((259,0,0),(284,0,0),(290,20,0),(296,0,0),(299,0,0),(307,125,17),(313,164,0),(321,37,-17),(324,0,0),(353,0,0),(361,18,0),(370,0,0),(387,0,0),(395,16,0),(404,0,0))
            return V(x,h,-0.12*path.g(284,290,290,296)-0.38*flight+0.29*path.g(313,320,320,324),path.g(324,327,330,336))
        }
        var back:V {
            let x=path.curve((258,103,0),(274,103,0),(289,-30,0),(299,-30,0),(310,-67,-7),(320,-152,0),(331,-127,0),(357,-127,0),(375,0,0))
            let h=path.curve((258,0,0),(273,0,0),(281,24,0),(290,0,0),(299,0,0),(309,104,16),(317,145,0),(331,0,0),(356,0,0),(366,28,0),(376,0,0))
            let z=path.curve((258,61,0),(282,61,0),(297,-34,0),(302,-34,0),(312,-77,-7),(324,-119,0),(334,-103,0),(342,-103,0),(356,-28,0),(375,-28,0),(390,0,0))
            let w=path.curve((258,0,0),(281,0,0),(290,29,0),(298,0,0),(302,0,0),(311,102,13),(317,127,0),(334,0,0),(341,0,0),(349,20,0),(357,0,0),(374,0,0),(382,14,0),(391,0,0))
            return V(x,h,z,w)
        }
        func pose(_ k:inout [V]) {
            if mix==0{return}
            func put(_ i:Int,_ v:V){k[i]+=mix*(v-k[i])}
            put(1,body);put(3,face);put(8,strike)
            let check=path.g(289,298,299,306)
            let drag=path.g(311,321,324,360)
            let step=path.g(337,351,355,372)
            let air=path.g(308,316,317,330)
            let sx:Float=21*watch-15*check-75*recoil-45*drag+13*caught-12*step+10*reset
            let sy:Float=13*watch-13*check-95*air+24*caught-12*breath+6*step
            let hip:Float=14*watch-18*recoil-34*drag-8*step
            let base:Float=7*watch-12*check-33*path.g(309,317,318,327)+19*caught-5*breath
            put(0,V(sx,sy,hip,base))
            let hx:Float=20*watch-17*check-82*hit-44*drag+15*caught-7*step+11*reset
            let hy:Float=6*watch-26*check-58*hit-64*air+19*caught-19*breath+6*step
            put(2,V(hx,hy,0.071*watch-0.07*check-0.29*hit+0.15*caught-0.08*breath,-0.20*hit+0.09*caught))
            let l:Float = -0.17*watch-0.27*hit-0.19*recoil+0.19*caught-0.1*breath
            let r:Float=0.11*watch+0.21*check-0.25*recoil+0.16*path.g(319,327,327,341)-0.12*step
            let sl:Float=0.18*load+0.26*run+0.29*flight-0.22*tuck+0.28*land-0.13*breath
            let sr:Float=0.23*load+0.26*run+0.34*hook-0.16*tuck+0.23*land-0.14*path.g(346,351,354,366)
            put(4,V(l,r,sl,sr))
            let shut=path.g(305.5,307,329,343)+0.56*path.g(341,348,349,358)+path.g(367,372,373,380)
            let squeeze=path.g(327,331,332,339)*0.61+path.g(392,396,397,404)
            put(5,V(shut,squeeze,0.19*watch+0.12*caught,0.29*load+0.25*run+0.15*flight+0.2*land+0.13*breath))
            put(6,V(4*watch+3*breath,3*watch-7*check+4*breath,-5*load-3*flight-4*breath,-3*run+6*flight+3*tuck))
            let fx=path.curve((258,0,0),(276,0,0),(288,33,0),(306,33,0),(315,-114,-5),(329,-72,0),(353,-72,0),(370,0,0))
            let fy=path.curve((258,0,0),(275,0,0),(282,18,0),(289,0,0),(307,0,0),(316,127,0),(329,0,0),(352,0,0),(361,26,0),(371,0,0))
            put(7,V(fx,fy,0.32*recoil-0.19*path.g(317,323,323,329),path.g(329,331,332,335)))
            k[9].x+=mix*(watch*0.47+hit*0.62+recoil*0.41+caught*0.77-k[9].x)
            k[9].y+=mix*(load*0.85+run*0.79+flight*0.84+land*0.83-k[9].y)
            k[10].z+=mix*(0.46*watch-0.37*check+0.9*recoil-0.52*caught+0.27*step-k[10].z)
        }
        func finish(_ k:inout [V]){
            if mix==0{return}
            func put(_ i:Int,_ v:V){k[i]+=mix*(v-k[i])}
            let x=path.curve((258,0,0),(292,0,0),(301,22,0),(308,22,0),(318,-68,0),(332,-49,0),(341,-49,0),(355,0,0))
            let y=path.curve((258,0,0),(291,0,0),(297,15,0),(302,0,0),(308,0,0),(317,108,0),(332,0,0),(340,0,0),(348,22,0),(356,0,0))
            put(17,V(x,y,paw.x,paw.y))
            put(23,V(-35*path.g(311,324,351,367),14*path.g(310,317,317,325)+17*path.g(350,358,358,368),-45*path.g(312,326,345,359),23*path.g(311,319,319,327)+16*path.g(344,351,351,360)))
            put(30,back)
            put(31,V(paw.z,paw.w,0.29*load-0.27*flight+0.49*tuck,1))
            let lag=path.curve((258,-0.41,0.04),(270,-0.10,0),(282,-0.38,0),(300,0.44,0),(312,0.11,-0.05),(328,-0.44,0),(346,0.23,0),(369,-0.17,0),(397,0.11,0),(423,0,0))
            put(32,V(lag,0.21*load-0.52*run+0.34*tuck-0.3*land,0.97*flight+0.63*run,tuck))
            put(33,V(load,tuck,land+0.73*path.g(261,267,282,294),0.51*breath))
            put(34,V(0.38*run+0.68*flight,0.41*land,0.9*load,0))
            put(21,V(path.g(305,307,308,313),0,0,0))
            put(22,V(0,0,0,0.42*recoil))
            put(24,V(0.22*recoil-0.12*caught,path.g(305,306,333,334),0,0))
            put(29,V(0.95-0.58*path.g(307,314,325,333),0,0,0))
            put(27,V(702,551,0,0));put(28,V(0.19,0.75,1,0))
            let d=clock-Jab.moonHit
            let j:Float=d<0 ? 0:exp(-0.19*d)
            let z:Float=0.014*load+0.048*path.g(286,305,314,346)+0.025*j
            let dx:Float=12*run+28*flight+34*recoil+16*land-12*j*cos(1.34*d)
            let dy:Float=6*flight+11*recoil+10*j*cos(1.61*d+0.3)
            put(18,V(1+z,dx,dy,j))
        }
    }
}
