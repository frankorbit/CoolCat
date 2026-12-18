"use strict";
let freeSnap=true,pickedMount=null;
const snapping=()=>ranked||freeSnap;
const socketColor={W:"#ffae54",D:"#66cdff",U:"#cc9bff"};
function mountAt(q,radius=18){
 const near=mounts[hull].map(s=>({s,d:hypot(s.x-q.x,s.y-q.y)})).sort((a,b)=>a.d-b.d)[0];
 return near.d<=radius?near.s:null
}
function mountSummary(type){
 const list=mounts[type];
 return ["W","D","U"].map(kind=>[mountLabel[kind],list.filter(s=>s.kind===kind).length]).filter(([,n])=>n).map(([name,n])=>name+" × "+n).join(" · ")+" · 轮轴 × "+wheelSlots[type].length
}
function compatibleEmpty(p){
 return mounts[hull].filter(s=>accepts(s,p)&&occupant(kit,s)<0)
}
function putPart(p,s,idx=-1){
 if(!s||!accepts(s,p))return null;
 const target=occupant(kit,s),layout=kit.slice(),newPart=atMount(p,s);
 let index=idx;
 if(target>=0&&target!==idx){
   layout[target]=newPart;
   if(idx>=0)layout.splice(idx,1);
   index=target-Number(idx>=0&&idx<target)
 }else if(idx<0){index=layout.length;layout.push(newPart)}
 else layout[idx]=newPart;
 if(layout.length>LIMIT||mountFault(layout,hull))return null;
 return {layout,index,target}
}
function commitMount(value){
 if(!value)return;
 const {layout,index}=value;
 if(layout.length!==kit.length||layout.some((q,i)=>q.k!==kit[i].k||q.x!==kit[i].x||q.y!==kit[i].y||q.a!==kit[i].a))snapshot();
 kit=layout;sel=index;applyChange()
}
function autoMount(p,copy=false){
 const options=compatibleEmpty(p);
 // 优先专用孔和无遮挡的炮口，通用孔留给后续改装。
 function score(s){
   return (isGun(p)&&!clearBarrel(atMount(p,s),hull)?1000:0)+(s.kind==="U"?75:0)+hypot(p.x-s.x,p.y-s.y)
 }
 options.sort((a,b)=>score(a)-score(b));
 const s=!copy&&pickedMount?pickedMount:options[0];
 if(!s)return say(copy?"没有空闲的兼容孔位":"兼容孔位已满，拖到已有配件上替换");
 if(!accepts(s,p))return say("此孔只能安装"+mountLabel[s.kind]+"，请选择其他孔位");
 commitMount(putPart(p,s))
}
function stepMount(p,dx,dy){
 const options=compatibleEmpty(p).filter(s=>(s.x-p.x)*dx+(s.y-p.y)*dy>0);
 options.sort((a,b)=>hypot(a.x-p.x,a.y-p.y)-hypot(b.x-p.x,b.y-p.y));
 if(!options.length)return say("这个方向没有可用孔位");
 commitMount(putPart(p,options[0],sel))
}
function selectMount(s){
 if(!snapping()||turn||drag)return;
 if(pickedMount===s){pickedMount=null;sel=Math.max(0,sel);refresh();stageResize();return}
 pickedMount=s;sel=occupant(kit,s);
 const category=sel>=0?parts[kit[sel].k].group:s.kind==="D"?MOD:s.kind==="U"&&section===MOD?MOD:section===FAR?FAR:EDGE;
 if(section!==category||$("search").value){
   section=category;$("search").value="";rackPage=0;updateShelf()
 }else{refresh();stageResize()}
}
function dragMount(x,y){
 const s=mountAt({x,y},max(18,min(25,17/zoom)));
 drag.socket=s;drag.plan=putPart(drag.p,s,drag.idx);
 drag.drop=drag.plan?.layout[drag.plan.index];
 drag.valid=!!drag.plan;
 const b=limits(hull,x);
 drag.detach=drag.idx>=0&&!s&&(abs(x)>frameset[hull].w+30||y<b.top-32||y>b.bottom+32);
 const old=drag.plan?.target;
 $("helpLine").textContent=drag.detach?"松手拆下 · 可撤销":!s?"移到高亮孔位，空白处松手取消":!drag.valid?"此孔只接受"+mountLabel[s.kind]:old>=0&&old!==drag.idx?"松手替换 "+parts[kit[old].k].n:"松手安装到"+mountLabel[s.kind]+"孔";
}
function showPinState(preview=kit){
 const list=mounts[hull];
 $("mountHead").textContent="安装孔 "+preview.filter(p=>!isWheel(p)).length+"/"+list.length;
 for(const el of $("mountList").children){
   const s=list[+el.dataset.index];
   const i=occupant(preview,s);
   el.lastChild.textContent=i<0?"空位":parts[preview[i].k].n;
   el.classList.toggle("vacant",i<0);
   el.classList.toggle("lit",!!drag&&!drag.wheel&&accepts(s,drag.p));
   el.classList.toggle("over",drag?.socket===s&&drag.valid)
 }
}
function mountPanel(){
 const on=snapping(),list=mounts[hull],box=$("mountList");
 $("snapButton").hidden=ranked;
 $("snapButton").textContent=on?"孔位吸附 · 开":"孔位吸附 · 关";
 $("snapButton").setAttribute("aria-pressed",String(on));
 $("mountHead").hidden=!ranked;
 $("freeNote").hidden=on;box.hidden=!on;
 if(!on)return;
 if(box.dataset.type!==hull){
   box.dataset.type=hull;
   box.replaceChildren(...list.map(s=>{
     const el=document.createElement("button");
     el.dataset.index=s.index;el.dataset.kind=s.kind;
     el.innerHTML="<i></i><span></span>";
     el.onclick=()=>selectMount(s);
     return el
   }))
 }
 for(const s of list){
   const el=box.children[s.index],i=occupant(kit,s),part=i===-1?"空位":parts[kit[i].k].n;
   el.firstChild.textContent=mountLabel[s.kind][0];
   el.classList.toggle("current",i>=0&&i===sel);
   el.setAttribute("aria-pressed",String(pickedMount===s));
   el.title=mountLabel[s.kind]+"孔 · "+part+" · "+(i<0?"点击选孔":"点击指定替换");
   el.setAttribute("aria-label",(s.index+1)+" 号"+el.title)
 }
 if(pickedMount&&sel<0){
   $("installed").disabled=false;
   $("installed").add(new Option(mountLabel[pickedMount.kind]+"空孔","-1",true,true),0);
   $("partInfo").textContent="已选"+mountLabel[pickedMount.kind]+"孔 · 点击零件安装，再点孔位取消"
 }
 showPinState()
}
function drawMounts(preview){
 if(!snapping()||drag?.wheel)return;
 for(const s of mounts[hull]){
   const used=occupant(preview,s)>=0,match=!drag||accepts(s,drag.p),target=drag?drag.socket===s:pickedMount===s;
   const c=match?socketColor[s.kind]:target?"#ff745b":"#758994";
   const r=used&&!drag&&!target?6:9;
   local(s.x,s.y,0,clamp(1.06/zoom,.88,1.18));
   if(target||drag&&match){
     dot(0,0,r+5,match?c+"58":"#fa786b55",target?"#fff7d5":c,target?2.8:1.5)
   }
   dot(0,0,r+1,ink,"#102330",1.6);
   dot(0,0,r,used?c:"#163346",c,2.2);
   if(!used){line(-4,0,4,0,c,2);line(0,-4,0,4,c,2)}
   else if(r>6)textAt(mountLabel[s.kind][0],0,0,12,ink,850);
   else dot(0,0,2.8,ink,null);
   out()
 }
}
function drawFramePins(type,scale){
 const r=clamp(6/scale,5,10);
 for(const s of mounts[type])dot(s.x,s.y,r,socketColor[s.kind],ink,r*.32);
 for(const s of wheelSlots[type])dot(s.x,s.y,r*1.12,ink,"#fff9e7",r*.27)
}
function mountScars(b,t){
 for(const p of b.scars||[]){
   local(p.x,p.y);
   dot(0,0,p.wheel?10:8,"#1c252b",t-p.born<.42?"#ff8949":"#774a39",3);
   for(let n=0;n<4;n++){local(0,0,n*PI/2+.25);line(7,0,11,2,"#532f20",2);line(11,2,14,-1,"#532f20",1.5);out()}
   dot(0,0,3,"#0f171b","#897363",1.4);out()
 }
}
function fitForMode(next){
 if(!snapping())return next;
 const fixed=alignMounts(next,hull);
 if(fixed.length<next.length)say("已卸下 "+(next.length-fixed.length)+" 件不适配的配件，可撤销");
 else if(fixed!==next)say("已对齐兼容孔位，可撤销");
 return fixed
}
function changeSnap(value){
 if(ranked||drag||turn)return;
 snapshot();freeSnap=value;kit=fitForMode(kit);applyChange()
}
