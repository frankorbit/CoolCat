#include <metal_stdlib>
using namespace metal;
typedef constant float4 *Score;
// Keep the mat and camera at full resolution. The fighter pass and particles
// share a ground pivot. Silhouette textures stay in rig space.
constant float framing = .82;
constant float2 ground = float2(836.,697.);
float2 stagePoint(float2 p) { return ground+(p-ground)*framing; }
float2 rigPoint(float2 p) { return ground+(p-ground)/framing; }
struct Out {
    float4 clip [[position]];
    float2 p;
    float light;
    int id [[flat]];
};
float sq(float x){return x*x;}
float2 rot(float2 p,float a){return float2(cos(a)*p.x-sin(a)*p.y,sin(a)*p.x+cos(a)*p.y);}
float bump(float2 p,float2 r){float2 v=p/r;return exp(-dot(v,v));}
float3 skull(float2 p, int i, Score k) {
    float2 origin=i==0?float2(562,562):float2(1052,537);
    float2 r=p-origin;
    float z=(i?105.:83.)*sqrt(max(.055,1.-sq(r.x/(i?221.:188.))-sq(r.y/(i?175.:144.))));
    float3 v=float3(r,z);
    float2 ear=i==0?float2(567,492):float2(1051,468);
    bool far=p.x<ear.x;
    if(i==0)far=p.x<620.;
    float2 root=i==0?(far?float2(531,505):float2(663,486)):(far?float2(986,441):float2(1103,502));
    float weight=i==0?(far?smoothstep(0.,79.,503.-p.y+.42*(540.-p.x)):smoothstep(0.,33.,478.-p.y)*smoothstep(620.,659.,p.x)):
          (far?smoothstep(0.,103.,437.-p.y):smoothstep(0.,109.,p.x-1074.+.35*(481.-p.y))*smoothstep(0.,56.,573.-p.y));
    float a=k[4][i*2+(far?0:1)]*weight;
    float3 pivot=float3(root-origin,32.);
    v-=pivot;v.xy=rot(v.xy,a);v.xz=rot(v.xz,-a*.53);v+=pivot;
    v.xz=rot(v.xz,-k[2+i].w);
    v.xy=rot(v.xy,k[2+i].z);
    if(i) v.xy+=float2(9.,-3.)*k[20].x*bump(p-float2(901.,593.),float2(46.,39.));
    else v.xy+=float2(-9.,-5.)*k[21].x*bump(p-float2(703.,610.),float2(44.,41.));
    v.xy+=origin+k[2+i].xy;
    return v;
}
float3 solve(float3 u,float3 v,float s,float A,float B){
    float d=length(v-u);
    float3 axis=(v-u)/d;
    float3 pole=float3(-.38*s,.48,-1.4);
    float3 ortho=normalize(pole-dot(axis,pole)*axis);
    float proj=(A*A-B*B+d*d)/(2.*d);
    return u+proj*axis+sqrt(max(0.,A*A-proj*proj))*ortho;
}
float3 bezier(float3 a,float3 b,float3 c,float u){
    return mix(mix(a,b,u),mix(b,c,u),u);
}
// Rotation of the pelvis in depth, shared by the rump and tail base.
float2 vaultLeg(float2 p,int id,Score k) {
    float4 spine=k[1], rear=k[30], pose=k[31], motion=k[32], beats=k[33];
    float turn=pose.z, spring=motion.z;
    float flank=smoothstep(1160.,1342.,p.x);
    float2 core=mix(spine.xy,spine.zw,flank);
    float2 offset=core;
    offset.y-=bump(p-float2(1250,485),float2(113,109))*(14.*turn-8.*beats.x);
    offset.y+=bump(p-float2(1102,620),float2(72,93))*(k[3].y-spine.y)*.56;
    float yaw=turn*.54;
    float depth=sin(flank*M_PI_F)*38.;
    offset.x+=depth*sin(yaw)*.51;
    float2 torso=p+offset;
    bool far=id==4;
    bool front=false;
    float2 root=front?float2(1206,578):(far?float2(1280,582):float2(1390,557));
    float2 toe=front?float2(1156,682):(far?float2(1274,675):float2(1464,679));
    float2 step=front?k[17].zw:(far?rear.xy:rear.zw);
    float2 wrist=toe+step*float2(1.,-1.);
    float2 attach=root+(front?spine.xy:spine.zw);
    float2 mid=front?float2(1195,634):(far?float2(1304,639):float2(1432,614));
    float lift=saturate(step.y*.035);
    float angle=front?pose.x:(far?(.28*spring-.22*turn):(.28*spring-.34*turn+.17*beats.y));
    float2 bend=mid+mix(attach-root,wrist-toe,.48);
    float flex=clamp((length(root-toe)-length(attach-wrist))*.42,-17.,22.);
    bend+=float2(1.,-.32)*(flex+(front?16.:11.)*turn);
    float2 shin=p+mix(attach-root,bend-mid,smoothstep(root.y-5.,mid.y,p.y));
    float2 digit=p-toe;
    if(front) {
        digit.x*=1.+.06*pose.y;
        digit.y+=(20.-digit.y)*.12*pose.y;
    }
    float2 foot=wrist+rot(digit,angle*lift);
    shin=mix(shin,foot,smoothstep(mid.y-13.,toe.y-12.,p.y));
    float w=far?1.:(front?smoothstep(1093.,1152.,p.x)*smoothstep(532.,619.,p.y):smoothstep(1314.,1425.,p.x)*smoothstep(514.,608.,p.y));
    if(!far){
        float chest=(1.-smoothstep(1106.,1225.,p.x))*smoothstep(594.,675.,p.y);
        torso.y-=chest*max(0.,spine.y-9.);
    }
    return mix(torso,shin,w);
}
float2 limb(float2 p,int i,Score k, thread float &light){
    float s=i?-1.:1.;
    float3 socket=i?float3(1085,578,-29):float3(502,584,-30);
    float3 wrist=i?float3(964,677,-12):float3(650,677,-12);
    float3 elbow=solve(socket,wrist,s,i?102.:115.,i?114.:121.);
    int n=11+i*3;
    float4 touch=k[7+i];
    float u=saturate((p.x-socket.x)/(wrist.x-socket.x));
    float3 from=bezier(socket,elbow,wrist,u);
    float3 to=bezier(k[n].xyz,k[n+1].xyz,k[n+2].xyz,u);
    float3 local=float3(p-from.xy,18.*sin(u*M_PI_F));
    float3 old=normalize(mix(elbow-socket,wrist-elbow,u));
    float3 dir=normalize(mix(k[n+1].xyz-k[n].xyz,k[n+2].xyz-k[n+1].xyz,u));
    float3 perp=cross(old,dir);
    float3 twist=local+cross(perp,local)+cross(perp,cross(perp,local))/(1.+dot(old,dir));
    float2 arm=to.xy+mix(local.xy,twist.xy,.54);
    float2 digit=p-wrist.xy;
    float roll=touch.z;
    float paw=smoothstep(-32.,15.,s*digit.x);
    digit.x*=1.+.043*touch.w;
    float elevation=touch.y+(i?k[31].w*k[1].y:k[38].w*k[0].y);
    digit.y+=(sin(.085*digit.x)*.75-1.4)*elevation/50.;
    digit.y+=(20.-digit.y)*touch.w*.13;
    light+=.045*dot(dir-old,float3(.5,-.6,.4))+.0011*elevation;
    return mix(arm,k[n+2].xy+rot(digit,roll),paw);
}
float2 matPoint(float2 q,Score k){
    return float2(410,698)+k[36].xy+(q-float2(410,698))*k[36].zw;
}
// During the running sequence, build the hind limb in a local space
// attached to the pelvis. The hock trails the toe and leads the thigh.
float2 stepBody(float2 p,int id,Score k){
    float4 spine=k[0];
    float w=smoothstep(305.,488.,p.x);
    float2 core=mix(spine.zw,spine.xy,w);
    core.y-=12.*sin(w*M_PI_F)*k[38].z;
    float2 q=p+core;
    bool far=id==3;
    float2 foot=far?k[23].zw:k[23].xy;
    float2 toe=far?float2(384,679):float2(235,682);
    float2 delta=foot*float2(1,-1)-spine.zw;
    float2 joint=delta*.48;
    joint.x+=clamp(-.31*delta.y,-12.,12.);
    float2 ankle=p+spine.zw+joint*smoothstep(560.,647.,p.y);
    float2 digits=toe+foot*float2(1,-1)+rot(p-toe,-.14*smoothstep(4.,84.,foot.y));
    float2 leg=mix(ankle,digits,smoothstep(608.,668.,p.y));
    float weight=far?1.:(1.-smoothstep(249.,357.,p.x))*smoothstep(511.,604.,p.y);
    return mix(q,leg,weight);
}
float2 tail(float2 p,int i,Score k,thread float &light){
    float t=k[10].y;
    float2 q=p;
    // FK sections use distinct rotation axes and a progressive phase lag.
    if(!i){
        float2 r=float2(301.,522.);
        float3 v=float3(p-r,0.);
        float u=saturate((315.-p.x)/230.);
        float a=.108*sin(t-.34)+.13*k[22].w+.17*k[9].x+.23*k[10].z;
        float b=.205*sin(2*t-.96)+.34*k[22].w+.25*k[9].x;
        float3 pivot=float3(-116.,91.,0.);
        a+=.77*k[38].x;
        b+=.64*k[38].x+.35*k[38].z;
        v-=pivot;
        v.xy=rot(v.xy,b*smoothstep(.22,.89,u));
        v.xz=rot(v.xz,.31*sin(2*t-.67)*u);
        v+=pivot;
        v.xy=rot(v.xy,a);
        v.xz=rot(v.xz,.87*k[38].y*smoothstep(0.,.8,u));
        q=r+v.xy+k[0].zw;
        q.x+=34.*smoothstep(.06,.86,u)*k[22].x;
        q.x+=smoothstep(65.,18.,q.x)*24.*(1.-k[22].x);
        float ground=max(q.y-663.,0.);
        q.y-=ground*ground/(ground+32.);
        if(k[38].w>0.){
            // Integrate the tail centerline, then rotate each cross section
            // in its own transported frame. No perspective thinning at the tip.
            float2 base=float2(298.,534.),axis=float2(-.905,.4254);
            float d=clamp(dot(p-base,axis),0.,203.);
            float2 center=base;
            float s=k[38].x;
            float bend=.87*k[38].y+.92*s+.24*sin(t*2.4);
            float root=.47*s+.235*k[38].y+.087*sin(t);
            float da=0.;
            for(int j=0;j<12;j++){
                float h=(float(j)+.5)*d/2436.;
                da=root+bend*smoothstep(.05,1.,h)+.18*sin(1.75*t-4.*h);
                center+=rot(axis,da)*d/12.;
            }
            float2 pos=center+rot(p-base-axis*d,da)+k[0].zw;
            pos.x+=18.*k[38].w*smoothstep(0.,190.,d);
            q=mix(q,pos,k[38].w);
        }
        light+=v.z*.0013;
    } else {
        float2 r=float2(1401.,506.);
        float3 v=float3(p-r,0.);
        float tip=smoothstep(0.,121.,485.-p.y)*smoothstep(1614.,1495.,p.x);
        float3 pivot=float3(125.,-73.,0.);
        v-=pivot;
        v.xy=rot(v.xy,(.25*sin(2*t-.66)+.13*k[9].y+.22*k[20].z+k[32].y)*tip);
        v.yz=rot(v.yz,.38*sin(3*t-.63)*tip);
        v+=pivot;
        v.xy=rot(v.xy,.135*sin(t+.25)-.11*k[9].y-.085*k[20].y+k[32].x);
        v.xz=rot(v.xz,.24*sin(2*t-.42)+.82*k[31].z+.39*k[33].y+.42*k[33].z);
        q=mix(p,r+v.xy,smoothstep(0.,79.,length(p-r))*.89)+k[1].zw;
        float cone=smoothstep(1405.,1590.,p.x);
        q.x-=cone*(31.*k[33].y+42.*k[33].z+33.*k[33].w);
        light+=v.z*.00087;
    }
    return q;
}
vertex Out pose(uint n [[vertex_id]],device const float4 *v [[buffer(0)]],Score k [[buffer(1)]]) {
    float2 p=v[n].xy,q=p;
    int id=int(v[n].z), i=(id+1)%2;
    float light=1.;
    if(id==18) {
        float2 elbow=float2(1197.,614.);
        float2 paw=float2(1157.,681.);
        float2 wrist=paw+k[17].zw*float2(1.,-1.);
        float2 joint=elbow+k[1].xy+float2(7.*k[31].z+8.*k[33].x,1.);
        float branch=smoothstep(259.,269.,k[10].x)*(1.-smoothstep(407.,433.,k[10].x));
        branch=max(branch,k[40].w);
        float2 error=wrist-joint-float2(-40.,67.);
        // Move the scapula toward the wrist under load, retaining a
        // rounded elbow even when the planted toes pass below the ribs.
        joint+=branch*clamp(error*float2(.38,.57),float2(-20.,-23.),float2(18.,19.));
        float2 d=wrist-joint;
        float bend=atan2(d.y,d.x)-atan2(67.,-40.);
        float2 arm=joint+rot(p-elbow,bend);
        float2 digit=p-paw;
        digit.x*=1.+.05*k[31].y; digit.y+=(22.-digit.y)*.12*k[31].y;
        float2 foot=wrist+rot(digit,k[31].x);
        float2 cap=joint+rot(p-elbow,(.53-.26*branch)*bend);
        cap+=branch*(elbow+k[1].xy-joint)*(1.-smoothstep(562.,613.,p.y));
        float2 body=mix(cap,arm,smoothstep(586.,637.,p.y));
        float weight=smoothstep(638.-7.*branch,677.-4.*branch,p.y-.22*(p.x-1157.));
        q=mix(body,foot,weight);
        // Match the previous support pose exactly during the layer hand-off.
        float j=smoothstep(560.,668.,p.y)*(1.-smoothstep(1210.,1270.,p.x));
        float weight0=1.-smoothstep(581.,669.,p.y);
        float flex=sin(M_PI_F*weight0);
        float rib=bump(p-float2(1160.,553.),float2(112.,105.));
        float2 upper=mix(k[1].zw,k[1].xy,smoothstep(0.,1.,(p.x-1342.)/(-182.)));
        float2 old=p+weight0*upper+j*k[17].zw*float2(1.,-1.);
        old.x-=flex*(.34*upper.y+.14*upper.x)+weight0*rib*5.15*k[9].y;
        old.y+=weight0*rib*(p.y-553.)*k[9].w*.032;
        q=mix(old,q,smoothstep(.32,1.,k[31].w));
        q.y=min(q.y,704.0);
        light+=.044*sin(bend);
    }
    else if(id==19){if(k[24].y<=0.)q=float2(-2.);}
    else if(id>=15) {
        float u=p.x/120.;
        float2 start=id==15?float2(905.,605.):(id==16?float2(910.,612.):float2(919.,615.));
        float2 c=id==15?float2(846.,545.):(id==16?float2(844.,581.):float2(866.,594.));
        float2 end=id==15?float2(790.,551.):(id==16?float2(793.,612.):float2(834.,644.));
        end.x-=25.*k[19].y;end.y+=15.*k[19].z+7.*sin(k[10].y*4.+float(id)*.55)+9.*k[9].y;
        end.x+=k[21].y*24.;end.y-=k[21].z*21.;
        end.y+=(float(id)-16.)*(k[20].x*15.+k[20].y*13.);
        c.y+=k[20].x*(float(id)-16.)*8.;
        end+=float2(24.,26.)*k[32].z+float2(-28.,34.)*k[31].z+float2(-11.,-24.)*k[33].z;
        float2 s=mix(mix(start,c,u),mix(c,end,u),u);
        q=skull(s,1,k).xy+float2(0,p.y-3.);
    } else if(id==9||id==10){
        float3 h=skull(p,i,k);q=h.xy;
        light+=.00037*(h.z-70.)+.015*sin(k[10].y*2.+i);
    } else if(id==7||id==8||id==3||id==4){
        float hip=i?1342.:346.;
        float shoulder=i?1160.:472.;
        float w=smoothstep(0.,1.,(p.x-hip)/(shoulder-hip));
        float2 d=mix(k[i].zw,k[i].xy,w);
        float floor=i?(p.x<1210.?702.:697.):(p.x>386.?702.:697.);
        if(id<5)floor=691.;
        float planted=1.-smoothstep(floor-121.,floor-33.,p.y);
        float flex=sin(M_PI_F*planted);
        float rib=bump(p-float2(shoulder,553.),float2(112.,105.));
        float load=k[9][i];
        float3 local=float3(p.x-shoulder,p.y-553.,rib*78.);
        local.xz=rot(local.xz,(i?1.:-1.)*.066*load);
        q.x+=planted*(d.x+local.x-(p.x-shoulder))+flex*(i?-1.:1.)*(.34*d.y+.14*d.x);
        q.y+=planted*d.y+planted*rib*(p.y-553.)*k[9][2+i]*.032;
        light+=.024*rib*k[9][2+i]-.077*load*flex;
        if(id==7||id==8){
            float2 paw=i?k[17].zw:k[17].xy;
            if(!i) paw=mix(paw,float2(k[0].x,-k[0].y),smoothstep(.995,1.,k[24].y));
            float near=i?(1.-smoothstep(1210.,1270.,p.x)):smoothstep(370.,420.,p.x);
            float joint=smoothstep(560.,668.,p.y)*near;
            q+=float2(paw.x,-paw.y)*joint;
            if(i){
                // Carry the shoulder and upper foreleg together. Elbow flex
                // is local to the lower leg, never stretched into the ribs.
                float hold=(1.-smoothstep(1240.,1315.,p.x))*k[22].y;
                float base=smoothstep(565.,670.,p.y);
                float stride=mix(k[1].x,paw.x,base);
                float poseX=p.x+stride+7.*sin(base*M_PI_F);
                q.x=mix(q.x,poseX,hold);
                q.y-=hold*6.*sin(base*M_PI_F);
            }
            if(i){
                float tuft=k[26].x*(1.-smoothstep(1010.,1130.,p.x));
                float bend=1.-smoothstep(570.,652.,p.y);
                q.x=mix(q.x,p.x+mix(k[1].x+9.,k[3].x,bend),tuft);
                q.y=mix(q.y,p.y+k[1].y-.24*(k[1].y-k[3].y),tuft);
            }
            if(!i){
                float chest=smoothstep(470.,545.,p.x)*smoothstep(572.,647.,p.y);
                q.y-=22.*chest*k[22].z;
                q.x+=17.*chest*k[22].z;
            }
            q.y+=joint*paw.y*.003*(p.x-(i?1158.:477.));
        }
        if(!i){
            float2 rear=id==3?k[23].zw:k[23].xy;
            float heel=id==3?1.:1.-smoothstep(325.,380.,p.x);
            q+=heel*(1.-planted)*float2(rear.x,-rear.y);
            if(id==7){
                float u=k[24].y*smoothstep(374.,415.,p.x)*(1.-smoothstep(628.,662.,p.y));
                if(k[10].x>260.) {
                    u=k[24].y*smoothstep(307.,477.,p.x)*smoothstep(531.,605.,p.y)*(1.-smoothstep(625.,672.,p.y));
                    float weight=smoothstep(285.,490.,p.x);
                    float2 spine=mix(k[0].zw,k[0].xy,weight);
                    float2 root=p+spine;
                    root.y-=9.*sin(weight*M_PI_F);
                    q=mix(q,root,k[24].y*(1.-smoothstep(547.,612.,p.y)));
                }
                q.x=mix(q.x,p.x+k[0].x-5.*rib,u);
                q.y=mix(q.y,p.y+k[0].y,u);
            }
        }
        if(!i && k[10].x>=346.)q=mix(q,stepBody(p,id,k),k[24].y);
        if(i){
            float w=k[31].w;
            if(id==8 && p.x<1250.)w*=smoothstep(.35,1.,w);
            q=mix(q,vaultLeg(p,id,k),w);
        }
    } else if(id==1||id==2) q=tail(p,i,k,light);
    else if(id==5||id==6)q=limb(p,i,k,light);
    if(k[10].x>346. && ((id>=1 && id<=9 && !i) || id==19))q=matPoint(q,k);
    if(id!=0 && k[10].w==0.)q=stagePoint(q);
    q=(q-float2(836.,535.))*k[18].x+float2(836.,535.)+k[18].yz;
    return Out{float4(q*float2(2./1672.,-2./941.)+float2(-1.,1.),0.,1.),p,light,id};
}
constexpr sampler pix(coord::pixel,address::clamp_to_edge,filter::linear);
float3 color(texture2d<float> im,float2 p){return im.sample(pix,p).rgb;}
float3 face(texture2d<float> im,texture2d_array<float> m,float2 p,int i,Score k){
    bool big=i==0?p.x<662.:p.x>942.;
    uint lid=uint(10+2*i+(big?0:1));
    float mask=m.sample(pix,p,lid).r;
    float3 c=color(im,p);
    if(mask<=.001 && (i!=0 || k[5].x<.14))return c;
    float2 center=i==0?(big?float2(594,552):float2(692,561)):(big?float2(1001,571):float2(913,558));
    float2 dim=i==0?(big?float2(63,71):float2(26,57)):(big?float2(43,30):float2(12,31));
    float2 uv=(p-center)/dim;
    float2 gaze=i==0?k[6].xy:k[6].zw;
    float2 tx=p-gaze*(1.-smoothstep(.62,.92,length(uv)))*(big?1.:.5);
    if(i) {
        float2 pup=big?float2(981.,569.):float2(912.,558.);
        float2 uvp=tx-pup;
        tx.x+=k[34].z*uvp.x*(1.-smoothstep(.44,1.,length(uvp/(big?float2(30.,33.):float2(10.,23.)))))*.52;
    }
    float3 eye=color(im,tx);
    float shut=k[5][i], tense=k[5][2+i];
    float seam=.17-.28*uv.x*uv.x+(i==0?.06:-.21)*uv.x;
    float y=mix(-1.2+.48*sq(uv.x)+(i==0?.13:-.32)*uv.x+1.53*tense,seam,shut);
    float low=mix(1.28-.36*sq(uv.x)-.47*tense,seam,shut);
    float cusp=smoothstep(.13,.71,shut)*(1.-smoothstep(.85,1.,shut));
    float edge=.33*cusp*sq(uv.x);
    y+=edge*.82; low-=edge*1.15;
    float d=min(uv.y-y,low-uv.y)*dim.y;
    // The lash changes to a single curve as soon as the lids touch.
    if(i==0) d=mix(d,-abs((uv.y-seam)*dim.y),smoothstep(.87,.945,shut));
    float a=max(smoothstep(-1.3,.8,-d),smoothstep(.956,1.,shut));
    float3 fur=i==0?float3(.113,.082,.096)+float3(.057,.03,.018)*saturate(-uv.y):mix(float3(.275,.129,.128),float3(.423,.227,.189),saturate(.5-.6*uv.y));
    float3 line=i==0?float3(.56,.342,.207):float3(.123,.056,.063);
    fur=mix(fur,line,1.-smoothstep(1.,3.2,abs(d)));
    if(i==0){
        // Preserve the visible rim of the head while hiding both ivory
        // sclerae completely before drawing the closing lash.
        float2 pixel=float2(4.5);
        float wide=mask;
        for(int j=0;j<8;j++){
            float a=j*.785398;
            wide=max(wide,m.sample(pix,p+pixel*float2(cos(a),sin(a)),lid).r);
        }
        if(!big) {
            float outside=1.-smoothstep(700.,717.,p.x);
            wide=max(wide, (1.-smoothstep(1.,1.17,length(uv)))*outside);
        }
        float closure=smoothstep(.15,.49,shut);
        if(!big) wide=max(wide,(1.-smoothstep(1.05,1.18,length((p-float2(691.,555.))/float2(29.,57.)))));
        mask=mix(mask,wide,closure);
        float hem=smoothstep(.86,1.09,length(uv));
        fur=mix(fur,float3(.112,.084,.103)+float3(.066,.036,.022)*saturate(-uv.y),hem*closure);
    }
    return mix(c,mix(eye,fur,a),mask);
}
// Near forearm comes in front of the chest on the cross. Rounded upper arm,
// flexing elbow, tapered forearm and the painted toes share a wrist pivot.
float4 swipe(float2 p,texture2d<float> im,texture2d_array<float> m,Score k){
    float swing=k[29].y;
    float2 socket=mix(float2(431.,604.),float2(453.,590.),k[29].x)+k[0].xy;
    float2 wrist=float2(461.,681.)+k[17].xy*float2(1.,-1.);
    float2 axis=normalize(wrist-socket);
    float reach=length(wrist-socket);
    float2 normal=float2(-axis.y,axis.x);
    float elbowFlex=k[10].x>260. ? .016+.38*smoothstep(0.,76.,k[17].y):.41;
    float2 elbow=.5*(socket+wrist)+normal*sqrt(max(0.,sq(126.)-sq(.5*reach)))*elbowFlex;
    float s=saturate(dot(p-socket,axis)/reach);
    float2 tangent=2.*(elbow-socket), curve=socket-2.*elbow+wrist;
    for(int iter=0;iter<5;iter++){
        float2 diff=socket+s*(tangent+s*curve)-p;
        float2 dir=tangent+2.*s*curve;
        s=saturate(s-dot(diff,dir)/max(.5*dot(dir,dir),dot(dir,dir)+2.*dot(diff,curve)));
    }
    float2 pos=p-(socket+s*(tangent+s*curve));
    float radius=mix(41.,20.,smoothstep(.14,1.,s))+(1.-swing)*6.5*sin(M_PI_F*s);
    float dist=length(pos)-radius;
    float2 tex=float2(461.,681.)+rot(p-wrist,-k[24].x);
    float pad=m.sample(pix,tex,6).r*smoothstep(659.,668.,tex.y)*smoothstep(424.,448.,tex.x);
    float arm=1.-smoothstep(-1.,.85,dist);
    float alpha=max(arm,pad);
    float3 base=mix(float3(.076,.054,.072),float3(.153,.098,.091),saturate(.42-.018*pos.y-.01*pos.x));
    float rim=saturate(-dot(normalize(pos+.001),float2(.63,.82)));
    float3 gold=float3(1.,.565,.218),blue=float3(.176,.165,.29);
    base+=float3(.09,.04,.011)*rim*exp(-sq((dist+8.)/6.));
    base=mix(base,mix(blue,gold,rim*rim),smoothstep(-3.8,-.9,dist));
    float fade=smoothstep(444.,469.,tex.x);
    float3 toe=color(im,tex);
    float3 c=mix(base,toe,pad*max(fade,1.-arm));
    c+=float3(.065,.029,.008)*exp(-sq((dist+5.)/4.))*smoothstep(.18,.65,s)*(1.-pad)*rim;
    float reveal=mix(k[29].x,1.,smoothstep(-25.,17.,p.y-socket.y));
    if(k[10].x>260.)reveal*=mix(smoothstep(-21.,14.,p.y-socket.y),1.,smoothstep(1.,48.,k[17].y));
    return float4(c,alpha*reveal*smoothstep(0.,.48,k[24].y));
}
fragment float4 paint(Out v [[stage_in]],texture2d<float> im [[texture(0)]],texture2d<float> bg [[texture(1)]],
            texture2d_array<float> m [[texture(2)]],texture2d_array<float> wakes [[texture(3)]],Score k [[buffer(1)]]) {
    float2 p=v.p;int id=v.id;int i=(id+1)%2;
    if(k[34].w>0.){
        if(id>10 || id%2==1 || id==0) discard_fragment();
        float alpha=m.sample(pix,p,id-1).r;
        if(alpha<.01) discard_fragment();
        float edge=1.-m.sample(pix,p+float2(-3.,2.),id-1).r;
        float3 ice=mix(float3(.028,.354,.96),float3(.33,1.,1.),edge);
        float depth=(id==10?.66:1.);
        return float4(ice,alpha*k[34].w*(depth+edge*2.6));
    }
    if(id==0){
        if(k[10].w>.5) return float4(0.);
        // Mirror the fighters, but keep the arena sign readable.
        float3 c=color(bg,k[43].x>.5 ? float2(1672.-p.x,p.y):p);
        p=rigPoint(p);
        float a=k[10].y;
        float box=smoothstep(600.,684.,p.y)*(1.-smoothstep(754.,820.,p.y));
        float sheen=sin(3.*a-.002*p.x)*.032;
        c*=1.+sheen*box;
        if(box>0.||k[37].x>0.){
            float dark=0.;
            float glow=1.;
            float2 tip=tail(float2(112.,662.),0,k,glow);
            float2 left=float2(410,698)+(p-float2(410,698)-k[36].xy)/k[36].zw;
            dark+=.48*bump(left-float2(tip.x+20.,692.),float2(91.,8.))*exp(-max(682.-tip.y,0.)*.037);
            for(int j=0;j<2;j++){
                float2 spot=j==0?left:p;
                float2 center=float2((j==0?403.:1228.)+k[j].x*.4,696.);
                float air=j==0?k[38].w*saturate(-(k[0].y+k[0].w)/204.):saturate(-(k[1].y+k[1].w)/361.)*k[31].w;
                center.x+=air*(j==0?0.:48.);
                dark+=(.51-.3*air)*bump(spot-center,float2(281.-55.*air,11.+7.*air));
                float2 toe=float2(j==0?683.:936.,696.)+float2(k[7+j].x,0.);
                dark+=.67*bump(spot-toe,float2(61.,5.+.18*k[7+j].y))*exp(-k[7+j].y*.048);
                dark+=.67*bump(spot-float2(j==0?477.+k[17].x:1158.+k[17].z,701.),float2(65.,7.))*exp(-.09*(j==0?k[17].y:k[17].w));
                dark+=.66*bump(spot-float2(j==0?235.+k[23].x:1467.+k[30].z,697.),float2(57.,6.))*exp(j==0?-.065*k[23].y:-.065*k[30].w);
                dark+=.56*bump(spot-float2(j==0?380.+k[23].z:1277.+k[30].x,692.),float2(56.,5.))*exp(j==0?-.065*k[23].w:-.065*k[30].y);
                float gleam=bump(spot-toe-float2(0.,12.),float2(26.,35.))*exp(-k[7+j].y*.054);
                c+=float3(.12,.056,.021)*gleam;
            }
            c*=1.-.84*saturate(dark);
        }
        float flight=k[34].x, dust=k[34].y;
        if(k[10].x>260.){flight*=.24;dust*=.34;}
        float energy=flight+dust;
        if(energy>0.) {
            float3 ice=float3(.053,.58,1.);
            c*=1.-.13*energy;
            c+=ice*(.39*bump(p-float2(1370.,700.),float2(271.,25.))+.14*bump(p-float2(1340.,723.),float2(230.,56.)))*energy;
        }
        if(k[10].x>260.){
            float rush=k[35].x, charge=k[35].y;
            float2 center=float2(936.+k[8].x,696.-k[8].y);
            float3 ice=float3(.095,.53,1.);
            c*=1.-(.12*charge+.19*rush);
            c+=ice*(.26*charge*bump(p-center,float2(197.,82.))+.37*rush*bump(p-float2(950.,700.),float2(325.,26.)));
        }
        if(k[37].x>0.){
            float wind=k[37].x,rush=k[37].y;
            float3 jade=float3(.052,1.,.79);
            float pool=bump(p-float2(435.,692.),float2(413.,79.));
            c*=1.-.19*wind-.085*rush;
            float ripple=sin(.18*p.y+.61*sin(.02*p.x+2.*a)-8.*a);
            c+=float3(.015,.22,.24)*pool*(wind+.34*rush)*(.78+.14*ripple);
            float4 u=k[39];
            if(u.z>0. && p.x<920.){
                float h=u.y, fall=smoothstep(.33,.97,h);
                float chop=sin(.12*p.y-26.*h)+.46*sin(.27*p.y-12.*h);
                float shiver=sin(p.y*.035+p.x*.008+14.*h);
                float2 q=p+float2((0.3+11.*fall)*chop-u.w*(10.*h+fall*(35.+31.*shiver)),fall*(35.+11.*shiver));
                uint j=uint(u.x);
                float4 d=wakes.sample(pix,q,j);
                float a0=wakes.sample(pix,q+float2(-3.,1.),j).a;
                float a1=wakes.sample(pix,q+float2(2.,3.),j).a;
                float a2=wakes.sample(pix,q+float2(1.,-2.),j).a;
                float rim=abs(d.a-(a0+a1+a2)/3.);
                float haze=abs(d.a-wakes.sample(pix,q+float2(-12.*u.w,6.),j).a);
                float level=.5+.5*sin(p.y*.63+sin(.027*p.x+4.*a)+a*11.);
                float life=u.z*(1.-fall*smoothstep(-.9,.7,chop+shiver));
                float eye=smoothstep(.4,.98,d.g);
                float3 wash=mix(float3(.0,.15,.23),float3(.03,.62,.61),smoothstep(395.,705.,p.y));
                c=mix(c,wash,d.a*life*(.58+.15*level));
                c+=life*(jade*(rim*1.42+.21*haze+.21*d.r)+eye*float3(.28,.40,.30));
            }
        }
        if(k[10].x>474. && k[10].w==0. && k[41].x!=-1.){
            float f=k[40].x;
            float power=k[40].y+k[40].z;
            float3 hue=f<572.?float3(.46,.23,1.):f<675.?float3(.07,.61,1.):f<779.?float3(1.,.45,.04):f<864.?float3(.04,1.,.79):f<964.?float3(1.,.57,.06):f<1090.?float3(.32,.24,1.):float3(1.,.19,.02);
            float curtain=smoothstep(957.,991.,f)*(1.-smoothstep(1060.,1102.,f));
            float dawn=smoothstep(1107.,1146.,f)*(1.-smoothstep(1172.,1232.,f));
            float veil=.21*power+.38*curtain+.27*dawn;
            c*=1.-veil*(1.-.36*box);
            c+=hue*power*(.13*bump(p-float2(799.,701.),float2(500.,32.))+.045);
            if(f<540.){
                for(uint i=0;i<2;i++){
                    float4 layer=k[41+i];
                    if(layer.w<=0.)continue;
                    float dissolve=1.-layer.w;
                    float2 uv=(p-layer.xy)/layer.z;
                    uv.x+=dissolve*(13.*sin(.09*p.y-1.7*f)+4.*sin(.38*p.y+.9*f));
                    float4 src=wakes.sample(pix,uv,4+i);
                    float edge=abs(src.a-wakes.sample(pix,uv+float2(4.,-3.),4+i).a);
                    float3 ink=i==0?float3(.49,.26,1.):float3(.16,.73,1.);
                    float3 aura=ink*(.19+.24*smoothstep(450.,690.,uv.y));
                    float stripe=.5+.5*sin(.18*p.y-.003*p.x+f);
                    float a=layer.w*(1.-stripe*.38*dissolve);
                    c=mix(c,aura+src.rgb*.32,src.a*.89*a);
                    c+=a*(ink*(.92*edge+.53*src.g)+src.g*float3(.21,.23,.3));
                }
            }
        }
        float glow=k[18].w;
        if(k[10].x>=165.){
            float2 lit=k[27].xy;
            c*=1.-.32*glow;
            c+=k[28].rgb*glow*(.61*bump(p-float2(lit.x,711.),float2(208.,23.))+.26*bump(p-lit,float2(360.,244.)));
            return float4(c,1.);
        }
        if(k[10].x>=114.) {
            c*=1.-.33*glow;
            c+=float3(.087,.63,1.)*glow*(.57*bump(p-float2(705.,709.),float2(179.,22.))+.23*bump(p-float2(716.,595.),float2(277.,158.)));
            return float4(c,1.);
        }
        c*=1.-.30*glow;
        c+=float3(1.,.44,.118)*glow*(.32*bump(p-float2(880.,702.),float2(198.,26.))+.24*bump(p-float2(881.,587.),float2(268.,196.)));
        return float4(c,1.);
    }
    if(id==19){
        if(k[10].w>2.5) discard_fragment();
        float4 paw=swipe(p,im,m,k);
        paw.rgb+=k[18].w*k[28].rgb*.43*bump(p-k[27].xy,float2(95.,90.));
        return paw;
    }
    if(id==18) {
        if(k[10].w==2.||k[31].w==0.)discard_fragment();
        float alpha=m.sample(pix,p,14).r;
        float trim=smoothstep(554.,591.,p.y+.16*(p.x-1187.));

        trim*=1.-(1.-smoothstep(1150.,1176.,p.x))*(1.-smoothstep(590.,620.,p.y));
        float3 c=color(im,p)*v.light;
        // Hide the old shoulder contour underneath the turning upper arm.
        float smoothCap=(1.-smoothstep(567.,603.,p.y))*(1.-smoothstep(1183.,1211.,p.x));
        c=mix(c,float3(.993,.779,.613),smoothCap*.94);
        c+=float3(.066,.146,.21)*smoothstep(605.,701.,p.y)*(k[34].x+k[34].y);
        return float4(c,alpha*trim*smoothstep(.0,.20,k[31].w));
    }
    if(k[10].w>1.5 && (id>=15 || (k[10].w<2.5 ? i==1 : i==0))) discard_fragment();
    if(id>=15){
        float u=p.x/120.;
        return float4(1.,.86,.68,(1.-smoothstep(.08,1.37-.47*u,abs(p.y-3.)))*(1.-smoothstep(.7,1.,u))*.94);
    }
    float alpha=m.sample(pix,p,id-1).r;
    if(alpha<.001)discard_fragment();
    float3 c=color(im,p);
    if(id==9||id==10)c=face(im,m,p,i,k);
    if(id==5||id==6) {
        float sleeve=i==0?smoothstep(649.,679.,p.x):1.-smoothstep(949.,985.,p.x);
        float3 shadow=i==0?float3(.081,.064,.083):float3(.44,.219,.146);
        float3 b=mix(shadow,i==0?float3(.191,.121,.102):float3(.92,.654,.461),saturate((688.-p.y)/76.));
        if(i){
            sleeve*=smoothstep(649.,664.,p.y);
            float ridge=661.-.50*(p.x-952.)+k[22].y*6.*sin(.098*(p.x-967.)+.01*p.y);
            b=mix(b,float3(.988,.788,.594),.74*smoothstep(936.,1013.,p.x)*(1.-smoothstep(-6.,1.,p.y-ridge)));
            b=mix(b,float3(.421,.232,.244),.72*smoothstep(919.,998.,p.x)*smoothstep(12.,16.,p.y-ridge));
            b+=.064*exp(-sq((p.y-ridge+15.)/5.));
            float fore=smoothstep(942.,992.,p.x)*k[22].y;
            b+=float3(.089,.048,.026)*fore*exp(-sq((p.y-ridge+2.)/3.));
            b=mix(b,float3(.29,.131,.151),.43*fore*smoothstep(1.,28.,p.y-ridge));
            b-=.043*fore*smoothstep(-3.,2.,p.y-ridge-6.);
        }
        if(!i) {

            float cut=smoothstep(657.,667.,p.y);
            sleeve*=mix(cut,1.,smoothstep(662.,683.,p.x));
            b+=float3(.112,.063,.028)*exp(-sq((p.y-(628.+.17*(p.x-540.)))/8.));
        }
        c=mix(b,c,sleeve);
        // Roll the rim over the wrist, with a cooler contact edge under it.
        float2 dx=float2(0.,1.);
        float cap=1.-m.sample(pix,p-2.8*dx,id-1).r;
        float bottom=1.-m.sample(pix,p+1.8*dx,id-1).r;
        float bounce=1.-m.sample(pix,p+6.4*dx,id-1).r;
        float band=1.-m.sample(pix,p-9.*dx,id-1).r;
        float u=i?smoothstep(940.,1000.,p.x):1.-smoothstep(615.,675.,p.x);
        float w=i?smoothstep(654.,691.,p.y+.40*(p.x-957.)):smoothstep(640.,686.,p.y-.30*(p.x-629.));
        float3 shade=i?float3(.235,.112,.133):float3(.054,.041,.073);
        c=mix(c,shade,u*(w*.41+.16*bounce));
        c+=u*(i?float3(.12,.056,.038):float3(.068,.031,.017))*band;
        c=mix(c,i?float3(.985,.601,.299):float3(.544,.231,.089),u*.77*cap);
        c=mix(c,i?float3(.118,.051,.093):float3(.052,.035,.082),bottom*u*.93);
    }
    // Retouch only the normally hidden side of the articulation. Do not
    // carry baked-in glints from one surface onto a neighbouring surface.
    if(id==1) {
        float y=618.-.8*(p.x-218.);
        float base=smoothstep(198.,233.,p.x)*smoothstep(-22.,0.,p.y-y);
        c=mix(c,float3(.092,.069,.084)+.026*smoothstep(633.,551.,p.y),base);
    }
    if(id==2) {
        float u=(1.-smoothstep(1463.,1506.,p.x))*smoothstep(502.,555.,p.y);
        c=mix(c,mix(float3(.192,.113,.167),float3(.313,.173,.187),smoothstep(579.,492.,p.y)),u);
    }
    // Rear shin under the hip.
    if(id==3) {
        float fill=smoothstep(361.,380.,p.x)*(1.-smoothstep(642.,661.,p.y));
        c=mix(c,mix(float3(.114,.065,.071),float3(.046,.038,.067),smoothstep(590.,650.,p.y)),fill);
    }
    if(id==4){
        float w=max(k[22].y,smoothstep(259.,269.,k[10].x)*(1.-smoothstep(409.,433.,k[10].x)))*(1.-smoothstep(1263.,1282.,p.x))*(1.-smoothstep(630.,656.,p.y));
        float3 shade=mix(float3(.238,.112,.159),float3(.496,.268,.29),smoothstep(602.,653.,p.y));
        if(k[10].x>260.)shade*=.9+.1*smoothstep(1243.,1259.,p.x);
        c=mix(c,shade,w);
    }
    if(id==7){
        float mask=smoothstep(.07,.33,k[24].y)*smoothstep(382.,406.,p.x);
        float cutoff=607.+19.*smoothstep(400.,473.,p.x);
        if(k[10].x>260.){
            float a=saturate((p.x-416.)/132.);
            cutoff=608.-36.*a*a+13.*sin(M_PI_F*a);
            mask=max(mask,k[24].y*smoothstep(413.,473.,p.x));
            c=mix(c,float3(.093,.063,.087),.77*k[24].y*smoothstep(455.,507.,p.x)*smoothstep(529.,600.,p.y));
        }
        float socketShade=smoothstep(383.,403.,p.x)*(1.-smoothstep(454.,474.,p.x))*smoothstep(553.,585.,p.y);
        c=mix(c,float3(.105,.073,.087),socketShade*mask);
        alpha*=1.-mask*smoothstep(cutoff-2.,cutoff+1.,p.y);
        float weight=smoothstep(478.,497.,p.x)*(1.-smoothstep(642.,660.,p.y));
        c=mix(c,mix(float3(.069,.059,.082),float3(.124,.082,.091),smoothstep(632.,505.,p.y)),weight);
    }
    if(id==8) {
        float surface=smoothstep(.18,.50,k[31].w);
        float branch=smoothstep(259.,269.,k[10].x)*(1.-smoothstep(407.,433.,k[10].x));
        branch=max(branch,k[40].w);
        float underArm=smoothstep(1080.,1125.,p.x)*(1.-smoothstep(1246.,1270.,p.x))*smoothstep(558.,610.,p.y);
        float3 rib=mix(float3(.93,.633,.51),float3(.455,.235,.267),smoothstep(572.,653.,p.y+.3*(p.x-1160.)));
        float belly=655.-.29*(p.x-1120.)+15.*(1.-smoothstep(1092.,1140.,p.x));
        float chestMask=smoothstep(1090.,1093.,p.x)*(1.-smoothstep(1238.,1270.,p.x));
        rib+=float3(.118,.086,.077)*exp(-sq((p.y-belly+9.)/4.));
        rib*=1.-.22*smoothstep(-6.,1.,p.y-belly);
        belly+=branch*(-10.-5.*sin((p.x-1130.)*.018)-7.*smoothstep(1185.,1248.,p.x));
        chestMask=mix(chestMask,smoothstep(1090.,1093.,p.x)*(1.-smoothstep(1286.,1320.,p.x)),branch);
        alpha*=1.-surface*chestMask*smoothstep(-1.,1.,p.y-belly);
        underArm=max(underArm,branch*smoothstep(1114.,1160.,p.x)*(1.-smoothstep(1255.,1294.,p.x))*smoothstep(556.,589.,p.y));
        rib+=branch*float3(.17,.10,.09)*exp(-sq((p.y-belly+7.)/4.));
        rib*=1.-.49*branch*smoothstep(-5.,0.,p.y-belly);
        c=mix(c,rib,underArm*surface);
        // Continue the cream shoulder behind the independently swiveling ear.
        float u=(1.-smoothstep(1211.,1233.,p.x));
        float3 neck=mix(float3(.811,.507,.438),float3(1.,.837,.666),saturate((565.-p.y)/145.));
        float rim=exp(-sq((p.y-414.)/4.));
        neck+=rim*float3(.0,.068,.094);
        float earBack=571.-.49*(p.x-1130.)-.007*sq(max(0.,p.x-1162.));
        float top=1.-smoothstep(earBack-9.,earBack+14.,p.y);
        c=mix(c,neck,top*u);
        float chin=(1.-smoothstep(1100.,1155.,p.x))*smoothstep(503.,564.,p.y)*(1.-smoothstep(623.,656.,p.y));
        float3 chest=mix(float3(.56,.324,.296),float3(.947,.673,.53),saturate((655.-p.y)/74.));
        float tuft=p.y-(628.+.22*(p.x-1040.)-.0035*sq(p.x-1068.));
        chest+=float3(.084,.067,.04)*smoothstep(0.,4.,tuft)*(1.-smoothstep(11.,15.,tuft));
        c=mix(c,chest,chin);
        // Light across the clavicle and short chest tufts below the chin.
        float u2=(1.-smoothstep(1095.,1154.,p.x))*(1.-smoothstep(621.,662.,p.y));
        float root=saturate((p.x-956.)/122.);
        float y0=590.+0.35*(p.x-1000.);
        float3 under=mix(float3(.45,.228,.217),float3(.92,.624,.478),saturate((p.y-y0+46.)/78.));
        under*=.82+.18*root;
        float t0=p.y-594.-.61*(p.x-994.)+.004*sq(p.x-988.);
        float t1=p.y-618.-.80*(p.x-994.)+.004*sq(p.x-988.);
        under+=float3(.122,.105,.087)*smoothstep(-4.,8.,t0)*(1.-smoothstep(8.,20.,t0));
        under+=float3(.137,.091,.055)*smoothstep(-2.,3.,t1)*(1.-smoothstep(3.,10.,t1));
        under+=.13*exp(-sq((p.y-610.-.6*(p.x-997.)+.006*sq(p.x-1002.))/2.))*smoothstep(1060.,1000.,p.x);
        c=mix(c,under,u2);
        float outline=1.-m.sample(pix,p-float2(2.5,0.),7).r;
        c=mix(c,float3(1.,.726,.47),outline*u2*.89);
    }
    if(i && k[34].x+k[34].y>0.){
        float rim=1.-m.sample(pix,p+float2(-5.,6.),id-1).r;
        float3 frost=float3(.15,.69,1.);
        float glint=smoothstep(501.,700.,p.y);
        c+=frost*(.23*glint+.46*rim)*k[34].x;
        c+=frost*(.27*glint+.26*rim)*glint*k[34].y;
    }
    if(k[10].x>=165.){
        float2 q=rigPoint((v.clip.xy-k[18].yz-float2(836.,535.))/k[18].x+float2(836.,535.));
        if(!i && k[37].x>0.) {
            float rim=1.-m.sample(pix,p+float2(-4.,5.),id-1).r;
            float foot=smoothstep(521.,700.,p.y);
            c+=float3(.062,1.,.84)*(.10*foot*k[37].x+(.25*rim+.06*foot)*k[37].y);
        }
        if(k[40].z+k[40].y>0.){
            float f=k[40].x;
            float3 glow=f<569.?float3(.49,.32,1.):f<676.?float3(.1,.8,1.):f<780.?float3(1.,.68,.12):f<868.?float3(.08,1.,.76):f<966.?float3(1.,.61,.08):f<1091.?float3(.54,.35,1.):float3(1.,.25,.04);
            float rim=1.-m.sample(pix,p+float2(i?-5.:5.,-5.),id-1).r;
            float strength=i?k[40].y:k[40].z;
            c+=glow*strength*(.32*rim+.044);
        }
        float2 delta=q-k[27].xy;
        if(k[10].x>260.){
            float rim=(id==7?0.:1.-m.sample(pix,p+float2(i?-4.:4.,2.),id-1).r);
            float gleam=k[35].x*(.25*rim+.16)*bump(delta,float2(352.,255.));
            float charge=k[35].y*bump(q-float2(936.+k[8].x,696.-k[8].y),float2(195.,102.));
            c+=float3(.11,.56,1.)*(gleam+.28*charge+.18*k[35].z*rim);
        }
        c+=k[18].w*k[28].rgb*(.37*bump(delta,float2(147.,117.))+.11*bump(delta,float2(263.,177.)));
        return float4(c*v.light,alpha);
    }
    if(k[10].x>=114.) {
        float2 light=rigPoint(v.clip.xy)-float2(703.,590.);
        float3 frost=float3(.13,.65,1.);
        c+=k[18].w*frost*(.35*bump(light,float2(131.,106.))+.12*bump(light,float2(278.,171.)));
        return float4(c*v.light,alpha);
    }
    float2 location=rigPoint(v.clip.xy)-float2(885.,591.);
    c+=k[18].w*float3(1.,.43,.12)*(.32*bump(location,float2(131.,110.))+.13*bump(location,float2(278.,186.)));
    return float4(c*v.light,alpha);
}

struct Flame {
    float4 clip [[position]];
    float4 rgb;
};
vertex Flame fx(uint n [[vertex_id]],device const float4 *v [[buffer(0)]],Score k [[buffer(1)]]) {
    float2 q=stagePoint(v[n*2].xy);
    q=(q-float2(836.,535.))*k[18].x+float2(836.,535.)+k[18].yz;
    return Flame{float4(q*float2(2./1672.,-2./941.)+float2(-1.,1.),0.,1.),float4(v[n*2].zw,v[n*2+1].xy)};
}
fragment float4 emission(Flame v [[stage_in]]) {return v.rgb;}
