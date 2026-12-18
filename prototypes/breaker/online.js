"use strict";
// Only the signed-in native client talks to the API. No token or general HTTP
// capability enters this page. The same garage still runs without a connection.
(() => {
 const send=message=>{
   const text=JSON.stringify(message);
   if(window.webkit?.messageHandlers?.breaker) window.webkit.messageHandlers.breaker.postMessage(text);
   else window.chrome.webview.postMessage(text);
 };
 const el=(tag,text,cls)=>{
   const e=document.createElement(tag);
   if(cls)e.className=cls;
   if(text!=null)e.textContent=text;
   return e;
 };
 const line=(...children)=>{const e=el("div",null,"line");e.append(...children);return e};
 const button=(title,fn,cls,off=false)=>{
   const b=el("button",title,cls);b.onclick=fn;b.disabled=off;return b;
 };
 let state=null, peer=0, watch="", played="", last="", pending=null, seq=0, at=false, received=0;
 const stakes=new Map(), pit=el("aside"), list=el("div"), note=el("div"), wallet=el("section"), invite=el("section");
 const toggle=button("好友对战",()=>open(pit.hidden));toggle.id="raceToggle";
 document.querySelector(".headerOpts").prepend(toggle);
 const picker=el("select");picker.setAttribute("aria-label","在线好友");picker.onchange=()=>peer=+picker.value;
 const challenge=button("下战书",()=>submit("invite",{peer}),"pick");
 const help=el("p");
 invite.append(el("h3","好友挑战"),line(picker,challenge),help);
 pit.id="pit";pit.hidden=true;note.id="pitNote";note.role="status";
 const close=button("×",()=>open(false));close.id="pitClose";close.setAttribute("aria-label","收起好友对战");
 pit.append(el("div","COOLCAT  /  LIVE","tagline"),line(el("h2","好友破坏赛"),close),note,wallet,invite,list);
 document.body.append(pit);
 function open(on) {
   pit.hidden=!on;
   document.body.classList.toggle("pitOpen",on);
   window.dispatchEvent(new Event("resize"));
   if(on)render();
 }
 function submit(action,data={}) {
   if(pending)return;
   if(action==="invite"||action==="accept") {
     if(page!=="garage"||!ranked||drag||turn||!eligibility(kit,hull).ok){
       note.textContent="请回改装台，切换到竞技模式并通过出战检查。";return;
     }
     data.car={hull,kit:kit.map(({k,x,y,a})=>({k,x,y,a}))};
   }
   note.textContent="正在同步…";
   pending={action,data,seq:++seq};
   const request=pending;
   send({action,...data,seq});
   setTimeout(()=>{if(pending===request){pending=null;note.textContent="同步超时，请查看最新场次。"}},12000);
 }
 const remaining=m=>Math.max(0,Math.ceil(m.deadline-state.now-(performance.now()-received)/1000));
 function showClock(){
   if(!state||pit.hidden)return;
   for(const c of pit.querySelectorAll("[data-clock]")) {
     const m=state.matches.find(x=>x.id===c.dataset.clock);
     if(!m)continue;
     const seconds=remaining(m);
     c.textContent=seconds?seconds+" 秒":"正在同步";
     if(!seconds)c.closest("section").querySelectorAll("button.bet").forEach(b=>b.disabled=true);
   }
 }
 function card(m){
   const box=el("section",null,m.phase==="carDone"?"":"featured");
   const caption={carOpen:"押注中",carInvite:m.mine?"收到战书":"等待应战",carLive:"比赛中",carDone:"战报"}[m.phase];
   const clock=el("b","","score");
   if(m.phase!=="carDone")clock.dataset.clock=m.id;
   box.append(line(el("h3",caption),clock));
   const pool=m.pool, red=pool.redFish||0,blue=pool.blueFish||0;
   m.names.forEach((name,i)=>{
     const nameTag=el("b",(i?"蓝 · ":"红 · ")+name+(m.mine===i?"（我）":""),i?"blue":"red");
     const model=frameset[m.hulls[i]]?.n||"待选车";
     box.append(line(nameTag,el("span",model)));
   });
   if(m.phase==="carInvite"){
     const actions=line(button(m.mine?"拒绝":"撤回",()=>submit("decline",{id:m.id})));
     if(m.mine)actions.append(button("用当前战车应战",()=>submit("accept",{id:m.id}),"pick"));
     box.append(el("p","以竞技配置出战，接受后锁定双方蓝图。"),actions);
     return box;
   }
   box.append(line(el("small","红 "+red+" 条 · "+(pool.redFans||0)+" 人","red"),
                   el("small","蓝 "+blue+" 条 · "+(pool.blueFans||0)+" 人","blue")));
   const bar=el("div",null,"bar"), fill=el("div");fill.style.width=(red+blue?100*red/(red+blue):50)+"%";bar.append(fill);box.append(bar);
   if(m.stake)box.append(el("b","已押"+(m.side?"蓝":"红")+"方 "+m.stake+" 条","score"));
   if(m.phase==="carOpen"){
     if(m.mine<0&&!m.stake){
       const count=stakes.get(m.id)||1;
       const amounts=line();
       for(let i=1;i<=5;i++){
         const btn=button(i,()=>{stakes.set(m.id,i);render()},"amount",i>state.fish);
         btn.setAttribute("aria-pressed",String(i===count));amounts.append(btn);
       }
       const bet=i=>button(i?"押蓝方":"押红方",()=>{
         submit("bet",{id:m.id,side:i,stake:count});
       },(i?"blue":"red")+" bet",count>state.fish||!remaining(m));
       box.append(amounts,line(bet(0),bet(1)),el("p",m.eligible?"本场可获 2 爪币，猜中再加 2。":"本场无额外爪币。"));
     }
     box.append(el("p","封盘后按胜方押注比例分奖池。平局、单边押注退回本金。"),
       button(watch===m.id?"已预约观战":"免费围观",()=>{watch=m.id;render()},"pick"));
   } else {
     if(m.phase==="carDone"){
       let text=m.win==null?"已作废":m.win===0?"平局":m.win===1?"红方获胜":"蓝方获胜";
       if(m.stake)text+=m.refund?" · 已退款":" · 返还 "+m.paid+" 条，净收益 "+(m.paid-m.stake)+" 条，+"+m.award+" 爪币";
       box.append(el("p",text,"score"));
     }
     if(m.win!==null)box.append(button(m.phase==="carLive"?"观看比赛":"回放",()=>submit("replay",{id:m.id}),"pick"));
   }
   return box;
 }
 function render(){
   if(pit.hidden)return;
   invite.hidden=!state;
   if(!state) {
     wallet.replaceChildren(el("h3","本机车库"),el("p","登录小聚并连接支持战车的服务器后，即可邀请好友和参与押注。单机改装、试驾和蓝图不受影响。"));
     list.replaceChildren();return;
   }
   wallet.replaceChildren(line(el("b","🐾 "+state.coins+" 爪币"),el("b","🐟 "+state.fish+" 条"),
      button("兑换",()=>send({action:"shop"}))),el("p",state.price+" 爪币 / 条 · 今日还能买 "+state.left+" 条"));
   if(picker.dataset.list!==JSON.stringify(state.friends)){
     picker.dataset.list=JSON.stringify(state.friends);
     picker.replaceChildren(...state.friends.map(f=>new Option(f.name,String(f.id))));
     if(state.friends.some(f=>f.id===peer))picker.value=String(peer);
     peer=+picker.value;
     if(!peer)picker.add(new Option("暂无在线好友",""));
   }
   challenge.disabled=!peer||!state.ready||state.matches.some(m=>m.mine>=0&&m.phase!=="carDone");
   help.textContent=state.opened===false?"首次打开小窝后，参赛可获得日常爪币。":!state.ready?"开启串门并允许好友访问后可以挑战。":"正式赛首场、首胜各 4 爪币，计入小窝日常 24 枚上限。";
   // A one-second clock tick must not interrupt a click or close the friend picker.
   const key=JSON.stringify([state.matches,state.fish,[...stakes],watch]);
   if(key!==last){
     last=key;
     list.replaceChildren(...state.matches.map(card));
     if(!state.matches.length)list.append(el("p","暂无比赛。等待好友应战，或返回改装台试驾。"));
   }
   showClock();
 }
 function showReceipt(m){
   if(!officialPlayback || played!==m.id)return;
   const summary=m.stake?(m.refund?"已退回 "+m.stake+" 条鱼干":"押 "+m.stake+" 条，返还 "+m.paid+" 条，净收益 "+(m.paid-m.stake)+" 条，+"+m.award+" 爪币"):"";
   setLabel("tips","正式赛回放 · 左红右蓝"+(summary?" · "+summary:""));
 }
 window.breakerState=data=>{
   received=performance.now();
   if(!data){
     last="";pending=null;watch="";stakes.clear();note.textContent="";
     picker.replaceChildren();delete picker.dataset.list;peer=0;
     if(officialPlayback)back();
     played="";
   }
   state=data;
   const active=state?.matches.filter(m=>m.phase!=="carDone")||[];
   if(officialPlayback)for(const m of state?.matches||[])if(m.phase==="carDone")showReceipt(m);
   toggle.toggleAttribute("data-alert",active.length>0);
   for(const id of stakes.keys()) if(!active.some(m=>m.id===id))stakes.delete(id);
   if(state&&active.some(m=>m.mine===1&&m.phase==="carInvite")&&!at){open(true)}
   if(watch&&!state?.matches.some(m=>m.id===watch))watch="";
   if(!watch)watch=active.find(m=>m.id!==played&&m.phase!=="carInvite"&&(m.mine>=0||m.stake))?.id||"";
   at=active.some(m=>m.mine===1&&m.phase==="carInvite");
   render();
   const live=state?.matches.find(m=>(m.phase==="carLive"||m.phase==="carDone")&&m.id===watch);
   if(live&&!pending&&page==="garage"&&!document.hidden&&!drag&&!turn){
     played=live.id;watch="";submit("replay",{id:live.id});
   }
 };
 window.breakerReply=(id,res)=>{
   if(!pending||id!==pending.seq)return;
   const {action,data}=pending;pending=null;
   if(!res||res.error){note.textContent=res?.error||"请求失败，请检查小聚连接。";return}
   note.textContent={invite:"战书已发送",accept:"应战成功",decline:"已取消",bet:"已押注",replay:""}[action];
   setTimeout(()=>{if(seq===id&&!pending)note.textContent=""},2600);
   if(action==="accept"||action==="bet"||action==="invite")watch=res.id;
   if(action==="replay"){
     const m=state?.matches.find(x=>x.id===data.id);
     if(!m||!res.result)return;
     played=m.id;watch="";open(false);
     playOfficial(res,m.names);
     if(m.phase==="carDone")showReceipt(m);
   }
 };
 if(window.webkit?.messageHandlers?.breaker){
   $("exportKit").onclick=()=>send({action:"export",blueprint:{format:"CoolCat-Workshop",version:6,hull,snap:snapping(),parts:kit}});
 }
 setInterval(showClock,250);
 if(window.chrome?.webview)window.chrome.webview.addEventListener("message",({data})=>{
   if("state" in data)window.breakerState(data.state);
   else window.breakerReply(data.seq,data.reply);
 });
 send({action:"ready"});
})();
