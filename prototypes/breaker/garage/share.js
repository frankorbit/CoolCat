"use strict";
let friend=null;
function cleanKit(raw,type="courier"){
 if(!Object.hasOwn(frameset,type)||!Array.isArray(raw)||raw.length>LIMIT)return null;
 const clean=[];
 for(const p of raw){
   if(!p||typeof p.k!=="string"||!Object.hasOwn(parts,p.k)||!Number.isInteger(p.x)||!Number.isInteger(p.y)||!Number.isInteger(p.a)||abs(p.a)>180)return null;
   const v=fit(p,type);if(v.x!==p.x||v.y!==p.y)return null;
   clean.push({k:p.k,x:p.x,y:p.y,a:p.a})
 }
 return clean
}
function opponentKit(){return rival===FRIEND&&friend?clone(friend):build(rival)}
function opponentName(){return rival===FRIEND?"好友蓝图":blueprints[rival].name}
function shareBlueprint(){
 const data={format:"CoolCat-Workshop",version:6,hull,snap:snapping(),parts:clone(kit)};
 const u=URL.createObjectURL(new Blob([JSON.stringify(data,null,2)],{type:"application/json"}));
 const a=document.createElement("a");a.href=u;a.download="CoolCat-Car-"+Date.now()+".json";document.body.appendChild(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(u),5000);
 say("已生成蓝图文件，可在另一台设备载入")
}
function acceptBlueprint(source){
 let spec;
 try{spec=JSON.parse(source)}catch{say("无法识别这个蓝图文件");return false}
 const type=spec?.version===1?"courier":spec?.hull;
 const parsed=spec?.format==="CoolCat-Workshop"&&[1,2,3,4,5,6].includes(spec.version)&&typeof type==="string"&&cleanKit(spec.parts,type);
 if(!parsed||!parsed.length){say("蓝图无效，请选择车库导出的 JSON");return false}
 const valid=wheelLayoutOK(parsed,type);
 if(!valid&&spec.version>=5){say("蓝图轮位或轮径不符合底盘");return false}
 const fixed=valid?parsed:remount(parsed,type);
 if(!fixed){say("补齐轮位后会超过 12 件，无法载入");return false}
 let next=fixed;
 if(mountFault(fixed,type)){
   if(spec.version>=6&&spec.snap!==false){say("蓝图的孔位重复、越界或类型不匹配");return false}
   if(spec.version<6&&ranked)next=alignMounts(fixed,type);
   if(ranked&&(next.length!==fixed.length||mountFault(next,type))){say("此蓝图不符合孔位规则，请切自由改装后载入");return false}
 }
 friend=next;friendHull=type;rival=FRIEND;
 if(!$("foe").querySelector('[value="-1"]'))$("foe").add(new Option("好友蓝图",String(FRIEND)));
 refreshFoe();refresh();saveData();say(!valid||next!==fixed?"已按底盘对齐旧蓝图，并设为对手":"已设为对手，也能载入车库改装");return true
}
function installBlueprint(){
 $("exportKit").onclick=()=>kit.length?shareBlueprint():say("先装一件零件，再导出蓝图");
 $("importKit").onclick=()=>$("blueprintFile").click();
 $("blueprintFile").onchange=async e=>{
   const file=e.target.files[0];e.target.value="";if(!file)return;
   if(file.size>16384){say("文件过大，请选择车库导出的蓝图");return}
   try{acceptBlueprint(await file.text())}catch{say("读取蓝图失败，请重新选择")}
 };
 $("useKit").onclick=()=>{
   if(!friend)return;
   if(ranked&&mountFault(friend,friendHull))return say("请切换到自由改装再载入");
   snapshot();hull=friendHull;kit=clone(friend);if(mountFault(kit,hull))freeSnap=false;sel=kit.length-1;applyChange();revealFrame();say("好友战车已载入，点撤销能恢复原车")
 }
}
