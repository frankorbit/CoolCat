"use strict";
function specialDrive(p,b,t,dx){
 const k=p.k;
 if(k==="prop"||k==="whisk"||k==="buzz")p.rot+=dt*25;
 if(k==="claw")p.rot=dx<435?.48+.51*sin(t*14):0;
 if(k==="flail"){p.rate=8.7;p.angle+=p.rate*dt;return}
 if(k==="hammer"){
   const target=dx<455&&t%.51<.16?103:58;
   p.slide=clamp((target-p.ext)/dt,-375,1110);p.ext+=p.slide*dt;return
 }
 if(!["scythe","stamp","meteor"].includes(k))return;
 if(dx<430&&t-p.last>1.24)p.last=t;
 const phase=t-p.last;
 const swing=k==="meteor"?.12+.95*sin(t*5.2):k==="stamp"?(phase<.2?-1.51:phase<.44?.33:-.76):(phase<.34?.41:-.7);
 p.rate=clamp((p.a*rad+swing-p.angle)/dt,k==="scythe"?-10:-4.2,k==="stamp"?12:5.5);
 p.angle+=dt*p.rate
}
function edgeShape(p,arm){
 const l=p.ext,k=p.k;
 for(let i=12;i<l-6;i+=16)arm(i,0,k==="buzz"?14:8,k==="buzz"?1.22:.07);
 switch(k){
 case "claw":
   for(const s of [-1,1]){arm(l-9,s*(22-10*p.rot),12,.76);arm(l+11,s*(25-20*p.rot),11,p.rot>.54?1.5:.7)}break;
 case "hammer":arm(l,0,21,p.slide>0?1.78:.35);break;
 case "whisk":arm(l,0,19,1.1);arm(l-21,0,15,.7);break;
 case "shovel":for(let s of [-1,0,1])arm(l+s*9,s*16,10,.49);break;
 case "scythe":arm(l,0,11,.67);arm(l+2,16,10,1.1);arm(l-11,29,9,1.22);break;
 case "prod":for(let s of [-1,1])arm(l+6,s*9,8,.76);break;
 case "stamp":for(let s of [-1,0,1])arm(l+s*15,6,13,p.rate>0?1.79:.36);break;
 default:arm(l,0,parts[k].size,k==="meteor"?1.2:1.03);
 }
}
function specialHit(r,v,p,other,x,y){
 const arm=other.p,t=r.t;
 if(!arm||!other.active||t-(arm.struck??-1)<.43)return;
 const k=arm.k,s=other.b.side;
 if(k==="whisk"||k==="shovel")kick(v,x,y,s*(k==="shovel"?2460:770),k==="whisk"?-3620:-1120);
 if(k==="scythe"&&arm.rate<0)kick(v,x,y,-s*2360,-1860);
 if(k==="prod"){v.stun=t+.26;powerEvent(r,"wave",v,x,y,.5,k)}
 if(k==="meteor"&&v.type!=="noodle")v.burn=t+1.18;
 arm.struck=t;
}
function chassisDrive(r,b){
 const t=r.t,h=b.type;
 if(h==="saucer")b.vy-=dt*565;
 if(h==="bat"&&b.vy>0)b.vy*=1-6*dt;
 if(h==="melon")b.w-=clamp(6*b.w+13*angleOf(b.a),-25,25)*dt;
 if((h==="racer"&&t<.42)||(h==="rocket"&&(t<.29||t>1.36&&t<1.74)))b.vx+=b.side*dt*720;
 for(const p of b.parts)if(p.k==="rescue"&&t-p.hurt>.67)p.hp=min(parts[p.k].hp,p.hp+dt*4.6);
}
function specialDevice(r,b,p,enemy,x,y,u,v){
 const t=r.t,k=p.k;
 if(k==="prop")kick(b,x,y,u*dt*12200,v*dt*12200);
 if(k==="anchor")kick(b,x,y,0,dt*14200);
 if(k==="ramjet"&&t<.5){kick(b,x,y,-u*dt*33100,-v*dt*33100);p.glow=t+.06}
 if(k==="parasol"&&b.vy>120)kick(b,x,y,0,-dt*min(27100,b.vy*115));
 if(t<p.next)return;
 if(k==="winch"&&hypot(enemy.x-x,enemy.y-y)<470){
   const s=Math.sign(enemy.x-x);
   kick(enemy,enemy.x,enemy.y+17,-s*3900,-500);kick(b,x,y,s*2300,0);
   powerEvent(r,"rope",b,x,y,1,k,enemy.x,enemy.y);p.next=t+1.58
 }
 if(k==="spray"&&(b.burn>t||b.freeze>t)){
   b.burn=b.freeze=0;powerEvent(r,"wave",b,x,y,1,k);p.next=t+1.18
 }
 if(k==="stitch"&&(!b.ranked||t>=(b.sewAt??0))){
    const q=b.parts.reduce((a,z)=>a.hp/parts[a.k].hp<z.hp/parts[z.k].hp?a:z);
    if(q.hp>=parts[q.k].hp-1)return;
    q.hp=min(parts[q.k].hp,q.hp+11);const pt=transform(b,q.x,q.y);powerEvent(r,"fix",b,pt.x,pt.y,1,k);b.sewAt=p.next=t+1.35
 }
}
function intercept(r,b,s){
 for(const p of b.parts){
   if(b.ranked&&(b.interceptAt??0)>r.t)break;
   if((p.k!=="reflect"&&p.k!=="radar")||r.t<p.next||b.stun>r.t)continue;
   const q=pose(p),z=transform(b,q.x,q.y),mirror=p.k==="reflect";
   if(hypot(z.x-s.x,z.y-s.y)>(mirror?68:155)+s.r)continue;
   powerEvent(r,"beam",b,z.x,z.y,.65,p.k,s.x,s.y);p.next=r.t+(mirror?1.37:1.02);
   b.interceptAt=r.t+.65;
   if(!mirror)return "drop";
   s.side=b.side;s.vx*=-1;s.vy*=-1;s.first=false;s.born=r.t;return "return";
 }
}
function curveShot(s,t,b){
 const age=t-s.born;
 if(s.k==="echo")s.r=min(45,7+age*44);
 if(s.k==="boomer"&&age>.63&&!s.turned){s.vx*=-1;s.vy*=-1;s.turned=true}
 if(s.k==="fish"){
    const a=Math.atan2(s.vy,s.vx*s.side),speed=hypot(s.vx,s.vy);
    const dir=a+clamp(angleOf(Math.atan2(b.y-s.y,(b.x-s.x)*s.side)-a),-dt*1.38,dt*1.38);
    s.vx=speed*cos(dir)*s.side;s.vy=speed*sin(dir)
 }
}
function aimPin(b,target,dir,end){
 const wheels=target.parts.filter(p=>parts[p.k].r).map(p=>transform(target,p.x,p.y));
 const distance=q=>hypot(q.x-end.x,q.y-end.y);
 if(!wheels.length)return dir;
 const q=wheels.reduce((a,x)=>distance(a)<distance(x)?a:x);
 return dir+clamp(angleOf(Math.atan2(q.y-end.y,(q.x-end.x)*b.side)-dir),-.5,.5)
}
