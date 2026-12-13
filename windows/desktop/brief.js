'use strict';
const DesktopBrief=(()=>{
 const W=typeof module!=='undefined'?require('./core.js'):Whale;
 const length=s=>Array.from(s).length;
 const slice=(s,n)=>Array.from(s).slice(0,n).join('');
 function clean(raw){
  return String(raw||'').replace(/\[([^\]\n]+)\]\(https?:\/\/[^)\n]+\)/g,'$1')
   .replace(/https?:\/\/[A-Za-z0-9./?%_#=&@+\-~:]+/g,'')
   .replace(/^\s*(?:#{1,6}|[-*•])\s+/gm,'').replace(/[*_]{2}|\x60/g,'')
   .replace(/[！!]+/g,'。').replace(/([。？?])[。？?，、]*/g,'$1').replace(/[。]?\s*\n+/g,'。')
   .replace(/[ \t]*[·|][ \t]*/g,'，').replace(/([，。])[，。]+/g,'。')
   .replace(/(?<![\d:])([01]?\d|2[0-3]):([0-5]\d)(?![:\d])/g,(_,h,m)=>+h+'点'+(+m===0?'':+m===30?'半':(+m<10?'零':'')+(+m)+'分')).trim();
 }
 const plain=s=>String(s||'').replace(/\[([^\]]+)\]\(https?:\/\/[^)\s]+\)/g,'$1').replace(/<[^>]+>/g,' ').replace(/&nbsp;/g,' ').replace(/&amp;/g,'&').replace(/https?:\/\/[^\s，。！？）]+/g,'').replace(/\s+/g,' ').trim();
 const title=(s,n=32)=>{const t=plain(s);return length(t)>n?slice(t,n-1)+'…':t};
 const sentence=s=>{const t=plain(s).replace(/^[ ，,。；;]+|[ ，,。；;]+$/g,'');return t?(/[！？.]$/.test(t)?t:t+'。'):''};
 function fact(row,limit=52){
  if(!row.url||!row.verifiedPublication||!row.time)return '';
  let body=plain(row.text).split('。').filter(s=>!['欢迎收听','感谢收听','敬请期待','更多精彩','请持续关注','让我们拭目以待','让我们一起来看看','详情请见原文'].some(x=>s.trim().startsWith(x))).join('。').trim();
  for(const x of ['值得关注的是，','值得注意的是，','据悉，','下面来看，','今天为您带来'])if(body.startsWith(x))body=body.slice(x.length);
  if(body&&!body.endsWith('…')&&length(sentence(body))<=limit)return sentence(body);
  const clauses=body.split(/[。！？\n]/);
  if(clauses[0]&&clauses.length>1&&length(sentence(clauses[0]))<=limit&&!/但|尚未|仍未|仅限|不过|更正|澄清/.test(clauses.slice(1).join('')))return sentence(clauses[0]);
  const headline=plain(row.title);
  return length(headline)>=5&&length(sentence(headline))<=limit&&!headline.endsWith('…')&&!/一文看懂|重磅消息|不容错过|点击查看|热点盘点/.test(headline)?sentence(headline):'';
 }
 function newsOrder(db,now=new Date()){
  const rows=db.news.filter(r=>(db.prefs.topics.includes(r.topic)||db.prefs.sources.some(s=>s.name===r.source))&&r.url&&r.time&&!db.newsRead.includes(r.url)&&+new Date(r.time)<=+now&&+now-new Date(r.time)<=36*3600000);
  const topics=[...new Set(db.prefs.topics.concat(rows.map(x=>x.topic)))];
  if(db.prefs.newsPersonalization!==false&&db.prefs.learn==='自适应'){
   const scores={};
   for(const topic of topics){
    const list=(db.interests||[]).filter(x=>x.topic===topic&&+now-x.at<28*86400000&&+now>=x.at);
    if(list.length>=2)scores[topic]=list.reduce((sum,x)=>sum+x.weight*Math.pow(.5,(+now-x.at)/(7*86400000)),0);
   }
   topics.sort((a,b)=>(scores[b]||0)-(scores[a]||0));
  }
  const groups=topics.map(topic=>rows.filter(x=>x.topic===topic));
  const ordered=[];for(let i=0;i<Math.max(0,...groups.map(x=>x.length));i++)for(const g of groups)if(g[i])ordered.push(g[i]);
  return ordered;
 }
 function build(db,evening,now=new Date()){
  const p=db.prefs,today=W.day(now),early=evening&&now.getHours()<9,review=early?W.shift(today,-1):today,target=evening?W.shift(review,1):today,targetName=evening&&!early?'明天':'今天',reviewName=early?'昨天':'今天',deep=p.briefLength==='展开';
  const layout=[...new Set(evening?(p.pmOrder||['回顾','待办','日程','天气','下一步']):p.briefOrder)];
  const candidates=[],add=(block,priority,heading,text,extra={})=>{const copy=sentence(text);if(layout.includes(block)&&copy)candidates.push({block,priority,title:heading,text:copy,...extra})};
  const time=t=>t.time||'';
  const planned=W.on(db,target).filter(t=>!W.completed(t,target)).sort((a,b)=>(a.time||'00:00').localeCompare(b.time||'00:00'));
  const reference=evening?new Date(target+'T00:00'):now;
  const timed=planned.filter(t=>t.time&&(+new Date(target+'T'+t.time)+t.minutes*60000)>+reference);
  const scheduled=timed.slice(0,deep?2:1),announced=new Set();
  for(const t of scheduled){
   announced.add(t.id);
   const start=new Date(target+'T'+t.time),end=new Date(+start+t.minutes*60000),active=start<reference&&end>reference;
   add('日程',1,active?'进行中':'接下来',active?'进行中，'+title(t.title)+'，至'+W.hh(end.getHours()*60+end.getMinutes()):targetName+time(t)+'，'+title(t.title));
  }
  for(let i=1;i<timed.length;i++){
   const a=timed[i-1],b=timed[i];
   if(W.minute(a.time)+a.minutes>W.minute(b.time)){add('日程',0,'时间冲突',time(b)+'有冲突，'+title(a.title,20)+'和'+title(b.title,20)+'重叠');break}
  }
  const pool=db.tasks.filter(t=>!t.date&&!t.done?.length).sort((a,b)=>(a.priority||2)-(b.priority||2)||a.title.localeCompare(b.title));
  const priority=planned.filter(t=>!announced.has(t.id)).sort((a,b)=>(a.priority||2)-(b.priority||2)||((a.date||'9999')+(a.time||'')).localeCompare((b.date||'9999')+(b.time||'')));
  const selected=priority[0]||pool.find(x=>x.star||x.priority===1)||scheduled[0]||(!planned.length?pool[0]:null);
  if(selected&&(!announced.has(selected.id)||selected.steps?.some(x=>!x.date))){
   const step=selected.steps?.find(x=>!x.date);
   add('待办',1,'第一步',(announced.has(selected.id)?'':(selected.date?targetName+'重点，':'未排期，')+title(selected.title))+(step?(announced.has(selected.id)?'先':'，先')+title(step.title,24):''));
  }else if(!scheduled.length&&planned.some(x=>!x.time)){
   const all=planned.find(x=>!x.time);add('待办',1,'全天',targetName+'全天，'+title(all.title));
  }
  if(!evening){
   const due=db.projects.filter(x=>!x.archived&&x.to&&W.days(target,x.to)>=0&&W.days(target,x.to)<=14).sort((a,b)=>a.to.localeCompare(b.to))[0];
   if(due){let n=W.days(target,due.to);add('待办',n<=2?1:2,'课题节点',title(due.title,21)+(n===0?'今天到期':'还有'+n+'天到期'))}
   const cd=db.dates.map(x=>({...x,...W.countdown(x,target)})).filter(x=>x.n>=0).sort((a,b)=>+!!b.pinned-+!!a.pinned||a.n-b.n)[0];
   if(cd)add('待办',3,'倒数日',title(cd.title,21)+(cd.n===0?'就在今天':'还有'+cd.n+cd.unit));
  }else{
   const all=W.on(db,review),done=all.filter(t=>W.completed(t,review));
   const expected=all.filter(t=>W.completed(t,review)||t.time&&+new Date(review+'T'+t.time)+t.minutes*60000<=+now||!t.time&&W.shift(review,1)<=today);
   const unfinished=expected.filter(t=>!W.completed(t,review));
   if(expected.length)add('回顾',1,'计划执行',reviewName+'到期'+expected.length+'项，已完成'+done.length+'项');
   else if(done.length)add('回顾',1,'计划执行',reviewName+'完成'+done.length+'项，包括'+title(done[0].title,19));
   if(unfinished.length){const t=unfinished[0],step=t.steps?.find(x=>!x.date);add('回顾',1,'待收尾','待收尾，'+title(t.title,21)+(step?'，下一步'+title(step.title,16):''))}
   const logs=db.logs.filter(x=>x.date===review),sum=k=>logs.filter(x=>x.kind===k).reduce((a,x)=>a+(x.qty||1),0),actual=[];
   if(sum('focus'))actual.push('专注'+sum('focus')+'分钟');
   if(sum('water'))actual.push('记录喝水'+sum('water')+'杯');
   const sport=logs.filter(x=>x.kind==='sport').reduce((a,x)=>a+(x.minutes||0),0);
   if(sport)actual.push('记录活动'+sport+'分钟');else if(sum('move'))actual.push('活动'+sum('move')+'次');
   if(actual.length)add('回顾',2,'习惯记录',actual.join('，'));
   if(p.dailyUsageSummary&&db.usage.some(x=>x.date===review)){
    const usage={};db.usage.filter(x=>x.date===review).forEach(x=>usage[x.category]=(usage[x.category]||0)+x.end-x.start);
    const top=Object.entries(usage).sort((a,b)=>b[1]-a[1]).slice(0,2);add('回顾',4,'前台概览',reviewName+top.map(([k,v])=>k+v+'分钟').join('，'));
   }
   if(!selected&&!scheduled.length)add('下一步',unfinished.length?2:5,'睡前计划',unfinished.length?'在纸上写下'+targetName+'第一步，'+title(unfinished[0].steps?.find(x=>!x.date)?.title||unfinished[0].title,26):'在纸上记下'+targetName+'开始工作的第一件事');
  }
  if(db.weather?.day===today&&(/雨|雪|雾|雷|风|降水/.test(db.weather.text)||deep))add('天气',deep?7:3,'出行天气',db.weather.text);
  if(p.news){
   let n=0,seen=new Set();
   for(const row of newsOrder(db,now)){
    const text=fact(row,deep?78:52),key=clean(row.title);if(!text||seen.has(key))continue;seen.add(key);
    add('资讯',4+n,row.title,text,{story:row.id,url:row.url,source:row.source});if(++n>=Math.min(p.readLimit,deep?5:3))break;
   }
  }
  let remaining=deep?(evening?270:365):(evening?145:190),chosen=new Set(),said=new Set();
  for(const [i,c] of candidates.map((v,i)=>[i,v]).sort((a,b)=>a[1].priority-b[1].priority||a[0]-b[0]))if(length(c.text)<=remaining&&!said.has(c.text)){remaining-=length(c.text);chosen.add(i);said.add(c.text)}
  const parts=layout.flatMap(block=>candidates.filter((c,i)=>c.block===block&&chosen.has(i)));
  return parts.length?parts:[{title:evening?'晚报':'早报',text:layout.length?(evening?'本次晚报暂无更新。':'本次早报暂无更新。'):'简报栏目已关闭。'}];
 }
 return {clean,plain,fact,title,sentence,build,newsOrder};
})();
if(typeof module!=='undefined')module.exports=DesktopBrief;
