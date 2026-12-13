'use strict';
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const root=path.resolve(__dirname,'../..');
const W=require(root+'/windows/desktop/core.js'),R=require(root+'/windows/desktop/rules.js'),A=require(root+'/windows/desktop/tools.js');
const contract=JSON.parse(fs.readFileSync(__dirname+'/mac-contract.json'));
let tested=0;
for(const x of contract.radar){
 const credit=R.credit(x.domain,[{source:x.source,key:x.key,count:x.count,minutes:x.minutes}]);
 assert.ok(Math.abs(credit-x.credit)<1e-9,JSON.stringify(x));tested++;
}
function canonical(db){return db.tasks.slice().sort((a,b)=>a.title.localeCompare(b.title,'en')).map(t=>({title:t.title,domain:R.domainIDs[t.domain??0],start:t.date?t.date+' '+(t.time||'00:00'):null,end:A.str(t.date?new Date(+A.stamp(t.date+' '+(t.time||'00:00'))+t.minutes*60000):null),done:!!t.done?.length,steps:(t.steps||[]).map(x=>({title:x.title,done:!!x.date})),alert:!!t.alert}))}
let diffs=[];
for(const scenario of contract.toolCases||[]){
 const run=new A.Run(W.model({},'2030-05-10'),new Date('2030-05-10T10:00:00'),{},'请安排这些事项，按要求修改');
 for(const step of scenario.steps){
  const {name}=step.call,args=structuredClone(step.call.arguments);
  if(args.id==='$first')args.id=run.db.tasks[0]?.id;
  if(args.changes)for(const c of args.changes)if(c.id==='$first')c.id=run.db.tasks[0]?.id;
  let failed=false;
  try{run.call(name,args)}catch(e){failed=true}
  const actual={failed,tasks:canonical(run.db)},expected={failed:step.failed,tasks:step.tasks.slice().sort((a,b)=>a.title.localeCompare(b.title,'en'))};
  try{assert.deepEqual(actual,expected)}catch(e){diffs.push({scenario:scenario.title,name,actual,expected})}
  tested++;
 }
}
const B=require(root+'/windows/desktop/brief.js');
for(const fixture of contract.briefCases||[]){
 const db=W.model(),at=new Date(fixture.at.replace(' ','T'));
 db.prefs.briefOrder=['日程','待办','天气','资讯'];db.prefs.pmOrder=['回顾','待办','日程','天气','下一步'];db.prefs.news=false;
 db.tasks=fixture.input.map((x,i)=>({id:String(i),title:x.title,domain:R.domainIDs.indexOf(x.domain),date:x.start?.slice(0,10)||'',time:x.start?.slice(11)||'',minutes:x.start&&x.end?(new Date(x.end.replace(' ','T'))-new Date(x.start.replace(' ','T')))/60000:60,done:x.done?['2030-05-10']:[],steps:x.steps.map(v=>({title:v.title,date:v.done?'2030-05-10':''})),repeat:'单次',priority:2}));
 const actual=B.build(db,fixture.evening,at).map(({title,text})=>({title,text}));
 try{assert.deepEqual(actual,fixture.output)}catch(e){diffs.push({brief:fixture.at,evening:fixture.evening,input:fixture.input,actual,expected:fixture.output})}tested++;
}
for(const fixture of contract.speechCases||[]){try{assert.equal(B.clean(fixture.raw),fixture.clean)}catch(e){diffs.push({speech:fixture.raw,actual:B.clean(fixture.raw),expected:fixture.clean})}tested++}
for(const fixture of contract.goalCases||[]){
 const actual=W.goalRows(fixture.raw).map(({raw,timing,body})=>({raw,timing,body}));
 try{assert.deepEqual(actual,fixture.rows)}catch(e){diffs.push({goals:fixture.raw,actual,expected:fixture.rows})}tested++;
}
for(const fixture of contract.axisCases||[]){
 const db=W.model(),d='2030-05-10';db.prefs.folds=fixture.periods.map(([a,b])=>[W.hh(a),b===1440?'24:00':W.hh(b)]);
 db.tasks=fixture.busy.map(([a,b],i)=>({id:String(i),title:'Busy',date:d,time:W.hh(a),minutes:b-a,repeat:'单次'}));
 const axis=W.axis(db,[d],fixture.height);
 try{assert.ok(Math.abs(axis.height-fixture.total)<1e-7);for(const p of fixture.points)assert.ok(Math.abs(axis.y(p.minute)-p.y)<1e-7)}catch(e){diffs.push({axis:fixture,actual:axis.height})}tested++;
}

for(const fixture of contract.weekCases||[]){
 const db=W.model({},'2030-05-10');db.tasks=fixture.tasks;db.logs=fixture.logs;
 const actual=W.progress(db,'2030-05-10');
 try{assert.deepEqual(actual.matrix,fixture.matrix);actual.scores.forEach((x,i)=>assert.ok(Math.abs(x-fixture.scores[i])<1e-8))}catch(e){diffs.push({week:fixture.variant,actual:{scores:actual.scores,matrix:actual.matrix},expected:{scores:fixture.scores,matrix:fixture.matrix}})}tested++;
}
const Learning=require(root+'/windows/desktop/learning.js');
function closeJSON(a,b){
 if(typeof a==='number'&&typeof b==='number'){assert.ok(Math.abs(a-b)<1e-8);return}
 if(Array.isArray(a)&&Array.isArray(b)){assert.equal(a.length,b.length);a.forEach((x,i)=>closeJSON(x,b[i]));return}
 if(a&&b&&typeof a==='object'&&typeof b==='object'){assert.deepEqual(Object.keys(a).sort(),Object.keys(b).sort());for(const k of Object.keys(a))closeJSON(a[k],b[k]);return}
 assert.deepEqual(a,b);
}
for(const fixture of contract.learningCases||[]){
 const actual=JSON.parse(JSON.stringify(Learning.plan(fixture.memory,fixture.moment,fixture.app)));
 try{closeJSON(actual,fixture.expected)}catch(e){diffs.push({learning:fixture.memory.events.length,actual,expected:fixture.expected})}tested++;
}
for(const fixture of contract.flowCases||[]){
 const flow=new Learning.ResearchFlow();
 for(const s of fixture.steps){const actual=flow.update({role:s.role,idle:0,audio:false,video:false,transitions:s.transitions,planned:s.planned,enabled:true},s.time);try{assert.equal(actual,s.related)}catch(e){diffs.push({flow:s,actual})}}
 tested++;
}
if(diffs.length){console.error(JSON.stringify(diffs,null,2));process.exit(1)}
const db=W.model({},'2030-05-10'),run=new A.Run(db);
assert.throws(()=>run.call('schedule_time_blocks',{blocks:[{title:'科研',start_at:'2030-05-10 10:00'},{title:'',start_at:'2030-05-10 16:00'}]}));
assert.deepEqual(run.db,db);
const fields=contract.butlerFields.map(x=>x.id);
assert.deepEqual(Object.keys(A.fieldMap).sort(),fields.sort());
assert.deepEqual(contract.agentTools.map(x=>x.name).sort(),A.schemas.filter(x=>contract.agentTools.some(y=>y.name===x.name)).map(x=>x.name).sort());
console.log('PASS',tested,'production Mac comparisons, transaction rollback and tool/setting coverage');
