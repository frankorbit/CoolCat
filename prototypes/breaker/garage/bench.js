"use strict";
let hull=blueprints[base].body,friendHull="courier",section=HULL,turn=null;
const groups=[HULL,WHEELS,EDGE,FAR,MOD];
function opponentFrame(){return rival===FRIEND?friendHull:blueprints[rival].body}
function resetKit(i){
 base=i;kit=build(i);hull=blueprints[i].body;sel=kit.length-1;
}
function changeFrame(type){
 if(hull===type||drag||turn)return;
 const from=frameset[hull],dest=frameset[type],prev=kit[sel],before=axleIndices();
 const scaled=kit.map(p=>{
   if(isWheel(p))return p;
   const x=Math.round(p.x*dest.w/from.w),a=limits(hull,p.x),b=limits(type,x);
   const y=b.top+(p.y-a.top)*(b.bottom-b.top)/(a.bottom-a.top);
   return fit({...p,x,y},type)
 });
 // 换底盘保留原有前、后轮，三轴底盘独有的中轮单独增减。
 const outer=[before[0],before.at(-1)];
 const source=scaled.filter((p,i)=>!isWheel(p)||outer.includes(i));
 const slots=wheelSlots[type];
 outer.forEach((i,j)=>{const s=j?slots.at(-1):slots[0];source[source.indexOf(kit[i])]={...s,k:kit[i].k}});
 if(slots.length===3)source.push({...slots[1]});
 const next=remount(snapping()?alignMounts(source,type):source,type);
 if(!next)return say("三轴底盘需要多一件空间，请先拆下一个配件");
 snapshot();
 const selectedWheel=isWheel(prev),rear=sel===outer[0],item=scaled[sel];
 const removed=source.length-next.length;
 const resized=next.filter(isWheel).some(p=>!source.some(q=>isWheel(q)&&q.x===p.x&&q.k===p.k));
 kit=next;hull=type;
 sel=selectedWheel?(rear?axleIndices()[0]:axleIndices().at(-1)):kit.findIndex(p=>p===item||p.k===item?.k);
 applyChange();
 if(removed||resized)say([removed?"已卸下 "+removed+" 件不适配的配件":"",resized?"轮径冲突，已换原厂轮":"","可撤销"].filter(Boolean).join(" · "))
}

