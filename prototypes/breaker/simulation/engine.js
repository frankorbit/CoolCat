"use strict";
const TAU=Math.PI*2,rad=Math.PI/180, dt=1/180,W=1240,H=510,F=444;
const clamp=(a,l,h)=>Math.max(l,Math.min(h,a)), {cos,sin,hypot,abs,max,min,PI}=Math;
const clone=x=>JSON.parse(JSON.stringify(x));
const parts={
 mini:{n:"竞速轮",tip:"轻快 · 贴地",r:25,m:1.25,hp:42,speed:455,grip:.94},
 tire:{n:"越野轮",tip:"抓地 · 均衡",r:36,m:2.05,hp:54,speed:352,grip:1.43},
 big:{n:"巨齿轮",tip:"高底盘 · 重型",r:49,m:3.1,hp:69,speed:290,grip:1.58},
 saw:{n:"飞旋锯",tip:"高速切削",m:2.55,hp:59,len:65},
 axe:{n:"摆臂斧",tip:"蓄势下劈",m:2.9,hp:58,len:105},
 fork:{n:"掀翻铲",tip:"挑起底盘",m:2.4,hp:66,len:104},
 fist:{n:"弹簧拳",tip:"水平击退",m:2.25,hp:51,len:79}
};
const blueprints=[
 {name:"双刃先锋",kit:[['tire',-72,36],['tire',64,36],['saw',89,15,0],['axe',59,-31,-7]]},
 {name:"铁铲猛将",kit:[['tire',-80,34],['mini',57,38],['fork',89,32,0],['fist',58,-30,0]]},
 {name:"高脚旋风",kit:[['big',-72,38],['big',59,39],['saw',94,6,16],['saw',57,-32,-28]]},
 {name:"轻装快斧",kit:[['mini',-57,31],['mini',36,31],['axe',83,-27,4]]},
 {name:"重拳铁骑",kit:[['big',-76,35],['tire',69,41],['fist',93,-11,8],['fork',85,37,3]]}
];
const build=i=>blueprints[i].kit.map(([k,x,y,a=0])=>({k,x,y,a}));
const angleOf=a=>Math.atan2(sin(a),cos(a));
function massProps(kit,type="courier"){
 const h=frameset[type];let m=h.m,x=(h.mx??-.92)*m,y=(h.my??(-.2*h.h))*m;
 for(const p of kit){
  const d=parts[p.k],a=p.a*rad+d.rest,l=(p.k==="fist"?59:d.len||0)*.55;
  m+=d.m;x+=d.m*(p.x+l*cos(a));y+=d.m*(p.y+l*sin(a));
 }
 x/=m;y/=m;
 let I=h.profile?h.m*(h.inertia+(h.mx-x)**2+(h.my-y)**2):h.m*((h.w*h.w+h.h*h.h)/3+120+x*x+(y+h.h*.2)**2);
 for(const p of kit){
  const d=parts[p.k],a=p.a*rad+d.rest,l=(p.k==="fist"?59:d.len||0)*.55;
  I+=d.m*((p.x+l*cos(a)-x)**2+(p.y+l*sin(a)-y)**2+(d.r||d.len*.54)**2*.5);
 }
 return {m,x,y,I};
}
// 所有安装坐标都在车身本地空间内，车头朝右。右侧车辆只在转换时镜像一次。
function transform(b,x,y){
 const xx=x*b.side-b.cx,yy=y-b.cy;
 return {x:b.x+cos(b.a)*xx-sin(b.a)*yy,y:b.y+sin(b.a)*xx+cos(b.a)*yy};
}
function pose(p){
 const t=p.angle,k=p.k;
 if(parts[k].r)return {x:p.x,y:p.y,a:p.rot,rot:0};
 if(k==="saw")return {x:p.x+65*cos(t),y:p.y+65*sin(t),a:t,rot:p.rot};
 if(k==="fist"||k==="pike"||k==="hammer")return {x:p.x+p.ext*cos(t),y:p.y+p.ext*sin(t),a:t,rot:0};
 return {x:p.x+parts[k].len*cos(t),y:p.y+parts[k].len*sin(t),a:t,rot:0};
}
function assemble(kit,side,type="courier"){
 const h=frameset[type];
 const props=massProps(kit,type),cx=props.x*side,cy=props.y;
 const height=max(45,...kit.map(p=>p.y+(parts[p.k].r||0)));
 const b={side,x:side*(234-W/2)+cx,y:F-height+cy-9,cx,cy,m:props.m,I:props.I,vx:0,vy:0,a:0,w:0,type,maxHP:h.hp,hp:h.hp,freeze:0,stun:0,burn:0,nextBurn:0,parts:[],hurt:-5,flips:0,up:true,tip:0,lastBoost:-5,ground:0};
 b.parts=kit.map(makePart);
 // 向下安装的长武器可能比轮子更低，开局先放到桌面上方，避免深度穿透。
 const floorTouch=Math.max(...colliders(b).map(c=>c.y+c.r));
 if(floorTouch>F)b.y-=floorTouch-F+2;
 const edges=colliders(b).map(c=>W/2+c.x*side-c.r);b.x+=side*max(0,16-min(...edges));
 return b;
}
// 驱动上限按轮缘推力标定，转动惯量为 m·r²/2。否则小轮即使目标速度高也很难起步。
const wheelForce={mini:3720,tire:2804.4,big:4450,puck:2200,clamp:4947.6,jump:2356,nail:4848.8,turbo:6200,
 snow:3952,shielded:2910,coin:2450,drum:3980,thornRoll:4001.4,flywheel:3600,brake:3283.2,rescue:3556.8};
