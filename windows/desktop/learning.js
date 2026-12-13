'use strict';
const HabitLearning=(()=>{
 const W=typeof module!=='undefined'?require('./core.js'):Whale;
 const horizon=28*86400,passive=new Set(['screenGap','inputPause','dayStart','browserVisit','idleReview']),actions=['water','eye','stretch'],labels=['work','course','leisure','meeting'];
 const unique=a=>new Set(a).size;
 const group=(a,key)=>{const m={};for(const x of a)(m[key(x)]??=[]).push(x);return m};
 const median=a=>a.slice().sort((a,b)=>a-b)[Math.floor(a.length/2)];
 const weight=(e,t)=>Math.pow(.5,Math.max(0,t-e.moment.at)/(14*86400));
 const sceneName=s=>({ai:'AI 工具',document:'写作或文献工具',development:'开发工具',browser:'浏览器',player:'播放器',meeting:'会议工具',paper:'纸笔思考'})[s]||'桌前';
 function moment(t,scene){
  const date=new Date(t*1000),block=Math.floor((date.getHours()*60+date.getMinutes())/240);
  return {at:t,day:W.day(date),block,scene};
 }
 const emptyEvidence=()=>({total:0,positives:0,days:0,sameScene:false,rate:.5});
 const usable=e=>e.total>=4&&e.days>=3;
 function evidence(rows,target,sameScene,t){
  let all=0,hits=0,positives=0;
  for(const e of rows){let w=weight(e,t);all+=w;if(e.answer===target){hits+=w;positives++}}
  return {total:rows.length,positives,days:unique(rows.map(e=>e.moment.day)),sameScene,rate:(1+hits)/(2+all)};
 }
 function record(memory,event,resolved){
  memory.events??=[];const m=event.moment;
  if(!m||m.at<(memory.since||0)||m.at>resolved||resolved-m.at>4*3600)return false;
  if(event.topic==='move'||event.topic==='early'){
   const i=memory.events.findIndex(e=>e.topic===event.topic&&e.moment.at===m.at);
   if(i>=0){if(memory.events[i].answer!=='observed'||event.answer!=='completed')return false;memory.events[i]=event;return true}
  }
  if(passive.has(event.topic)){
   if(event.topic==='dayStart'&&memory.events.some(e=>e.topic==='dayStart'&&e.moment.day===m.day))return false;
   const rows=memory.events.filter(e=>e.topic===event.topic&&e.moment.day===m.day&&e.moment.block===m.block&&e.moment.scene===m.scene);
   if(rows.length>=3||rows.some(e=>Math.abs(e.moment.at-m.at)<2))return false;
  }
  if(event.topic==='label'){
   if(!event.app||!labels.includes(event.label))return false;
   memory.events=memory.events.filter(e=>!(e.topic==='label'&&e.app===event.app&&e.moment.day===m.day&&e.moment.block===m.block));
  }else if(actions.includes(event.topic)&&memory.events.some(e=>e.topic===event.topic&&e.answer===event.answer&&Math.abs(e.moment.at-m.at)<15*60))return false;
  memory.events.push(event);memory.events=memory.events.filter(e=>e.moment.at>resolved-horizon).slice(-720);return true;
 }
 function plan(memory,m,app,allowed=actions){
  const t=m.at,recent=(memory.events||[]).filter(e=>e.moment.at>t-horizon&&e.moment.at<=t),band=recent.filter(e=>e.moment.block===m.block);
  const result={records:recent.length,days:unique(recent.map(e=>e.moment.day)),timeRange:W.pad(m.block*4)+':00–'+W.pad((m.block+1)*4)+':00',scene:sceneName(m.scene),
   movement:emptyEvidence(),prepareEarly:false,coolingDown:false,leadSeconds:300,voluntaryDays:0,hasAppLabels:false,earlyFinished:0,earlyDeclined:0,actionEvidence:emptyEvidence(),
   labelVotes:0,labelDays:0,passiveRecords:recent.filter(e=>passive.has(e.topic)).length,screenDays:0,pauseDays:0,startDays:0,browserRoutes:{}};
  const ev=(topic,target)=>{
   const all=band.filter(e=>e.topic===topic&&e.answer!=='rested'),local=evidence(all.filter(e=>e.moment.scene===m.scene),target,true,t);
   return usable(local)?local:evidence(all,target,false,t);
  };
  const daily=(rows,topic,min,tolerance)=>{
   const byDay=group(rows.filter(e=>e.topic===topic&&e.seconds!=null),e=>e.moment.day);
   const values=Object.keys(byDay).sort().reverse().slice(0,7).map(k=>median(byDay[k].map(e=>e.seconds))).sort((a,b)=>a-b);
   if(values.length<min)return [values.length,undefined];
   const middle=median(values),count=values.filter(v=>Math.abs(v-middle)<=tolerance).length;
   return [values.length,count*4>=values.length*3?Math.round(middle/60):undefined];
  };
  [result.screenDays,result.screenMinute]=daily(band,'screenGap',3,6*60);
  [result.pauseDays,result.pauseMinute]=daily(band,'inputPause',4,5*60);
  const local=band.filter(e=>e.moment.scene===m.scene),screen=daily(local,'screenGap',3,6*60),pause=daily(local,'inputPause',4,5*60);
  if(screen[0]>=3)[result.screenDays,result.screenMinute]=screen;
  if(pause[0]>=4)[result.pauseDays,result.pauseMinute]=pause;
  [result.startDays,result.startMinute]=daily(recent,'dayStart',3,35*60);
  for(const [origin,visits] of Object.entries(group(band.filter(e=>e.topic==='browserVisit'),e=>e.moment.scene))){
   const yes=visits.filter(e=>e.answer==='observed'),days=unique(yes.map(e=>e.moment.day)),all=visits.reduce((n,e)=>n+weight(e,t),0),support=yes.reduce((n,e)=>n+weight(e,t),0);
   if(days>=3&&support>=all*.75&&visits.slice().sort((a,b)=>b.moment.at-a.moment.at)[0]?.answer==='observed')result.browserRoutes[origin]=days;
  }
  result.movement=ev('move','declined');
  const early=band.filter(e=>e.topic==='early').sort((a,b)=>a.moment.at-b.moment.at);
  result.earlyFinished=early.filter(e=>e.answer==='completed').length;result.earlyDeclined=early.filter(e=>e.answer==='declined').length;
  const last=early.filter(e=>e.answer!=='rested').slice(-2);
  result.coolingDown=last.length===2&&last.every(e=>e.answer==='declined')&&last.at(-1).moment.at>t-7*86400;
  const byDay=group(band.filter(e=>e.topic==='voluntary'&&e.answer==='completed'&&e.lead!=null),e=>e.moment.day),leads=Object.values(byDay).map(a=>median(a.map(e=>e.lead))).sort((a,b)=>a-b);
  result.voluntaryDays=leads.length;if(leads.length>=3)result.leadSeconds=Math.min(300,Math.max(60,median(leads)));
  result.prepareEarly=(usable(result.movement)&&result.movement.positives>=3&&result.movement.rate>=.58||leads.length>=3)&&!result.coolingDown;
  for(const kind of actions)if(allowed.includes(kind)){
   const candidate=ev(kind,'completed');
   if(usable(candidate)&&candidate.positives>=3&&candidate.rate>=.6&&(!result.action||candidate.rate>result.actionEvidence.rate)){result.action=kind;result.actionEvidence=candidate}
  }
  const votes=band.filter(e=>e.topic==='label'&&e.app===app).sort((a,b)=>a.moment.at-b.moment.at);
  result.hasAppLabels=recent.some(e=>e.topic==='label'&&e.app===app);result.labelDays=unique(votes.map(e=>e.moment.day));
  if(result.labelDays>=3){
   const latest=votes.at(-1).label,matches=votes.filter(e=>e.label===latest),all=votes.reduce((n,e)=>n+weight(e,t),0),support=matches.reduce((n,e)=>n+weight(e,t),0);
   if(matches.length>=3&&support>=all*.75){result.inferredMode=latest;result.labelVotes=matches.length}
  }
  return result;
 }
 function cycle(p,policy){return p.learn!=='自适应'||p.fixedDefaults?.includes('work')||policy.screenMinute==null?p.work:Math.min(p.work,Math.max(Math.max(5,p.work-Math.min(10,Math.floor(p.work/5))),policy.screenMinute))}
 function start(p,policy){const base=W.minute(p.start);return p.learn!=='自适应'||p.fixedDefaults?.includes('start')||policy.startMinute==null?base:Math.min(1439,Math.max(0,Math.min(base+90,Math.max(base-90,Math.floor((policy.startMinute+2)/5)*5))))}
 class ResearchFlow{
  constructor(){this.current=null;this.started=0;this.recent=[];this.related=false;this.disconnected=null}
  update(input,t){
   const roles=['document','literature','simulation','coding','browser','ai'],role=input.role;
   if(!input.enabled||input.video||input.audio||input.idle>=90||!roles.includes(role)){Object.assign(this,new ResearchFlow());return false}
   if(input.transitions>1||this.current&&input.transitions>0&&(t-this.started<4||this.current===role)){this.recent=[];this.disconnected=t;this.started=t}
   if(this.current!==role){if(this.current&&t-this.started>=4)this.recent.push({role:this.current,left:t});this.current=role;this.started=t}
   this.recent=this.recent.filter(x=>t-x.left<=120);
   if(this.recent.length<2||this.disconnected!=null&&t-this.disconnected<25||role==='browser'&&t-this.started>45){this.related=false;return false}
   const active=new Set(this.recent.map(x=>x.role).concat(role)),reference=active.has('literature')||active.has('simulation'),writing=active.has('document')||active.has('coding');
   this.related=(reference&&(writing||active.has('ai'))||writing&&active.size>=3&&(input.planned||reference))&&(role!=='browser'||writing||input.planned);
   return this.related;
  }
 }
 return {horizon,record,plan,moment,evidence,cycle,start,ResearchFlow};
})();
if(typeof module!=='undefined')module.exports=HabitLearning;