let rackPage=0;
const catalogue=Object.entries({...frameset,...parts}).sort(([,a],[,b])=>Number(!!(b.profile||b.v3))-Number(!!(a.profile||a.v3)));
function listEntries(group){
 const word=$("search").value.trim();
 return catalogue.filter(([k,d])=>(d.group||HULL)===group&&(!word||[d.n,d.tip,group].some(s=>s.includes(word))))
}
function updateShelf(){
 $("rack").replaceChildren();
 const rows=groups.map(listEntries),total=rows.reduce((acc,x)=>acc+x.length,0);
 if(!rows[groups.indexOf(section)].length&&total)section=groups[rows.findIndex(a=>a.length)];
 for(const [i,tab] of Array.from($("tabs").children).entries()){
   tab.setAttribute("aria-pressed",tab.dataset.group===section);
   tab.disabled=!rows[i].length;tab.innerHTML=groups[i]+"<small>"+rows[i].length+"</small>"
 }
 if(section===WHEELS&&!turn&&!drag){pickedMount=null;sel=activeAxle()}
 if(section===HULL&&pickedMount){pickedMount=null;sel=max(0,sel)}
 const entries=rows[groups.indexOf(section)],size=section===HULL?6:12,pages=max(1,Math.ceil(entries.length/size));
 rackPage=clamp(rackPage,0,pages-1);
 $("shelfCount").textContent=$("search").value.trim()?total+" 个结果":Object.keys(frameset).length+" 款车身 · "+Object.keys(parts).length+" 件配件";
 $("rack").dataset.kind=section;
 $("pageText").textContent=rackPage+1+" / "+pages;
 $("rackPrev").disabled=rackPage===0;$("rackNext").disabled=rackPage===pages-1;
 if(!entries.length)$("rack").innerHTML='<div class="empty">没有匹配的车身或配件<button id="resetSearch">清除搜索</button></div>';
 if($("resetSearch"))$("resetSearch").onclick=()=>{$("search").value="";updateShelf()};
 for(const [k,d] of entries.slice(rackPage*size,(rackPage+1)*size)){
   const btn=document.createElement("button");btn.className="bin";btn.dataset.key=k;
   btn.title=d.n+" · "+d.tip+" · "+Number(d.m.toFixed(2))+" kg · "+d.hp+" 耐久";
   btn.innerHTML="<canvas></canvas><strong>"+d.n+"</strong><span>"+d.tip+"</span><i class=\"fee\"></i>";
   $("rack").appendChild(btn);
   if(section===HULL)btn.onclick=()=>changeFrame(k);
   else{
     if(d.r){
       btn.onpointerenter=btn.onfocus=()=>{if(!drag)compareWheel(k)};
       btn.onpointerleave=btn.onblur=()=>{if(!drag)compareWheel()}
     }
     btn.onpointerdown=e=>beginDrag(e,-1,k);
     btn.onclick=e=>{if(!e.detail)spawnPart(newPart(k))}
   }
 }
 shelfArt();refresh();stageResize()
}
function inspire(){
 const pick=list=>list[Math.floor(Math.random()*list.length)];
 // 在预设上换装，保留轮轴和可用的安装角度，避免生成悬空或完全无武器的蓝图。
 for(let i=0;i<32;i++){
  const id=pick(blueprints.map((v,i)=>i).filter(i=>blueprints[i].body!==hull));
  const type=blueprints[id].body,layout=build(id);
  const swap=pick(layout.filter(p=>[EDGE,FAR].includes(parts[p.k].group)));
  if(!swap)continue;
  const original=parts[swap.k],k=pick(Object.keys(parts).filter(k=>parts[k].group===original.group&&k!==swap.k));
  swap.k=k;swap.a=clamp(parts[k].defaultA+(swap.a-original.defaultA),-180,180);
  if(contactInfo(layout,type).msg||ranked&&!eligibility(layout,type).ok)continue;
  snapshot();base=id;hull=type;kit=layout;sel=kit.indexOf(swap);applyChange();revealFrame();
  say(frameset[type].n+" × "+parts[k].n+"　可撤销");return
 }
 say("没有找到平稳的组合，再试一次")
}
function revealFrame(){
 if(section!==HULL||$("search").value)return;
 rackPage=Math.floor(listEntries(HULL).findIndex(([key])=>key===hull)/6);updateShelf()
}

