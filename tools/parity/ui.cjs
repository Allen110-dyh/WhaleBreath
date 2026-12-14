const {chromium}=require('playwright');
const fs=require('fs'),http=require('http'),assert=require('assert/strict'),path=require('path');
const root=path.resolve(__dirname,'../..'),W=require(root+'/windows/desktop/core.js'),contract=require(root+'/windows/desktop/contract.js');
const source=root+'/windows/desktop',tmp=process.env.WHALE_UI_OUTPUT||fs.mkdtempSync(path.join(require('os').tmpdir(),'whaleflow-ui-'));
let html=fs.readFileSync(source+'/shell.html','utf8').replaceAll('{{nonce}}','fixture');
for(const f of fs.readdirSync(source).filter(x=>/\.(js|css)$/.test(x)))html=html.replaceAll('{{'+f+'}}',()=>fs.readFileSync(source+'/'+f,'utf8'));
for(const n of ['logo','faces','whale'])html=html.replaceAll('{{'+n+'}}','https://assets.whaleflow.invalid/'+n+'.png');
const artwork=Object.fromEntries(fs.readdirSync(source+'/art').filter(n=>/^(theme|scene|avatar)/.test(n)).map(n=>[n.replace(/\.png$/,''),'https://assets.whaleflow.invalid/'+n]));html=html.replaceAll('{{artwork}}',JSON.stringify(artwork));assert.ok(!html.replaceAll('{{english}}','').includes('{{'));assert.ok(Buffer.byteLength(html)<1500000,'Native document resource budget');
html=html.replaceAll('{{english}}',()=>fs.readFileSync(source+'/language.json','utf8'));
const demo=W.model();demo.prefs.model='fixture-model';demo.prefs.provider='OpenAI';demo.prefs.petSound=false;
demo.dates=[0,1,2,3].map((x)=>({id:'d'+x,title:['毕业','分享会','论文初稿','复盘'][x],date:W.shift(W.day(new Date()),10+x),pinned:x===0}));
const server=http.createServer((q,s)=>{s.setHeader('Content-Type','text/html;charset=utf-8');s.end(html)});
async function typography(page){
 await page.evaluate(()=>document.fonts.ready);
 const proof=await page.evaluate(()=>{
  const style=s=>getComputedStyle(document.querySelector(s)),box=s=>document.querySelector(s).getBoundingClientRect();
  const workspace=box('#workspace'),column=box('#view .content');
  return {body:parseFloat(style('body').fontSize),bodyLine:parseFloat(style('body').lineHeight),
   control:parseFloat(style('#view .content>.segment button').fontSize),sidebar:parseFloat(style('.nav').fontSize),
   sidebarRow:box('.nav').height,pageTitle:parseFloat(style('#top h1').fontSize),cardTitle:parseFloat(style('.card h2').fontSize),
   width:column.width,leading:column.x-workspace.x,available:workspace.width,
   faces:[...document.fonts].map(f=>({family:f.family,status:f.status})),
   palette:{brand:getComputedStyle(document.body).getPropertyValue('--brand').trim(),sky:getComputedStyle(document.body).getPropertyValue('--sky').trim(),horizon:getComputedStyle(document.body).getPropertyValue('--horizon').trim()},theme:p().theme,dark:document.body.classList.contains('dark'),
   overflow:document.querySelector('#view').scrollWidth>document.querySelector('#view').clientWidth};
 });
 for(const key of ['body','bodyLine','control','sidebar','sidebarRow','pageTitle','cardTitle'])assert.equal(proof[key],contract.typography[key],'Mac typography '+key);
 assert.equal(proof.width,2*Math.floor(Math.min(contract.layout.maxContent,Math.max(0,proof.available-2*contract.layout.margin))/2));
 assert.equal(proof.leading,Math.floor((proof.available-proof.width)/2));
 assert.equal(proof.overflow,false);
 const dot=await page.locator('#nav .dot').first().boundingBox();assert.equal(dot.width,dot.height,'Theme shortcut stays circular');
 const palette=contract.palettes[proof.theme][proof.dark?'dark':'light'];
 assert.equal(proof.palette.brand,palette.accent);assert.equal(proof.palette.sky,palette.sky);assert.equal(proof.palette.horizon,palette.horizon);
 for(const name of ['Whale Inter','Whale Noto'])assert.ok(proof.faces.some(f=>f.family===name&&f.status==='loaded'),'Offline font loaded: '+name);
}
const mock=({demo,contract})=>{
 let rev=0;window.rpc=[];window.saved=demo;window.agentReplies=[];
 window.chrome??={};
 window.chrome.webview={postMessage:async raw=>{
  const m=JSON.parse(raw),a=m.Arg;window.rpc.push(m);let out=null,err='';
  try{
   if(m.Op==='init')out={state:window.saved,revision:rev,keys:[],testing:false};
   if(m.Op==='save'){if(a.Revision!==rev)throw Error('Revision mismatch');if(window.rejectTitle&&a.State.tasks.some(t=>t.title===window.rejectTitle)){window.rejectTitle='';throw Error('模拟写入失败')};window.saved=a.State;out=++rev}
   if(m.Op==='live')out={mic:'可用',palette:'可用'};
   if(m.Op==='agent'){
    if(!window.agentReplies.length)throw Error('Mock agent response not prepared');
    out=window.agentReplies.shift();
   }
   if(m.Op==='record'){setTimeout(()=>window.deliver('recording',a.text==='cancel'?'':'正在听'),10)}
   if(m.Op==='speak'){setTimeout(()=>window.deliver('speaking',true),10)}
   if(m.Op==='stopSpeech')setTimeout(()=>window.deliver('speaking',false),10);
  }catch(e){err=e.message}
  setTimeout(()=>window.deliver('result',{id:m.ID,value:out,error:err}),5);
 }};
};
(async()=>{
 await new Promise(r=>server.listen(0,'127.0.0.1',r));
 const browser=await chromium.launch({headless:true,channel:process.env.WHALE_BROWSER_CHANNEL||'chrome',args:['--no-sandbox']});
 const page=await browser.newPage({viewport:{width:1090,height:740}}),errors=[];
 page.on('pageerror',e=>errors.push(e.message));
 page.on('console',m=>{if(m.type()==='error')errors.push(m.text())});
 await page.route('https://assets.whaleflow.invalid/**',route=>{
  const name=new URL(route.request().url()).pathname.slice(1);
  if(name==='InterVariable.woff2'||name==='NotoSansSC.woff2')return route.fulfill({path:source+'/fonts/'+name,contentType:name.endsWith('.woff2')?'font/woff2':'font/ttf'});
  if(name==='language-data.js')return route.fulfill({path:source+'/language-data.js',contentType:'application/javascript'});
  if(!/^(theme|scene|avatar|logo|faces|whale)[A-Za-z0-9]*\.png$/.test(name))return route.abort();
  return route.fulfill({path:source+'/art/'+name,contentType:'image/png'});
 });
 await page.addInitScript(mock,{demo,contract});
 await page.goto('http://127.0.0.1:'+server.address().port);
 await page.waitForSelector('.datecard');
 await page.evaluate(()=>document.fonts.ready);
 assert.equal(await page.locator('.datecard').count(),3);
 await page.getByRole('button',{name:/展开|其余/}).last().click();
 assert.equal(await page.locator('.datecard').count(),4);
 for(let i=0;i<5;i++){await page.evaluate(i=>go(i),i);assert.ok((await page.locator('#view').innerText()).length>10)}
 for(let i=0;i<6;i++){
  await page.evaluate(i=>{settings=i;go(4)},i);
  assert.equal(await page.locator('#view .content>.segment .sel').innerText(),['通用与外观','声音与播报','早晚报','作息提醒','智能管家','连接设置'][i]);
  await page.screenshot({path:tmp+'/settings-'+i+'.png'});
 }
 await page.evaluate(()=>{settings=0;go(4)});
 for(let i=0;i<6;i++){
  await page.locator('[data-a="theme:'+i+'"]').last().click();
  await typography(page);
  const sizes=await page.locator('.theme-option').evaluateAll(es=>es.map(x=>Math.round(x.getBoundingClientRect().height)));
  assert.equal(new Set(sizes).size,1);assert.ok(sizes[0]<=103,'Mac theme preview height');
 }
 await page.evaluate(()=>{settings=4;go(4)});await page.getByRole('button',{name:'记一条',exact:true}).click();
 await page.locator('[name=content]').fill('上午 10 点前不安排科研');await page.locator('[name=pinned]').check();await page.locator('#form button[type=submit]').click();
 assert.equal(await page.evaluate(()=>db.memory.length),1);
 await page.evaluate(()=>{db.prefs.model='fixture-model';openChat()});
 const blocks=contract.agentTools.find(x=>x.name==='schedule_time_blocks').parameters.properties.blocks.items;
 function value(schema){
  if(Array.isArray(schema.type)&&schema.type.includes('null'))return null;
  if(schema.type==='array')return [];
  if(schema.type==='object')return Object.fromEntries(Object.entries(schema.properties).map(([k,v])=>[k,value(v)]));
  if(schema.enum)return schema.enum[0];
  if(schema.type==='boolean')return false;
  if(schema.type==='integer')return 0;
  return '';
 }
 const args={blocks:[{...value(blocks),title:'整理实验数据',domain:'research',kind:'task',start_at:W.shift(W.day(new Date()),1)+' 14:00',end_at:W.shift(W.day(new Date()),1)+' 15:00'}]};
 await page.evaluate(({args})=>window.agentReplies.push({calls:[{name:'schedule_time_blocks',arguments:args,id:'call-1'}]},{reply:'已安排明天下午整理实验数据。'}),{args});
 await page.evaluate(()=>ask('帮我把整理实验数据安排到明天下午两点到三点'));
 assert.equal(await page.evaluate(()=>db.tasks[0].title),'整理实验数据');
 const taskID=await page.evaluate(()=>db.tasks[0].id);
 await page.evaluate(({id})=>window.agentReplies.push({calls:[{name:'reschedule_or_rebalance',arguments:{changes:[{id,start_at:Whale.shift(today(),2)+' 16:00',end_at:null}]},id:'call-2'}]},{reply:'已改到后天下午四点。'}),{id:taskID});
 await page.evaluate(()=>ask('还是改到后天下午四点吧'));
 assert.equal(await page.evaluate(()=>db.tasks.length),1);
 assert.equal(await page.evaluate(()=>db.tasks[0].time),'16:00');
 const agentCalls=await page.evaluate(()=>window.rpc.filter(x=>x.Op==='agent'));
 assert.equal(agentCalls.length,4);
 assert.ok(agentCalls[2].Arg.input.some(x=>x.content?.includes('整理实验数据安排')));
 assert.ok(agentCalls[2].Arg.input.some(x=>x.type==='function_call_output'));
 assert.equal(await page.evaluate(()=>threadObject().agentTurns.length),2);
 await page.evaluate(()=>roll(stack,redo));
 assert.equal(await page.evaluate(()=>db.tasks[0].time),'14:00');

 assert.ok(await page.locator('.chat-task-card').count()>0);
 const beforeAtomic=await page.evaluate(()=>db.tasks.length);
 const atomicArgs={blocks:[{...value(blocks),title:'原子性回归事项',domain:'research',kind:'task',start_at:null,end_at:null}]};
 await page.evaluate(args=>window.agentReplies.push({calls:[{name:'schedule_time_blocks',arguments:args,id:'atomic-1'},{name:'reschedule_or_rebalance',arguments:{changes:[{id:'missing-item',start_at:today()+' 20:00',end_at:null}]},id:'atomic-2'}]},{reply:'已处理。'}),atomicArgs);
 await page.evaluate(()=>ask('批量操作回归'));
 assert.equal(await page.evaluate(()=>db.tasks.length),beforeAtomic);
 assert.ok((await page.evaluate(()=>threadObject().messages.at(-1).text)).includes('整批操作'));
 await page.evaluate(()=>window.rejectTitle='保存回退回归事项');
 const failArgs={blocks:[{...value(blocks),title:'保存回退回归事项',domain:'research',kind:'task',start_at:null,end_at:null}]};
 await page.evaluate(args=>window.agentReplies.push({calls:[{name:'schedule_time_blocks',arguments:args,id:'disk-1'}]},{reply:'已处理。'}),failArgs);
 await page.evaluate(()=>ask('保存回退回归'));
 assert.equal(await page.evaluate(()=>db.tasks.some(t=>t.title==='保存回退回归事项')),false);
 assert.equal(await page.evaluate(()=>window.saved.tasks.some(t=>t.title==='保存回退回归事项')),false);
 await page.evaluate(()=>change('独立事项',()=>db.tasks.push(makeTask({title:'独立事项',repeat:'单次'}))));
 const undoMessage=await page.evaluate(()=>db.chats.flatMap(t=>t.messages).find(m=>m.undoID&&!m.reversed)?.id);
 await page.evaluate(id=>run('undoMessage:'+id),undoMessage);
 assert.equal(await page.evaluate(()=>db.tasks.some(t=>t.title==='独立事项')),true);
 assert.equal(await page.evaluate(()=>db.tasks.some(t=>t.id===threadObject().context?.[0])),false);
  await page.evaluate(()=>api('record',{text:'auto'}));
 await page.waitForTimeout(30);await page.getByRole('button',{name:'关闭对话',exact:true}).click();
 assert.equal(await page.locator('#drawer').isHidden(),true);
 assert.equal(await page.evaluate(()=>voiceState),'');
 for(const width of [770,1090,1440]){
  await page.setViewportSize({width,height:740});await page.evaluate(()=>{settings=0;go(4)});
  assert.equal(await page.locator('#view').evaluate(x=>x.scrollWidth<=x.clientWidth),true);
  await page.evaluate(()=>openChat());await page.screenshot({path:tmp+'/drawer-'+width+'.png'});
  await page.evaluate(()=>{chatOpen=false;$('#drawer').hidden=true;render()});
 }

 await page.evaluate(()=>{
  const OriginalDate=Date;
  window.Date=class extends OriginalDate{constructor(...args){super(...(args.length?args:[2030,4,10,10,0,0]))}static now(){return new OriginalDate(2030,4,10,10,0,0).getTime()}};
  readAloud('第一段早报。'+String.fromCharCode(10)+'第二段安排。'+String.fromCharCode(10)+'第三段收尾。',true);
 });
 await page.waitForTimeout(40);
 const spoken=await page.evaluate(()=>window.rpc.filter(x=>x.Op==='speak').at(-1).Arg);
 assert.deepEqual(spoken.parts,['第一段早报。','第二段安排。','第三段收尾。']);
 await page.evaluate(()=>window.deliver('speechProgress',{index:0,count:3}));
 assert.equal(await page.locator('#readingBar').count(),1);
 await page.locator('[data-a=nextSpeech]').click();
 assert.equal(await page.evaluate(()=>window.rpc.filter(x=>x.Op==='voiceControl').at(-1).Arg.text),'下一条');
 await page.evaluate(()=>window.deliver('speechProgress',{index:1,count:3}));
 await page.locator('[data-a=toggleSpeech]').click();
 assert.equal(await page.locator('[data-a=toggleSpeech]').innerText(),'继续');
 const beforeSpeech=await page.evaluate(()=>window.rpc.filter(x=>x.Op==='speak').length);
 await page.evaluate(()=>readAloud('自动提醒',false,true));
 assert.equal(await page.evaluate(()=>window.rpc.filter(x=>x.Op==='speak').length),beforeSpeech);
 await page.locator('[data-a=stopSpeech]').click();
 await page.waitForTimeout(30);
 assert.equal(await page.locator('#readingBar').count(),0);

 await page.evaluate(()=>{chatOpen=false;$('#drawer').hidden=true;settings=0;go(4)});
 await page.locator('[name="p.language"]').selectOption('en');
 await page.waitForFunction(()=>document.documentElement.lang==='en');
 assert.equal((await page.locator('[data-a="tab:0"]').innerText()).trim(),'Today');
 assert.equal(await page.evaluate(()=>db.prefs.language),'en');
 for(let i=0;i<6;i++){
  await page.evaluate(i=>{settings=i;go(4)},i);
  await page.waitForTimeout(20);
  assert.equal(await page.locator('#view .content>.segment .sel').innerText(),['General','Voice','Briefings','Wellbeing','Assistant','Connections'][i]);
  assert.equal(await page.locator('#view').evaluate(x=>x.scrollWidth<=x.clientWidth),true);
 }
 await page.evaluate(()=>{settings=0;go(4)});
 await page.locator('[data-pref="dark"][data-value="浅色"]').click();
 assert.equal(await page.evaluate(()=>db.prefs.dark),'浅色');
 for(let i=0;i<6;i++){
  await page.locator('[data-a="theme:'+i+'"]').last().click();
  const sizes=await page.locator('.theme-option').evaluateAll(es=>es.map(x=>Math.round(x.getBoundingClientRect().height)));
  assert.equal(new Set(sizes).size,1);
 }
 await page.evaluate(()=>{db.tasks.push({...makeTask({title:'计划'}),id:'language-user-title',notes:'设置'});db.notes.push({id:'language-note',kind:'日记',text:'今日',date:today()});mode=0;go(1)});
 await page.waitForTimeout(20);
 assert.equal(await page.evaluate(()=>db.tasks.find(t=>t.id==='language-user-title').title),'计划');
 assert.ok((await page.locator('[data-user-content]').allTextContents()).includes('计划'));
 await page.evaluate(()=>openChat());
 await page.locator('#draft').fill('设置');
 assert.equal(await page.locator('#draft').inputValue(),'设置');
 for(const width of [770,1090,1440]){
  await page.setViewportSize({width,height:740});
  await page.screenshot({path:tmp+'/english-'+width+'.png'});
  assert.equal(await page.locator('#view').evaluate(x=>x.scrollWidth<=x.clientWidth),true);
 }
 await page.evaluate(()=>{chatOpen=false;$('#drawer').hidden=true;settings=1;go(4)});
 await page.locator('[name="p.quietStart"]').fill('09:00');await page.locator('[name="p.quietStart"]').dispatchEvent('change');
 await page.locator('[name="p.quietEnd"]').fill('11:00');await page.locator('[name="p.quietEnd"]').dispatchEvent('change');
 assert.equal(await page.evaluate(()=>Whale.quiet(p(),now())),true);
 const mutedCount=await page.evaluate(()=>window.rpc.filter(x=>x.Op==='speak').length);
 await page.evaluate(()=>readAloud('静音测试'));
 assert.equal(await page.evaluate(()=>window.rpc.filter(x=>x.Op==='speak').length),mutedCount);
 await page.evaluate(()=>{settings=0;go(4)});
 await page.locator('[name="p.language"]').selectOption('zh');
 await page.waitForFunction(()=>document.documentElement.lang==='zh-CN');
 assert.equal((await page.locator('[data-a="tab:0"]').innerText()).trim(),'今日');
 assert.equal(await page.evaluate(()=>db.tasks.find(t=>t.id==='language-user-title').title),'计划');
 await page.evaluate(()=>{
  db.prefs.execution='自动执行';db.prefs.model='fixture-model';
  db.tasks.push({...makeTask({title:'删除回归甲'}),id:'cancel-a'},
                {...makeTask({title:'删除回归乙'}),id:'cancel-b'},
                {...makeTask({title:'删除回归旧记录'}),id:'cancel-done',done:[today()]});
  const args={targets:['cancel-a','cancel-b'].map(id=>({id,scope:'item',occurrence_day:null})),include_completed:false};
  window.cancelFixture=args;
  window.agentReplies.push(
   {reply:'当前没有删除接口。'},
   {calls:[{id:'cancel-search',name:'search_tasks',arguments:{queries:['删除回归'],status:'pending',offset:0,limit:100}}]},
   {calls:[{id:'cancel-write',name:'cancel_tasks',arguments:args}]},
   {reply:'我不能直接删除。'});
 });
 await page.evaluate(()=>ask('帮我删除删除回归甲和删除回归乙'));
 assert.equal(await page.evaluate(()=>db.tasks.some(x=>x.id==='cancel-a'||x.id==='cancel-b')),false);
 assert.equal(await page.evaluate(()=>db.tasks.some(x=>x.id==='cancel-done')),true);
 assert.ok((await page.evaluate(()=>threadObject().messages.at(-1).text)).includes('已删除 2 项'),await page.evaluate(()=>threadObject().messages.at(-1).text));
 await page.evaluate(()=>roll(stack,redo));
 assert.equal(await page.evaluate(()=>db.tasks.filter(x=>x.id==='cancel-a'||x.id==='cancel-b').length),2);
 await page.evaluate(()=>{
  const target=threadObject(),cards=structuredClone(db.tasks.filter(x=>['cancel-a','cancel-b'].includes(x.id)));
  target.messages.push({id:uid(),text:'请选择要删除的课程',user:false,cards,pendingCancellation:Date.now()});
  window.agentReplies.push({calls:[{id:'cancel-selection',name:'cancel_tasks',arguments:window.cancelFixture}]},{reply:'已处理。'});
 });
 await page.evaluate(()=>ask('这几项都是'));
 assert.equal(await page.evaluate(()=>db.tasks.some(x=>x.id==='cancel-a'||x.id==='cancel-b')),false);
 await page.evaluate(()=>roll(stack,redo));
 await page.evaluate(()=>{
  const target=threadObject(),cards=structuredClone(db.tasks.filter(x=>['cancel-a','cancel-b'].includes(x.id)));
  target.messages.push({id:uid(),text:'请选择要删除的课程',user:false,cards,pendingCancellation:Date.now()});
  db.tasks.find(x=>x.id==='cancel-a').notes='查询之后发生的新修改';
  window.agentReplies.push({calls:[{id:'cancel-stale',name:'cancel_tasks',arguments:window.cancelFixture}]},{reply:'已经删除。'});
 });
 await page.evaluate(()=>ask('这些都删掉'));
 assert.equal(await page.evaluate(()=>db.tasks.filter(x=>x.id==='cancel-a'||x.id==='cancel-b').length),2);
 assert.ok((await page.evaluate(()=>threadObject().messages.at(-1).text)).includes('原计划已保留'));
 const protectedB=await page.evaluate(()=>JSON.stringify(db.tasks.find(x=>x.id==='cancel-b')));
 await page.evaluate(()=>{
  const old=db.tasks.find(x=>x.id==='cancel-a');
  window.agentReplies.push({calls:[
   {id:'detail-time',name:'reschedule_or_rebalance',arguments:{changes:[{id:old.id,start_at:Whale.shift(today(),1)+' 14:00',end_at:Whale.shift(today(),1)+' 14:30'}]}},
   {id:'detail-update',name:'update_tasks',arguments:{changes:[{id:old.id,notes:(old.notes||'')+'\n带材料',priority:1,voice_enabled:false,trigger_offset_minutes:-10}]}}
  ]},{reply:'所有任务都已完成。'});
 });
 await page.evaluate(()=>ask('把删除回归甲安排到明天下午两点，持续30分钟，备注后面加带材料，提前十分钟提醒，只弹窗不用语音。删除回归乙别动。'));
 const edited=await page.evaluate(()=>db.tasks.find(x=>x.id==='cancel-a'));
 assert.equal(edited.time,'14:00');assert.equal(edited.minutes,30);assert.equal(edited.alert,true);assert.equal(edited.voice,false);assert.equal(edited.lead,10);assert.equal(edited.priority,1);assert.ok(edited.notes.endsWith('带材料'));
 assert.equal(await page.evaluate(()=>JSON.stringify(db.tasks.find(x=>x.id==='cancel-b'))),protectedB);
 assert.equal(await page.evaluate(()=>db.tasks.find(x=>x.id==='cancel-a').done?.length||0),0);
 assert.ok(!(await page.evaluate(()=>threadObject().messages.at(-1).text)).includes('所有任务都已完成'));
 assert.ok((await page.evaluate(()=>threadObject().toolCalls)).every(x=>x.result==='已保存'));
 await page.evaluate(()=>roll(stack,redo));
 const unchanged=await page.evaluate(()=>JSON.stringify(db.tasks));
 await page.evaluate(()=>window.agentReplies.push({calls:[{id:'no-write',name:'update_tasks',arguments:{changes:[{id:'cancel-a',notes:'不该写入'}]}}]},{reply:'已经更新。'}));
 await page.evaluate(()=>ask('只给建议，先别改任何东西'));
 assert.equal(await page.evaluate(()=>JSON.stringify(db.tasks)),unchanged);
 const nativeCalls=await page.evaluate(()=>window.rpc.filter(x=>x.Op==='agent').length);
 await page.evaluate(()=>ask('明天管家简报'));
 assert.equal(await page.evaluate(()=>window.rpc.filter(x=>x.Op==='agent').length),nativeCalls);
 assert.match(await page.evaluate(()=>threadObject().messages.at(-1).text),/最长连续空档/);
 await page.evaluate(()=>{
  const day=Whale.shift(today(),2);
  db.tasks.push({...makeTask({title:'预约回归',minutes:30}),id:'butler-fixture'});
  window.agentReplies.push(
   {calls:[{id:'preview-fit',name:'fit_tasks_into_day',arguments:{day,ids:['butler-fixture'],commit:false}}]},
   {reply:'已写入日程。'}
  );
 });
 await page.evaluate(()=>ask('预览能不能把预约回归安排进后天'));
 assert.match(await page.evaluate(()=>threadObject().messages.at(-1).text),/空档预览，尚未安排/);
 assert.ok(!(await page.evaluate(()=>db.tasks.find(x=>x.id==='butler-fixture').date)));
 await page.evaluate(()=>{
  const day=Whale.shift(today(),2);
  window.agentReplies.push(
   {calls:[{id:'book-fit',name:'fit_tasks_into_day',arguments:{day,ids:['butler-fixture'],commit:true}}]},
   {reply:'可以自己去添加。'}
  );
 });
 await page.evaluate(()=>ask('帮我把预约回归安排进后天'));
 assert.equal(await page.evaluate(()=>db.tasks.find(x=>x.id==='butler-fixture').date),await page.evaluate(()=>Whale.shift(today(),2)));
 assert.match(await page.evaluate(()=>threadObject().messages.at(-1).text),/已安排[：:]?\n预约回归/);
 await page.evaluate(()=>roll(stack,redo));
 assert.ok(!(await page.evaluate(()=>db.tasks.find(x=>x.id==='butler-fixture').date)));
 assert.deepEqual(errors,[]);
 console.log('PASS Mac typography contract and offline fonts in 6 themes and 2 languages; UI theme alignment, 6 settings pages, context, linked task cards, atomic changes, failed writes, older undo, recording closure, audio controls and 3 widths');
 await browser.close();server.close();
})().catch(e=>{console.error(e);server.close();process.exitCode=1;setTimeout(()=>process.exit(1),500)});
