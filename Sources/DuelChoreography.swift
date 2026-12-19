import Foundation
import simd

enum Jab {
    typealias V = SIMD4<Float>
    typealias P = SIMD3<Float>
    static func smooth(_ a:Float,_ b:Float,_ t:Float)->Float {
        let u=max(0,min(1,(t-a)/(b-a)))
        return u*u*u*(10+u*(-15+6*u))
    }
    static func score(_ time:Double) -> [V] {
        let clock=Float((time-floor(time/23)*23)*60)
        // Character time stops on the strike. The light, particles and lens
        // keep running on presentation time throughout the three-frame hold.
        let end=Finale(clock)
        let moon=Moon(clock:end.f)
        var f=moon.f-min(3,max(0,clock-63))-min(4,max(0,clock-114))
        for (at,hold) in zip(beats,stops) { f-=min(Float(hold),max(0,clock-Float(at))) }
        let combo=Combo(f:f)
        let a=(f+132*smooth(136,342,f)-6*smooth(210,335,f)+123*smooth(270,454,f)+117*smooth(349,576,f)+229*smooth(560,1260,f))*Float.pi*2/237
        func g(_ a:Float,_ b:Float,_ c:Float,_ d:Float)->Float {
            smooth(a,b,f)*(1-smooth(c,d,f))
        }
        func pulse(_ a:Float,_ b:Float,_ c:Float)->Float {g(a,b,b,c)}
        let lung=sin(2*a)*0.85+0.15*sin(4*a), breath=sin(a+0.38*sin(2*a))
        let set=g(18,41,47,61), crouch=g(23,48,51,61)
        let drive=g(48,63,65,94), reach=g(52,64,67,96)
        let lift=g(41,59,65,87), drop=pulse(76,86,104)
        let pivot=g(51,60,90,106)
        let seek=g(15,49,61,70)
        let hit=g(62.5,71,74,100), brace=g(65,78,84,115)
        let lean=g(68,88,117,145), settle=pulse(79,91,110)
        // Absorb the jab with the near paw, fold the other wrist underneath
        // the chest and drive back up before the shoulders return to neutral.
        let load=g(79,95,98,110)
        let launch=g(95,111,115,146)
        let turn=g(96,113,116,142)
        let flick=g(100,114,114,131)
        let through=pulse(109,116,128)
        let catchStep=pulse(125,138,155)
        let alert=g(78,94,109,117)
        let snap=g(110.2,118,121,148)
        let thrown=g(112,125,128,155)
        let sink=pulse(125,140,157)
        let recoil=g(117,135,152,179)
        let nod=pulse(148,161,181), breathe=pulse(166,187,219)
        let uncoil=1-smooth(83,110,f)
        var k=[V]()
        let sx = -42*set+114*drive+23*pivot-6*drop+15*alert-50*thrown-14*recoil
        let sy = 23*crouch-34*drive-7*lift+11*drop-4*lung-24*thrown+26*sink
        let tx = -11*seek+(47*brace+20*lean)*uncoil-130*launch-6*breathe
        let ty = 5*seek+(-21*brace+24*settle)*uncoil-33*launch-14*through+22*load+15*catchStep-4*breath
        k.append(V(sx,sy,-24*set+68*g(45,61,69,97)+11*pivot-30*recoil,16*crouch-20*reach-4*lung-11*recoil+19*sink))
        k.append(V(tx,ty,-6*seek+30*g(68,82,87,126)*uncoil-66*g(92,108,120,145),(-9*lean+14*settle)*uncoil+19*load-17*turn-5*breath))
        let hx = -33*set+86*reach+9*pivot+18*alert-74*snap-21*recoil+10*nod
        let hy = 18*crouch-52*lift-10*drive+10*drop-5*lung-51*snap+13*sink-8*nod
        k.append(V(hx,hy,0.064*crouch-0.045*lift+0.05*drop-0.224*snap+0.098*sink,0.08*reach-0.04*set-0.119*snap))
        let shx = -16*seek+69*hit+38*lean*uncoil-86*turn-8*nod-10*breathe
        let shy = 7*seek-47*hit-7*lean*uncoil+11*settle+14*load-58*turn-7*through+9*catchStep-4*breath
        let pitch:Float = -0.025*seek+0.237*g(63,73,75,94)-0.087*settle+0.035*nod-0.066*load+0.057*turn-0.054*catchStep
        k.append(V(shx,shy,pitch,0.165*hit-0.062*settle-0.092*turn))
        let xl = -0.17*pulse(5,13,20)-0.25*set-0.32*lift+0.09*drop
        let xr = 0.19*crouch+0.17*reach-0.11*pulse(91,98,110)
        let sl = 0.12*seek-0.25*g(65,77,79,99)+0.15*nod
        let sr = 0.09*seek+0.24*g(61,72,80,101)-0.12*nod+0.15*pulse(154,164,179)
        let ears=g(113,123,127,146)
        k.append(V(xl-0.29*ears+0.13*sink,xr-0.20*snap+0.16*nod,
                   sl+0.17*launch-0.14*load,sr+0.23*turn-0.12*catchStep))
        let blink=g(108.7,111,125,136)+0.19*pulse(137,142,154)
        let squeeze=g(60,63,78,92)+g(172,177,178,188)
        k.append(V(blink,squeeze,0.285*set+0.17*drive+0.17*recoil,0.14*seek+0.32*lean*uncoil+0.22*load+0.19*turn))
        k.append(V(3*set+2*drive-2*alert,5*set+3*lift+6*alert,-3*seek+3*lean*uncoil-3*load,4*seek-3*lean+5*turn))
        // Let the shoulder lead the accelerating wrist. At the contact sample
        // the toes roll towards the pad, then release on the recoil.
        let chamber=g(29,49,53,61)
        let jab=g(53,66,66,81)
        let back=g(72,81,84,99)
        let xToeX = -55*chamber+187*jab+24*back-76*g(113,129,158,174)
        let xToeH = 34*g(27,46,74,88)+42*g(51,64,66,83)+9*back+41*g(111,120,122,133)+20*pulse(156,166,177)
        let sToeX = 82*g(68,83,95,110)-197*flick-44*g(121,130,144,162)
        let raised=g(93,103,126,137)
        let sToeH = 39*g(65,73,75,86)+20*raised+63*g(103,116,117,131)+20*pulse(142,153,165)
        let roll:Float = 0.14*chamber-0.15*jab+0.15*back*min(1,xToeH/15)
        k.append(V(xToeX,xToeH,roll+0.24*snap*min(1,xToeH/21),pulse(87,90,96)+pulse(131,134,140)))
        let clawRoll:Float = -0.21*hit+0.08*settle-0.17*load+0.24*flick+0.17*through-0.09*catchStep
        k.append(V(sToeX,sToeH,clawRoll*min(1,sToeH/16),pulse(85,88,95)+pulse(136,139,146)))
        k.append(V(set+0.93*drive+0.91*thrown,(brace+0.43*lean)*uncoil+0.64*load+0.83*launch,lung,breath))
        k.append(V(clock,a,0.65*set-0.26*drop+0.76*ears-0.26*sink,0))
        combo.body(&k,a)
        let vault=Vault(f:clock)
        vault.pose(&k)
        moon.pose(&k)
        let step=Step(f:clock)
        step.pose(&k)
        end.pose(&k)
        // Each foreleg has a shoulder socket and a backward bending elbow.
        // Solve the elbow on the intersection of two spheres in the pole plane.
        for i in 0...1 {
            let s:Float=i==0 ? 1:-1
            let base=i==0 ? P(502,584,-30):P(1085,578,-29)
            let hand=i==0 ? P(650,677,-12):P(964,677,-12)
            let socket=base+P(k[i].x,k[i].y,14*k[9][i])
            let wrist=hand+P(k[7+i].x,-k[7+i].y,0.52*(k[7+i].y+(i==1 ? max(vault.blend,moon.mix,step.blend,end.mix)*k[1].y:max(step.blend,end.mix)*k[0].y)))
            let ray=wrist-socket
            let distance=max(0.001,simd_length(ray))
            let A:Float=i==0 ? 115:102, B:Float=i==0 ? 121:114
            let d=min(A+B-0.001,max(abs(A-B)+0.001,distance))
            let axis=ray/distance
            let pole=P(-0.38*s,0.48,-1.4)
            let ortho=simd_normalize(pole-simd_dot(axis,pole)*axis)
            let len=(A*A-B*B+d*d)/(2*d)
            let elbow=socket+axis*len+ortho*sqrt(max(0,A*A-len*len))
            k.append(V(socket,0));k.append(V(elbow,0));k.append(V(wrist,0))
        }
        // Near paws. Complete the step before loading this foot.
        let xStep=81*pivot, xH=19*pulse(50,55,61)+20*pulse(89,98,107)
        let sStep=29*g(82,92,99,110)
        let xRecover=g(128,139,142,153)
        let xShift=13*pulse(126,133,140)+14*pulse(141,147,155)
        let sAdvance=g(100,110,132,149)
        let sShift=22*pulse(99,105,111)+19*pulse(131,141,151)
        k.append(V(xStep-23*xRecover,xH+xShift,sStep-106*sAdvance,15*pulse(81,87,93)+sShift))
        let d=clock-63
        let pulseCam:Float=d>=0 ? exp(-d*0.19):0
        let zoom:Float=1+0.039*g(25,60,76,120)+0.028*pulseCam
        let delta=clock-114
        let kick:Float=delta>=0 ? exp(-delta*0.21):0
        let focus=g(82,111,122,155)
        let dx=pulseCam*9*cos(d*1.45)+6*focus-8*kick*cos(delta*1.23)
        let dy = -6*pulseCam*sin(d*1.45+0.5)-9*kick*cos(delta*1.27-0.42)
        k.append(V(zoom+0.038*focus+0.021*kick,dx,dy,pulseCam+kick))
        k.append(V(drive,hit,brace,chamber))
        k.append(V(g(62,63,64,68),pulse(66,74,92),pulse(70,82,100),pulse(81,87,97)))
        k.append(V(g(110,111,112,117),turn,through,snap))
        k.append(V(g(108,127,149,185),launch,thrown,pulse(114,124,143)))
        let blend=combo.blend
        let near=combo.near
        k[17]+=(combo.step-k[17])*blend
        k[20].x+=combo.compression
        k[20].y+=combo.first+combo.second+combo.third
        k[20].z+=0.64*combo.first+0.45*combo.second+0.89*combo.third
        k.append(combo.rear*blend)
        k.append(V(near.z,near.w,combo.cross,combo.rise))
        k.append(V(combo.jab,combo.coil,combo.end,combo.land))
        k.append(V(combo.third,combo.first,combo.second,combo.cross))
        // A short lateral jolt, a glancing cross and an upward lift.
        let index=clock<184 ? 0 : (clock<219 ? 1:2)
        let centers=[V(892,601,0,0),V(891,570,0,0),V(918,584,0,0)]
        let colors=[V(1,0.34,0.08,0),V(1,0.13,0.32,0),V(1,0.58,0.11,0)]
        k.append(centers[index]);k.append(colors[index])
        k.append(V(g(151,164,185,194),g(158,168,182,190),0,0))
        if clock>144 {
            let dt=clock-Float(beats[index])
            let impulse:Float=dt<0 ? 0:exp(-dt*(index==2 ? 0.205:0.33))
            let intensity:Float=[0.52,0.72,1.0][index]
            let beat=impulse*intensity
            let z=0.024*g(139,157,180,198)+0.033*g(190,207,214,244)
            let dx=beat*9*cos(dt*1.43)+z*(-155)
            let dy=beat*(index==2 ? -11:4)*cos(dt*1.62-0.18)
            k[18]+=V(z+0.021*beat,dx,dy,beat)
        }
        vault.finish(&k)
        moon.finish(&k)
        let real=Vault(f:clock)
        k.append(V(real.g(289,306,310,330),real.g(262,280,281,296),real.g(304,307,314,325),0))
        step.finish(&k)
        end.finish(&k)
        return k
    }
}
