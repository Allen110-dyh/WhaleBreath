'use strict';
const CrossPlatform=(()=>{
 const domainIDs=['research','body','selfCare','joy','horizon'];
 const clamp=(v,a,b)=>Math.max(a,Math.min(b,v));
 function credit(domain,records,rules={}){
  const {movement=3,careKinds=2,waterGoal=8,researchMinutes=25}=rules;
  if(!records.length)return 0;
  const source=s=>records.filter(r=>r.source===s),sum=rows=>rows.reduce((n,r)=>n+(r.count??1),0);
  if(domain==='research'){
   if(records.some(r=>r.source==='task'||r.source==='habit'))return 1;
   return Math.min(1,.5*source('step').length+Math.min(.5,.5*source('studyFocus').reduce((n,r)=>n+(r.minutes||0),0)/Math.max(1,researchMinutes)));
  }
  if(domain==='horizon'){
   if(records.some(r=>r.source==='task'||r.source==='habit'))return 1;
   return Math.min(1,.5*source('step').length+.25*Math.min(2,sum(source('article'))));
  }
  if(domain==='joy'){
   if(records.some(r=>r.source!=='step'&&!['smile','breathing','confirmedRest'].includes(r.key)))return 1;
   return Math.min(1,.5*sum(records));
  }
  if(domain==='body'){
   if(records.some(r=>r.source!=='movement'&&r.source!=='step'&&!['move','stretch','posture'].includes(r.key)))return 1;
   return Math.min(1,.5*source('step').length+sum(records.filter(r=>r.source!=='step'))/Math.max(1,movement));
  }
  if(domain==='selfCare'){
   const water=sum(records.filter(r=>r.key==='water'));
   const kinds=new Set(records.filter(r=>r.key!=='water').map(r=>['skinAM','skinPM'].includes(r.key)?'skin':['eye','sleep'].includes(r.key)?r.key:'other'));
   return Math.min(1,(kinds.size+Math.min(1,water/Math.max(1,waterGoal)))/Math.max(1,careKinds));
  }
  throw Error('未知生活分域');
 }
 function group(kind,fallback='selfCare'){
  if(['move','stretch','posture','exercise','sport'].includes(kind))return 'body';
  if(['smile','breathing','breath','rest','confirmedRest'].includes(kind))return 'joy';
  if(['water','eye','face','skinAM','skinPM','meds','sleep'].includes(kind))return 'selfCare';
  if(['read','news'].includes(kind))return 'horizon';
  if(['progress','researchFocus'].includes(kind))return 'research';
  return fallback;
 }
 function habitKey(title){
  const labels={water:'喝水',eye:'远眺',stretch:'拉伸',smile:'微笑',move:'起身活动',skinAM:'晨间护肤',skinPM:'晚间护肤',meds:'服药或补剂',sleep:'睡眠目标'};
  let found=Object.keys(labels).find(k=>labels[k]===title);
  if(found)return found;
  const groups={water:['喝水','补水','喝了一杯','喝了水'],eye:['远眺','远望'],stretch:['拉伸','伸展'],smile:['微笑'],move:['散步','走路','起身活动','健身','跑步','步行']};
  found=Object.keys(groups).find(k=>groups[k].some(s=>title.includes(s)));
  if(found==='move'&&/散步|走路|步行|跑步|健身|慢跑|快走/.test(title))return 'exercise';
  return found||(/护肤/.test(title)?'skinAM':/体态检查/.test(title)?'posture':null);
 }
 function normalRecords(db,date,W){
  const rows=Array.from({length:5},()=>[]);
  const add=(domain,r)=>rows[domainIDs.indexOf(domain)]?.push(r);
  for(const t of db.tasks){
   const index=t.domain??0,key=habitKey(t.title),domain=group(key,domainIDs[index]);
   if(['reminder','routine'].includes(t.kind)||key==='meds'||t.kind==='event'&&['research','horizon'].includes(domain))continue;
   const completions=t.completions?Object.values(t.completions):(t.done||[]);
   if(completions.includes(date))add(domain,{source:'task',title:t.title,key,count:1});
   for(const step of t.steps||[])if(step.date===date)add(domain,{source:'step',title:step.title,key:step.id||step.title,count:1});
  }
  const unique=new Set();
  for(const log of db.logs.filter(x=>x.date===date)){
   if(['switch','screen','skip','focus','inferredPause'].includes(log.kind))continue;
   const key=({face:'skinAM',breath:'breathing',rest:'confirmedRest',sport:'exercise'})[log.kind]||(log.kind==='manual'?habitKey(log.title||'')||log.kind:log.kind);
   if(key==='meds')continue;
   let domain=group(key,log.domain!=null?domainIDs[log.domain]:group(log.kind));
   let source=key==='researchFocus'?'studyFocus':key==='news'?'article':['move','stretch','posture'].includes(key)?'movement':'habit';
   if(log.kind==='researchFocus')domain='research';
   let count=log.qty??1;
   if(source==='movement'){
    const stamp=log.at||log.id;
    if(stamp){const uid=key+'|'+stamp;if(unique.has(uid))continue;unique.add(uid)}
   }
   add(domain,{source,key,title:log.title||log.kind,count,minutes:log.kind==='researchFocus'?count:log.minutes});
  }
  for(const n of db.notes.filter(x=>x.date===date&&['日记','微日记'].includes(x.kind)))add('joy',{source:'habit',title:n.text,key:n.id,count:1});
  return rows;
 }
 function weekProgress(db,today,W){
  const start=W.monday(today),plan=Array.from({length:5},()=>Array(7).fill(false)),records=[],matrix=Array.from({length:5},()=>[]);
  for(let j=0;j<7;j++){
   const day=W.shift(start,j),r=day>today?Array.from({length:5},()=>[]):normalRecords(db,day,W);records.push(r);
   db.tasks.filter(t=>W.occurs(t,day)&&!W.completed(t,day)).forEach(t=>plan[t.domain??0][j]=true);
   domainIDs.forEach((domain,i)=>matrix[i][j]=credit(domain,r[i],{movement:db.prefs.move,careKinds:db.prefs.careKinds,waterGoal:db.prefs.water,researchMinutes:db.prefs.focus||25}));
  }
  const scores=matrix.map((r,i)=>db.prefs.goals[i]?Math.min(20,20*r.reduce((a,b)=>a+b,0)/db.prefs.goals[i]):0);
  return {scores,plan,matrix,records,total:scores.reduce((a,b)=>a+b,0),cap:db.prefs.goals.filter(Boolean).length*20};
 }
 function fold(periods,busy,enabled=true){
  if(!enabled)return [];
  let ranges=[];
  for(const [a,b] of periods){
   if(a<0||a>=1440||b<0||b>1440||a===b)continue;
   ranges.push(...(a<b?[[a,b]]:[[0,b],[a,1440]]).filter(([s,e])=>s<e));
  }
  ranges.sort((a,b)=>a[0]-b[0]);
  let merged=[];
  for(const r of ranges){let tail=merged.at(-1);if(tail&&tail[1]>=r[0])tail[1]=Math.max(tail[1],r[1]);else merged.push([...r])}
  for(const [s,e] of busy)merged=merged.flatMap(([a,b])=>e<=a||s>=b?[[a,b]]:[[a,Math.min(b,s)],[Math.max(a,e),b]].filter(([x,y])=>x<y));
  return merged;
 }
 function setting(p,key,value,mode='set'){
  const bounds={volume:[0,100],cueVolume:[0,100],catVolume:[0,100],speed:[.65,1.7],pauseSeconds:[1,10],focus:[1,180],pause:[1,30],work:[5,180],rest:[1,20],water:[1,20],exercise:[5,240]};
  if(bounds[key]){
   let v=Number(value);if(mode==='add')v=Number(p[key])+v;
   if(!Number.isFinite(v)||v<bounds[key][0]||v>bounds[key][1])throw Error('设置值超出范围');
   return v;
  }
  return value;
 }

 function overview(db,now,W){
  const day=W.day(now),min=now.getHours()*60+now.getMinutes(),items=W.on(db,day);
  const finished=items.filter(t=>W.completed(t,day)),open=items.filter(t=>!W.completed(t,day));
  const pool=db.tasks.filter(t=>!t.date&&!t.done?.length),order=(a,b)=>+!!b.star-+!!a.star+(a.priority||2)-(b.priority||2)||((a.date||'9999')+(a.time||'')).localeCompare((b.date||'9999')+(b.time||''));
  const active=open.filter(t=>t.time&&W.minute(t.time)<=min&&W.minute(t.time)+t.minutes>min);
  const future=open.filter(t=>t.time&&W.minute(t.time)>min),any=open.filter(t=>!t.time),past=open.filter(t=>t.time&&W.minute(t.time)+t.minutes<=min);
  const priority=any.concat(pool).filter(t=>t.star||t.priority===1).sort(order)[0],soon=future[0]&&W.minute(future[0].time)-min<=60;
  const lead=active[0]||(soon?future[0]:priority)||future[0]||any[0]||past.at(-1)||pool.sort(order)[0];
  const rows=active.concat(future,any,past.reverse(),pool.sort(order)).filter(t=>t!==lead);
  const kind=!lead?finished.length?'complete':'empty':!lead.date?'unscheduled':!lead.time?'today':active.includes(lead)?'current':future.includes(lead)?'upcoming':'check';
  return {lead,rows,kind,finished,remaining:open.length,unplaced:pool.length,phase:({current:'进行中',upcoming:'下一项',today:'今天',unscheduled:'未排期',check:'时间已过 · 待核对',complete:'今天的安排已完成',empty:'今日计划'})[kind]};
 }
 return {habitKey,overview,domainIDs,credit,group,normalRecords,weekProgress,fold,setting,clamp};
})();
if(typeof module!=='undefined')module.exports=CrossPlatform;