function shelfArt(){
 for(const el of document.querySelectorAll(".bin")){
    const canvas=el.firstElementChild,k=el.dataset.key;
    if(!canvas.clientWidth)continue;
    canvas.width=2*canvas.clientWidth;canvas.height=2*canvas.clientHeight;
    if(section===HULL){
      ctx(canvas);
      const h=frameset[k],scale=min(canvas.width/(h.w*2+25),canvas.height/(h.h+(h.high??h.h)+27));
      local(canvas.width/2,canvas.height/2+((h.high??h.h)-h.h)*scale/2,0,scale);
      if(k==="courier")chassis({side:1,hurt:-10,hp:130},0,false);else garageShell(k,1,false);drawFramePins(k,scale);out()
    }else miniPart(canvas,k)
 }
}
function contactInfo(preview,type=hull){
 const b=assemble(preview,1,type),shapes=colliders(b),y0=b.y-b.cy;
 const floor=max(...shapes.map(c=>c.y+c.r-y0));
 const onFloor=shapes.filter(c=>c.y+c.r-y0>=floor-.61);
 const first=onFloor.find(c=>c.p&&!parts[c.p.k].r);
 let msg=first?"⚠ "+parts[first.p.k].n+"先触地":!onFloor.some(c=>c.p&&parts[c.p.k].r)?"⚠ 车身先触地":"";
 const wheels=preview.filter(p=>parts[p.k].r);
 if(!msg&&wheels.length>=2){
   const contacts=onFloor.filter(c=>c.p&&parts[c.p.k].r);
   if(contacts.length<2)msg="单轮先落地";
   const x=b.cx;
   if(x>max(...wheels.map(q=>q.x))||x<min(...wheels.map(q=>q.x)))msg="重心在轴距外，容易翻车"
 }
 return {floor,msg,shapes,b};
}
function setPanel(){
 const p=kit[sel],player=frameset[hull];
 $("installed").innerHTML=kit.map((v,i)=>'<option value="'+i+'">'+(isWheel(v)?axleName(i):i+1)+" · "+parts[v.k].n+'</option>').join("")||'<option>空车身</option>';
 $("installed").value=sel;$("installed").disabled=!p;
 $("bodyTag").textContent=player.n+"  "+player.hp+" HP";
 $("rotate180").disabled=!!(!p||parts[p.k].r);
 const info=p?parts[p.k]:player;
 $("partInfo").textContent=info.n+" · "+info.tip+"　"+Number(info.m.toFixed(2))+" kg　"+(p?info.hp:durability(hull,ranked))+" 耐久"+(p?"　支点 ("+p.x+", "+p.y+")":"");
 const identical=kit.length===blueprints[base].kit.length&&hull===blueprints[base].body&&build(base).every((p,i)=>p.k===kit[i].k&&p.x===kit[i].x&&p.y===kit[i].y&&p.a===kit[i].a);
 $("preset").value=identical?base:"custom";
 for(const el of document.querySelectorAll(".bin"))el.classList.toggle("selected",el.dataset.key===(section===HULL?hull:p?.k))
}
function installBench(){
 for(const sectionName of groups){
   const btn=document.createElement("button");btn.textContent=sectionName;btn.dataset.group=sectionName;
   btn.onclick=()=>{section=sectionName;rackPage=0;updateShelf()};$("tabs").append(btn)
 }
 $("rackPrev").onclick=()=>{rackPage--;updateShelf()};
 $("rackNext").onclick=()=>{rackPage++;updateShelf()};
 $("search").oninput=()=>{rackPage=0;updateShelf()};
 $("inspire").onclick=inspire;
 $("rotate180").onclick=()=>{
   const p=kit[sel];if(!p||parts[p.k].r)return;
   snapshot();p.a=p.a>0?p.a-180:p.a+180;applyChange()
 };
 $("installed").onchange=()=>{choosePart(+$("installed").value);$("pad").focus({preventScroll:true})};
 $("pad").addEventListener("pointerdown",e=>{
   if(e.button!==0||drag||turn)return;
   const p=kit[sel];if(!p||parts[p.k].r)return;
   const at=localPoint(e),h=rotationGrip(p);
   if(hypot(at.x-h.x,at.y-h.y)>12/zoom||snapping()&&mountAt(at,8))return;
   e.stopImmediatePropagation();$("pad").setPointerCapture(e.pointerId);$("pad").focus({preventScroll:true});
   turn={id:e.pointerId,initial:p.a,changed:false}
 },true);
 window.addEventListener("pointermove",e=>{
   if(!turn||turn.id!==e.pointerId)return;
   const q=localPoint(e),p=kit[sel];
   if(!p||isWheel(p)){turn=null;return}
   const d=parts[p.k];
   if(!turn.changed){snapshot();turn.changed=true}
   p.a=Math.round(angleOf(Math.atan2(q.y-p.y,q.x-p.x)-d.rest)/rad);
   refresh();workshop()
 });
 function finish(e){
   if(!turn||e&&e.pointerId!==turn.id)return;
   if(e?.type==="pointercancel"&&kit[sel]&&!isWheel(kit[sel]))kit[sel].a=turn.initial;
   turn=null;applyChange()
 }
 window.addEventListener("pointerup",finish);window.addEventListener("pointercancel",finish);window.addEventListener("blur",()=>finish(null));
 revealFrame();
}
function rotationGrip(p){
 const a=trackPose(p).angle,d=parts[p.k],l=(p.k==="fist"?59:d.len)+(d.size||15)+16/zoom;
 return {x:p.x+l*cos(a),y:p.y+l*sin(a)}
}
function gripArt(p){
 if(!p||parts[p.k].r||drag)return;
 const h=rotationGrip(p),a=trackPose(p).angle,q=pose(trackPose(p));
 g.setLineDash([4,4]);line(q.x,q.y,h.x,h.y,"#fcdd98",1.4);g.setLineDash([]);
 local(h.x,h.y,0,1/zoom);dot(0,0,11,"#ffe18a",ink,2);
 path("M-5 2A5 5 0 1 0 -2 -5L-5 -3M-5 -7V-3H-1",null,ink,1.8);out();
 if(parts[p.k].group===FAR){
   const d=parts[p.k];
   g.setLineDash([4,6]);g.beginPath();g.moveTo(q.x,q.y);
   for(let i=1;i<22;i++){
     const s=i*8,t=s/max(1,d.vel);const x=q.x+s*cos(a),y=q.y+s*sin(a)+d.gravity*t*t*.5;
     g.lineTo(x,y)
   }
   paint(null,"#d7f8f791",1.2);g.setLineDash([])
 }
}