function motor(b,enemy,t){
 const dest=Math.sign(enemy.x-b.x)||b.side;
 const dx=abs(enemy.x-b.x);
 for(const p of b.parts){
   const key=p.k,d=parts[key];
   if(d.r){
     const factor=(b.freeze>t&&key!=="snow"?.14:1)*(key==="brake"&&dx<305?0:key==="flywheel"?min(1.5,.61+t*.57):1)*(travel(b,"battery")?1.36:1)*(key==="turbo"&&t%2.3<.68?1.85:1);
     const goal=dest*b.side*d.speed/d.r*factor*(b.drive??1);
     const maxChange=2*wheelForce[key]/(d.m*d.r)*dt*(b.drive??1);
     const change=clamp(goal-p.omega,-maxChange,maxChange);
     p.omega+=change;
     b.w-=change*b.side*d.m*d.r*d.r*.5/b.I;
     p.rot+=dt*p.omega;
   }else if(d.custom){customDrive(p,b,enemy,t,dx)
   }else if(key==="saw"){
     p.omega=-20;p.rot+=p.omega*dt;
   }else{
     if(p.phase<0&&dx<({fork:306,axe:409,fist:366})[key]&&t-p.last>({fork:1.14,axe:1.02,fist:.86})[key]){
       p.phase=0;p.last=t;
     }
     let target=p.a*rad;
     if(key==="axe")target+=p.phase<0?-.98:p.phase<.13?-1.36:p.phase<.36?.28:-.98;
     if(key==="fork")target+=p.phase<0?.155:p.phase<.12?.19:p.phase<.35?-.97:.155;
     const speed=key==="axe"?(target>p.angle?10.8:3.7):(target<p.angle?10.4:3.1);
     p.rate=clamp((target-p.angle)/dt,-speed,speed);
     p.angle+=p.rate*dt;
     if(key==="fist"){
       const reach=p.phase>=.10&&p.phase<.26?143:59;
       p.slide=clamp((reach-p.ext)/dt,-325,910);p.ext+=p.slide*dt;
     }
     if(p.phase>=0){p.phase+=dt;if(p.phase>.74)p.phase=-1}
   }
 }
}
// 刚体由一组圆形接触面构成。铲尖、斧刃和锯齿都参与碰撞，运动的工具带有自身的接触点速度。
function colliders(b){
 const list=[];
 const put=(x,y,r,p=null,vx=0,vy=0,spin=0,active=0)=>{
   const pos=transform(b,x,y),u=cos(b.a),v=sin(b.a);
   list.push({b,p,x:pos.x,y:pos.y,r,vx:vx*b.side*u-vy*v,vy:vx*b.side*v+vy*u,spin:spin*b.side,active});
 };
 if(b.scrap){
  const d=parts[b.key];
  if(d.r)put(0,0,d.r);
  else if(d.custom)scrapShapes(b.key,put);
  else if(b.key==="saw"){put(0,0,39);put(-36,0,11)}
  else if(b.key==="axe"){put(0,0,22);put(-30,0,8);put(-56,0,8);put(-81,0,9);put(-99,0,11)}
  else if(b.key==="fork"){for(let j=0;j<=4;j++)put(-j*24,0,6+j*2)}
  else {put(0,0,24);put(-31,0,10);put(-52,0,10)}
  return list;
 }
 shellShapes(b.type||"courier",put);
 for(const p of b.parts){
   const d=parts[p.k],q=pose(p),a=p.angle,u=cos(a),v=sin(a);
   if(d.r){put(p.x,p.y,d.r,p,0,0,p.omega,p.k==="nail"?.75:p.k==="thornRoll"?min(1.34,abs(p.omega)*.133):0);continue}
   if(d.custom){extraShapes(p,put);continue}
   if(p.k==="saw"){
     put(q.x,q.y,37,p,0,0,p.omega,1);
     for(let i=0;i<7;i++){
       const a=p.rot+i*TAU/7,rx=36*cos(a),ry=36*sin(a);
       put(q.x+rx,q.y+ry,7,p,-ry*p.omega,rx*p.omega,p.omega,1);
     }
   }else if(p.k==="fist"){
     put(q.x,q.y,25,p,p.slide*u,p.slide*v,0,p.slide>0?1.2:.2);
     put(q.x-23*u,q.y-23*v,16,p,p.slide*u,p.slide*v,0,.25);
   }else{
     const arm=(l,h,r,factor)=>{
       const x=l*u-h*v,y=l*v+h*u;
       put(p.x+x,p.y+y,r,p,-p.rate*y,p.rate*x,p.rate,factor);
     };
     if(p.k==="axe"){
       arm(40,0,8,.15);arm(74,0,8,.18);arm(105,-9,15,.45);arm(105,12,20,p.rate>0?1.5:.7);
     }else{
       for(let i=0;i<=5;i++)arm(13+i*18,0,16-i*2,p.rate<0?.86:.23);
     }
   }
 }
 return list;
}
const fixed={x:0,y:0,w:0,vx:0,vy:0,I:Infinity,m:Infinity,wall:true};
const wall={b:fixed,x:0,y:0,vx:0,vy:0,spin:0,active:0};
function kick(b,x,y,ix,iy){
 if(b.wall)return;
 b.vx+=ix/b.m;b.vy+=iy/b.m;
 b.w+=((x-b.x)*iy-(y-b.y)*ix)/b.I;
}
function surface(c,x,y){
 const b=c.b;
 return [b.vx-b.w*(y-b.y)+c.vx-c.spin*(y-c.y),b.vy+b.w*(x-b.x)+c.vy+c.spin*(x-c.x)];
}
function contact(A,B,x,y,nx,ny,depth){
 const a=A.b,b=B.b;
 const arx=x-a.x,ary=y-a.y,brx=x-b.x,bry=y-b.y;
 const denom=(dx,dy)=>1/a.m+1/b.m+(arx*dy-ary*dx)**2/a.I+(brx*dy-bry*dx)**2/b.I;
 const va=surface(A,x,y),vb=surface(B,x,y);
 const speed=(va[0]-vb[0])*nx+(va[1]-vb[1])*ny;
 const wheelA=A.p&&parts[A.p.k].r,wheelB=B.p&&parts[B.p.k].r;
 const rubber=wheelA||wheelB;
 const spring=[A.p?.k,B.p?.k].some(k=>k==="jump"||k==="spring");
 const e=speed>74&&spring?.84:speed>74?(b.wall?(a.scrap?.44:.14):.28):0;
 const grip=b.wall?(wheelA?parts[A.p.k].grip:a.scrap?.50:.42):rubber?.59:.39;
 const spinD=(c,r)=>r?2/parts[c.p.k].m:0;
 return {A,B,a,b,x,y,nx,ny,depth,speed,grip,wheelA,wheelB,
  bias:min(130,max(0,depth-.25)*.21/dt)+max(0,speed)*e,
  kn:1/denom(nx,ny),kt:1/(denom(-ny,nx)+spinD(A,wheelA)+spinD(B,wheelB)),j:0,jt:0};
}
// 迭代法线冲量和摩擦冲量。摩擦同时改变轮速，悬空的车轮不能驱动车身。
function solve(c,weight=1){
 const {A,B,a,b,x,y,nx,ny,grip,kn,kt,bias}=c;
 const va=surface(A,x,y),vb=surface(B,x,y),u=va[0]-vb[0],v=va[1]-vb[1];
 let j=(u*nx+v*ny+bias)*kn*weight;
 j=max(-c.j,j);c.j+=j;
 let f=(-u*ny+v*nx)*kt*weight;
 f=clamp(f+c.jt,-grip*c.j,grip*c.j)-c.jt;c.jt+=f;
 if(weight!==1){c.dj=j;c.df=f;return}
 applyImpulse(c,j,f)
}
function applyImpulse(c,j,f){
 const {A,B,a,b,x,y,nx,ny}=c;
 if(!j&&!f)return;
 const ix=j*nx-f*ny,iy=j*ny+f*nx;
 kick(a,x,y,-ix,-iy);kick(b,x,y,ix,iy);
 for(const [o,r] of [[A,c.wheelA],[B,c.wheelB]])if(r){
   const dw=-2*f/(parts[o.p.k].m*r);
   o.p.omega+=dw*o.b.side;o.spin+=dw;
   o.b.w-=dw*.5*parts[o.p.k].m*r*r/o.b.I;
 }
}
function contacts(bodies,t){
 let res=[];
 const groups=bodies.map(colliders);
 for(let i=0;i<groups.length;i++){
   const a=bodies[i];
   for(const s of groups[i]){
    if(s.y+s.r>F){res.push(contact(s,wall,s.x,F,0,1,s.y+s.r-F));a.ground=t}
    if(s.y-s.r<4)res.push(contact(s,wall,s.x,4,0,-1,4-s.y+s.r));
    if(s.x-s.r<12-W/2)res.push(contact(s,wall,12-W/2,s.y,-1,0,12-W/2-s.x+s.r));
    if(s.x+s.r>W/2-12)res.push(contact(s,wall,W/2-12,s.y,1,0,s.x-(W/2-12)+s.r));
   }
   for(let j=i+1;j<groups.length;j++){
     const b=bodies[j];
     if(abs(a.x-b.x)>610||abs(a.y-b.y)>610)continue;
     if((b.owner===a&&t-b.born<.19)||(a.owner===b&&t-a.born<.19))continue;
     for(const s of groups[i])for(const u of groups[j]){
       const dx=u.x-s.x,dy=u.y-s.y,rr=s.r+u.r,r2=dx*dx+dy*dy;
       if(r2>=rr*rr||r2<1e-8)continue;
       const d=Math.sqrt(r2),nx=dx/d,ny=dy/d;
       res.push(contact(s,u,(s.x+u.x+nx*(s.r-u.r))/2,(s.y+u.y+ny*(s.r-u.r))/2,nx,ny,rr-d));
     }
   }
 }
 return res;
}
