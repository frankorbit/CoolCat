// Run the actual chat scheduler with a fake browser clock and transport.
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const path = require('node:path');
const app = fs.readFileSync(path.join(__dirname,'../../server/xiaoju/static/app.js'),'utf8');
const calls = [], elements = new Map(), events = {}, timers = new Map();
let now = Date.UTC(2026,0,1,10), next = 0, failure;
class Clock extends Date { static now() { return now; } }
function element() {
  const styles = new Set();
  return {value:'', scrollTop:0, clientHeight:100, scrollHeight:100, setAttribute(){}, replaceChildren(){}, append(){},
    classList:{add:k=>styles.add(k),remove:k=>styles.delete(k),contains:k=>styles.has(k)}};
}
function get(id) {
  if (!elements.has(id)) elements.set(id,element());
  return elements.get(id);
}
const document = {getElementById:get,createElement:element,addEventListener:(k,cb)=>events[k]=cb,hidden:false};
const peer = {id:2,nickname:'小猫',username:'cat',unread:1};
let messages=[{id:5,sender:2,created:1,body:'你好'}];
async function fetch(url,opt) {
  calls.push(url);
  if (failure) {
    if (failure instanceof Error) throw failure;
    return {status:429,ok:false,text:async()=>failure.body,headers:{get:()=>failure.retry}};
  }
  const data = {};
  if (url==='/api/me') data.user={id:1,nickname:'猫',username:'me'};
  if (url==='/api/users'||url.includes('users=1')) data.users=[peer];
  if (url.startsWith('/api/messages/')) {
    const after = Number(new URL(url,'https://test.invalid').searchParams.get('after'));
    data.messages=messages.filter(m=>m.id>after);
  }
  if (url.startsWith('/api/read/')) assert.equal(JSON.parse(opt.body).last_id,5);
  return {status:200,ok:true,text:async()=>JSON.stringify(data)};
}
const ctx = vm.createContext({document,window:{matchMedia:()=>({matches:false})},fetch,Date:Clock,
  clearTimeout:id=>timers.delete(id),setTimeout:(fn,delay)=>{timers.set(++next,{fn,delay});return next;}});
const flush=()=>new Promise(done=>setImmediate(done));
async function advance(delay) {
  assert.equal(timers.size,1);
  const [id,timer]=[...timers][0];
  assert.equal(timer.delay,delay);
  timers.delete(id); now+=delay;
  await timer.fn(); await flush();
}
async function main() {
  vm.runInContext(app,ctx);
  await flush();
  assert.deepEqual(calls,['/api/me','/api/users']);
  await advance(15000);
  await ctx.selectPeer(peer);
  const start=calls.length;
  get('message').value='还没发';
  get('message').oninput();
  for (let i=0;i<6;i++) await advance(2500);
  assert.equal(calls.length-start,6);
  assert.match(calls.at(-1),/after=5&users=1/);
  messages.push({id:6,sender:1,created:2,body:'我发的'});
  await advance(2500);
  assert.equal(calls.filter(p=>p.startsWith('/api/read/')).length,1);
  document.hidden=true; events.visibilitychange();
  assert.equal(timers.size,0);
  failure={body:'Too Many Requests',retry:'17'};
  document.hidden=false; events.visibilitychange(); await flush();
  const before=calls.length;
  events.visibilitychange();await flush();
  assert.equal(calls.length,before);
  failure=new Error('offline');
  await advance(17000);
  for (const seconds of [5,15,30,60]) await advance(seconds*1000);
  failure={body:'error code: 1027',retry:null};
  await advance(60000);
  failure=null;
  await advance(86400000-now%86400000);
  await advance(2500);
  assert.equal(get('message').value,'还没发');
  assert.equal(get('connection').hidden,true);
  get('back').onclick(); await advance(0); await advance(15000);
  assert.equal(calls.at(-1),'/api/users');
  await get('logout').onclick();
  assert.equal(timers.size,0);
  console.log('PASS chat: 6 combined requests in 15 s, deduplicated reads, pause, 429, backoff, drafts and logout');
}
main().catch(error=>{console.error(error);process.exitCode=1;});
