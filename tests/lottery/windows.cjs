// Run on the packaged offline page with NODE_PATH pointing to playwright-core.
// node tests/lottery/windows.cjs <package-root> [--frames]
const {chromium}=require('playwright-core');
const assert=require('node:assert/strict');
const {pathToFileURL}=require('node:url');
const path=require('node:path'), fs=require('node:fs');
const out=path.resolve(process.argv[2]);
async function test(browser) {
    const page=await browser.newPage({viewport:{width:356,height:456},deviceScaleFactor:2});
    const errors=[];
    page.on('pageerror',err=>errors.push(err.message));
    page.on('console',msg=>{if(msg.type()==='error') errors.push(msg.text());});
    await page.addInitScript(()=>{
        window.requests=[];
        window.chrome ||= {};
        window.chrome.webview={
            postMessage:text=>requests.push(JSON.parse(text)),
            addEventListener:(_,fn)=>window.sync=data=>fn({data})
        };
        window.clock=0;
        performance.now=()=>window.clock;
        window.requestAnimationFrame=fn=>{window.frame=fn;return 1;};
        window.cancelAnimationFrame=()=>window.frame=null;
    });
    await page.goto(pathToFileURL(path.join(out,'Lottery','index.html')).href);
    assert.deepEqual(errors,[]);
    const post=data=>page.evaluate(d=>window.sync(d),data);
    const click=id=>page.evaluate(id=>document.getElementById(id).click(),id);
    const req=()=>page.evaluate(()=>requests);
    const take=name=>page.screenshot({path:path.join(out,name+'.png')});
    const at=t=>page.evaluate(t=>{clock=t*1000;window.frame?.();},t);
    const draft=page.locator('input');
    let state={day:Math.floor(Date.UTC(2026,11,22)/86400000),previous:'527',sales:true,ticket:null,letters:[],more:false,unread:0};
    const data={owner:1,serial:1,online:true,open:0,fish:5,busy:false,checking:false,message:'',state};
    assert.deepEqual(await req(),[{action:'ready'}]);
    await post(data);
    await take('blank');
    for(const n of ['00','1.5','１23','0123',' 00']) {
        await draft.fill(n);
        assert(await page.locator('#buy').isDisabled());
    }
    await click('shuffle');
    assert.match(await draft.inputValue(),/^[0-9]{3}$/);
    await draft.fill('007');
    await take('choose');
    // Exercise resized host bounds and pointer hit testing independently of
    // WebView2's device scale, including a work area smaller than the card.
    for(const factor of [.75,1.25,1.5,2,1]) {
        const width=Math.round(356*factor),height=Math.round(456*factor);
        await page.setViewportSize({width,height});
        await page.waitForFunction(([w,h])=>{
            const box=document.querySelector('main').getBoundingClientRect();
            return Math.abs(box.width-w)<1 && Math.abs(box.height-h)<1;
        },[width,height],{polling:25,timeout:3000});
        for(const id of ['back','link','shuffle','buy']) {
            assert(await page.locator('#'+id).evaluate(el=>{
                const b=el.getBoundingClientRect();
                return el.contains(document.elementFromPoint(b.x+b.width/2,b.y+b.height/2));
            }),id+' at '+factor);
        }
    }
    await page.locator('#buy').click();
    await click('buy');
    assert.equal((await req()).length,2);
    assert.deepEqual((await req()).at(-1),{action:'buy',day:state.day,serial:1,number:'007'});
    await post({...data,checking:true});
    assert(await draft.isDisabled());
    state.ticket='007';data.fish=4;
    await post(data);
    await take('receipt');
    const item={day:state.day,number:'007',draw:'070',hits:1,prize:2,seen:0};
    Object.assign(state,{day:state.day+1,ticket:null,letters:[item],previous:'070',unread:1});
    data.fish=7;
    await post(data);
    assert.equal((await req()).at(-1).action,'read');
    item.seen=1;state.unread=0;
    await post(data);
    if(process.argv.includes('--frames')) fs.mkdirSync(path.join(out,'frames'),{recursive:true});
    for(let i=0;i<=108;i++) {
        await at(i/24);
        if([12,35,50,65,108].includes(i)) await take('draw-'+String(i).padStart(3,'0'));
        if(process.argv.includes('--frames')) await take('frames/'+String(i).padStart(3,'0'));
        if(i===53) assert.equal(await page.locator('#result').textContent(),'等待号码落定');
        if(i===54) assert.match(await page.locator('#result').textContent(),/命中 1 位/);
        const position=await page.locator('.reel b:nth-child(2)').allTextContents();
        for(let j=0;j<3;j++) if(i/24>=1.1+.45*j) assert.equal(position[j],item.draw[j]);
    }
    assert(await page.locator('#won').isVisible());
    assert.equal(await page.locator('.reel.hit').count(),1);
    await click('control');await click('control');
    assert.equal((await req()).length,3);
    await click('link');await click('link');
    await take('history');
    await post({...data,state:{...state,more:true}});
    await click('more');
    assert.equal((await req()).at(-1).before,item.day);
    await post({serial:1,page:{letters:[{...item,day:item.day-1,number:'123',hits:0,prize:0}],more:false},before:item.day});
    await post(data);
    await page.emulateMedia({reducedMotion:'reduce'});
    await page.locator('.letter').last().evaluate(el=>el.click());
    assert.equal(await page.locator('#result').textContent(),'本期未中奖');
    await take('no-prize');
    await click('back');await click('link');
    await post({...data,online:false});
    assert(await draft.isDisabled());
    await post({...data,fish:0});
    await click('buy');assert.equal((await req()).at(-1).action,'shop');
    await post({...data,state:{...state,sales:false}});
    assert(await page.locator('#buy').isDisabled());
    await post({reset:true});
    assert(await page.locator('main').first().isHidden());
    await post({...data,serial:2,owner:2,state:{...state,letters:[]}});
    assert.equal(await draft.inputValue(),'');
    await click('link');
    assert.equal(await page.locator('.letter').count(),0);
    const card={serial:3,open:-2,owner:2,week:1797782400,rank:0,medals:[]};
    await post(card);
    assert(await page.locator('#waiting').isVisible());
    await take('medals-empty');
    card.rank=3;
    card.medals=Array.from({length:5},(_,i)=>({weekStart:card.week-604800*(1+i),wins:20-i,losses:2+i}));
    await post(card);
    assert.equal(await page.locator('.award').count(),5);
    assert.equal(await page.locator('#medalCount').textContent(),'共 5 枚');
    await take('medals');
    await click('returnBoard');
    assert.deepEqual((await req()).at(-1),{action:'back',serial:3});
    await post({...data,serial:4});
    assert(await page.locator('#collection').isHidden());
    assert(await draft.isVisible());
    assert.deepEqual(errors,[]);
    console.log('PASS: scaled controls, ticket validation, leading zero, double click, midnight, 109 draw frames, skip/replay, archive, offline, reset, medals');
}
(async()=>{
    const browser=await chromium.launch({channel:process.env.BROWSER_CHANNEL || 'chrome',headless:true});
    try { await test(browser); } finally { await browser.close(); }
})().catch(e=>{console.error(e);process.exitCode=1;});
