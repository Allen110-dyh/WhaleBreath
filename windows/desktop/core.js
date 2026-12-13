'use strict';
// Works on local civil dates. Recurring entries keep a completion and exception ledger.
const Whale=(()=>{
const pad=n=>String(n).padStart(2,'0')
const day=d=>d.getFullYear()+'-'+pad(d.getMonth()+1)+'-'+pad(d.getDate())
const date=s=>new Date(s+'T12:00:00')
const shift=(s,n)=>{let d=date(s);d.setDate(d.getDate()+n);return day(d)}
const days=(a,b)=>Math.round((date(b)-date(a))/86400000)
const monday=s=>shift(s,-((date(s).getDay()+6)%7))
const hh=m=>pad(Math.floor(m/60)%24)+':'+pad(m%60)
const minute=s=>Number(s.slice(0,2))*60+Number(s.slice(3,5))
const uid=()=>Array.from(crypto.getRandomValues(new Uint8Array(16)),b=>b.toString(16).padStart(2,'0')).join('')
const domains=['科研推进','体能活动','日常自护','休息放松','阅读学习']
const cats=['糯米','松针','墨玉','跳豆','栗子','晴海']
const colors=['#b17139','#28775f','#625ac0','#b94670','#c85627','#087eaf']
const names={water:'喝水',eye:'远眺',move:'起身活动',stretch:'颈肩拉伸',face:'护肤',smile:'微笑',posture:'坐姿调整',breath:'呼吸练习',rest:'确认休息',sport:'运动',read:'阅读',progress:'科研成果',joy:'放松',news:'阅读资讯'}
const themes=['墨笺','青松','星河','莓果','暮橙','晴海']
const defaults={theme:1,dark:'跟随系统',motion:true,pet:'常驻',petSize:100,petSound:true,catVolume:30,work:50,rest:5,away:6,grace:10,autoReset:true,autoReturn:true,focus:25,pause:5,noise:'安静',wake:'08:30',start:'09:30',sleep:'23:45',water:8,move:3,exercise:30,careKinds:2,goals:[3,3,3,3,3],care:'智能合并',intervals:{water:90,eye:20,move:60,stretch:60,face:720,smile:120,posture:45,breath:150},breakMode:'主题动画',chime:false,careSpeak:false,speak:false,reply:false,automaticVoice:false,pauseSeconds:4,voice:'系统默认',briefVoice:'跟随对话',engine:'系统语音',volume:65,speed:1,city:'',am:'09:30',pm:'00:00',noon:'12:30',morning:true,evening:true,midday:false,news:false,topics:['AI','科技','财经'],readLimit:3,watch:false,activity:false,retain:90,exclude:[],rules:{},mode:'自动',attention:true,sensitivity:5,learn:'自适应',autoPlan:false,execution:'自动执行',share:false,provider:'OpenAI',model:'',endpoint:'',region:'eastasia',recordKey:'Ctrl+Shift+R',paletteKey:'Ctrl+Shift+K',fold:true,folds:[['00:00','08:00']],overlay:'叠加显示',quietTo:0,customHabits:[],briefOrder:['日程','待办','天气','倒数日','资讯'],sources:[]}
function model(old={},today=day(new Date())){
 const db={version:3,prefs:structuredClone(defaults),tasks:[],projects:[],dates:[],logs:[],notes:[],library:[],chats:[],usage:[],news:[],reminded:{},patterns:{},routines:[],plans:[],newsRead:[],autoHistory:[]}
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
 if(/锻炼|训练|健身|跑步|骑行|散步|游泳|球|运动|瑜伽/.test(t))return 1
 if(/水|护肤|洗|吃|护眼|看医生|复诊|收拾|打扫|取快递/.test(t))return 2
 if(/休息|玩|电影|音乐|约会|睡|聚餐|旅行|游戏/.test(t))return 3
 if(/读|文献|学习|看书|课程|资料|新闻/.test(t))return 4
 return 0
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
function axis(db,dates){
 const covered=Array(1440).fill(false)
 if(db.prefs.fold)for(let [a,b] of db.prefs.folds){
  let x=minute(a),y=minute(b)
  if(x>y){covered.fill(true,x);covered.fill(true,0,y)}
  else covered.fill(true,x,y)
 }
 for(let d of dates) {
  for(let [a,b,t] of ranges(db,d))if(t.time)covered.fill(false,a,b)
  if(db.prefs.activity&&db.prefs.overlay!=='仅计划')for(let r of db.usage)if(r.date===d)covered.fill(false,r.start,r.end)
 }
 const gaps=[];let i=0
 while(i<1440){if(!covered[i]){i++;continue}let j=i;while(covered[j])j++;if(j-i>=30)gaps.push([i,j]);i=j}
 const y=m=>m-gaps.reduce((n,[a,b])=>n+Math.max(0,Math.min(1,(m-a)/(b-a)))*(b-a-18),0)
 function from(p){for(let m=0;m<1440;m++)if(y(m)>=p)return m;return 1439}
 return {y,from,gaps}
}
function goalLines(s=''){
 let list=[],order=0
 for(let v of s.split(/[；;\n]+|[，,。](?=(?:\d{4}年)?\d{1,2}月|第[一二三四五六七八九十\d]+阶段|后续|.{0,8}完成后)/).map(v=>v.trim()).filter(Boolean)){
  let m=v.match(/(?:(\d{4})[年/-])?(\d{1,2})[月/-](\d{1,2})?/),n=v.match(/第([一二三四五六七八九十\d]+)阶段/)
  if(!m&&!n&&list.length&&/^(后续|随后|然后|之后|.{0,8}完成后|收尾后)/.test(v)){list.at(-1).text.push(v);continue}
  let rank=m?+(String(m[1]||'0000')+pad(m[2])+pad(m[3]||0)):n?1e8+(+n[1]||'一二三四五六七八九十'.indexOf(n[1])):2e8
  list.push({rank,text:[v],order:order++})
 }
 return list.sort((a,b)=>a.rank-b.rank||a.order-b.order).flatMap(r=>r.text)
}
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
function progress(db,today){
 const start=monday(today),plan=Array.from({length:5},()=>Array(7).fill(false)),p=db.prefs
 const matrix=Array.from({length:5},()=>Array(7).fill(0))
 for(let j=0;j<7;j++){
  const d=shift(start,j),logs=db.logs.filter(x=>x.date===d)
  let sum=k=>logs.filter(x=>x.kind===k).reduce((a,x)=>a+(x.qty||1),0)
  for(let t of db.tasks){
   let domain=t.domain??0
   if(t.done?.includes(d))matrix[domain][j]=1
   else if(occurs(t,d)&&!completed(t,d))plan[domain][j]=true
   if([0,4].includes(domain)&&t.steps?.some(x=>x.date===d))matrix[domain][j]+=0.5
  }
  for(let log of logs)if(log.domain!=null)matrix[log.domain][j]+=1
  matrix[0][j]+=sum('progress')+Math.min(0.5,sum('researchFocus')/50)
  matrix[1][j]+=sum('sport')+(sum('move')+sum('stretch'))/p.move
  matrix[2][j]+=([Math.min(1,sum('water')/p.water),...['face','posture','eye','smile'].map(k=>+!!sum(k))].reduce((a,b)=>a+b,0))/p.careKinds
  matrix[3][j]+=sum('joy')+(sum('breath')+sum('rest'))/2
  matrix[4][j]+=sum('read')+Math.min(2,sum('news'))/4
  for(let x of matrix)x[j]=Math.min(1,x[j])
 }
 let scores=matrix.map((row,i)=>p.goals[i]?Math.min(20,20*row.reduce((a,b)=>a+b,0)/p.goals[i]):0)
 return {scores,plan,matrix,total:scores.reduce((x,y)=>x+y,0),cap:p.goals.filter(Boolean).length*20}
}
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
return {defaults,model,uid,pad,hh,minute,day,date,days,shift,monday,domains,names,cats,themes,colors,classify,occurs,completed,on,ranges,axis,goalLines,countdown,schedule,progress,spans,summary}
})()
if(typeof module!=='undefined')module.exports=Whale
