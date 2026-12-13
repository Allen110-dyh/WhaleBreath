'use strict';
const assert=require('assert/strict'),W=require('../../windows/desktop/core.js'),A=require('../../windows/desktop/tools.js');
const db=W.model({},'2030-05-10'),clock=new Date('2030-05-10T10:00:00');
let history=[],requests=0;
async function turn(request){
 const session=new A.Run(db,clock,{},request),start=history.length;
 history.push({role:'user',content:request});
 let final='',finished=false,calls=[];
 for(let i=0;i<10;i++){
  const response=await fetch(process.argv[2],{method:'POST',body:JSON.stringify({instructions:A.policy(db,clock,request),input:history,tools:A.schemas})});
  const r=await response.json();requests++;
  if(r.error)throw Error(r.error);
  if(r.outputs?.length)history.push(...r.outputs);else history.push({role:'assistant',content:JSON.stringify(r)});
  if(!r.calls?.length){final=r.reply||'';finished=true;break}
  for(const c of r.calls){
   let result;
   try{result=session.call(c.name,c.arguments,true);calls.push(c.name)}
   catch(e){result={error:e.message}}
   history.push({type:'function_call_output',call_id:c.id||c.name,output:JSON.stringify(result)});
  }
 }
 assert.ok(finished,'tool chain did not finish');
 if(session.changes.length)for(const k of Object.keys(session.db))db[k]=session.db[k];
 if(history.length>80){let n=history.findIndex((x,i)=>i>30&&x.role==='user'&&x.content?.length<300);if(n>0)history=history.slice(n)}
 console.log('TURN',request,'TOOLS',calls.join(','),'REPLY',final.slice(0,200));
 return final;
}
(async()=>{
 await turn('明天下午两点到三点，我得把论文的方法部分整理一下，帮我放进计划。');
 assert.equal(db.tasks.length,1);assert.equal(db.tasks[0].date,'2030-05-11');assert.equal(db.tasks[0].time,'14:00');
 const id=db.tasks[0].id;
 await turn('再往后推半小时吧。');
 assert.equal(db.tasks.length,1);assert.equal(db.tasks[0].id,id);assert.equal(db.tasks[0].time,'14:30');assert.equal(db.tasks[0].minutes,60);
 await turn('把它拆成三个步骤：核对公式、整理论证、统一符号。');
 assert.equal(db.tasks[0].steps.length,3);
 await turn('第二步我做完了，标记一下。');
 assert.equal(db.tasks[0].steps.filter(x=>x.date).length,1);assert.ok(db.tasks[0].steps[1].date);
 await turn('后天下午三点安排跑步一小时，结束后接着读半小时文献。');
 assert.equal(db.tasks.length,3);assert.ok(db.tasks.some(x=>x.time==='16:00'&&x.minutes===30));
 await turn('刚安排的阅读文献那项先取消掉。');
 assert.equal(db.tasks.length,2);
 await turn('我的研究课题是海洋浮标的防污涂层，目标是六月份前完成对比试验，记到课题里。');
 assert.equal(db.projects.length,1);assert.ok(db.projects[0].goals);
 await turn('导师让我先控制温度变量，这条意见记在刚才那个课题里。');
 assert.ok(db.projects[0].records.some(x=>x.kind==='导师反馈'&&x.text.includes('温度')));
 await turn('语速调到1.1，主题换成墨玉，播报音量降到40。');
 assert.equal(db.prefs.speed,1.1);assert.equal(db.prefs.theme,2);assert.equal(db.prefs.volume,40);
 const before=JSON.stringify({tasks:db.tasks,prefs:db.prefs});
 await turn('先别改任何东西，只帮我分析明天安排会不会太挤。');
 assert.equal(JSON.stringify({tasks:db.tasks,prefs:db.prefs}),before);
 await turn('我的毕业日期是2031年6月30日，帮我记个毕业倒数日。');
 assert.ok(db.dates.some(x=>x.date==='2031-06-30'));
 await turn('我平时上午10点前不安排科研，记住这个习惯。');
 assert.ok(db.memory.some(x=>/10|十/.test(x.content)));
 await turn('后天找一段120分钟的科研空档，先只查空档。');
 assert.equal(db.tasks.length,2);
 await turn('我刚喝了一杯水，今天还去运动了40分钟，记一下。');
 assert.ok(db.logs.some(x=>x.minutes===40));
 console.log('PASS DeepSeek',requests,'real requests, 14 conversational scenarios, synthetic data only');
})().catch(e=>{console.error(e.message);process.exit(1)});
