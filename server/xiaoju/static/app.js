'use strict';
const $ = id => document.getElementById(id);
let me = null, peers = [], peer = null, items = [], mode = 'login', loading = false, polling = false, sending = false, generation = 0, hasEarlier = false;
const drafts = new Map(), readThrough = new Map();
let timer, bootstrap = true, failures = 0, blockedUntil = 0, usersDue = 0, again = false;
function inThread() {
  return !!peer && $('chat-view').classList.contains('in-thread');
}
function retryTime(header, text, now) {
  let until = header && /^\d+$/.test(header) ? now + Number(header)*1000 : Date.parse(header);
  const daily = /error[\s\S]{0,200}?\b1027\b/i.test(text);
  if (!Number.isFinite(until)) until = daily ? now : now+60000;
  if (daily) until = Math.max(until, (Math.floor(now/86400000)+1)*86400000);
  return Math.max(now+1000, until);
}
function limited() {
  const error = new Error('小聚请求受限，将在 '+new Date(blockedUntil).toLocaleString()+' 自动恢复');
  error.status = 429;
  return error;
}
function schedule(delay = inThread() ? 2500 : 15000) {
  clearTimeout(timer);
  if (document.hidden || (!me && !bootstrap)) return;
  timer = setTimeout(tick, Math.min(2147483647,Math.max(delay, blockedUntil-Date.now())));
}
async function api(path, body) {
  if (Date.now()<blockedUntil) throw limited();
  const response = await fetch('/api' + path, {method: body === undefined ? 'GET' : 'POST', credentials: 'same-origin', headers: body === undefined ? {} : {'Content-Type':'application/json','X-Chat-Request':'1'}, body: body === undefined ? undefined : JSON.stringify(body)});
  const text = await response.text();
  let data;
  try { data = JSON.parse(text); } catch { data = null; }
  if (response.status===429 && (!data || body===undefined)) {
    blockedUntil = Math.max(blockedUntil,retryTime(response.headers.get('Retry-After'),text,Date.now()));
    schedule(0);
    throw limited();
  }
  if (!data) throw new Error('服务暂时不可用，稍后重试');
  if (!response.ok) {const error = new Error(data.error || '连接失败，请稍后重试'); error.status = response.status; throw error;}
  return data;
}
function switchMode(next) {
  mode = next; const registering = mode === 'register';
  $('login-tab').classList.toggle('active',!registering); $('register-tab').classList.toggle('active',registering);
  $('login-tab').setAttribute('aria-selected',String(!registering)); $('register-tab').setAttribute('aria-selected',String(registering));
  document.querySelectorAll('.registration-only').forEach(el => el.hidden = !registering);
  $('nickname').required = $('invitation').required = registering;
  $('password').minLength = registering ? 10 : 1; $('password').autocomplete = registering ? 'new-password' : 'current-password';
  $('password').placeholder = registering ? '至少 10 个字符，请使用独立密码' : '请输入密码';
  $('auth-title').textContent = registering ? '认识你，真好。' : '好久不见。';
  $('auth-subtitle').textContent = registering ? '带上朋友给你的邀请码，一起加入。' : '登录账号，接着聊聊你的近况。';
  $('auth-submit').textContent = registering ? '创建账号' : '登录小聚';
  $('auth-hint').textContent = registering ? '请妥善保存密码，暂不支持自助找回。' : '只和认识的人，聊想聊的话。';
  $('auth-error').textContent = '';
}
$('login-tab').onclick = () => switchMode('login'); $('register-tab').onclick = () => switchMode('register');
$('auth-form').onsubmit = async event => {
  event.preventDefault(); $('auth-error').textContent = ''; $('auth-submit').disabled = true;
  try {const data = await api('/'+mode,{username:$('username').value,password:$('password').value,nickname:$('nickname').value,invitation:$('invitation').value}); $('password').value = ''; $('invitation').value = ''; await enter(data.user);}
  catch (error) {$('auth-error').textContent = error.message;} finally {$('auth-submit').disabled = false;}
};
function reset() {
  clearTimeout(timer); bootstrap=false; failures=0; usersDue=0; readThrough.clear();
  me = null; peer = null; peers = []; items = []; generation++; drafts.clear(); pending=null; $('message').value=''; $('message-list').replaceChildren(); $('friends').replaceChildren(); $('auth-view').hidden=false; $('chat-view').hidden=true; $('chat-view').classList.remove('in-thread');}
