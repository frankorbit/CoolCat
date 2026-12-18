"use strict";
function powerEvent(r,kind,b,x,y,power,k,ex=x,ey=y){
 r.log.push({t:r.t,kind,side:b.side,x:x+W/2,y,power,k,ex:ex+W/2,ey,text:""})
}
function injury(r,b,p,x,y,amount,kind){
 if(b.hp<=0||p&&!b.parts.includes(p))return;
 const t=r.t;
 if(p?.k==="shield")amount*=b.ranked?.72:.48;
 if(p?.k==="spring")amount*=.73;
 if(p?.k==="shielded")amount*=.65;
 if(p&&parts[p.k].r&&(b.type==="sail"||b.type==="bus"))amount*=.74;
 if(!p&&(b.type==="safe"||travel(b,"shock")))amount*=b.ranked?(travel(b,"shock")?.85:.90):.73;
 if(!p&&amount>9&&b.type==="toast"&&t-(b.bounceTime??-2)>1.15&&t-b.ground<.19&&!(b.glued>t)){
   b.vy=min(b.vy,-328);b.bounceTime=t;powerEvent(r,"wave",b,b.x,b.y,.8,"fuse")
 }
 const hit=p||b;
 hit.hurt=t;hit.hp=max(0,hit.hp-amount);
 if(p)b.hp=max(0,b.hp-amount*(p.k==="shield"?.11:.36));
 if(b.hp<=0){
   const spare=b.parts.find(q=>q.k==="fuse"&&!q.spent&&q.hp>0);
   if(spare&&(!b.ranked||!b.saved)){spare.spent=true;b.saved=true;b.hp=b.ranked?15:21;powerEvent(r,"fix",b,b.x,b.y,1.4,"fuse")}
 }
 if(amount>4){
  r.lastHit=t;r.add("hit",b,x,y,"",min(1.6,amount/18));
  if((p||b).hp<.5*(p?parts[p.k].hp:b.maxHP))powerEvent(r,"chips",b,x,y,.8,kind)
 }
 if(p&&p.hp<=0)r.detach(b,p);
}
function runDevice(r,b,p,other){
 const k=p.k,d=parts[k],t=r.t;
 const q=pose(p),z=transform(b,q.x,q.y),x=z.x,y=z.y;
 const a=b.a+b.side*p.angle,u=cos(a)*b.side,v=sin(a)*b.side;
 if(d.v3)return specialDevice(r,b,p,other,x,y,u,v);
 if(k==="wing")kick(b,x,y,0,-dt*min(b.m*1220,16700));
 if(k==="gyro")b.w-=clamp(8*b.w+9*angleOf(b.a),-27,27)*dt;
 if(k==="jack"&&b.tip>.38&&t>=p.next){
  if(r.jump(b.side===1?0:1)){p.next=t+4.2;powerEvent(r,"wave",b,x,y,.7,k)}
 }
 if(k==="boost"){
   if(t%1.73<.385){
     kick(b,x,y,-u*29500*dt,-v*29500*dt);p.glow=t+.045;
   }
 }
 if(k==="repair"&&b.hp>0&&t>p.next&&(!b.ranked||t>=(b.fixAt??0))&&b.hp<b.maxHP-1){
   b.fixAt=t+2.25;p.next=t+1.95;b.hp=min(b.maxHP,b.hp+(b.ranked?6:7));powerEvent(r,"fix",b,x,y,1,k)
 }
 if(k==="pulse"&&t>=p.next){
   const e=other.x-x,f=other.y-y,l=hypot(e,f);
   if(l<252&&e*u+f*v>0){
     kick(other,other.x,other.y+25,4450*e/max(1,l),-2100);
     kick(b,x,y,-1100*u,-1100*v);p.next=t+2.35;powerEvent(r,"wave",b,x,y,1,k)
   }
 }
}
// 子弹沿炮管方向发射，发射点承受反冲。炮管口贴住敌车时也从支架外缘开始检测。
function fire(r,b,p){
 const k=p.k,d=parts[k],t=r.t;if(t<p.next)return;
 const a=b.a+b.side*p.angle,xx=cos(a)*b.side,yy=sin(a)*b.side;
 const base=transform(b,p.x,p.y),m=pose(p),end=transform(b,m.x,m.y);
 let dir=Math.atan2(yy,xx*b.side);
 if(k==="pin")dir=aimPin(b,r.cars[b.side===1?1:0],dir,end);
 const vel=d.vel*(travel(b,"charger")?1.32:1);
 for(const da of (k==="fan"?[-.42,-.21,0,.21,.42]:k==="ember"?[-.18,0,.18]:k==="pepper"?[-.24,-.12,0,.12,.24]:[0])){
   const vx=cos(dir+da)*vel*b.side,vy=sin(dir+da)*vel;
   r.shots.push({k,eff:p.eff,born:t,x:end.x,y:end.y,vx,vy,side:b.side,r:d.radius,life:k==="spark"?.34:k==="bomb"?1.24:k==="coil"?.25:2.25,bounce:k==="skip"?4:k==="bomb"?6:0,startX:base.x,startY:base.y,first:true});
 }
 const recoil=abs(d.push)*(b.type==="keys"?.09:.35);kick(b,base.x,base.y,-recoil*xx,-recoil*yy);
 p.next=t+((k==="hail"&&++p.burst%3!==0)?.097:d.cool*(travel(b,"cooler")?.69:1));
 p.glow=t+.085;powerEvent(r,"muzzle",b,end.x,end.y,.6,k)
}
function armory(r){
 for(const b of r.actors){
   const enemy=r.cars[b.side===1?1:0];
   chassisDrive(r,b);
   if(b.burn>r.t&&r.t>b.nextBurn){injury(r,b,null,b.x,b.y,1.5,"ember");b.nextBurn=r.t+.24}
   if(b.stun>r.t||b.hp<=0)continue;
   for(const p of b.parts){
     const d=parts[p.k];
     if(d.group===MOD)runDevice(r,b,p,enemy);
     if(d.group===FAR)fire(r,b,p)
   }
 }
 if(!r.shots.length)return;
 const shapes=r.cars.map(colliders);
 const impacts=[],shards=[];
 r.shots=r.shots.filter(s=>{
  const d=parts[s.k],k=s.k,index=s.side===1?1:0,b=r.cars[index],laser=k==="laser";
  if(laser&&b.ranked&&r.t>= (b.beamAt??0)){
   const mirror=b.parts.find(q=>q.k==="reflect"&&q.next<=r.t);
   if(mirror&&b.stun<=r.t){s.eff*=.38;b.beamAt=mirror.next=r.t+1.8;powerEvent(r,"wave",b,b.x,b.y,1,"reflect")}
  }
  if(!laser){
   const action=intercept(r,b,s);if(action)return action==="return";
   curveShot(s,r.t,b);
   if(k==="split"&&!s.shard&&r.t-s.born>.38){
     powerEvent(r,"blast",b,s.x,s.y,.82,k);
     for(const offset of [-.52,-.26,0,.26,.52]){
       const a=Math.atan2(s.vy,s.vx*s.side)+offset;
       shards.push({...s,shard:true,r:6,vx:cos(a)*642*s.side,vy:sin(a)*642,first:false})
     }
     return false
   }
  }
  const x0=s.first?s.startX:s.x,y0=s.first?s.startY:s.y;
  const oldX=s.x,oldY=s.y;s.first=false;
  s.vy+=d.gravity*dt;s.life-=dt;
  const x=s.x+s.vx*(laser?1470:dt),y=s.y+s.vy*(laser?1470:dt);
  const dx=x-x0,dy=y-y0,len=hypot(dx,dy)||1,ux=dx/len,uy=dy/len;
  let cut=len,hit=null;
  // 线段扫掠，避免高速弹在两次模拟间穿过细小支点。
  for(const c of shapes[index]){
    const a=c.x-x0,f=c.y-y0,proj=a*ux+f*uy,off=a*uy-f*ux,radius=s.r+c.r;
    if(abs(off)>radius)continue;
    const delta=Math.sqrt(max(0,radius*radius-off*off));
    const enter=proj-delta;
    if(enter<=cut&&proj+delta>=0){cut=max(0,enter);hit=c}
  }
  s.x=x0+ux*cut;s.y=y0+uy*cut;
  if(laser)powerEvent(r,"beam",b,oldX,oldY,1,k,s.x,s.y);
  if(!hit&&s.y+s.r>=F&&s.bounce>0&&s.vy>0){
    s.bounce--;s.y=F-s.r;s.vy*=-.68;s.vx*=k==="bomb"?.46:.94
  }
  const stop=s.life<=0||s.y>F||s.y<0||abs(s.x)>W/2;
  if(!hit&&!laser&&!stop)return true;
  if(hit||k==="bomb"||k==="lob"||k==="rock"){
    const splash=k==="rock"||k==="bomb"||k==="lob";
    powerEvent(r,splash?"blast":"splash",b,s.x,s.y,splash?1.4:.65,k);
    if(hit){
      impacts.push({b,p:hit.p,s,scale:s.shard?.47:1});
      if(k==="tar"){b.glued=r.t+1.86;b.vx*=.32}
      if(k==="gust")b.w-=s.side*4.13;
      if(k==="siphon"){
        const caster=r.cars[1-index];if(caster.hp>0)caster.hp=min(caster.maxHP,caster.hp+(b.ranked?4:7));
        powerEvent(r,"rope",caster,caster.x,caster.y,1,k,s.x,s.y);powerEvent(r,"fix",caster,caster.x,caster.y,.85,k)
      }
      if(k==="ice"&&b.type!=="sub")b.freeze=r.t+1.26;
      if(k==="coil")b.stun=r.t+.56;
      if((k==="spark"||k==="ember")&&b.type!=="noodle")b.burn=r.t+1.16;
      if(k==="magnet")powerEvent(r,"rope",b,transform(r.cars[1-index],0,0).x,r.cars[1-index].y,1,k,s.x,s.y);
    }
    if(splash){
      const reached=new Set(hit?[hit.p]:[]);
      for(const c of shapes[index]){
       if(reached.has(c.p)||hypot(c.x-s.x,c.y-s.y)>c.r+95)continue;
       reached.add(c.p);impacts.push({b,p:c.p,s,scale:.34})
      }
    }
  }
  return false
 });
 r.shots.push(...shards);
 for(const {b,p,s,scale} of impacts){
  const d=parts[s.k],speed=hypot(s.vx,s.vy)||1,impulse=d.push*scale*s.eff*(b.ranked?.82:1);
  kick(b,s.x,s.y,s.vx/speed*impulse,(s.k==="bomb"||s.k==="lob")?-1.2*impulse:s.vy/speed*impulse);
  injury(r,b,p,s.x,s.y,d.damage*scale*s.eff*rangedFactor(s.k,b,p,hypot(s.x-s.startX,s.y-s.startY))*(s.k==="dart"&&p?1.6:1),s.k);
 }
}
