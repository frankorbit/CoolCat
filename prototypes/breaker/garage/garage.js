"use strict";
const legacyKey="coolcat.breaker.lab.4",storageKey="coolcat.breaker.lab.5";
let kit=build(15),base=15,rival=16,sel=2,history=[],wins=[],audioOn=false,storeOK=true;
let page="garage",drag=null,zoom=1,centerX,centerY,padW,padH,paintTime=0;
let toastTid;
function say(msg){
 $("toast").textContent=msg;$("toast").hidden=false;clearTimeout(toastTid);
 toastTid=setTimeout(()=>$("toast").hidden=true,1850);
}
function loadData(){
 try{
   const saved=JSON.parse(localStorage.getItem(storageKey)??localStorage.getItem(legacyKey+".1")??localStorage.getItem(legacyKey)??"null");
   if(!saved)return;
   const type=Object.hasOwn(frameset,saved.hull)?saved.hull:"courier";
   const savedKit=cleanKit(saved.kit,type);
   if(savedKit){
     const fixed=remount(savedKit,type);
     if(fixed){
       hull=type;kit=fixed;sel=kit.length-1;
       if(Number.isInteger(saved.base)&&blueprints[saved.base])base=saved.base;
       if(fixed!==savedKit)say("旧车已按底盘修复轮位，原存档已保留")
     }else say("补齐车轮后超过 12 件，原存档已保留，暂用预设");
     friendHull=Object.hasOwn(frameset,saved.friendHull)?saved.friendHull:"courier";
     const oldFriend=cleanKit(saved.friend,friendHull);
     friend=oldFriend?.length?remount(oldFriend,friendHull):null;
     if(Number.isInteger(saved.rival)&&(blueprints[saved.rival]||(saved.rival===FRIEND&&friend)))rival=saved.rival;
     ranked=saved.ranked!==false;freeSnap=saved.freeSnap!==false;
     if(snapping()&&mountFault(kit,hull)){
       const fixedKit=alignMounts(kit,hull);
       if(fixedKit.length===kit.length){kit=fixedKit;say("已将原车配件对齐安装孔")}
       else{ranked=false;freeSnap=false;say("旧车配件超过孔位，已在自由模式保留原车")}
     }
     if(friend&&ranked&&mountFault(friend,friendHull)){
       const aligned=alignMounts(friend,friendHull);
       if(aligned.length===friend.length)friend=aligned
     }
     for(const key of Object.keys(records))if(Array.isArray(saved.records?.[key]))records[key]=[...new Set(saved.records[key].filter(i=>Number.isInteger(i)&&blueprints[i]))];
     audioOn=saved.audioOn===true;
   }
 }catch{storeOK=false}
}
function saveData(){
 try{localStorage.setItem(storageKey,JSON.stringify({kit,base,rival,ranked:officialPlayback?.previousMode??ranked,freeSnap,records,audioOn,friend,hull,friendHull}));storeOK=true}catch{storeOK=false}
 $("saving").textContent=storeOK?"✓ 已存入本机":"仅本页保留";
}
function snapshot(){
 history.push({kit:clone(kit),sel,base,hull,rival,ranked,freeSnap});if(history.length>55)history.shift()
}
function applyChange(){
 // 触屏双指同时操作时，换车或撤销会使旧拖拽的配件下标失效。
 if(drag){drag=null;$("floating").style.display="none"}
 turn=null;pickedMount=null;
 if(section===WHEELS)sel=activeAxle();
 sel=min(kit.length-1,max(0,sel));
 saveData();refresh();stageResize()
}
function refresh(){
 const p=kit[sel];
 $("preset").value=base;
 $("undo").disabled=!history.length;
 $("cycle").disabled=!p;
 $("clear").disabled=kit.every(isWheel);
 $("remove").disabled=!p||isWheel(p);
 $("copy").disabled=!p||isWheel(p)||kit.length>=LIMIT||snapping()&&!compatibleEmpty(p).length;
 $("sel").textContent=p?parts[p.k].n+" "+(sel+1):"车身已拆空";
 $("rotBox").hidden=!p||!!parts[p.k].r;
 if(p){$("rot").value=p.a;$("angle").textContent=p.a+"°"}
 $("count").textContent=kit.length+" / "+(snapping()?mounts[hull].length+wheelSlots[hull].length:LIMIT)+" 件";
 $("weight").textContent=massProps(kit,hull).m.toFixed(1)+" kg";
 if(drag)$("helpLine").classList.remove("warn");
 if(drag)$("helpLine").textContent=drag.wheel?"拖到原车轮上，松手替换":snapping()?"拖到同色孔或紫色通用孔，松手安装":"把圆形支点放在车身范围内，松手安装";
 setPanel();wheelPanel();mountPanel();benchStatus();feeLabels();
}
function stageResize(){
 const pad=$("pad");
 if(!pad.clientWidth||!pad.clientHeight)return;
 const scale=clamp(window.devicePixelRatio,1,2);
 padW=pad.clientWidth;padH=pad.clientHeight;
 pad.width=Math.round(padW*scale);pad.height=Math.round(padH*scale);
 zoom=min(padW/461,padH/309);
 centerX=padW*.447;centerY=padH*.556;
 const info=contactInfo(kit),origin=transform(info.b,0,0);
 const extents=info.shapes.map(c=>({x:c.x-origin.x,y:c.y-origin.y,r:c.r}));
 for(const p of kit){
   if(parts[p.k].r)continue;
   const d=parts[p.k],q=pose(trackPose(p));
   extents.push({x:q.x,y:q.y,r:d.size+4});
   if(p===kit[sel]){const grip=rotationGrip(p);extents.push({...grip,r:8})}
 }
 for(const q of extents){
   if(q.x-q.r<0)zoom=min(zoom,(centerX-29)/(q.r-q.x));
   if(q.x+q.r>0)zoom=min(zoom,(padW-centerX-29)/(q.x+q.r));
   if(q.y-q.r<0)zoom=min(zoom,(centerY-32)/(q.r-q.y));
   if(q.y+q.r>0)zoom=min(zoom,(padH-centerY-52)/(q.y+q.r));
 }
 workshop()
}
function localPoint(e){
 const r=$("pad").getBoundingClientRect();
 return {x:(e.clientX-r.left-centerX)/zoom,y:(e.clientY-r.top-centerY)/zoom};
}
function trackPose(p){return makePart(p)}
function drawKit(kit,x,y,scale,side=1,t=0,type=hull){
 const b={x,y,side,a:0,cx:0,cy:0,hp:frameset[type].hp,maxHP:frameset[type].hp,hurt:-4,parts:kit.map(trackPose),type};
 local(0,0,0,scale);car(b,t);out()
}
function workshop(){
 if(page!=="garage"||!padW)return;
 const pad=$("pad");ctx(pad);const ratio=pad.width/padW;g.scale(ratio,ratio);
 const gradient=g.createRadialGradient(centerX,centerY,20,centerX,centerY,padW*.64);
 gradient.addColorStop(0,"#315564");gradient.addColorStop(1,"#132d39");g.fillStyle=gradient;g.fillRect(0,0,padW,padH);
 const size=22*zoom;
 for(let x=centerX%size,i=0;x<padW;x+=size,i++)line(x,0,x,padH,i%4===0?"#aac9d222":"#aac9d213",1);
 for(let y=centerY%size,i=0;y<padH;y+=size,i++)line(0,y,padW,y,i%4===0?"#aac9d222":"#aac9d213",1);
 for(let x=12;x<padW-12;x+=10)line(x,padH-1,x,padH-(x%50===12?9:4),"#c8f5e235",1);
 for(let y=51;y<padH-28;y+=10)line(0,y,y%50===1?7:4,y,"#c8f5e24a",1);
 if(padW>510){
   const w=padW-38;line(w,centerY,w-34,centerY,"#92ddd671",2);
   pathArrow(w,centerY);for(const a of [-1,1]){line(27,centerY+60*a,27,centerY+77*a,"#94bfc547",2);line(27,centerY+77*a,44,centerY+77*a,"#94bfc547",2)}
 }
 local(centerX,centerY,0,zoom);
 let preview=kit.slice();
 if(drag?.wheel&&drag.moved){
  if(drag.valid)preview[drag.target]=drag.drop
 }else if(drag?.moved&&snapping()){
  if(drag.plan)preview=drag.plan.layout;
  else if(drag.detach)preview.splice(drag.idx,1)
 }else if(drag&&drag.moved){
  if(drag.valid){if(drag.idx>=0)preview[drag.idx]=drag.drop;else preview.push(drag.drop)}
  else if(drag.idx>=0)preview.splice(drag.idx,1)
 }
 let cur=drag&&drag.moved?(drag.valid?(drag.wheel?drag.target:drag.plan?drag.plan.index:drag.idx<0?preview.length-1:drag.idx):-1):sel;
 const p=preview[cur],wheels=preview.filter(p=>parts[p.k].r),cm=massProps(preview,hull);
 $("spanAxis").hidden=wheels.length<2;
 if(wheels.length>=2)$("spanAxis").textContent="轴距 "+Math.round(max(...wheels.map(p=>p.x))-min(...wheels.map(p=>p.x)));
 const {floor:bottom,msg}=contactInfo(preview);
 if(drag?.moved&&ranked){
   const usage=eligibility(preview,hull);
   $("energy").textContent="功率 "+usage.used+" / "+usage.cap;
   $("gauge").style.width=min(100,100*usage.used/usage.cap)+"%";
   $("launchCheck").classList.toggle("problem",!usage.ok);
   $("checkText").textContent=usage.issues[0]?.text||(!drag.valid&&!drag.detach?"配置合规 · 未改变配装":drag.detach?"松手拆下":(drag.wheel?(drag.valid?"松手换轮 · 功率充足":"仅可替换已有车轮"):"松手安装 · 功率充足"));
 }
 $("count").textContent=preview.length+" / "+(snapping()?mounts[hull].length+wheelSlots[hull].length:LIMIT)+" 件";
 $("weight").textContent=cm.m.toFixed(1)+" kg";
 if(drag?.moved&&snapping()&&!drag.wheel)showPinState(preview);
 if(!drag){
   const hint=pickedMount?"已选"+mountLabel[pickedMount.kind]+"孔 · 点击零件"+(p?"替换":"安装"):isWheel(p)?"选轮位后点新轮，或把新轮拖到旧轮上":snapping()?"橙色装武器 · 蓝色装装置 · 紫色通用":"拖动支点调整位置 · Q / E 微调角度";
   $("helpLine").textContent=turn?"安装角 "+p.a+"°":pickedMount?hint:msg||hint;
   $("helpLine").classList.toggle("warn",!!msg&&!turn&&!pickedMount)
 }
 oval(0,bottom+2,125,6,"#0b182d47");line(-146,bottom+1,146,bottom+1,"#85b9c67d",1);
 if(wheels.length>=2){
  const left=min(...wheels.map(p=>p.x)),right=max(...wheels.map(p=>p.x));
  if(right-left>62){
    const y=bottom+9;
    line(left,y,right,y,"#8bc8c97d",1);
    for(const x of [left,right])line(x,y-3,x,y+3,"#8bc8c9",1.2);
  }
 }
 drawKit(preview,0,0,1,1,paintTime);
 if(drag?.wheel&&drag.moved){
   g.setLineDash([6,4]);
   for(const i of axleIndices()){
     const w=kit[i];
     if(i!==cur)dot(w.x,w.y,parts[w.k].r+5,null,replacement(i,drag.p.k)?"#89ffe1":"#ff9078",2.5)
   }
   g.setLineDash([])
 }else if(drag&&drag.moved&&!snapping()){
   const d=frameset[hull],w=d.w,h=d.h;
   g.setLineDash([6,4]);g.beginPath();if(d.profile){
     for(const [x,a] of d.profile)g.lineTo(x,a-4);
     for(const [x,,b] of d.profile.slice().reverse())g.lineTo(x,b+10);
   }else{g.moveTo(-w,h+10);g.lineTo(-w,-h-4);g.lineTo(hull==="wedge"?28:w,-h-4);g.lineTo(w,limits(hull,w).top);g.lineTo(w,h+10)}g.closePath();paint("#69ffd42b","#7ffada",2);g.setLineDash([])
 }
 for(const [idx,q] of preview.entries()){
  const active=idx===cur;
  if(active){
   let r=parts[q.k].r||14;
   dot(q.x,q.y,r+5,null,"#111f2d",4);dot(q.x,q.y,r+5,null,"#ffe17e",2.4);
   for(let a=0;a<4;a++){local(q.x,q.y,PI*a/2);line(0,r+5,0,r+11,"#ffe17e",2.3);out()}
  }
   if(ranked&&isGun(q)&&!clearBarrel(q,hull)){
     const end=pose(trackPose(q));dot(end.x,end.y,13,"#ed593d",ink,2);
     textAt("!",end.x,end.y,17,milk)
   }
   if((!snapping()||isWheel(q))&&(active||drag&&!drag.wheel&&!snapping())){
    dot(q.x,q.y,5,"#ffd967",ink,1.7);dot(q.x,q.y,1.6,ink,null)
  }
 }
 gripArt(p);
 dot(cm.x,cm.y,7,"#192e35ba","#85ffe1",1.5);line(cm.x-10,cm.y,cm.x+10,cm.y,"#89ffe1",1.5);line(cm.x,cm.y-10,cm.x,cm.y+10,"#89ffe1",1.5);
 drawMounts(preview);
 out()
}
function pathArrow(x,y){line(x-10,y-7,x,y,"#92ddd671",2);line(x-10,y+7,x,y,"#92ddd671",2)}
function hitPart(point){
 if(snapping()){
   const socket=mountAt(point,max(10,10/zoom));
   if(socket)return occupant(kit,socket)
 }
 // 从列表选中被遮住的支点后，第一次拖动优先命中该支点。
 const active=kit[sel];
 if(active&&hypot(point.x-active.x,point.y-active.y)<8/zoom)return sel;
 let best=-1,score=Infinity;
 kit.forEach((p,i)=>{
  const q=pose(trackPose(p)),r=parts[p.k].r;
  const dx=q.x-p.x,dy=q.y-p.y,tx=point.x-p.x,ty=point.y-p.y;
  const l=clamp((tx*dx+ty*dy)/(dx*dx+dy*dy||1),0,1);
  const dist=hypot(tx,ty),tip=hypot(point.x-q.x,point.y-q.y),arm=hypot(tx-dx*l,ty-dy*l);
  const value=dist<19?dist:r&&dist<r+7?dist+12:!r&&tip<parts[p.k].size+5?25+tip:!r&&arm<17?36+arm:Infinity;
  if(value<score||value===score&&value<Infinity&&best!==sel){score=value;best=i}
 });
 return best
}
function newPart(k){
 if(parts[k].r)return {...kit[activeAxle()],k};
 const d=parts[k],body=frameset[hull],w=body.w,h=body.h;
 const low=["fork","scoop","jack","weight"].includes(k),back=(d.v3&&d.group===MOD&&d.defaultA!==0)||["boost","wing","repair","weight","gyro","battery","cooler"].includes(k);
 const candidates=back?[[-.85,-.7],[-.8,.42],[-.4,0]]:low?[[.87,.97],[.57,.97]]:[[.68,-.76],[.91,0],[.37,-.64]];
 for(const v of [-.76,0,.82])for(const u of [.88,-.88,.58,-.58,.29,-.29,0])candidates.push([u,v]);
 let best,bestGap=-1;
 for(const [u,v] of candidates){
   const p=fit({k,x:u*w,y:v*h,a:d.defaultA},hull),gap=min(999,...kit.map(o=>hypot(o.x-p.x,o.y-p.y)));
   if(gap>=24)return p;
   if(gap>bestGap){best=p;bestGap=gap}
 }
 return best
}
function spawnPart(p,copy=false){
 if(isWheel(p))return replaceWheel(activeAxle(),p.k);
 if(snapping())return autoMount(p,copy);
 if(kit.length>=LIMIT)return say("已装满 12 件，先拆下一件");
 snapshot();kit.push(p);sel=kit.length-1;applyChange();
}
function beginDrag(e,i,k){
 if(e.button!==0||drag||turn||page!=="garage")return;
 if(i>=0&&isWheel(kit[i])){
   choosePart(i);$("pad").focus({preventScroll:true});return
 }
 if(i===-1&&!parts[k].r&&kit.length>=LIMIT){say("已装满 12 件，先拆下一件");return}
 const el=e.currentTarget,p=i<0?newPart(k):{...kit[i]};
 if(i>=0)choosePart(i);
 const origin=localPoint(e);
 drag={idx:i,p,wheel:isWheel(p),startX:e.clientX,startY:e.clientY,dx:i<0?0:p.x-origin.x,dy:i<0?0:p.y-origin.y,pid:e.pointerId,valid:false,moved:false};
 el.setPointerCapture(e.pointerId);if(i>=0)$("pad").focus({preventScroll:true});
 miniPart($("floating"),p.k);refresh();workshop();
}
function dragMove(e){
 if(!drag||drag.pid!==e.pointerId)return;
 if(!drag.moved&&hypot(e.clientX-drag.startX,e.clientY-drag.startY)<3)return;
 drag.moved=true;
 const point=localPoint(e),x=point.x+drag.dx,y=point.y+drag.dy;
 if(drag.wheel)dragWheel(point);
 else if(snapping())dragMount(x,y);
 else{
   const bound=limits(hull,x);
   drag.valid=abs(x)<=frameset[hull].w+25&&y>=bound.top-23&&y<=bound.bottom+29;
   drag.drop=fit({...drag.p,x,y},hull)
 }
 const el=$("floating");el.style.display=drag.valid?"none":"block";el.style.left=e.clientX-54+"px";el.style.top=e.clientY-45+"px";
 if(!drag.wheel&&!snapping())$("helpLine").textContent=drag.valid?"松手固定支点   X "+drag.drop.x+"    Y "+drag.drop.y:drag.idx>=0?"松手拆下 · 可撤销":"将零件拖到高亮的车身上";
 workshop();
}
function finishDrag(e,cancel=false){
 if(!drag||e&&drag.pid!==e.pointerId)return;
 if(!cancel&&e)dragMove(e);
 const d=drag;drag=null;
 $("floating").style.display="none";
 if(!cancel){
   if(d.wheel){
     if(!d.moved||d.valid)replaceWheel(d.moved?d.target:activeAxle(),d.p.k);
     else if(d.target>=0)say(wheelConflict)
   }else if(snapping()){
     if(!d.moved&&d.idx<0)autoMount(d.p);
     else if(d.plan)commitMount(d.plan);
     else if(d.detach&&d.idx>=0&&!isWheel(kit[d.idx])){snapshot();kit.splice(d.idx,1);applyChange()}
   }else if(d.idx<0){if(!d.moved||d.valid)spawnPart(d.moved?d.drop:d.p)}
   else if(d.moved&&kit[d.idx]&&!isWheel(kit[d.idx])){snapshot();if(d.valid)kit[d.idx]=d.drop;else kit.splice(d.idx,1);applyChange()}
 }
 refresh();workshop()
}
function rotate(delta){
 const p=kit[sel];if(!p||parts[p.k].r)return;
 snapshot();p.a=clamp(p.a+delta,-180,180);applyChange();
}
function refreshFoe(){
 $("foe").value=rival;
 const messages=["前锯拆轮，摆斧补刀。试试从下方挑起来。","提防贴地的铲尖，留一点离地间隙。","双锯一高一低，小心前轮和武器支点。","轴距短，转得快。把它的前轮抬起来。","重拳会把轻车打退，试试换长轴距底盘。"];
 $("opText").textContent=rival===FRIEND?"来自文件的战车 · "+friend.length+" 件零件":(blueprints[rival].tip||messages[rival]);
 $("useKit").hidden=rival!==FRIEND;
 $("stars").innerHTML='<small>已胜 '+wins.length+'/'+blueprints.length+'</small>';
 ctx($("foePic"));local(221,122,0,1);drawKit(opponentKit(),0,0,.69,-1,0,opponentFrame());out();
}
function installEditor(){
 const opts=blueprints.map((v,i)=>'<option value="'+i+'">'+v.name+'</option>').join("");
 $("preset").innerHTML='<option disabled value="custom">我的改装</option>'+opts;$("foe").innerHTML=opts;if(friend)$("foe").add(new Option("好友蓝图",String(FRIEND)));
 $("foe").onchange=()=>{rival=+$("foe").value;refreshFoe();refresh();saveData()};
 $("preset").onchange=()=>{snapshot();resetKit(+$("preset").value);applyChange();revealFrame()};
 installBench();
 $("snapButton").onclick=()=>changeSnap(!freeSnap);
 $("pad").onpointerdown=e=>{
   if(e.button!==0||drag||turn)return;
   const q=localPoint(e),i=hitPart(q),s=snapping()&&mountAt(q,max(10,10/zoom));
   if(i>=0)beginDrag(e,i);
   else if(s)selectMount(s);
   else if(pickedMount){pickedMount=null;sel=max(0,sel);refresh();stageResize()}
 };
 $("pad").onpointermove=e=>{if(!drag){const i=hitPart(localPoint(e));$("pad").style.cursor=i===-1?(snapping()&&mountAt(localPoint(e))?"pointer":"default"):isWheel(kit[i])?"pointer":"grab"}};
 window.addEventListener("pointermove",dragMove);
 window.addEventListener("pointerup",e=>finishDrag(e));
 window.addEventListener("pointercancel",e=>finishDrag(e,true));
 window.addEventListener("blur",()=>finishDrag(null,true));
 $("cycle").onclick=()=>{choosePart((sel+1)%kit.length)};
 $("undo").onclick=()=>{if(history.length){({kit,sel,base,hull,rival,ranked,freeSnap}=history.pop());wins=records[modeKey()];modeDisplay();refreshFoe();applyChange();revealFrame()}};
 $("clear").onclick=()=>{snapshot();kit=kit.filter(isWheel);sel=activeAxle();applyChange()};
 $("restore").onclick=()=>{snapshot();resetKit(base);applyChange();revealFrame()};
 $("remove").onclick=()=>{if(kit[sel]&&!isWheel(kit[sel])){snapshot();kit.splice(sel,1);applyChange()}};
 $("copy").onclick=()=>{const p=kit[sel];if(p&&!isWheel(p))spawnPart(fit({...p,x:p.x>0?p.x-33:p.x+33},hull),true)};
 let slider=false;
 $("rot").oninput=()=>{let p=kit[sel];if(!p||isWheel(p))return;if(!slider)snapshot();slider=true;p.a=+$("rot").value;refresh();stageResize()};
 $("rot").onchange=()=>{slider=false;saveData()};
 const resize=()=>{if(page==="garage"){stageResize();shelfArt()}};
 new ResizeObserver(resize).observe(document.querySelector(".work"));
 drawBadge();refreshFoe();refresh();resize();saveData();
}
