"use strict";
class Round{
 constructor(left,right,leftType="courier",rightType="courier",ranked=false){
  if(!wheelLayoutOK(left,leftType)||!wheelLayoutOK(right,rightType))throw Error("车轮与底盘轮位不匹配");
  this.shots=[];
  this.ranked=ranked;
  if(ranked&&(!eligibility(left,leftType).ok||!eligibility(right,rightType).ok))throw Error("蓝图未通过竞技检查");
  left=ordered(left);right=ordered(right);
  const a=combatBody(left,leftType,1,ranked),b=combatBody(right,rightType,-1,ranked);
  const ka=JSON.stringify([leftType,left]),kb=JSON.stringify([rightType,right]);
  a.order=ka<=kb?0:1;b.order=1-a.order;
  this.cars=[a,b];this.actors=a.order?[b,a]:[a,b];this.bodies=this.cars.slice();this.t=0;this.step=0;this.log=[];this.done=false;this.endAt=Infinity;this.winner=0;this.reason="";this.lastHit=0;this.stuck=0;
 }
 add(kind,b,x,y,text,power=1){
   this.log.push({t:this.t,kind,side:b.side,x:x+W/2,y,text,power});
 }
 jump(i){
   const b=this.cars[i];
   if(b.glued>this.t||this.t-b.lastBoost<2.8||this.done||b.hp<=0||this.t-b.ground>.28)return false;
   const a=angleOf(b.a);b.lastBoost=this.t;
   b.vy=min(b.vy,b.type==="shoe"?-519:-370);b.vx+=clamp((this.cars[1-i].x-b.x)*.4,-120,120);
   if(abs(a)>1.14)b.w=-Math.sign(a)*6.15;
   else b.w-=1.05*b.side;
   this.add("jump",b,b.x,b.y+32,"弹跳",1);return true;
 }
 detach(b,p){
   const t=this.t,d=parts[p.k],q=pose(p),pos=transform(b,q.x,q.y);
   const oldOrigin=transform(b,0,0);
   const a=b.a+b.side*(q.a+q.rot),m=d.m,rx=pos.x-b.x,ry=pos.y-b.y;
   const dir=clamp(rx/100,-1,1),s= b.side;
   const velX=clamp(b.vx-b.w*ry,-360,360),velY=clamp(b.vy+b.w*rx,-230,240);
   // 断轴时释放弹力并给车身反冲，碎片保留脱落瞬间的角速度。
   const vx=velX+dir*138-s*95,vy=min(-280,velY-392);
   const scrap={order:2+p.id*2+b.order,scrap:true,side:s,key:p.k,x:pos.x,y:pos.y,vx,vy,cx:0,cy:0,a,
     I:m*(d.r?d.r*d.r*.5:p.k==="saw"?820:1700),m,w:clamp(b.w+s*(p.omega+p.rate+6),-24,24),owner:b,born:t};
   // 替换数组保留回放中脱落前的状态。
   b.scars=[...(b.scars||[]),{x:p.x,y:p.y,born:t,wheel:!!d.r}];
   this.bodies.push(scrap);
   b.parts=b.parts.filter(v=>v!==p);
   const pr=massProps(b.parts,b.type);
   b.m=pr.m;b.I=pr.I;b.cx=pr.x*s;b.cy=pr.y;
   const ox=b.x,oy=b.y;b.x=oldOrigin.x+cos(b.a)*b.cx-sin(b.a)*b.cy;b.y=oldOrigin.y+sin(b.a)*b.cx+cos(b.a)*b.cy;
   b.vx-=b.w*(b.y-oy);b.vy+=b.w*(b.x-ox);
   kick(b,pos.x,pos.y,-(vx-velX)*m,-(vy-velY)*m);
   this.add(d.r?"wheel":d.group===MOD?"module":"weapon",b,pos.x,pos.y,d.n+(d.r?"断轴":"脱落"),1.2);
 }
 damage(cs){
   const t=this.t, hits=new Map();
   for(const c of cs){
     const {A,B,a,b,j,speed,x,y}=c;
     if(a.scrap&&b.scrap||j<13)continue;
     if(b.wall&&(!A.p||a.scrap||speed<318||t<.36))continue;
     if((a.scrap||b.scrap)&&speed<195)continue;
     for(const [own,other] of [[A,B],[B,A]]){
       const v=own.b,p=own.p;
       if(v.wall||v.scrap||v.hp<=0)continue;
       const hit=p||v;
       if(t-hit.hurt<.163)continue;
       const blade=other.active||0,ownActive=own.active||0;
       if(!b.wall&&speed<43&&!blade&&!ownActive&&j<120)continue;
       let amount=clamp(j/112+max(0,speed-50)*.012,0,29);
       if(other.p?.k==="scoop"&&other.p.rate<0&&t-(other.p.lastHook??-1)>.4){
         kick(v,x,y,-other.b.side*2040,-1300);other.p.lastHook=t
       }
       if(b.wall)amount*=.38;
       else if(a.scrap||b.scrap)amount*=.33;
       else{
         if(!other.p&&other.b.type==="crab")amount+=6;
         if(blade&&parts[other.p.k].v3)specialHit(this,v,p,other,x,y);
         amount+=(blade*12+ownActive*2.9)*min(1,j/52);
         amount*=hitFactor(v,p,other);
         if(p&&!parts[p.k].r)amount*=.8;
         if(!p)amount*=1.25;
       }
       if(amount<1.7)continue;
       const last=hits.get(hit);
       if(!last||amount>last.amount)hits.set(hit,{v,p,amount,x,y});
     }
   }
   for(const [hit,{v,p,amount,x,y}] of hits){
     injury(this,v,p,x,y,amount,p?.k);
   }
 }
 update(){
  if(this.done)return;
  this.t=++this.step*dt;
  const t=this.t,[a,b]=this.cars;
  if(this.endAt===Infinity){
    for(const c of this.cars){
      if(c.stun<=t)motor(c,c===a?b:a,t);
      else for(const p of c.parts){p.rate=0;p.slide=0;p.omega*=.94}
    }
    armory(this);
    settleInputs(this);
  }
  for(const b of this.bodies){
    b.vy+=1500*dt;b.vx*=1-.09*dt;b.w*=1-(b.scrap?.39:.55)*dt;
    b.x+=b.vx*dt;b.y+=b.vy*dt;b.a+=b.w*dt;
  }
  const cs=solveWorld(this,t);
  if(this.endAt===Infinity)this.damage(cs);
  for(const c of this.bodies){
    c.vx=clamp(c.vx,-890,890);c.vy=clamp(c.vy,-950,950);c.w=clamp(c.w,c.scrap?-32:-12,c.scrap?32:12);
    // 将叠加冲量的浮点尾差限制在亚像素级，防止密集接触将尾差逐帧放大。
    c.vx=quantize(c.vx);c.vy=quantize(c.vy);c.w=quantize(c.w);
    if(c.scrap)continue;
    for(const p of c.parts)if(parts[p.k].r)p.omega=quantize(p.omega);
    if(cos(c.a)<-.35){
     c.tip+=dt;
     if(c.up){c.up=false;c.flips++;this.add("flip",c,c.x,c.y-44,"翻车！",1)}
    }else{c.tip=0;if(cos(c.a)>.5)c.up=true}
  }
  if(this.endAt===Infinity){
    const out=c=>c.hp<=0||c.tip>3.35;
    if(out(a)||out(b)||t>=18){
      this.endAt=t+1.32;this.shots=[];
      this.reason=(a.hp<=0||b.hp<=0)?"车身损毁":(out(a)||out(b))?"倒地超时":"时间到";
      this.winner=out(a)&&out(b)?0:out(a)?-1:out(b)?1:this.ranked?Math.sign(Math.round(100*a.hp/a.maxHP)-Math.round(100*b.hp/b.maxHP)):Math.sign(Math.ceil(a.hp)-Math.ceil(b.hp));
      for(const c of this.cars){
       if(c.hp<=0){
         c.broken=t;
         this.add("ko",c,c.x,c.y,"车身损毁",2);
         for(const p of c.parts.slice())this.detach(c,p);
       }
       for(const p of c.parts){p.rate=0;p.slide=0}
      }
    }
  }
  this.done=t>=this.endAt;
 }
}
