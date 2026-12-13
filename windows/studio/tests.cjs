'use strict'
const assert=require('node:assert/strict')
const Whale=require('../desktop/core.js')
global.Whale=Whale
const agent=require('../desktop/assistant.js')
const now=new Date(2030,0,2,13,0),today=Whale.day(now)
const input={Work:60,Rest:7,ProtectedKey:'opaque',Entries:[{Title:'看展览',Kind:'待办',When:'2030-01-04 12:00'},{Title:'读书',Kind:'待办',When:'20:00',Daily:true},{Title:'课程结束',Kind:'倒数日',When:'2030-02-05'},{Title:'相册',Kind:'目标',When:''}],Days:{'2030-01-02':{Water:3}}}
const db=Whale.model(input,today)
assert.equal(db.prefs.work,60);assert.equal(db.tasks.length,2);assert.equal(db.projects.length,1);assert.equal(db.dates.length,1);assert.equal(JSON.stringify(db).includes('opaque'),false)
assert.equal(Whale.on(db,'2030-02-02').length,1)
assert.equal(Whale.on(db,'2030-01-04').length,2)
db.tasks.push({id:'x',date:today,time:'23:40',minutes:90,repeat:'单次',title:'整理样本'})
const axis=Whale.axis(db,[today,'2030-01-03'],60)
assert.equal(axis.y(70),70);assert(axis.y(480)<130)
assert.equal(Whale.ranges(db,'2030-01-03')[0][1],70)
for(const [s,t] of [['明天下午两点到三点整理样本','14:00'],['整理样本移到明天下午四点','16:00'],['改到下午五点','17:00']]){
 const res=agent.local(s,db,['x'],now);assert.equal(res.actions[0].time,t)
}
assert.equal(agent.local('把整理样本取消',db,[],now).actions[0].op,'delete')
assert(!agent.local('先别删除整理样本',db,[],now).actions)
assert.equal(agent.local('换成松针主题',db,[],now).actions[0].value,1)
assert.equal(Whale.countdown(db.dates[0],today).n,34)
assert.deepEqual(Whale.goalLines('2030年3月交稿；2030年1月校验，校验完成后拍照'),['2030年1月校验','校验完成后拍照','2030年3月交稿'])
db.logs.push({date:today,kind:'sport',minutes:30},{date:today,kind:'sport',minutes:5})
assert.equal(Whale.progress(db,today).matrix[1][2],1)
db.prefs.goals[1]=0;assert.equal(Whale.progress(db,today).cap,80)
db.tasks.push({title:'草稿',id:'z',minutes:60,date:''})
assert.equal(Whale.schedule(db,'2030-01-04')[0].time,'09:30')
console.log('PASS migration, date exceptions, schedule and context, health limits and preferences')

const pair=agent.local('明天九点整理照片，十点散步，帮我加入待办',db,[],now).actions
assert.equal(pair.length,2)
assert.equal(pair[0].date,pair[1].date)
assert.equal(agent.local('往后推半个小时',db,['x'],now).actions[0].time,'00:10')
assert.equal(agent.local('往后推半个小时',db,['x'],now).actions[0].date,'2030-01-03')
assert.equal(agent.local('音量调到百分之二十',db,[],now).actions[0].value,20)
assert.equal(agent.local('今晚八点到明天早上八点值班',db,[],now).actions[0].minutes,720)
console.log('PASS compound utterances, relative edits, midnight rollover and voice settings')
