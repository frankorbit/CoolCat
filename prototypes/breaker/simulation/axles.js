"use strict";
const wheelSlots={
 courier:[{"k":"tire","x":-72,"y":36,"a":0},{"k":"tire","x":64,"y":36,"a":0}],
 skate:[{"k":"tire","x":-88,"y":29,"a":0},{"k":"mini","x":88,"y":31,"a":0}],
 kettle:[{"k":"big","x":-57,"y":46,"a":0},{"k":"tire","x":52,"y":53,"a":0}],
 wedge:[{"k":"turbo","x":-90,"y":38,"a":0},{"k":"puck","x":82,"y":39,"a":0}],
 can:[{"k":"flywheel","x":-49,"y":44,"a":0},{"k":"flywheel","x":49,"y":44,"a":0}],
 cargo:[{"k":"clamp","x":-97,"y":47,"a":0},{"k":"nail","x":89,"y":45,"a":0}],
 orca:[{"k":"snow","x":-78,"y":38,"a":0},{"k":"snow","x":78,"y":38,"a":0}],
 rail:[{"k":"shielded","x":-92,"y":50,"a":0},{"k":"shielded","x":92,"y":50,"a":0}],
 saucer:[{"k":"big","x":-78,"y":28,"a":0},{"k":"big","x":78,"y":28,"a":0}],
 fort:[{"k":"brake","x":-84,"y":49,"a":0},{"k":"brake","x":84,"y":49,"a":0}],
 racer:[{"k":"coin","x":-92,"y":34,"a":0},{"k":"coin","x":92,"y":34,"a":0}],
 sail:[{"k":"tire","x":-67,"y":39,"a":0},{"k":"tire","x":67,"y":39,"a":0}],
 shoe:[{"k":"flywheel","x":-75,"y":48,"a":0},{"k":"flywheel","x":75,"y":48,"a":0}],
 crab:[{"k":"thornRoll","x":-65,"y":36,"a":0},{"k":"thornRoll","x":65,"y":36,"a":0}],
 arcade:[{"k":"rescue","x":-51,"y":61,"a":0},{"k":"rescue","x":51,"y":61,"a":0}],
 sub:[{"k":"snow","x":-72,"y":44,"a":0},{"k":"snow","x":72,"y":44,"a":0}],
 rocket:[{"k":"mini","x":-104,"y":30,"a":0},{"k":"mini","x":104,"y":30,"a":0}],
 toast:[{"k":"drum","x":-59,"y":57,"a":0},{"k":"drum","x":59,"y":57,"a":0}],
 keys:[{"k":"coin","x":-115,"y":30,"a":0},{"k":"coin","x":115,"y":30,"a":0}],
 melon:[{"k":"jump","x":-64,"y":39,"a":0},{"k":"jump","x":64,"y":39,"a":0}],
 safe:[{"k":"mini","x":-70,"y":65,"a":0},{"k":"mini","x":70,"y":65,"a":0}],
 noodle:[{"k":"brake","x":-61,"y":39,"a":0},{"k":"brake","x":61,"y":39,"a":0}],
 bat:[{"k":"turbo","x":-94,"y":22,"a":0},{"k":"turbo","x":94,"y":22,"a":0}],
 bus:[{"k":"tire","x":-106,"y":50,"a":0},{"k":"tire","x":0,"y":50,"a":0},{"k":"tire","x":105,"y":50,"a":0}]
};

// 轮位属于底盘，与配件的添加次序无关。轴心从车尾到车头排列。
const isWheel=p=>!!(p&&parts[p.k]?.r);
function wheelLayoutOK(layout,type){
 const wheels=layout.filter(isWheel),slots=wheelSlots[type];
 return layout.length<=LIMIT&&wheels.length===slots.length&&slots.every(s=>wheels.some(p=>p.x===s.x&&p.y===s.y&&p.a===0))
   &&wheels.every((p,i)=>wheels.slice(i+1).every(q=>hypot(p.x-q.x,p.y-q.y)>=parts[p.k].r+parts[q.k].r))
}
function remount(layout,type){
 if(wheelLayoutOK(layout,type))return layout;
 const slots=wheelSlots[type],wheels=layout.filter(isWheel).sort((a,b)=>a.x-b.x);
 if(layout.length-wheels.length+slots.length>LIMIT)return null;
 const chosen=new Map();
 if(wheels.length===slots.length)slots.forEach((s,i)=>chosen.set(s,wheels[i]));
 else{
   // 旧蓝图可能把轮子堆在车顶。就近匹配且每个旧轮只使用一次，缺位补原厂轮。
   const pairs=slots.flatMap(s=>wheels.map(p=>({s,p,dist:hypot(s.x-p.x,s.y-p.y)})));
   const used=new Set();
   for(const {s,p} of pairs.sort((a,b)=>a.dist-b.dist)){
     if(!chosen.has(s)&&!used.has(p)){chosen.set(s,p);used.add(p)}
   }
 }
 const replacements=new Map(),add=[];
 const mounted=slots.map(s=>({...s,k:chosen.get(s)?.k??s.k}));
 // 只有换车身或迁移旧档时才补齐轮位。正常换轮遇到尺寸冲突直接拒绝。
 if(!wheelLayoutOK(mounted,type)){
   for(let i=0;i<slots.length;i++){
     if(parts[mounted[i].k].r>parts[slots[i].k].r)mounted[i]={...slots[i]};
     if(wheelLayoutOK(mounted,type))break
   }
 }
 slots.forEach((s,i)=>{if(chosen.has(s))replacements.set(chosen.get(s),mounted[i]);else add.push(mounted[i])});
 return layout.filter(p=>!isWheel(p)||replacements.has(p)).map(p=>replacements.get(p)??p).concat(add)
}
blueprints.forEach((bp,i)=>{
 const normalized=remount(build(i),bp.body);
 if(!normalized||!wheelLayoutOK(normalized,bp.body))throw Error("预设轮位错误 "+bp.name);
 bp.kit=normalized.map(({k,x,y,a})=>[k,x,y,a])
});
