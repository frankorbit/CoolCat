"use strict";
function axleIndices(){
 return kit.map((p,i)=>i).filter(i=>isWheel(kit[i])).sort((a,b)=>kit[a].x-kit[b].x)
}
function axleName(i){
 const list=axleIndices();
 return i===list[0]?"后轮":i===list.at(-1)?"前轮":"中轮"
}
function axleAt(point){
 const list=axleIndices().map(i=>({i,d:hypot(kit[i].x-point.x,kit[i].y-point.y)}));
 return list.filter(({i,d})=>d<=parts[kit[i].k].r+2).sort((a,b)=>a.d-b.d)[0]?.i??-1
}
function activeAxle(){return isWheel(kit[sel])?sel:axleIndices().at(-1)}
function choosePart(i){
 if(drag||turn||!kit[i])return;
 pickedMount=null;sel=i;
 const wheel=isWheel(kit[i]);
 if(wheel&&section!==WHEELS||!wheel&&section===WHEELS){
   section=parts[kit[i].k].group;$("search").value="";rackPage=0;updateShelf()
 }else{refresh();stageResize()}
}
function replacement(i,k){
 if(!isWheel(kit[i])||!parts[k]?.r)return null;
 const p={...kit[i],k};
 return wheelLayoutOK(kit.with(i,p),hull)?p:null
}
const wheelConflict="轮径过大，会碰到相邻车轮";
function replaceWheel(i,k){
 const p=replacement(i,k);
 if(!p){say(wheelConflict);return}
 if(kit[i].k!==k){snapshot();kit[i]=p}
 sel=i;applyChange()
}
const wheelEffect={
 shielded:"车轮减伤 35%",rescue:"脱战后每秒修复 4.6",turbo:"每 2.3 秒加速 0.68 秒",
 snow:"冻结时仍可全速驱动",flywheel:"逐步升至 1.5 倍轮速",brake:"接近对手自动刹车",
 mini:"轻量快起步",puck:"低抓地，易漂移",clamp:"抓地强，擅长推挤",jump:"落地回弹，容易腾空"
};
function compareWheel(k,i=activeAxle()){
 if(!isWheel(kit[i]))return;
 const old=kit[i].k,d=parts[old],next=parts[k]?.r?k:old;
 const diff=old!==next,valid=!diff||!!replacement(i,next);
 $("wheelName").textContent=axleName(i)+" · "+d.n+(diff?" → "+parts[next].n:"");
 $("wheelNote").textContent=valid?(wheelEffect[next]||parts[next].tip):wheelConflict;
 $("wheelPower").textContent="驱动力 "+Math.round(wheelForce[old])+(diff?" → "+Math.round(wheelForce[next]):"");
 $("wheelNote").classList.toggle("conflict",!valid);
 const stats=[["基础轮速",q=>parts[q].speed],["抓地力",q=>parts[q].grip],["耐久",q=>parts[q].hp],["重量 kg",q=>parts[q].m],["直径",q=>parts[q].r*2],["竞技功率",cost]];
 $("wheelStats").innerHTML=stats.map(([name,val])=>{
   const a=val(old),b=val(next);
   return `<div>${name}<b>${a}${a===b?"":`<em>→</em><strong>${b}</strong>`}</b></div>`
 }).join("")
}
function wheelPanel(){
 const visible=isWheel(kit[sel]);
 $("wheelDeck").hidden=$("axles").hidden=!visible;
 $("partInfo").hidden=$("toolActions").hidden=visible;
 if(!visible)return;
 const list=axleIndices();
 const bar=$("axles");
 if(bar.children.length!==list.length){
   bar.replaceChildren(...list.map((i,j)=>{
     const btn=document.createElement("button");
     btn.onclick=()=>choosePart(axleIndices()[j]);return btn
   }))
 }
 list.forEach((i,j)=>{
   const btn=bar.children[j];btn.setAttribute("aria-pressed",String(i===sel));
   btn.textContent=axleName(i)+" · "+parts[kit[i].k].n
 });
 compareWheel(drag?.wheel?drag.p.k:null)
}
function dragWheel(point){
 drag.target=axleAt(point);
 drag.drop=replacement(drag.target,drag.p.k);
 drag.valid=!!drag.drop;
 compareWheel(drag.p.k,drag.target<0?activeAxle():drag.target);
 $("helpLine").textContent=drag.valid?"松手更换"+axleName(drag.target):drag.target<0?"拖到已有车轮上替换，其他位置松手取消":wheelConflict;
}
