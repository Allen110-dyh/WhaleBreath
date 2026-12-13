'use strict';
const DesktopAutomation=(()=>{
 const W=typeof module!=='undefined'?require('./core.js'):Whale;
 const A=typeof module!=='undefined'?require('./tools.js'):DesktopAgent;
 function schedule(db,start,after=0,limit=3,span=3,onlyID){
  const p=db.prefs,result=[],durations=db.durationSamples||{};
  const done=t=>t.repeat==='单次'?!!t.done?.length:W.completed(t,start);
  let todo=db.tasks.filter(t=>(!t.date||t.auto&&t.date<start)&&!t.fixed&&!t.locked&&!done(t)&&t.repeat==='单次'&&(!onlyID||t.id===onlyID));
  todo.sort((a,b)=>+!!b.star-+!!a.star+(a.priority||2)-(b.priority||2)||(a.deadline||'9999').localeCompare(b.deadline||'9999'));
  const pending=todo.slice(),ordered=[];
  while(pending.length){const i=pending.findIndex(t=>!t.dependsOn||!pending.some(p=>p.id===t.dependsOn));if(i<0)break;ordered.push(pending.splice(i,1)[0])}
  todo=ordered;
  for(let day=0;day<span&&result.length<limit;day++){
   const date=W.shift(start,day),busy=W.ranges(db,date).filter(([, ,t])=>!todo.includes(t)).map(([a,b])=>[a,b]);
   let end=W.minute(p.sleep);if(end<=W.minute(p.start))end=1440;
   for(const t of todo){
    if(result.length>=limit||result.some(x=>x.id===t.id))continue;
    const parent=t.dependsOn&&db.tasks.find(x=>x.id===t.dependsOn),placed=parent&&(result.find(x=>x.id===parent.id)||(parent.date&&parent.time?parent:null));
    if(parent&&!done(parent)&&!placed)continue;
    const domain=A.object(t).domain,boundary=domain==='research'?A.boundary(db):0;
    let lo=Math.max(W.minute(p.start),day?0:after,boundary);
    if(t.notBefore){if(t.notBefore.slice(0,10)>date)continue;if(t.notBefore.slice(0,10)===date)lo=Math.max(lo,W.minute(t.notBefore.slice(11)))}
    if(t.deadline&&t.deadline.slice(0,10)<date)continue;
    if(placed){if(placed.date>date)continue;if(placed.date===date)lo=Math.max(lo,W.minute(placed.time)+placed.minutes)}
    let minutes=t.minutes||60;
    if(!p.ignoreDurations&&p.learn==='自适应'&&durations[t.domain]?.length>=3){const a=durations[t.domain].slice().sort((a,b)=>a-b);minutes=Math.max(5,Math.min(240,Math.round(a[Math.floor(a.length/2)]/5)*5))}
    let hi=end;if(t.deadline?.slice(0,10)===date&&t.deadline.slice(11))hi=Math.min(hi,W.minute(t.deadline.slice(11)));
    const candidates=[];
    for(let m=Math.ceil(lo/5)*5;m+minutes<=hi;m+=5){
     if(busy.some(([a,b])=>m<b+5&&m+minutes+5>a))continue;
     let score=0;
     if(p.learn==='自适应'&&!p.ignoreTimePattern)score=db.patterns[t.domain+'-'+Math.floor(m/60)]||0;
     if(t.domain===0&&p.preferredHour>=0)score+=Math.max(0,8-Math.abs(m/60-p.preferredHour)*2);
     candidates.push({m,score});
    }
    candidates.sort((a,b)=>b.score-a.score||a.m-b.m);if(!candidates.length)continue;
    const time=W.hh(candidates[0].m),before={date:t.date,time:t.time,minutes:t.minutes,auto:t.auto||false};
    result.push({id:t.id,title:t.title,date,time,minutes,before,reason:!t.date?'根据空档安排未排期待办':'顺延尚未开始的自动安排'});
    busy.push([W.minute(time),W.minute(time)+minutes]);
   }
  }
  return result;
 }
 function routines(db,now=new Date()){
  const p=db.prefs,today=W.day(now),skin=p.skinCycle?.length?p.skinCycle:['清洁、保湿','修护','清洁、保湿','修护'];
  const index=((W.days(p.skinAnchor||today,today)%skin.length)+skin.length)%skin.length;
  const all=[
   {id:'skin-am',purpose:'skinMorning',title:'晨间护理',time:p.skinMorningAt||p.wake,enabled:p.skinMorning,prompt:p.skinMorningText||'按晨间护理清单走一遍。'},
   {id:'skin-pm',purpose:'skinEvening',title:'晚间护理',time:p.skinEveningAt||W.hh((W.minute(p.sleep)-30+1440)%1440),enabled:p.skinEvening,prompt:p.skinTonight?.date===today?p.skinTonight.text:skin[index]},
   {id:'wake',purpose:'wake',title:'起床',time:p.wake,enabled:p.wakeAlarm,prompt:'起床后先看看今天的第一件事。'}
  ];
  for(const r of db.routines||[]){const i=all.findIndex(x=>x.purpose===r.purpose);if(i>=0)all[i]={...all[i],...r};else all.push(r)}
  return all;
 }
 function dueRoutines(db,now){
  const today=W.day(now),minute=now.getHours()*60+now.getMinutes();
  return routines(db,now).filter(r=>r.enabled&&r.time&&minute>=W.minute(r.time)&&minute<W.minute(r.time)+10&&
   (!r.weekdays?.length||r.weekdays.includes(now.getDay()))&&(!r.date||r.date<=today)&&
   !db.reminded['routine'+r.id+today]&&!['morningBrief','eveningBrief','middayBrief'].includes(r.purpose));
 }
 return {schedule,routines,dueRoutines};
})();
if(typeof module!=='undefined')module.exports=DesktopAutomation;
