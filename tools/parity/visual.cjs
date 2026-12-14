'use strict';
const {chromium}=require('playwright'),fs=require('fs'),path=require('path'),assert=require('assert/strict');
const root=path.resolve(__dirname,'../..'),source=root+'/windows/desktop',output=process.env.WHALE_UI_OUTPUT||'/tmp';
(async()=>{
 const browser=await chromium.launch({headless:true,channel:'chrome',args:['--no-sandbox']});
 const page=await browser.newPage({viewport:{width:406,height:240},deviceScaleFactor:1});
 await page.route('https://assets.whaleflow.invalid/**',route=>{
  const file=new URL(route.request().url()).pathname.slice(1);
  if(!['InterVariable.woff2','NotoSansSC.woff2'].includes(file))return route.abort();
  return route.fulfill({path:source+'/fonts/'+file,contentType:'font/woff2'});
 });
 let html=fs.readFileSync(source+'/notice.html','utf8').replaceAll('{{design.css}}',fs.readFileSync(source+'/design.css','utf8')).replaceAll('{{nonce}}','fixture');
 html=html.replace("const nonce='fixture';","window.chrome={webview:{postMessage:m=>(window.events??=[]).push(JSON.parse(m))}};const nonce='fixture';");
 const palettes=[
 {name:'light',language:'zh',dark:false,title:'到时间了',text:'先写下下一步：核对图三的说明。完成后离开屏幕，活动一下。',palette:{brand:'#08639c',rgb:'8 99 156',text:'#202124',sub:'#686a70','notice-panel':'#f8fbfcf2',edge:'#ffffffb0'},quiet:true},
 {name:'dark',language:'en',dark:true,title:'Time for a break',text:'Write down your next step, then look away and stretch. Your video can keep playing.',palette:{brand:'#85dbff',rgb:'8 99 156',text:'#f2f2f5',sub:'#b5b5bd','notice-panel':'#202730f5',edge:'#ffffff24','notice-on-accent':'#15212a'},quiet:true}
 ];
 for(const [i,data]of palettes.entries()){
  await page.goto('about:blank');await page.setContent(html);await page.evaluate(data=>render({...data,sequence:1,actions:[{id:901,title:data.language==='en'?'Take a break':'开始休息',style:'primary'},{id:910,title:data.language==='en'?'In 5 min':'稍后 5 分'},{id:912,title:data.language==='en'?'View':'查看',style:'view'}]}),data);
  await page.evaluate(()=>document.fonts.ready);await page.waitForTimeout(200);
  const size=await page.locator('#card').boundingBox();
  assert.ok(size.height>=125&&size.height<=220,JSON.stringify(await page.locator('#card').evaluate(e=>({height:e.getBoundingClientRect().height,text:document.querySelector('#text').getBoundingClientRect().height,actions:document.querySelector('#actions').getBoundingClientRect().height,html:e.outerHTML,styles:getComputedStyle(e).cssText})))) ;
  assert.equal(await page.locator('#text').evaluate(e=>getComputedStyle(e).fontSize),'14px');
  assert.equal(await page.locator('#actions button').first().evaluate(e=>getComputedStyle(e).fontSize),'12px');
  await page.screenshot({path:output+'/notification-'+data.name+'.png',clip:{x:0,y:0,width:406,height:Math.ceil(size.height)}});
  await page.locator('[data-command="901"]').click();
  assert.equal(await page.evaluate(()=>events.findLast(x=>x.action==='command').command),901);
  await page.locator('[data-action=collapse]').click();
  const small=await page.locator('#card').boundingBox();assert.ok(small.height<size.height);
  await page.locator('[data-action=close]').click();
  assert.equal(await page.evaluate(()=>events.at(-1).action),'close');
 }
 console.log('PASS themed notification light/dark, Chinese/English, typography, action, collapse and close');
 await browser.close();
})().catch(e=>{console.error(e);process.exit(1)});
