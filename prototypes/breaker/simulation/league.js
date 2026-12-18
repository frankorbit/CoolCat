"use strict";
// 竞技规则按部件功能计费。只读取真实的车身、支点和安装角度，不依赖预设名称或胜场记录。
const tier=h=>h.m>=16?"重型":h.m<=11?"轻型":"中型";
function powerLimit(type){return {"重型":19,"中型":20,"轻型":21}[tier(frameset[type])]}
function durability(type,ranked){
 const base=frameset[type].hp;
 return ranked?Math.round(148+(base-150)*.32):base
}
function cost(k){
 const d=parts[k];
 if(d.r)return d.r>=48||k==="thornRoll"||k==="shielded"||k==="turbo"?3:2;
 return ({laser:9,pepper:7,fan:7,fish:7,rock:7,bomb:7,hail:7,ember:7,spark:6,
  coil:4,magnet:4,ice:4,tar:4,water:4,saw:5,mill:5,buzz:5,claw:5,pike:5,
  repair:5,stitch:3,fuse:4,shield:4,radar:4,reflect:4,shock:4,weight:2,anchor:2,gyro:2,wing:2,parasol:2,spray:2,prop:2,charger:2,jack:2,ramjet:2,battery:2,cooler:3})[k]??(d.group===FAR?6:d.group===EDGE?4:3)
}
const isGun=p=>parts[p.k].group===FAR;
const isTool=p=>isGun(p)||parts[p.k].group===EDGE;
// 从炮口沿射线检查后续车身截面。炮口在外仍可能朝向自己的车头或高塔。
function clearBarrel(p,type){
 const h=frameset[type],d=parts[p.k],u=cos(p.a*rad),v=sin(p.a*rad);
 for(let l=d.len-3;l<=h.w*2+165;l+=2){
   const x=p.x+l*u,y=p.y+l*v;
   if(abs(x)>h.w+1)break;
   const [t,b]=h.profile?sectionAt(h,x):[limits(type,x).top+4,h.h];
   if(y>=t-1&&y<=b+1)return false
 }
 return true
}
function eligibility(kit,type){
 const issues=[],counts={},cap=powerLimit(type),wheels=kit.filter(p=>parts[p.k].r);
 if(!wheelLayoutOK(kit,type))issues.push({text:"车轮与底盘轮位不匹配"});
 const fault=mountFault(kit,type);if(fault)issues.push(fault);
 let used=0;
 for(const p of kit){
   const d=parts[p.k],n=counts[p.k]=(counts[p.k]||0)+1;
   used+=cost(p.k)+(!d.r?(n-1)*2:0)
 }
 if(used>cap)issues.push({text:"超出 "+(used-cap)+" 点功率"});
 const floor=Math.max(frameset[type].h,...wheels.map(p=>p.y+parts[p.k].r));
 if(!wheels.length||floor<frameset[type].h+3)issues.push({text:"至少一只车轮需低于车底"});
 if(!kit.some(isTool))issues.push({text:"至少装一件近战或远程武器"});
 kit.forEach((p,i)=>{
   const d=parts[p.k];
   if(d.r)return;
   if(isGun(p)&&!clearBarrel(p,type))issues.push({i,text:`${i+1} · ${d.n} 炮口被车身挡住`});
   if(kit.slice(0,i).some(q=>!parts[q.k].r&&hypot(q.x-p.x,q.y-p.y)<17))
     issues.push({i,text:`${i+1} · ${d.n} 支点太近，需间隔 17`})
 });
 return {used,cap,issues,ok:issues.length===0}
}
function ordered(kit){
 return kit.map(({k,x,y,a})=>({k,x,y,a:a===-180?180:a})).sort((a,b)=>a.x-b.x||a.y-b.y||a.a-b.a||(a.k<b.k?-1:a.k>b.k?1:0))
}
function combatBody(kit,type,side,ranked){
 const b=assemble(kit,side,type);
 b.ranked=ranked;b.maxHP=b.hp=durability(type,ranked);
 const counts={};
 for(const p of b.parts)counts[p.k]=(counts[p.k]||0)+1;
 for(const p of b.parts){
   p.eff=ranked?1/(1+.48*(counts[p.k]-1)):1;
   if(ranked&&isGun(p))p.next+=.21;
 }
 b.drive=ranked?clamp(1+(14-frameset[type].m)*.03,.78,1.22):1;
 b.guntotal=kit.filter(isGun).length;
 return b
}
function hitFactor(b,p,other){
 if(!b.ranked)return 1;
 const k=other.p?.k;
 if(!other.active)return 1;
 // 切削武器破装甲，钩铲压制高底盘，近身攻击对外露的炮管格外危险。
 let f=other.p.eff;
 if(p&&isGun(p))f*=1.55;
 if(["saw","buzz","drill","pike","hammer"].includes(k)&&tier(frameset[b.type])==="重型")f*=1.42;
 if(["scythe","shovel","fork","scoop"].includes(k)&&p&&parts[p.k].r)f*=1.48;
 return f*1.25
}
function rangedFactor(k,b,p,range){
 if(!b.ranked)return 1;
 const heavy=tier(frameset[b.type])==="重型";
 let f=.78;
 if(["pepper","fan","ember","bomb","rock"].includes(k))f=.58;
 if(k==="laser")f=.72;
 if(k==="pin"&&p&&parts[p.k].r)f*=1.50;
 if(["dart","laser","rock"].includes(k)&&heavy)f*=1.17;
 if(["fish","pin","ice"].includes(k)&&!heavy)f*=1.18;
 if(range<105&&!["spark","coil","magnet","water"].includes(k))f*=.70;
 return f
}
const quantize=v=>Math.sign(v)*Math.round(abs(v)*1e8)/1e8;
function settleInputs(r){
 // 基于同一帧的状态决定双方是否自救，避免先跳的一方重置另一方的计时。
 const t=r.t,[a,b]=r.cars,stalled=t-r.lastHit>2.35&&t>2.5&&abs(b.x-a.x)<450;
 const decide=(c,i)=>(c.tip>1.2||stalled)&&r.jump(i);
 const one=r.ranked&&decide(a,0),two=decide(b,1);
 if(stalled&&(one||two))r.lastHit=t
}
function solveWorld(r,t){
 // 先解各自的地面约束，再解相互碰撞。固定接触顺序，正反交替迭代以减小顺序误差。
 const bodies=r.bodies.slice().sort((a,b)=>a.order-b.order);
 const cs=contacts(bodies,t);
 if(!cs.length)return cs;
 cs.sort((a,b)=>Number(b.b.wall)-Number(a.b.wall)||b.depth-a.depth);
 // 同一深度的同时碰撞先计算再施加冲量，不让前一次施力提前改变后一侧的接触速度。
 const groups=[];
 for(let i=0,end;i<cs.length;i=end){
   end=i+1;
   while(end<cs.length&&cs[i].b.wall===cs[end].b.wall&&abs(cs[i].depth-cs[end].depth)<1e-8)end++;
   groups.push([i,end])
 }
 for(let j=0;j<8;j++){
   for(let index=0;index<groups.length;index++){
     const [start,end]=groups[j%2?groups.length-1-index:index];
     if(start+1===end){solve(cs[start]);continue}
     const weight=cs[start].b.wall&&end-start===2&&cs[start].a!==cs[start+1].a?1:1/(end-start);
     if(weight===1){solve(cs[start]);solve(cs[start+1]);continue}
     for(let k=start;k<end;k++)solve(cs[k],weight);
     for(let k=start;k<end;k++)applyImpulse(cs[k],cs[k].dj,cs[k].df);
   }
 }
 return cs
}
