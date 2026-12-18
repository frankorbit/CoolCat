"use strict";
const modes={league:"竞技模式",free:"自由改装"};
let ranked=true,records={league:[],free:[]},trial=0;
const modeKey=()=>ranked?"league":"free";
function modeDisplay(){
 document.body.dataset.mode=modeKey();
 for(const k of Object.keys(modes))$(k).setAttribute("aria-pressed",k===modeKey());
 $("go").innerHTML=icon("M13 2L4 14H11L10 22L20 9H13Z")+(ranked?"开始竞技":"开始破坏赛");
 $("tips").textContent=ranked?"竞技模式 · 双方自动进攻和自救，限时 18 秒，超时按剩余耐久百分比结算。":"自由改装 · 不限功率，最多 12 件。空格弹跳，拖动黄色旋钮调节方向。";
 $("fightMode").textContent=modes[modeKey()];
 $("cycleMatch").hidden=!ranked;
 $("openScout").hidden=!ranked
}
function changeMode(next){
 if(page!=="garage"||next===ranked||drag||turn)return;
 snapshot();ranked=next;wins=records[modeKey()];pickedMount=null;
 kit=fitForMode(kit);sel=clamp(sel,0,kit.length-1);
 modeDisplay();updateShelf();refreshFoe();saveData()
}
function checkTeams(){
 const mine=eligibility(kit,hull),other=eligibility(opponentKit(),opponentFrame());
 return {mine,other,valid:ranked?mine.ok&&other.ok:wheelLayoutOK(kit,hull)&&wheelLayoutOK(opponentKit(),opponentFrame())}
}
function hints(type,layout){
 const has=k=>layout.some(p=>p.k===k);
 if(has("laser"))return "反射镜能削弱光束，冲刺罐可抢先近身";
 if(has("ice"))return "雪地链抗冻，灭火器可解冻";
 if(has("meteor")||has("ember")||has("spark"))return "拉面碗免疫灼烧，灭火器能灭火";
 if(layout.filter(isGun).length>=2)return "雷达拦截来弹，贴身攻击炮管";
 if(tier(frameset[type])==="重型")return "重甲怕切削，试试链齿剑或螺旋钻";
 if(has("prod")||has("coil"))return "保持距离，用高压喷头推开电击武器";
 if(layout.some(p=>parts[p.k].r>=39))return "试试弯月镰，从下方勾住大轮";
 if(!layout.some(isGun))return "用高压喷头拉开距离，再用远程炮消耗";
 return "磁钉枪追踪轮轴，打掉前轮后更容易掀翻"
}
function benchStatus(){
 const {mine,other,valid}=checkTeams(),fault=mine.issues[0]||other.issues[0];
 $("launchCheck").classList.toggle("problem",!valid);
 $("gauge").style.width=min(100,mine.used*100/mine.cap)+"%";
 $("energy").textContent=ranked?"功率 "+mine.used+" / "+mine.cap:"自由改装";
 $("go").disabled=!valid;
 $("go").title=valid?"":fault.text;
 $("checkText").textContent=!ranked?(freeSnap?"不限功率 · 按孔安装，可关闭吸附":"不限功率 · 配件自由摆放，车轮固定"):valid?"配置合规 · 双方自动驾驶与自救":(mine.ok?"对手 · ":"")+fault.text;
 $("locate").hidden=valid||mine.ok||fault?.i==null;
 $("freeLink").hidden=valid;
 $("gaugeTrack").hidden=!ranked;
 $("bodyTag").textContent=frameset[hull].n+" · "+durability(hull,ranked)+" HP";
 $("threat").textContent=ranked?"对策　"+hints(opponentFrame(),opponentKit()):"";
 $("threat").hidden=!ranked;
}
function feeText(k){
 if(frameset[k])return tier(frameset[k])+" · "+powerLimit(k)+" 功率";
 const n=kit.filter(p=>p.k===k&&(!pickedMount||!onMount(p,pickedMount))).length;
 const extra=parts[k].r?0:n*2;
 return "⚡"+(cost(k)+extra)
}
function feeLabels(){
 for(const btn of document.querySelectorAll(".bin")){
  const k=btn.dataset.key,info=parts[k]||frameset[k],fee=btn.querySelector(".fee");
  fee.textContent=ranked?feeText(k):"";
  btn.title=[info.n,info.tip,frameset[k]?mountSummary(k):"",...(info.r?["基础轮速 "+info.speed,"抓地力 "+info.grip,"直径 "+info.r*2]:[]),Number(info.m.toFixed(2))+" kg",(frameset[k]?durability(k,ranked):info.hp)+" 耐久",fee.textContent].filter(Boolean).join(" · ")
 }
}
function configureModes(){
 $("league").onclick=()=>changeMode(true);$("free").onclick=$("freeLink").onclick=()=>changeMode(false);
 $("openScout").onclick=openScout;
 $("locate").onclick=()=>{
   const which=eligibility(kit,hull).issues[0]?.i;
   if(which==null)return;
   choosePart(which);$("pad").focus({preventScroll:true})
 };
 $("cycleMatch").onclick=()=>{
   const a=demoCycle[trial],b=demoCycle[(trial+1)%demoCycle.length];
   trial=(trial+1)%demoCycle.length;
   selectPair(a,b);
   say("克制试驾 "+(trial||3)+" / 3　·　"+blueprints[a].name+" vs "+blueprints[b].name);
 };
 modeDisplay()
}
const demoCycle=[19,6,15];
