"use strict";
// 每个孔位使用车身局部坐标。W 是武器、D 是装置、U 是通用；轮轴由 wheelSlots 独立管理。
const mountPlan={
 courier:[["W",89,20],["W",57,-28],["D",-78,-18],["U",49,3]],
 skate:[["W",114,-4],["W",57,-20],["U",-106,-12],["U",-43,8]],
 kettle:[["W",59,-40],["D",-64,-31],["U",72,0]],
 wedge:[["W",94,16],["U",43,-19],["D",-65,-21],["D",-38,29]],
 can:[["W",55,-10],["D",-58,-34],["U",58,18]],
 cargo:[["W",102,-16],["D",114,9],["D",-54,0],["U",43,-41]],
 orca:[["W",97,13],["W",45,-26],["D",-86,-15],["U",-26,25]],
 rail:[["W",120,17],["D",-15,13],["D",-100,-45],["U",95,-18]],
 saucer:[["W",98,0],["D",-79,-7],["U",69,3]],
 fort:[["W",95,-24],["W",-90,-60],["D",106,0],["U",8,-13]],
 racer:[["W",141,13],["W",37,-11],["D",-110,-23]],
 sail:[["W",85,18],["D",-83,-26],["U",91,-27],["U",-24,18]],
 shoe:[["W",93,-1],["D",-73,-47],["U",34,-10]],
 crab:[["W",94,-20],["W",56,-32],["D",-63,-21],["W",-94,-12]],
 arcade:[["W",41,-17],["D",-60,-48],["D",-25,28],["U",73,24]],
 sub:[["W",72,-34],["W",94,18],["W",71,13],["D",-80,-14]],
 rocket:[["W",130,1],["W",55,-24],["D",-120,-20],["D",-45,13]],
 toast:[["W",66,-20],["D",-57,-27],["U",60,22]],
 keys:[["W",119,5],["W",52,-12],["D",-132,-13],["U",-65,-15]],
 melon:[["W",80,-19],["D",-85,-25],["U",60,17],["U",-25,19]],
 safe:[["W",79,-19],["D",-54,0],["U",76,14]],
 noodle:[["W",69,-29],["D",-70,-19],["D",-20,28],["U",83,1]],
 bat:[["W",98,0],["U",68,-16],["U",-118,-25]],
 bus:[["W",131,23],["D",-111,-24],["D",22,14],["U",103,-33]]
};
const mounts=Object.fromEntries(Object.entries(mountPlan).map(([type,rows])=>[type,rows.map(([kind,x,y],index)=>({kind,x,y,index}))]));
const mountLabel={W:"武器",D:"装置",U:"通用"};
const onMount=(p,s)=>p.x===s.x&&p.y===s.y;
const mountFor=(p,type)=>mounts[type].find(s=>onMount(p,s));
const accepts=(s,p)=>!isWheel(p)&&(s.kind==="U"||s.kind===(isTool(p)?"W":"D"));
const atMount=(p,s)=>({...p,x:s.x,y:s.y});
const occupant=(layout,s)=>layout.findIndex(p=>!isWheel(p)&&onMount(p,s));
function mountFault(layout,type){
 const seen=new Set();
 for(const [i,p] of layout.entries()){
   if(isWheel(p))continue;
   const s=mountFor(p,type);
   if(!s||!accepts(s,p))return {i,text:parts[p.k].n+" 没有装在兼容孔位"};
   if(seen.has(s))return {i,text:"一个安装孔只能装一件配件"};
   seen.add(s)
 }
}
// 孔位数很少，可枚举已占用位的组合。先保留最多件，再优先保证炮口畅通和支点就近。
function alignMounts(layout,type){
 if(!mountFault(layout,type))return layout;
 let states=new Map([[0,{score:0,list:[]}]]);
 for(const p of layout){
   const next=new Map();
   function offer(mask,score,list){
     if(!next.has(mask)||score<next.get(mask).score)next.set(mask,{score,list})
   }
   for(const [mask,{score,list}] of states){
     if(isWheel(p)){offer(mask,score,[...list,p]);continue}
     offer(mask,score+1e6+(isTool(p)?1e4:0),list);
     for(const s of mounts[type]){
       const bit=1<<s.index;
       if(mask&bit||!accepts(s,p))continue;
       const q=atMount(p,s),blocked=isGun(q)&&!clearBarrel(q,type);
       offer(mask|bit,score+hypot(p.x-s.x,p.y-s.y)+(blocked?2000:0),[...list,q])
     }
   }
   states=next
 }
 return [...states.values()].sort((a,b)=>a.score-b.score)[0].list
}
for(const type of Object.keys(frameset)){
 for(const s of mounts[type]){
   if(!onMount(fit(s,type),s)||mounts[type].some(q=>q!==s&&hypot(s.x-q.x,s.y-q.y)<17))throw Error("孔位越界或过近 "+type+" "+s.index)
 }
}
// 让所有预设共用底盘孔位，避免预设绕过玩家的装车规则。
blueprints.forEach((bp,i)=>{
 const raw=build(i);
 const fixed=alignMounts(raw,bp.body);
 if(raw.length!==fixed.length||mountFault(fixed,bp.body))throw Error("预设缺少兼容孔位 "+bp.name);
 bp.kit=fixed.map(({k,x,y,a})=>[k,x,y,a])
});
