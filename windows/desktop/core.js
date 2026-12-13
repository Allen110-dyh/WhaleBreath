'use strict';
// Works on local civil dates. Recurring entries keep a completion and exception ledger.
const Whale=(()=>{
const DesktopRules=typeof module!=='undefined'?require('./rules.js'):CrossPlatform;
const pad=n=>String(n).padStart(2,'0')
const day=d=>d.getFullYear()+'-'+pad(d.getMonth()+1)+'-'+pad(d.getDate())
const date=s=>new Date(s+'T12:00:00')
const shift=(s,n)=>{let d=date(s);d.setDate(d.getDate()+n);return day(d)}
const days=(a,b)=>Math.round((date(b)-date(a))/86400000)
const monday=s=>shift(s,-((date(s).getDay()+6)%7))
const hh=m=>pad(Math.floor(m/60)%24)+':'+pad(m%60)
const minute=s=>Number(s.slice(0,2))*60+Number(s.slice(3,5))
const uid=()=>Array.from(crypto.getRandomValues(new Uint8Array(16)),b=>b.toString(16).padStart(2,'0')).join('')
const domains=['科研推进','起身与运动','日常自护','休息与放松','阅读与学习']
const cats=['糯米','松针','墨玉','跳豆','栗子','鲸娘']
const colors=['#23639f','#307854','#827568','#7752ab','#aa690f','#7a8690']
const names={water:'喝水',eye:'远眺',move:'起身活动',stretch:'颈肩拉伸',face:'护肤',smile:'微笑',posture:'坐姿调整',breath:'呼吸练习',rest:'确认休息',sport:'运动',read:'阅读',progress:'科研成果',joy:'放松',news:'阅读资讯'}
const themes=['墨笺','青松','星河','莓果','暮橙','晴海']
const defaults={theme:5,dark:'跟随系统',motion:true,pet:'常驻',petSize:100,petSound:true,catVolume:30,work:50,rest:2,away:6,grace:10,autoReset:true,autoReturn:true,focus:25,pause:5,noise:'安静',wake:'08:30',start:'09:30',sleep:'23:45',water:8,move:3,exercise:30,careKinds:2,goals:[3,3,3,3,3],care:'智能合并',intervals:{water:90,eye:20,move:60,stretch:65,face:720,smile:150,posture:45,breath:150},breakMode:'主题动画',chime:true,careSpeak:false,speak:true,reply:false,automaticVoice:true,pauseSeconds:3.5,voice:'Serena · 轻柔女声',briefVoice:'跟随对话',engine:'微软 Edge',volume:55,speed:1.15,city:'',am:'09:30',pm:'00:00',noon:'12:30',morning:true,evening:true,midday:false,news:false,topics:['AI','科技','财经'],readLimit:3,watch:false,activity:false,retain:90,exclude:[],rules:{},mode:'自动',attention:true,sensitivity:5,learn:'自适应',autoPlan:false,execution:'自动执行',share:false,provider:'OpenAI',model:'',endpoint:'',region:'eastasia',recordKey:'Ctrl+Shift+R',paletteKey:'Ctrl+Shift+K',fold:true,folds:[['00:00','08:00']],overlay:'叠加显示',quietTo:0,quietEnabled:true,quietStart:'00:00',quietEnd:'09:00',language:'zh',customHabits:[],briefOrder:['日程','待办','天气','倒数日','资讯'],sources:[]}
function model(old={},today=day(new Date())){
 const db={version:3,prefs:structuredClone(defaults),tasks:[],projects:[],dates:[],logs:[],notes:[],library:[],chats:[],usage:[],news:[],reminded:{},patterns:{},routines:[],memory:[],nudges:[],briefHistory:[],interests:[],plans:[],newsRead:[],autoHistory:[],habitMemory:{events:[]},learnedProfile:null,durationSamples:{},taskMinutes:{}}
 if(old.version===3){
  Object.assign(db,old)
  db.prefs={...structuredClone(defaults),...old.prefs,intervals:{...defaults.intervals,...old.prefs.intervals}}
  return db
 }
 if(old.Work)Object.assign(db.prefs,{work:old.Work,rest:old.Rest,chime:!!old.Voice,model:old.Model||'',provider:old.Provider||'OpenAI',breakMode:old.DisableYarn?'普通提醒':'主题动画'})
 for(const e of old.Entries||[]){
  const base={id:uid(),title:e.Title}
  if(e.Kind==='倒数日'){db.dates.push({...base,date:e.When});continue}
  if(e.Kind==='目标'){db.projects.push({...base,goals:e.When?e.When+' '+e.Title:e.Title,records:[],archived:!!e.Done});continue}
  let [d,t]=(e.When||'').split(' ');if(e.Daily){t=d;d=today}
  db.tasks.push({...base,date:d,time:t||'',minutes:60,domain:classify(e.Title),repeat:e.Daily?'每天':'单次',done:e.Done?[e.Daily?e.Last:d||today]:[],steps:[],skip:[],alert:!!e.When,legacyLast:e.Last})
 }
 for(let [d,v] of Object.entries(old.Days||{})){
  for(let [k,q] of Object.entries({water:v.Water,rest:v.Breaks,skip:v.Skips,screen:v.Minutes})){
   if(q>0) db.logs.push({id:uid(),date:d,kind:k,qty:q})
  }
 }
 return db
}
function classify(t){
 const groups=[
  [2,['护肤','洗漱','拉伸','喝水','补水','杂事','防晒','家务','还款','交费','呼吸','睡前','维生素']],
  [1,['健身','跑步','打球','羽毛球','游泳','运动','训练','散步','瑜伽','体态']],
  [3,['观展','聚餐','娱乐','刷视频','看视频','游戏','电影','散心','哔哩哔哩']],
  [4,['跨界','阅读','知识','学习','练英语','英语','历史','读书']],
  [0,['科研','论文','仿真','写作','组会','会议','开会','报告','实验','投稿','返修','工作','研究']]
 ];
 return groups.find(([,words])=>words.some(x=>t.toLowerCase().includes(x.toLowerCase())))?.[0]??2;
}
function occurs(t,d){
 if(!t.date||d<t.date||t.skip?.includes(d)||t.until&&d>t.until)return false
 if(t.date===d)return true
 const a=date(t.date),b=date(d),w=b.getDay()
 switch(t.repeat){
 case '每天':return true
 case '工作日':return w>0&&w<6
 case '周末':return !w||w===6
 case '每周':return a.getDay()===w
 case '每月':return a.getDate()===b.getDate()
 case '每年':return d.slice(5)===t.date.slice(5)
 case '自定义':return !!t.weekdays?.includes(w)
 default:return false}
}
const completed=(t,d)=>t.repeat&&t.repeat!=='单次'?t.done?.includes(d):!!t.done?.length
const on=(db,d)=>db.tasks.filter(t=>occurs(t,d)).sort((a,b)=>(a.time||'00:00').localeCompare(b.time||'00:00')||a.priority-b.priority)
function ranges(db,d,skipID){
 const a=[]
 for(let offset of [-1,0]){
  for(let t of on(db,shift(d,offset))){
   if(t.id===skipID)continue
   let s=(t.time?minute(t.time):0)+1440*offset,e=s+(t.time?t.minutes:1440)
   if(e>0)a.push([Math.max(0,s),Math.min(1440,e),t])
  }
 }
 return a.sort((a,b)=>a[0]-b[0])
}
function axis(db,dates,pointsPerHour=112){
 const busy=[];
 for(const d of dates){
  for(const [a,b,t] of ranges(db,d))if(t.time)busy.push([a,b]);
  if(db.prefs.activity&&db.prefs.overlay!=='仅计划')for(const row of db.usage)if(row.date===d)busy.push([row.start,row.end]);
 }
 busy.push(...(db.prefs.expandedFolds||[]));
 const gaps=DesktopRules.fold(db.prefs.folds.map(([a,b])=>[minute(a),minute(b)]),busy,db.prefs.fold);
 const scale=Math.max(30,pointsPerHour)/60,bands=[];let savings=0;
 for(const [a,b] of gaps){const original=(b-a)*scale,h=Math.min(28,original*.56);bands.push({a,b,y:a*scale-savings,h,saving:original-h});savings+=original-h}
 const y=m=>{
  let offset=0;
  for(const band of bands){if(m<=band.a)break;if(m<band.b)return band.y+(m-band.a)/(band.b-band.a)*band.h;offset+=band.saving}
  return m*scale-offset;
 };
 const from=p=>{
  let offset=0;
  for(const b of bands){if(p<b.y)break;if(p<b.y+b.h)return null;offset+=b.saving}
  return Math.min(1440,(p+offset)/scale);
 };
 return {y,from,gaps,bands,height:1440*scale-savings,pointsPerHour};
}
function goalRows(s=''){return (typeof module!=='undefined'?require('./goals.js'):GoalLines).rows(s)}
function goalLines(s=''){return goalRows(s).map(x=>x.raw)}
function countdown(row,today){
 let dt=row.date
 if(row.yearly){dt=today.slice(0,4)+dt.slice(4);if(dt<today)dt=String(+today.slice(0,4)+1)+dt.slice(4)}
 return row.monthOnly?{n:(+dt.slice(0,4)- +today.slice(0,4))*12+ +dt.slice(5,7)- +today.slice(5,7),unit:'个月'}:{n:days(today,dt),unit:'天'}
}
function schedule(db,today,from=0,maxTasks=8,span=3){
 let result=[],p=db.prefs
 const todo=db.tasks.filter(t=>!t.date&&!t.fixed&&!completed(t,today)).sort((a,b)=>(a.priority||2)-(b.priority||2))
 for(let n=0;n<span&&result.length<maxTasks;n++){
  const d=shift(today,n)
  const begin=Math.ceil(Math.max(minute(p.start),n?0:from)/5)*5,end=minute(p.sleep)||1440
  const free=ranges(db,d).map(v=>v.slice(0,2))
  for(let t of todo){
   if(result.length>=maxTasks||result.some(x=>x.id===t.id))continue
   const options=[]
   for(let m=begin;m+t.minutes<=end;m+=5){
    if(free.some(([a,b])=>m<b+5&&m+t.minutes+5>a))continue
    const score=p.learn==='自适应'?(db.patterns[t.domain+'-'+Math.floor(m/60)]||0):0
    options.push([m,score])
   }
   if(!options.length)continue
   const m=options.sort((a,b)=>b[1]-a[1]||a[0]-b[0])[0][0]
   result.push({id:t.id,title:t.title,date:d,time:hh(m),minutes:t.minutes});free.push([m,m+t.minutes])
  }
 }
 return result
}
function progress(db,today){return DesktopRules.weekProgress(db,today,{monday,shift,completed,occurs})}

function spans(rows,d){
 // Smooth brief app switches into 5-minute majority buckets; never bridge unobserved gaps.
 const bins=new Map()
 for(let a of rows)if(a.date===d)for(let i=a.start;i<a.end;i++){
  const n=Math.floor(i/5),q=bins.get(n)||{}
  q[a.category]=(q[a.category]||0)+1;bins.set(n,q)
 }
 const result=[]
 for(let i of [...bins.keys()].sort((a,b)=>a-b)){
  const best=Object.entries(bins.get(i)).sort((a,b)=>b[1]-a[1])[0][0]
  const previous=result.at(-1)
  if(previous?.category===best&&previous.end===i*5)previous.end+=5
  else result.push({start:i*5,end:i*5+5,category:best})
 }
 return result
}
function summary(db,evening,now=new Date()){
 const p=db.prefs,today=day(now),ref=evening&&now.getHours()<9?shift(today,-1):today,d=evening?shift(ref,1):ref
 let parts={}
 const due=on(db,ref),done=due.filter(t=>completed(t,ref))
 const logs=db.logs.filter(x=>x.date===ref)
 parts['回顾']='已完成 '+done.length+' / '+due.length+' 项。'+(done.length?'完成了'+done.slice(0,2).map(x=>x.title).join('、')+'。':'')+'喝水 '+logs.filter(x=>x.kind==='water').reduce((a,x)=>a+(x.qty||1),0)+' 杯，运动 '+logs.filter(x=>x.kind==='sport').reduce((a,x)=>a+(x.minutes||0),0)+' 分钟。'
 const plan=on(db,d).filter(t=>!completed(t,d))
 parts['日程']=(d===today?'今天':'明天')+(plan.length?plan.slice(0,4).map(t=>(t.time||'全天')+' '+t.title).join('，')+'。':'暂时没有固定安排。')
 const next=db.tasks.filter(t=>!t.date&&!completed(t,d)).sort((a,b)=>a.priority-b.priority)[0]
 if(next)parts['待办']='未排期重点，'+next.title+'。'
 const closest=db.dates.map(x=>({...x,...countdown(x,d)})).filter(x=>x.n>=0).sort((a,b)=>a.n-b.n)[0]
 if(closest)parts['倒数日']=closest.title+(closest.n?'还有 '+closest.n+closest.unit:'就在今天')+'。'
 if(db.weather?.day===today)parts['天气']=db.weather.text
 if(evening)parts['下一步']=db.notes.find(x=>x.date===ref&&x.kind==='日记')?.text||'睡前写下明天第一步。'
 if(p.news&&!evening)parts['资讯']=db.news.filter(x=>!db.newsRead.includes(x.url)).slice(0,p.readLimit).map(x=>x.title+'。').join('')
 return (evening?['回顾','日程','待办','天气','下一步']:p.briefOrder).map(k=>parts[k]).filter(Boolean)
}
function quiet(p,at=new Date()){
 if(p.quietEnabled===false)return false;
 const a=minute(p.quietStart||'00:00'),b=minute(p.quietEnd||'09:00'),m=at.getHours()*60+at.getMinutes();
 return a===b|| (a<b ? m>=a&&m<b:m>=a||m<b);
}
function muteUntil(p,at=new Date()){
 const m=minute(p.quietEnd||'09:00'),end=new Date(at);end.setHours(Math.floor(m/60),m%60,0,0);
 if(end<=at)end.setDate(end.getDate()+1);
 return +end;
}
return {quiet,muteUntil,defaults,model,uid,pad,hh,minute,day,date,days,shift,monday,domains,names,cats,themes,colors,classify,occurs,completed,on,ranges,axis,goalRows,goalLines,countdown,schedule,progress,spans,summary}
})()
if(typeof module!=='undefined')module.exports=Whale
