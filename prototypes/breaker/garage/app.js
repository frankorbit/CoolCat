"use strict";
function icon(d){return '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linejoin="round" stroke-linecap="round" aria-hidden="true"><path d="'+d+'"/></svg>'}
function soundLabel(){
 $("sound").innerHTML=icon("M3 9H7L12 5V19L7 15H3Z"+(audioOn?"M16 8Q20 12 16 16M19 5Q26 12 19 19":"M16 9L22 15M22 9L16 15"))+'<span class="compact">音效'+(audioOn?"开":"关")+"</span>";
 $("sound").setAttribute("aria-pressed",String(audioOn))
}
function installActions(){
 $("go").innerHTML=icon("M13 2L4 14H11L10 22L20 9H13Z")+"开始破坏赛";
 $("undo").innerHTML=icon("M9 4L3 10L9 16M4 10H14Q21 10 21 18")+"撤销";
 soundLabel();$("sound").onclick=()=>{audioOn=!audioOn;initSound();tone(480,.19,.07);soundLabel();saveData()};
 $("how").onclick=()=>{if(running){running=false;schedule()}$("guide").showModal()};
 $("closeGuide").onclick=()=>$("guide").close();
 document.addEventListener("keydown",e=>{
   if($("guide").open||$("scout").open||e.target===$("search"))return;
   if(e.key==="Escape"){if(drag)finishDrag(null,true);else if(page==="garage"&&pickedMount)selectMount(pickedMount);else if(page==="fight")back();return}
   if(e.target.tagName==="SELECT"&&e.key.startsWith("Arrow"))return;
   if(page==="fight"){
     if(e.code==="Space"&&!e.repeat){e.preventDefault();jump()}
     else if(e.code==="KeyP"&&!e.repeat)togglePlay();
     return;
   }
   if(drag||turn)return;
   if((e.metaKey||e.ctrlKey)&&e.code==="KeyZ"){e.preventDefault();$("undo").click();return}
   if(e.metaKey||e.ctrlKey||e.altKey||e.target.tagName==="INPUT")return;
   const p=kit[sel];if(!p)return;
   if(e.key==="Backspace"||e.key==="Delete"){e.preventDefault();$("remove").click();return}
   if(e.code==="KeyQ"||e.code==="KeyE"){rotate(e.code==="KeyQ"?-5:5);return}
   const dir={ArrowLeft:[-1,0],ArrowRight:[1,0],ArrowUp:[0,-1],ArrowDown:[0,1]}[e.key];
   if(dir){
    e.preventDefault();if(isWheel(p))return;if(snapping()){if(!e.repeat)stepMount(p,...dir);return}if(!e.repeat)snapshot();const n=e.shiftKey?5:1;
    kit[sel]=fit({...p,x:p.x+dir[0]*n,y:p.y+dir[1]*n},hull);applyChange();
   }
 })
}
loadData();wins=records[modeKey()];installActions();configureModes();installEditor();installArena();installBlueprint();
