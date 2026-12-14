'use strict';
const assert=require('node:assert/strict'),W=require('../../windows/desktop/core.js'),A=require('../../windows/desktop/tools.js'),C=require('./mac-contract.json');
for(const f of C.cancellationCases){
 const db=W.model({},'2030-05-10');db.tasks=f.input;
 const run=new A.Run(db,new Date('2030-05-10T10:00:00'),{},'删除这些课程安排');
 let failed=false;try{run.call('cancel_tasks',f.args,true)}catch(e){failed=true}
 assert.equal(failed,f.failed,'Mac cancellation variant '+f.variant);
 assert.deepEqual(run.db.tasks.map(t=>({id:t.id,skip:[...(t.skip||[])].sort()})),f.remaining,'Remaining scope '+f.variant);
}
const db=W.model({},'2030-05-10');db.tasks=Array.from({length:27},(_,i)=>({id:String(i),title:'课程 '+i,notes:'',domain:4,repeat:'单次',done:i===26?['2030-05-10']:[],date:'',time:'',minutes:60}));
db.tasks[0].title='其他';db.tasks[0].notes='课程准备';db.tasks[1].title='练习';db.tasks[1].steps=[{title:'课程预习'}];
const run=new A.Run(db);
const first=run.call('search_tasks',{queries:['课程'],status:'pending',offset:0,limit:20},true);
const second=run.call('search_tasks',{queries:['课程'],status:'pending',offset:20,limit:20},true);
assert.equal(first.total,26);assert.equal(first.next_offset,20);assert.equal(first.items.length,20);
assert.equal(second.items.length,6);assert.equal(second.next_offset,null);assert.deepEqual(run.db,db);
for(const request of ['不要删除这些课程','只关闭课程的提醒，日程留着','为什么不能删除？','Do not delete these tasks']){
 const r=new A.Run(db,undefined,{},request);assert.throws(()=>r.call('cancel_tasks',{targets:[{id:'0',scope:'item',occurrence_day:null}],include_completed:false},true));assert.deepEqual(r.db,db);
}
assert.equal(A.mayCancel('把这些课程从我的时间表里拿掉吧'),true);
console.log('PASS 10 Mac/Windows cancellation scopes, rollback, paginated keyword search and read-only protection');