async function enter(user) {
  bootstrap=false; $('auth-error').textContent=''; me = user; $('auth-view').hidden=true; $('chat-view').hidden=false; $('welcome').hidden=false; $('thread').hidden=true;
  $('my-name').textContent=user.nickname; $('my-handle').textContent='@'+user.username; $('my-avatar').textContent=Array.from(user.nickname)[0];
  usersDue = 0;
  if (!polling) await tick();
}
$('logout').onclick = async () => {try {await api('/logout',{});reset();} catch(error) {toast(error.message);}};
function toast(message){$('toast').textContent=message;$('toast').hidden=false;setTimeout(()=>$('toast').hidden=true,4000);}
function renderFriends() {
  const query=$('search').value.trim().toLowerCase(), list=$('friends'); list.replaceChildren();
  $('friend-count').textContent=peers.length+' 位朋友';
  const filtered=peers.filter(p=>(p.nickname+' '+p.username).toLowerCase().includes(query));
  if(!filtered.length){const el=document.createElement('p');el.className='friend-empty';el.textContent=query?'没有找到这位朋友。':'朋友还没加入。\n把网址和邀请码分享给他们吧。';list.append(el);return;}
  for(const p of filtered){const button=document.createElement('button');button.className='friend'+(peer?.id===p.id?' selected':'');button.setAttribute('aria-label','和 '+p.nickname+' 聊天'+(p.unread?'，'+p.unread+' 条未读':''));button.setAttribute('aria-pressed',String(peer?.id===p.id));
    const avatar=document.createElement('span');avatar.className='avatar';avatar.textContent=Array.from(p.nickname)[0];
    const info=document.createElement('span');info.className='friend-info';const name=document.createElement('span');name.className='friend-name';name.textContent=p.nickname;const detail=document.createElement('span');detail.className='friend-detail';detail.textContent=(p.online?'在线 · ':'')+'@'+p.username;info.append(name,detail);button.append(avatar,info);
    if(p.unread){const badge=document.createElement('span');badge.className='badge';badge.textContent=p.unread>99?'99+':p.unread;button.append(badge);}
    button.onclick=()=>selectPeer(p);list.append(button);
  }
}
$('search').oninput=renderFriends;
function applyUsers(users) {
  usersDue = Date.now()+15000;
  const changed = JSON.stringify(peers)!==JSON.stringify(users);
  peers = users;
  if (changed) renderFriends();
  if (peer) {
    peer = peers.find(p=>p.id===peer.id) || peer;
    $('peer-status').textContent = (peer.online?'在线':'暂时离线，消息会为对方保留')+' · @'+peer.username;
  }
}
async function refreshUsers() {
  const identity = me;
  const result = await api('/users');
  if (identity===me) applyUsers(result.users);
}
async function selectPeer(person) {
  if(peer)drafts.set(peer.id,$('message').value);
  peer=person;items=[];const current=++generation;loading=true;hasEarlier=false;
  $('message').value=drafts.get(peer.id)||'';updateSend();$('send-error').textContent='';$('welcome').hidden=true;$('thread').hidden=false;$('chat-view').classList.add('in-thread');
  $('peer-name').textContent=peer.nickname;$('peer-avatar').textContent=Array.from(peer.nickname)[0];$('peer-status').textContent=(peer.online?'在线':'暂时离线，消息会为对方保留')+' · @'+peer.username;
  $('message-list').textContent='正在加载聊天记录…';$('older').hidden=true;renderFriends();
  try{const result=await api('/messages/'+person.id);if(current!==generation)return;items=result.messages;hasEarlier=result.has_more;renderMessages();$('messages').scrollTop=$('messages').scrollHeight;await markRead();}
  catch(error){if(current===generation){$('message-list').textContent='聊天记录加载失败，正在重试…';connection(error);}}finally{if(current===generation){loading=false;schedule();}}
}
$('back').onclick=()=>{$('chat-view').classList.remove('in-thread');if(peer)drafts.set(peer.id,$('message').value);usersDue=0;schedule(0);};
function renderMessages(){const list=$('message-list');list.replaceChildren();$('older').hidden=!hasEarlier;let day='';
  if(!items.length){const empty=document.createElement('p');empty.className='empty-messages';empty.textContent='这是你们聊天的开始。\n打个招呼吧。';list.append(empty);return;}
  for(const message of items){const date=new Date(message.created*1000),label=date.toLocaleDateString('zh-CN',{month:'long',day:'numeric',year:'numeric'});if(label!==day){day=label;const divider=document.createElement('div');divider.className='day';divider.textContent=day;list.append(divider);}
    const row=document.createElement('div');row.className='msg-row'+(message.sender===me.id?' mine':'');const bubble=document.createElement('div');bubble.className='bubble';bubble.textContent=message.body;const stamp=document.createElement('span');stamp.className='msg-time';stamp.textContent=date.toLocaleTimeString('zh-CN',{hour:'2-digit',minute:'2-digit',hour12:false});row.append(bubble,stamp);list.append(row);}
}
async function markRead() {
  if (document.hidden || !inThread()) return;
  const id = peer.id, identity = me;
  let last = 0;
  for (let i=items.length-1;i>=0;i--) {
    if (items[i].sender===id) { last=items[i].id; break; }
  }
  if (last <= (readThrough.get(id)||0)) return;
  await api('/read/'+id,{last_id:last});
  if (me!==identity) return;
  readThrough.set(id,Math.max(last,readThrough.get(id)||0));
  const friend = peers.find(p=>p.id===id);
  if (friend?.unread) { friend.unread=0; renderFriends(); }
}
function connection(error) {
  $('connection').hidden=false;
  $('connection').textContent=error.status===429 ? error.message : '连接暂时中断，正在重试。未发送的文字会保留。';
}
async function refreshMessages() {
  if (!inThread() || loading) return;
  const current=generation, id=peer.id, after=items.length?items[items.length-1].id:0;
  const includeUsers = Date.now()>=usersDue;
  const result = await api('/messages/'+id+'?after='+after+(includeUsers?'&users=1':''));
  if (current!==generation) return;
  if (result.users) applyUsers(result.users);
  else if (includeUsers) await refreshUsers(); // Older PHP deployments.
  if (current!==generation) return;
  if(!after || result.messages.length){const bottom=$('messages').scrollHeight-$('messages').scrollTop-$('messages').clientHeight<100;const known=new Set(items.map(m=>m.id));items.push(...result.messages.filter(m=>!known.has(m.id)));if(!after)hasEarlier=result.has_more;renderMessages();if(bottom||result.messages.some(m=>m.sender===me.id))$('messages').scrollTop=$('messages').scrollHeight;}
  $('connection').hidden=true;await markRead();
}
$('older').onclick=async()=>{if(!peer||!items.length)return;const current=generation,oldHeight=$('messages').scrollHeight;$('older').disabled=true;try{const result=await api('/messages/'+peer.id+'?before='+items[0].id);if(current!==generation)return;items=[...result.messages,...items];hasEarlier=result.has_more;renderMessages();$('messages').scrollTop=$('messages').scrollHeight-oldHeight;}catch(error){toast(error.message);}finally{$('older').disabled=false;}};
function updateSend(){$('send').disabled=sending||!$('message').value.trim();}
$('message').oninput=()=>{updateSend();if(peer)drafts.set(peer.id,$('message').value);};
$('message').onkeydown=event=>{if(event.key==='Enter'&&!event.shiftKey&&!event.isComposing&&!window.matchMedia('(pointer:coarse)').matches){event.preventDefault();$('composer').requestSubmit();}};
let pending=null;
$('composer').onsubmit=async event=>{event.preventDefault();if(sending||!peer||!$('message').value.trim())return;const target=peer.id,text=$('message').value.trim();if(!pending||pending.target!==target||pending.body!==text){pending={target,body:text,client_id:crypto.randomUUID?crypto.randomUUID():Date.now().toString(36)+Math.random().toString(36).slice(2)};}const message=pending;sending=true;updateSend();$('send-error').textContent='';
  try{await api('/messages/'+target,{body:message.body,client_id:message.client_id});pending=null;if(peer?.id===target&&$('message').value.trim()===message.body){drafts.delete(target);$('message').value='';}usersDue=0;await tick();}
  catch(error){if(peer?.id===target)$('send-error').textContent=error.message+'；文字已保留，可再次点击发送。';}finally{sending=false;updateSend();}
};
async function tick() {
  if (document.hidden || (!me && !bootstrap)) return;
  if (polling) { again=true; return; }
  if (Date.now()<blockedUntil) { schedule(0); return; }
  polling=true;
  clearTimeout(timer);
  let delay;
  try {
    if (bootstrap) {
      const result=await api('/me');
      if (bootstrap) await enter(result.user);
    }
    if (!me || document.hidden) return;
    if (inThread()) await refreshMessages();
    else await refreshUsers();
    failures=0;
    $('connection').hidden=true;
  } catch(error) {
    if (error.status===401) {
      const expired=!!me;
      reset();
      if (expired) $('auth-error').textContent='登录已过期，请重新登录。';
    } else {
      if (me) connection(error);
      else $('auth-error').textContent=error.message;
      delay = error.status===429 ? 0 : [5000,15000,30000,60000][Math.min(failures++,3)];
    }
  } finally {
    polling=false;
    schedule(delay ?? (again ? 0 : undefined));
    again=false;
  }
}
document.addEventListener('visibilitychange',()=>{
  clearTimeout(timer);
  if (!document.hidden) { usersDue=0; tick(); }
});
if(window.matchMedia('(pointer:coarse)').matches)$('compose-hint').textContent='写好消息后，轻点发送';
tick();
