'use strict';

const assert = require('node:assert/strict');
const Whale = require('../../windows/desktop/core.js');
const Agent = require('../../windows/desktop/tools.js');
const day = '2030-05-10';
const now = new Date(day + 'T10:00');

function fixture() {
 const db = Whale.model({}, day);
 Object.assign(db.prefs, {start:'09:30',sleep:'16:00'});
 return db;
}
const task = (id, extra = {}) => ({id,title:id,domain:4,minutes:30,date:'',time:'',repeat:'单次',done:[],...extra});
const appointment = (id, time, minutes) => task(id, {time,minutes,date:day,kind:'event'});
const args = (ids, commit = true, allow_partial = false) => ({day,ids,commit,allow_partial,buffer_minutes:10});
const run = (db, request = '帮我把待办安排进今天') => new Agent.Run(db, now, {}, request);

{
 const db = fixture();
 db.tasks = [appointment('长会','10:30',90), appointment('短会','11:00',15), appointment('讨论','11:30',45),
  appointment('外部活动样例','14:00',60), task('交讲稿',{deadline:day+'T13:00'}),task('递交表格',{deadline:day+'T09:45'})];
 const session = run(db);
 const report = session.call('review_workday',{day},true);
 assert.equal(report.longest_free_minutes,105);
 assert.equal(report.overdue_count,1);
 assert.equal(report.priorities[0].title,'递交表格');
 assert.equal(report.conflicts.length,2);
 assert.deepEqual(session.db,db);
}
{
 const db = fixture();
 db.tasks = [task('准备'),task('定稿',{dependsOn:'准备',notBefore:day+'T11:15',deadline:day+'T13:00'}),appointment('例会','10:45',30)];
 const session = run(db);
 const result = session.call('fit_tasks_into_day',args(['定稿','准备']),true);
 assert.equal(result.staged,true);
 assert.deepEqual(session.db.tasks.map(x=>x.time),['10:00','11:25','10:45']);
 assert.deepEqual(session.db.tasks[2],db.tasks[2]);
 assert.equal(session.db.tasks.length,3);
}
{
 const db = fixture();
 db.tasks = [task('简短事项'),task('长事项',{minutes:480})];
 const preview = run(db,'帮我看看能不能排进今天');
 assert.throws(()=>preview.call('fit_tasks_into_day',args(['简短事项']),true));
 assert.equal(preview.call('fit_tasks_into_day',args(['简短事项'],false),true).staged,false);
 assert.deepEqual(preview.db,db);
 const all = run(db);
 assert.equal(all.call('fit_tasks_into_day',args(db.tasks.map(x=>x.id),true,true),true).staged,false);
 assert.deepEqual(all.db,db);
 const partial = run(db,'帮我把两项安排进今天，排得下的先排');
 assert.equal(partial.call('fit_tasks_into_day',args(db.tasks.map(x=>x.id),true,true),true).staged,true);
 assert.deepEqual(partial.db.tasks[1],db.tasks[1]);
}
{
 const db = fixture();
 db.tasks = [task('缺前置',{dependsOn:'missing'}),task('已逾期',{deadline:day+'T09:59'}),task('已固定',{fixed:true})];
 const session = run(db);
 assert.throws(()=>session.call('fit_tasks_into_day',args(['已固定']),true));
 const result = session.call('fit_tasks_into_day',args(['缺前置','已逾期']),true);
 assert.deepEqual(new Set(result.unplaced.map(x=>x.reason)),new Set(['dependency','deadline_or_capacity']));
 assert.deepEqual(session.db,db);
 assert.throws(()=>session.call('review_workday',{day:'2030-02-30'},true));
 db.tasks.push(appointment('全天活动','',1440));
 assert.equal(run(db).call('review_workday',{day},true).longest_free_minutes,0);
}
console.log('PASS butler workload, nested conflicts, priority and deadline rules, booking preview, atomic and partial scheduling, dependencies and protected tasks');
