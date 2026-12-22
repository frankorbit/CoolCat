'use strict';
const $ = id => document.getElementById(id);
const bridge = window.chrome.webview;
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const input = document.querySelector('input');
const finish = 2.24, duration = 3.42;
let serial, owner, state, fish, online, busy, checking, message, more;
let older = [], letter = null, archive = false, animation, waiting = false;
const letters = () => state.letters.concat(older);
const date = day => new Date(day*86400000).toISOString().slice(0,10).replaceAll('-','.');
const send = (action, fields={}) => bridge.postMessage(JSON.stringify({action,serial,...fields}));
function resize() {
    document.documentElement.style.setProperty('--scale',Math.min(innerWidth/356,innerHeight/456));
}
resize();
addEventListener('resize',resize);
function text(tag, value, style='') {
    const el=document.createElement(tag);
    el.textContent=value; el.className=style;
    return el;
}
function smile(value) {
    $('won').hidden=!value;
    $('cat').hidden=value;
}
function leaveDraw() {
    cancelAnimationFrame(animation);
    letter=null;
    smile(false);
}
function page(history) {
    leaveDraw();
    archive=history;
    if(!checking) message='';
    render();
}
$('link').onclick=()=>page(!archive && !letter);
$('detail').onclick=()=>page(true);
$('back').onclick=()=>{
    if(letter && archive) page(true);
    else if(archive) page(false);
    else send('back');
};
document.addEventListener('keydown',e=>{
    if(e.key==='Escape') send('close');
});
input.oninput=()=>{message='';render();};
$('shuffle').onclick=()=>{
    input.value=String(Math.floor(Math.random()*1000)).padStart(3,'0');
    input.oninput();
};
function request(action,fields) {
    if(!online || busy || checking || waiting) return;
    waiting=true;
    send(action,fields);
    render();
}
$('buy').onclick=()=>{
    if(state.ticket || !state.sales || !online) return;
    if(fish<1) send('shop');
    else if(/^[0-9]{3}$/.test(input.value)) request('buy',{day:state.day,number:input.value});
};
function ticket() {
    const bought=!!state.ticket;
    const locked=busy || waiting || checking || !state.sales || !online;
    $('prompt').textContent=bought?'我的号码':'选择三位号码';
    $('choose').hidden=bought;
    $('receipt').hidden=!bought;
    input.disabled=$('shuffle').disabled=locked;
    const buy=$('buy');
    buy.classList.toggle('bought',bought);
    buy.disabled=bought || locked || (fish>0 && !/^[0-9]{3}$/.test(input.value));
    if(bought) {
        $('receipt').replaceChildren(...Array.from(state.ticket,n=>text('span',n)));
        buy.textContent='✓  已购票  ·  开奖后查收邮件';
    } else buy.textContent=!state.sales?'暂停售票':fish<1?'鱼干不足  ·  去商店':
        checking?'正在核对订单…':busy || waiting?'提交中…':'确认购买  ·  1 条小鱼干';
}
function showLetter(item) {
    if(!item) return page(true);
    leaveDraw();
    letter=item;
    render();
    play();
    if(!item.seen) request('read',{day:item.day});
}
function historyRows() {
    const box=$('history'), scroll=box.scrollTop;
    box.replaceChildren();
    if(!letters().length) {
        const empty=text('div','还没有开过奖的票根');
        empty.id='empty';
        empty.insertAdjacentHTML('afterbegin','<svg width="38" height="29" viewBox="0 0 38 29" fill="none" stroke="currentColor" stroke-width="2"><path d="M2 3H36V10Q28 14 36 18V26H2V18Q10 14 2 10Z"/><path d="M24 3V26" stroke-dasharray="3 3"/></svg>');
        box.append(empty);
    }
    for(const item of letters()) {
        const row=text('button','','letter');
        row.append(text('span','',item.seen?'':'dot'),text('span',date(item.day)),text('b',item.number),
            text('span',!item.seen?'拆信':item.hits?'+'+item.prize+' 条':'未中奖',!item.seen || item.hits?'win':'loss'),text('i',''));
        row.disabled=busy || waiting;
        row.onclick=()=>showLetter(item);
        box.append(row,text('div','','tear'));
    }
    if(more) {
        const next=text('button','更早的票根');
        next.id='more';
        next.disabled=busy || waiting || !online;
        next.onclick=()=>request('history',{before:letters().at(-1).day});
        box.append(next);
    }
    box.scrollTop=scroll;
}
function render() {
    if(!state) return;
    const history=archive && !letter;
    document.querySelector('main').hidden=false;
    document.querySelector('h1').textContent=history?'我的票根':'鱼干彩票';
    $('link').firstChild.textContent=archive || letter?'今日票':'票根';
    $('stub').firstChild.textContent=history?'往期开奖':date(letter?.day || state.day)+' 期';
    $('stub').lastChild.textContent=letter?'开奖信':'小鱼干  '+fish+' 条';
    $('draw').hidden=!letter;
    $('ticket').hidden=!!letter || archive;
    $('history').hidden=!history;
    if(history) historyRows();
    else if(!letter) ticket();
    const invalid=!state.ticket && input.value && !/^[0-9]{3}$/.test(input.value);
    $('detail').textContent=!online?'离线中 · 仅显示上次同步的记录':message ||
        (letter?'奖金自动入账 · 回看不重复结算':archive?'点开票根，回看开奖':
        invalid?'请输入 3 位半角数字':state.unread?'有 '+state.unread+' 封开奖信待拆  ·  查看票根 ›':
        state.previous?'上期 '+state.previous+'  ·  每日一张，购后不可改号':'每日限购一张 · 购后不可改号');
    $('detail').disabled=!!letter || archive || !!message || !!invalid || !state.unread;
}
// Same distances, spring, hit timing and particle trajectories as Lottery.swift.
// Replays only redraw the already settled letter. No wallet calls are made here.
const reels=Array.from({length:3},()=>{
    const reel=text('div','','reel');
    reel.append(text('b',''),text('b',''),text('b',''));
    $('slots').append(reel);
    return reel;
});
const confetti=Array.from({length:28},(_,i)=>{
    const piece=text('span','');
    piece.style.background=['#c93b38','#ff9500','#af52de','#ff2d55','#34c759'][i%5];
    $('confetti').append(piece);
    return piece;
});
let revealed;
function drawFrame(time) {
    const done=time>=finish, win=letter.hits>0;
    if(revealed!==done) {
        revealed=done;
        smile(done && win);
        $('caption').textContent=done?'本期开奖号码':'正在开奖…';
        $('result').textContent=!done?'等待号码落定':win?'命中 '+letter.hits+' 位  ·  +'+letter.prize+' 条小鱼干':'本期未中奖';
        $('result').classList.toggle('win',done && win);
        $('skip').style.display=done?'none':'block';
        $('again').style.display=done?'block':'none';
        $('control').lastElementChild.textContent=done?'再看一次':'跳过动画';
        $('mine').replaceChildren('我的号码',...Array.from(letter.number,(n,i)=>{
            const hit=done && letter.draw[i]===n;
            reels[i].classList.toggle('hit',hit);
            return text('span',n,hit?'hit':'');
        }));
    }
    reels.forEach((el,i)=>{
        const stop=1.1+.45*i, t=Math.min(1,time/stop);
        const position=Number(letter.draw[i])+30-(15+5*i)*(1-t)**2;
        const settle=Math.min(1,Math.max(0,(time-stop)/.21));
        const bounce=Math.sin(Math.PI*settle)*(1-settle);
        const base=Math.floor(position), offset=(position-base)*57+7*bounce;
        el.style.transform='scale('+(1+.07*bounce)+')';
        for(let j=-1;j<=1;j++) {
            const digit=el.children[j+1];
            const n=String((base+j+10)%10);
            if(digit.textContent!==n) digit.textContent=n;
            digit.style.transform='translateY('+(offset-j*57)+'px)';
        }
    });
    $('result').style.transform='scale('+(done?1+.08*Math.sin(Math.PI*Math.min(1,(time-finish)/.24)):1)+')';
    $('confetti').hidden=!(win && done && time<duration);
    if(!$('confetti').hidden) {
        const age=(time-finish)/(duration-finish);
        confetti.forEach((piece,i)=>{
            const spread=Math.sin(i*19.17);
            const x=(i%2?-1:1)*(141+spread*15-14*Math.sin(age*Math.PI));
            const y=71+spread*20-age*(415+94*Math.cos(i*5.37))+436*age*age;
            piece.style.transform='translate('+x+'px,'+y+'px) rotate('+(i*43+age*480)+'deg)';
            piece.style.opacity=Math.min(1,age*12,4*(1-age));
        });
    }
}
function skip() { cancelAnimationFrame(animation); drawFrame(duration); }
function play() {
    cancelAnimationFrame(animation);
    revealed=null;
    if(reduced.matches) return skip();
    const start=performance.now();
    function frame() {
        const t=Math.min(duration,(performance.now()-start)/1000);
        drawFrame(t);
        if(t<duration) animation=requestAnimationFrame(frame);
    }
    frame();
}
$('control').onclick=()=>revealed?play():skip();
reduced.onchange=()=>{if(reduced.matches && letter) skip();};
const svg=(name,attrs)=>{
    const el=document.createElementNS('http://www.w3.org/2000/svg',name);
    for(const [key,value] of Object.entries(attrs)) el.setAttribute(key,value);
    return el;
};
for(const side of [-1,1]) {
    for(let i=0;i<7;i++) {
        const a=.188*i,x=178+side*(35+58*Math.sin(a)),y=120-93*(1-Math.cos(a));
        for(const second of [false,true]) {
            const angle=side*(second?75-35*a:10-43*a);
            $('leaves').append(svg('ellipse',{rx:second?3.5:4,ry:second?8.5:9.5,fill:second?'#ff9500':'#ffd46b',
                transform:'translate('+(x+(second?side*11:0))+' '+(y+(second?6:0))+') rotate('+angle+')'}));
        }
    }
    $('leaves').append(svg('path',{fill:'#ffd46b',d:'M0-10L2-2L9 0L2 2L0 10L-2 2L-9 0L-2-2Z',transform:'translate('+(178+side*73)+' 28)'}));
}
$('returnBoard').onclick=()=>send('back');
function weekRange(epoch) {
    const monday=Math.floor((epoch+28800)/86400);
    const a=date(monday),b=date(monday+6);
    return a+' – '+(a.slice(0,4)===b.slice(0,4)?b.slice(5):b);
}
function collection(data) {
    const box=$('medals'),scroll=data.serial===serial?box.scrollTop:0;
    leaveDraw();
    serial=data.serial;
    document.querySelector('main').hidden=true;
    $('collection').hidden=false;
    $('medalCount').textContent='共 '+data.medals.length+' 枚';
    $('week').children[1].textContent=weekRange(data.week);
    $('week').lastChild.textContent=data.rank?'第 '+data.rank+' 名':'未上榜';
    $('waiting').hidden=!!data.medals.length;
    box.hidden=!data.medals.length;
    box.replaceChildren();
    for(const item of data.medals) {
        const award=text('div','','award'),title=text('b','八角笼之王');
        const icon=svg('svg',{width:29,height:38,viewBox:'-46 -46 92 120'});
        icon.append(svg('use',{href:'#medal'}));
        title.append(text('small',weekRange(item.weekStart)));
        award.append(icon,title,text('strong',item.wins+' 胜  '+item.losses+' 负'));
        box.append(award);
    }
    box.scrollTop=scroll;
}
bridge.addEventListener('message',({data})=>{
    if(data.open===-2 && data.medals) return collection(data);
    if(data.reset || data.state) $('collection').hidden=true;
    if(!$('collection').hidden) return;
    if(data.reset) {
        leaveDraw();
        state=owner=serial=null; older=[]; input.value='';
        document.querySelector('main').hidden=true;
        return;
    }
    if(data.serial!==serial && !data.state) return;
    if(data.page) {
        if(data.before===letters().at(-1)?.day) {
            older.push(...data.page.letters);
            more=data.page.more;
        }
        render();return;
    }
    if(data.read) {
        const item=letters().find(e=>e.day===data.read);
        if(item) item.seen=1;
        return;
    }
    if(!data.state) return;
    const opening=serial!==data.serial || owner!==data.owner;
    const rollover=state && state.day!==data.state.day;
    const autoReveal=!opening && rollover && !letter && !archive && state.ticket &&
        data.state.letters.find(e=>e.day===state.day && !e.seen);
    if(rollover || owner!==data.owner) { older=[];input.value=''; }
    if(data.state.ticket) input.value='';
    ({serial,owner,state,fish,online,busy,checking,message}=data);
    waiting=false;
    if(!older.length) more=state.more;
    if(!input.value && data.pending && !state.ticket) input.value=data.pending;
    if(opening) {
        leaveDraw();
        archive=data.open===-1;
        if(data.open>0) return showLetter(letters().find(e=>e.day===data.open));
    }
    if(autoReveal) return showLetter(autoReveal);
    if(rollover && !opening && !letter && !archive) message='已换期，请重新选号';
    render();
});
send('ready');
