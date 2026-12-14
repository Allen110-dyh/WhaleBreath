'use strict';
const assert=require('node:assert/strict'),W=require('../../windows/desktop/core.js'),A=require('../../windows/desktop/tools.js'),C=require('./mac-contract.json');
const rules={'每天':'daily','工作日':'weekdays','每周':'weekly','每月':'monthly','自定义':'custom'};
function snapshot(db){
 return db.tasks.map(t=>({
  title:t.title,notes:t.notes||'',start:t.date?t.date+' '+(t.time||'00:00'):null,minutes:t.date?t.minutes:0,
  priority:t.priority||2,starred:!!t.starred,done:(t.repeat||'单次')==='单次'&&!!t.done?.length,
  rule:rules[t.repeat]||null,weekdays:t.repeat==='自定义'?(t.weekdays||[]).map(x=>x+1).sort():[],
  skip:[...(t.skip||[])].sort(),steps:(t.steps||[]).map(s=>({title:s.title,done:!!s.date})),
  reminder:{enabled:!!t.alert,voice:t.voice!==false,offset:(-(t.lead||0)||0),chime:t.chime||'gentle_chime',warning:t.endWarning??null,level:t.level==='提醒卡'?2:1}
 }));
}
for(const fixture of C.assistantCases||[]){
 const db=W.model({},'2030-05-10');db.tasks=fixture.input;
 const run=new A.Run(db,new Date('2030-05-10T10:00:00'),{},fixture.request);
 let failed=false;try{for(const call of fixture.calls)run.call(call.name,call.args)}catch(e){failed=true}
 assert.equal(failed,fixture.failed,'Call validity '+fixture.variant);
 assert.deepEqual(snapshot(run.db),fixture.remaining,'Mac task details and mutations '+fixture.variant);
 assert.deepEqual(fixture.days.map(d=>W.on(run.db,d).length),fixture.occurrences,'Mac recurring calendar '+fixture.variant);
}
const db=W.model({},'2030-05-10');db.tasks=[{id:'nullable',title:'课程',date:'2030-05-11',time:'10:00',minutes:60,domain:4,repeat:'单次',done:[],skip:[],steps:[],alert:true,voice:true}];
const run=new A.Run(db,new Date('2030-05-10T10:00:00'),{},'补一条备注');
run.call('update_tasks',{changes:[{id:'nullable',notes:'只变备注'}]},true);
assert.equal(run.db.tasks[0].notes,'只变备注');assert.equal(run.db.tasks[0].time,'10:00');
const details=run.call('get_task_details',{ids:['nullable']},true);assert.equal(details.items[0].notes,'只变备注');
console.log('PASS 13 Mac/Windows edit, reminder, substep, recurring, scoped protection cases and nullable model parameters');
