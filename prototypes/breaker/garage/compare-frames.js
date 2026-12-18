"use strict";
function selectScoutView(showFrames){
 $("frameToggle").setAttribute("aria-pressed",String(showFrames));
 $("presetToggle").setAttribute("aria-pressed",String(!showFrames));
 $("presetPanel").hidden=showFrames;$("framePanel").hidden=!showFrames;
 if(showFrames)drawFrameTable();
 $("scout").scrollTop=0
}
function drawFrameTable(){
 const list=$("frameRows"),metric=$("sortFrames").value;
 const entries=Object.entries(controlResults);
 if(metric!=="default")entries.sort(([,a],[,b])=>b[metric]-a[metric]);
 list.replaceChildren();
 for(const [type,points] of entries){
   const h=frameset[type],button=document.createElement("button"),n=blueprints.findIndex(bp=>bp.body===type);
   button.className="frameRow";button.dataset.type=type;
   button.innerHTML=`<canvas width="236" height="134"></canvas><span><b>${h.n}</b><small>${mountSummary(type).split(" · ").map(v=>"<em>"+v.replace(" × ","")+"</em>").join(" ")}</small></span>`+
    points.map((score,i)=>`<span class="score ${i===3?"total":""}" style="--rate:${score/(i===3?69:23)*100}%">${score}</span>`).join("");
   button.title="载入「"+blueprints[n].name+"」预设 · "+h.tip;
   button.onclick=()=>{
     $("scout").close();snapshot();resetKit(n);
     section=HULL;$("search").value="";updateShelf();applyChange();revealFrame();say("已载入"+h.n+" · 可撤销")
   };
   list.append(button);
   const canvas=button.firstChild;ctx(canvas);
   const top=h.high??h.h,bottom=h.h+10,scale=min(212/(2*h.w+12),121/(top+bottom+12));
   local(118,67+(top-bottom)*scale/2,0,scale);
   if(type==="courier")chassis({side:1,hurt:-10,hp:130},0,false);else garageShell(type,1,false);
   drawFramePins(type,scale);out()
 }
}
function setupScoutViews(){
 $("frameToggle").onclick=()=>selectScoutView(true);
 $("presetToggle").onclick=()=>selectScoutView(false);
 $("sortFrames").onchange=drawFrameTable
}
