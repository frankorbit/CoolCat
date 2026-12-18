"use strict";
let game,frames=[],review=false,idx=0,running=false,fpsScale=1,clock=0,acc=0,raf=0,scene,audio=null;
function backdrop(){
 scene=document.createElement("canvas");scene.width=2480;scene.height=1020;ctx(scene);g.scale(2,2);
 const sky=g.createLinearGradient(0,0,0,F);
 sky.addColorStop(0,"#eaa877");sky.addColorStop(.46,"#ffdc98");sky.addColorStop(1,"#fff0bf");
 g.fillStyle=sky;g.fillRect(0,0,W,H);
 dot(814,157,88,"#fff2bb",null);
 for(const [x,y,h] of [[380,119,10],[756,154,14],[409,152,7],[534,94,8],[864,193,12]]){rect(x,y,142,h,7,"#fff3d784",null);rect(x+31,y-h+3,74,h,7,"#fff3d784",null)}
 for(let i=0;i<21;i++){
   const x=i*63,y=233+37*sin(i*10.5);
   rect(x,y,65,200,0,"#d49b70",null);
   if(i%3===0){rect(x+12,y-13,36,15,0,"#d49b70",null);line(x+20,y-28,x+20,y,"#d49b70",3)}
   for(let j=0;j<3;j++)for(let k=0;k<3;k++)rect(x+8+j*17,y+12+k*18,9,10,1,(i+j+k)%3===1?"#ffe7ae":"#ecbd8e",null)
 }
 path("M0 265L100 229L248 285L320 254L443 308L526 257L641 302L741 264L836 299L945 253L1080 298L1240 241V460H0Z","#a67764",null);
 for(const x of [272,549,928]){
   rect(x-11,-6,22,423,2,"#92705a",null);
   rect(x-6,-6,11,423,2,"#ad8566",null);
 }
 rect(0,64,W,13,0,"#ae7e60",null);
 rect(0,323,W,24,0,"#845f51",null);
 rect(0,331,W,93,0,"#596769",null);
 for(let i=0;i<16;i++){const y=346+5*sin(i);rect(i*83-5,y,79,63,6,"#405458",null);rect(i*83+23,y+8,25,6,3,"#96a396",null)}
 for(const side of [1,-1]){
   local(side===1?0:W,0,0,side,1);
   rect(-4,-12,218,357,7,"#445663",null);
   rect(0,-10,197,348,2,"#465d67",null);
   for(let i=0;i<10;i++)for(let j=0;j<17;j++)dot(i*19+7,j*19+8,2.7,"#334852",null);
   rect(0,12,211,13,2,"#253b45",null);
   rect(20,64,144,10,3,"#304554",null);
   for(let i=0;i<3;i++){
     const x=49+47*i,y=94;
     local(x,y,.09*(i-1));rect(-6,3,12,73,6,"#859695",null);dot(0,0,15,"#859695",null);
     rect(-6,-18,12,21,3,"#465d67",null);dot(0,65,3,"#425961",null);out()
   }
   rect(0,212,170,11,3,"#253e49",null);
   line(205,0,205,340,"#2a404a",8);
   path("M212 0H433L312 323H212Z","#fff4c91c",null);
   local(272,0);
   line(0,-4,0,59,"#394752",6);dot(0,107,17,"#fff3c8",null);rect(-17,50,34,19,5,"#364e54",null);
   path("M-16 61H16L51 103H-51Z","#3b5660","#2a424c",4);
   rect(-53,98,106,10,4,"#253f48",null);
   path("M-41 108H41L151 347H-150Z","#fff6c52a",null);out();out()
 }
 // 桌沿的小物件只做背景，实体碰撞范围以金属边界和桌面为准。
 local(97,330,-.1);rect(-49,-100,97,96,6,"#b5593d","#814e41",5);rect(-50,-86,98,42,5,"#ed9d63",null);
 path("M-19 -65Q0 -83 11 -65L26 -73V-56L10 -63Q0 -50 -19 -65Z","#ffda9c",null);out();
 local(1104,329,.06);
 for(let i=0;i<5;i++){local(-30+i*15,-12,(i-2)*.19);rect(-6,-149,12,144,3,i%2?"#f5ac55":"#97c4af","#665853",2);path("M-6 -149L0 -165L6 -149Z","#ffdb99",null);out()}
 rect(-52,-82,104,80,10,"#43736e","#324e51",4);rect(-56,-87,112,13,4,"#89ab91","#324e51",3);
 oval(0,-32,19,13,"#b9cab1");for(let i=-1;i<=1;i++)dot(i*14,-51+abs(i)*5,6,"#b9cab1",null);out();
 rect(0,385,W,65,0,"#986446",null);rect(0,389,W,52,0,"#ce9055",null);
 for(let i=0;i<19;i++){let x=(i*149)%1240;line(x,392+(i%6)*7,x+53+(i%4)*14,392+(i%6)*7,"#b87548",2)}
 rect(0,F,W,68,0,"#29444a",ink,5);rect(0,F+4,W,14,1,"#e1a060",null);
 line(0,F+6,W,F+6,"#ffe4a1",4);
 for(let i=0;i<27;i++){const x=i*49;local(x,F+23);path("M0 0H24L7 21H-17Z","#f1b451",null);out()}
 rect(0,F+46,W,23,0,"#253943",null);
 for(let i=0;i<13;i++)bolt(i*100+20,F+56,5);
 for(const x of [0,W-12]){
   rect(x,258,12,187,3,"#38535a",ink,3);for(let i=0;i<6;i++)rect(x,268+i*30,12,12,2,"#ed8951",null)
 }
}
let officialPlayback=null;
function playOfficial({cars,result},names){
 if(page==="fight")back();
 if(drag)finishDrag(null,true);
 officialPlayback={result,previousMode:ranked};
 ranked=true;
 $("toast").hidden=true;
 document.body.classList.add("fighting","official");
 initSound();if(!scene)backdrop();
 page="fight";$("garage").hidden=true;$("arena").hidden=false;
 document.querySelector(".hud .side b").textContent="红 · "+names[0];
 setLabel("opName","蓝 · "+names[1]);
 setLabel("fightMode","好友破坏赛");
 setLabel("tips","正式赛回放 · 左红右蓝 · 服务端裁定胜负");
 $("keyMoments").hidden=true;$("keyMoments").replaceChildren();
 game=officialRound(cars,result.grid);
 frames=[frameCopy()];idx=0;review=false;running=true;fpsScale=1;
 window.scrollTo(0,0);schedule();
}
function frameCopy(){
 const bodies=game.bodies.map(b=>b.scrap?{...b,x:b.x+W/2,owner:null}:{...b,x:b.x+W/2,parts:b.parts.map(p=>({...p}))});
 return {t:game.t,bodies,shots:game.shots.map(s=>({...s,x:s.x+W/2})),logSize:game.log.length,done:game.done,win:game.winner,reason:game.reason,end:game.endAt!==Infinity};
}
function scatter(e,age){
 const seed=e.x*.7+e.y*.44,boom=e.kind==="ko",r=boom?2:1;
 if(age>.68*r)return;
 local(e.x,e.y);
 const fade=1-age/(.68*r);g.globalAlpha=clamp(fade*2,0,1);
 if(age<.17*r){
   local(0,0,age*4,fade*e.power);
   path("M0 -39L7 -12L35 -24L14 -3L39 11L11 12L4 35L-8 13L-31 23L-15 2L-34 -16L-7 -11Z","#fff5a3","#f8863e",3);out()
 }
 for(let i=0;i<(boom?34:15);i++){
   const a=i*3.41+seed,v=110+155*abs(sin(i+seed));
   const x=cos(a)*v*age,y=sin(a)*v*age-age*128+370*age*age;
   if(y+e.y>F+6)continue;
   local(x,y,a+age*5);
   if(i%4===1)dot(0,0,4*fade,"#fff9d5",null);
   else rect(0,0,fade*(i%4===0?18:11),4,2,["#fff3b6",hot,"#ffb339",milk][i%4],null);out()
 }
 out()
}
function drawScene(s){
 ctx($("fight"));g.drawImage(scene,0,0);g.scale(2,2);
 const events=game.log.slice(0,s.logSize),age=e=>s.t-e.t;
 const recent=events.filter(e=>age(e)<1.5);
 let shake=0;
 for(const e of recent)if(age(e)<.105&&e.kind==="hit")shake=max(shake,3.5*e.power*(1-age(e)/.105));
 if(!window.matchMedia("(prefers-reduced-motion: reduce)").matches){g.translate(shake*sin(s.t*102),shake*cos(s.t*88))}
 for(const e of events){
   if(e.kind==="blast"||e.kind==="ko"||e.kind==="wheel"&&e.y>F-90){
     const x=clamp(e.x,33,W-33);
     oval(x,F-1,e.kind==="ko"?87:37,5,"#4d2e2759");
     for(let j=0;j<3;j++)line(x+15*j-21,F+1,x+15*j-32,F-4,"#4726225e",2)
   }
 }
 for(const b of s.bodies){
   const f=clamp(1-(F-b.y)/(b.scrap?400:500),.15,1);
   oval(b.x,F,b.scrap?34*f:113*f,b.scrap?5:9,"#25303152");
   if(!b.scrap&&b.hp<=b.maxHP*.33){
    for(let i=0;i<7;i++){
      const k=(s.t*1.4+i/7)%1;oval(b.x-32*b.side+18*sin(3*i+k),b.y-29-91*k,10+13*k,12+13*k,"#2238383d")
    }
   }
 }
 for(const b of s.bodies)if(!b.scrap)car(b,s.t,s.end&&s.win===b.side);
 for(const b of s.bodies)if(b.scrap)debris(b);
 aftermath(s,recent);
 for(const e of recent)if(["hit","wheel","weapon","ko","jump","module"].includes(e.kind))scatter(e,age(e));
 const labels=[];
 for(const side of [1,-1]){
   const msgs=recent.filter(e=>!s.end&&e.side===side&&age(e)<1.05&&["flip","wheel","weapon","module"].includes(e.kind)).slice(-2);
   msgs.forEach((e,i)=>{
    let x=clamp(e.x,113,W-113),y=clamp(e.y-112-68*age(e)-i*40,64,318);
    for(let j=0;j<5&&labels.some(p=>abs(p.x-x)<170&&abs(p.y-y)<49);j++){
      if(y>103)y-=49;else x=clamp(x+(x>W/2?-185:185),95,W-95)
    }
    labels.push({x,y});
    local(x,y,-.06*e.side);
    rect(-79,-17,158,35,9,side===1?"#ffce69":"#76e6ce",ink,2.8);textAt((side===1?"我方 ":"对手 ")+e.text,0,1,17);out()
   })
 }
 if(s.done&&s.win){
   for(let i=0;i<38;i++){
    local((i*131.25)%W,12+(i*73.4)%203,i*.8);rect(-6,-3,13,6,1,[aqua,sun,milk,hot][i%4],null);out()
   }
 }
}
function setLabel(id,text){
 if($(id).textContent!==text)$(id).textContent=text
}
function showFrame(){
 if(page!=="fight")return;
 const s=frames[idx],[a,b]=s.bodies;
 drawScene(s);
 $("hpA").style.width=100*a.hp/a.maxHP+"%";$("hpB").style.width=100*b.hp/b.maxHP+"%";
 const health=b=>Math.ceil(b.hp)+" / "+b.maxHP+(ranked?" · "+Math.round(100*b.hp/b.maxHP)+"%":"");
 setLabel("aLife",health(a));setLabel("bLife",health(b));
 setLabel("timer",max(0,18-s.t).toFixed(1));
 let msg="";
 if(s.end&&officialPlayback)msg=s.win===1?"红方获胜！":s.win===-1?"蓝方获胜！":"平局";
 else if(s.end)msg=(s.win===1?"阿橘获胜！":s.win===-1?"小黑获胜！":"平局");
 else if(a.tip>.38)msg=(ranked?"翻车 · ":"快弹跳自救 · ")+max(0,3.35-a.tip).toFixed(1)+" 秒";
 else if(b.tip>.38)msg="对手翻车！";
 const n=$("notice");if(msg!==n.textContent)n.innerHTML=msg?"<strong>"+msg+"</strong>":"";
 const all=game.log.slice(0,s.logSize),br=all.filter(e=>["wheel","weapon","module"].includes(e.kind));
 const last=all.filter(e=>e.text&&e.kind!=="ko").at(-1);
 let headline=last?(officialPlayback?(last.side===1?"红方 · ":"蓝方 · "):(last.side===1?"阿橘 · ":"小黑 · "))+last.text:"两车自动进攻";
 let note=ranked?"双方自动驾驶与自救 · 超时比较耐久百分比":"按空格弹跳，翻车后可尝试自救。";
 if(s.done||s.end){
   headline=msg+"　"+s.reason;
   note="掉落 "+br.filter(e=>e.kind==="wheel").length+" 个轮子、"+br.filter(e=>e.kind==="weapon").length+" 件武器、"+br.filter(e=>e.kind==="module").length+" 件装置，翻车 "+(a.flips+b.flips)+" 次。拖动进度条回看。";
 }else if(review){
   headline="回放　"+headline;note="回到现场可继续操作。";
 }else if(last){
   note="剩余零件　我方 "+a.parts.length+" 件　对手 "+b.parts.length+" 件";
 }
 setLabel("headline",headline);setLabel("resultSub",note);
 $("seek").max=max(1,frames.length-1);$("seek").value=idx;
 setLabel("stamp",s.t.toFixed(2)+" s");
 setLabel("play",running?"暂停":s.done?"回放":review?"播放":"继续");
 $("jump").hidden=(ranked||s.done)&&!review;
 $("next").hidden=!s.done||review;
 const cool=2.8-(s.t-a.lastBoost);
 $("jump").disabled=!review&&(cool>0||s.end||s.t-a.ground>.28||!running);
 setLabel("jump",review?"回到现场":cool>0?"冷却 "+cool.toFixed(1)+" s":s.t-a.ground>.28?"腾空中":"弹跳 ␣");
 setLabel("speed",fpsScale+"×")
}
function initSound(){
 if(!audioOn)return;
 if(!audio){
   const Audio=window.AudioContext||window.webkitAudioContext;
   if(!Audio){audioOn=false;say("浏览器不支持音效");return}
   audio=new Audio();
 }
 if(audio.state==="suspended")audio.resume().catch(()=>say("音效暂时不可用"))
}
function tone(freq,dur,volume,type="sine",ratio=.32){
 if(!audioOn||!audio||audio.state!=="running")return;
 const o=audio.createOscillator(),a=audio.createGain(),t=audio.currentTime;
 o.type=type;o.frequency.setValueAtTime(freq,t);o.frequency.exponentialRampToValueAtTime(freq*ratio,t+dur);
 a.gain.setValueAtTime(.0001,t);a.gain.exponentialRampToValueAtTime(volume,t+.006);a.gain.exponentialRampToValueAtTime(.0001,t+dur);
 o.connect(a);a.connect(audio.destination);o.start(t);o.stop(t+dur+.02)
}
function soundFx(e){
 if(e.kind==="hit")tone(120+e.power*39,.15,.09*e.power,"triangle");
 if(e.kind==="weapon"||e.kind==="wheel"){tone(615,.21,.05,"square");tone(245,.29,.08)}
 if(e.kind==="blast")tone(78,.31,.088,"triangle");
 if(e.kind==="muzzle")tone(e.k==="laser"?1120:340,.11,.027,"triangle");
 if(e.kind==="chips")tone(632,.091,.017,"square");
 if(e.kind==="wheel"||e.kind==="module")tone(100,.37,.085,"triangle",.45);
 if(e.kind==="ko")tone(110,.48,.15,"sawtooth");
 if(e.kind==="jump")tone(183,.22,.055,"triangle",3.2);
}
function highlights(){
 const list=$("keyMoments");list.replaceChildren();
 const events=game.log.filter(e=>["wheel","weapon","flip","module","ko"].includes(e.kind));
 list.hidden=!events.length;
 if(!events.length)return;
 const title=document.createElement("small");title.textContent="慢放";list.append(title);
 for(const e of events){
   const btn=document.createElement("button");
   btn.className=e.side===1?"mine":"op";
   btn.textContent=e.t.toFixed(1)+"s "+(e.side===1?"我方":"对手")+e.text;
   btn.onclick=()=>{
    idx=max(0,Math.round((e.t-.38)*60));review=true;running=true;fpsScale=.5;schedule()
   };
   list.append(btn)
 }
}
function endMatch(){
 highlights();
 running=false;
 if(!officialPlayback&&game.winner===1&&rival!==FRIEND&&!wins.includes(rival)){wins.push(rival);saveData()}
 tone(game.winner===1?385:260,.44,.09,"triangle",game.winner===1?2:.58);
}
function animate(now){
 if(page!=="fight"||!running)return;
 const elapsed=clamp((now-clock)/1000,0,.075);clock=now;const peak=game.log.slice(-14).some(e=>["wheel","weapon","ko","module"].includes(e.kind)&&frames[idx].t>=e.t&&frames[idx].t-e.t<.105);
 acc+=elapsed*fpsScale*(peak&&!review&&fpsScale===1?.49:1);
 const before=game.log.length;
 while(acc>=dt*3&&running){
   acc-=dt*3;
   if(review){
    idx++;
    if(idx>=frames.length-1){idx=frames.length-1;review=false;running=false}
   }else{
    for(let k=0;k<3&&!game.done;k++)game.update();
    if(officialPlayback&&game.endAt!==Infinity){
      game.winner=officialPlayback.result.win;
      game.reason=officialPlayback.result.reason;
    }
    frames.push(frameCopy());idx=frames.length-1;
    if(game.done)endMatch();
   }
 }
 for(let i=before;i<game.log.length;i++)soundFx(game.log[i]);
 showFrame();if(running)raf=requestAnimationFrame(animate)
}
function schedule(){
 cancelAnimationFrame(raf);clock=performance.now();acc=0;showFrame();
 if(running)raf=requestAnimationFrame(animate)
}
function start(){
 if(drag)finishDrag(null,true);
 if(!checkTeams().valid){say("请先调整竞技配置");return}
 $("toast").hidden=true;document.body.classList.add("fighting");
 initSound();if(!scene)backdrop();
 page="fight";$("garage").hidden=true;$("arena").hidden=false;
 setLabel("opName","小黑 · "+opponentName());
 setLabel("tips",(ranked?"自动自救":"空格弹跳")+" · P 暂停 · 拖动时间轴回看 · Esc 回车库");
 $("keyMoments").hidden=true;$("keyMoments").replaceChildren();
 if(review||game?.done)fpsScale=1;
 game=new Round(clone(kit),opponentKit(),hull,opponentFrame(),ranked);frames=[frameCopy()];idx=0;review=false;running=true;
 tone(233,.16,.05,"triangle",2);
 window.scrollTo({top:0,behavior:"instant"});schedule();
}
function back(){
 if(officialPlayback){
   ranked=officialPlayback.previousMode;officialPlayback=null;
   document.body.classList.remove("official");
   document.querySelector(".hud .side b").textContent="阿橘 · 我方";
 }
 running=false;cancelAnimationFrame(raf);page="garage";document.body.classList.remove("fighting");$("arena").hidden=true;$("garage").hidden=false;
 setLabel("tips","选中轮位换轮，调整支点和角度改变攻击范围。十字圆点标记重心。");
 modeDisplay();refreshFoe();refresh();stageResize();shelfArt();window.scrollTo({top:0,behavior:"instant"});
}
function jump(){
 if(review){review=false;idx=frames.length-1;running=!game.done;schedule();return}
 if(ranked||!running||game.endAt!==Infinity)return;
 if(game.jump(0))soundFx(game.log.at(-1));showFrame()
}
function togglePlay(){
 if(page!=="fight")return;
 if(game.done&&idx===frames.length-1){idx=0;review=true;running=true}
 else running=!running;
 schedule();
}
function installArena(){
 $("go").onclick=start;$("back").onclick=back;$("retry").onclick=start;$("play").onclick=togglePlay;
 $("jump").onclick=jump;
 $("next").onclick=()=>{rival=rival===FRIEND?0:(rival+1)%blueprints.length;saveData();start()};
 $("speed").onclick=()=>{fpsScale=fpsScale===1?.5:fpsScale===.5?.25:fpsScale===.25?2:1;showFrame()};
 $("seek").oninput=()=>{running=false;idx=min(frames.length-1,+$("seek").value);review=idx<frames.length-1;schedule()};
 document.addEventListener("visibilitychange",()=>{if(document.hidden&&running){running=false;schedule()}});
}
