const {pad,day,date,shift,days,monday,minute,hh,uid,domains,colors,themes,cats,names,completed,occurs,on,ranges}=Whale
const $=q=>document.querySelector(q),all=q=>Array.from(document.querySelectorAll(q))
const now=()=>new Date(),today=()=>day(now()),clock=()=>hh(now().getHours()*60+now().getMinutes())
const esc=v=>String(v??'').replace(/[&<>"']/g,m=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[m]))
const paths={今日:'M3 11 12 3l9 8M5 10v11h5v-7h4v7h5V10',计划:'M8 5h13M8 12h13M8 19h13M2 5l1 1 2-3M2 12l1 1 2-3M2 19l1 1 2-3',早晚报:'M5 19V3h16v16q0 2-2 2H4q-2 0-2-2V8h3M9 8h8M9 12h8M9 16h5',健康与成长:'M12 21C-6 11 4-3 12 6 20-3 30 11 12 21Z',设置:'M4 6h7m4 0h5M4 12h2m4 0h10M4 18h10m4 0h2M11 4v4h4V4ZM6 10v4h4v-4ZM14 16v4h4v-4Z',聊:'M4 4h16v13H9l-5 4ZM8 9h8M8 13h5',加:'M12 4v16M4 12h16',搜:'M18 10a8 8 0 1 1-16 0 8 8 0 1 1 16 0M16 16l6 6',麦:'M9 5a3 3 0 1 1 6 0v6a3 3 0 1 1-6 0ZM5 10a7 7 0 0 0 14 0M12 18v4',笔:'M3 21l5-1L21 7l-4-4L4 16zM14 6l4 4',日:'M3 5h18v16H3ZM7 3v4M17 3v4M3 10h18M7 14h4M7 17h4',叉:'M5 5l14 14M19 5 5 19',钟:'M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0M12 6v6l4 2',播:'M7 4v16l13-8Z',模型:'M5 5h14v14H5zM9 9h6v6H9zM9 2v3M15 2v3M9 19v3M15 19v3M2 9h3M2 15h3M19 9h3M19 15h3',星:'M12 2l3 7 7 1-5 5 1 7-6-4-6 4 1-7-5-5 7-1Z',书:'M12 6Q8 3 2 5v15q5-2 10 1 5-3 10-1V5q-6-2-10 1v15',图:'M4 20V4M4 20h17M8 15l4-6 3 3 6-8'}
function ico(n){return `<svg class=i viewBox="0 0 24 24" aria-hidden="true"><path d="${paths[n]||paths.星}"/></svg>`}
function btn(a,t,cls='',title=''){return `<button type="button" data-a="${esc(a)}" class="${cls}" ${title?'title="'+esc(title)+'" aria-label="'+esc(title)+'"':''}>${t}</button>`}
const bare=(a,t,title='')=>btn(a,t,'bare',title),primary=(a,t)=>btn(a,t,'primary')
const card=(title,main,right='',icon='星')=>`<section class="card">${title?`<div class="title"><h2>${ico(icon)}${title}</h2>${right}</div>`:''}${main}</section>`
const empty=t=>`<p class="empty">${t}</p>`
const seg=(key,opts,i)=>`<div class="segment">${opts.map((t,j)=>btn(key+':'+j,esc(t),j===i?'sel':'')).join('')}</div>`
const input=(k,val='',ph='',type='text',extra='')=>`<input name="${k}" value="${esc(val)}" type="${type}" placeholder="${esc(ph)}" ${extra}>`
const area=(k,val,ph='',rows=3)=>`<textarea name="${k}" rows="${rows}" placeholder="${esc(ph)}">${esc(val)}</textarea>`
const select=(k,opts,v)=>`<select name="${k}">${opts.map(o=>{let [a,b]=Array.isArray(o)?o:[o,o];return `<option value="${esc(a)}" ${String(v)===String(a)?'selected':''}>${esc(b)}</option>`}).join('')}</select>`
const field=(l,c)=>`<label class="form">${l}${c}</label>`
const box=(k,t,v)=>`<label><input name="${k}" type=checkbox ${v?'checked':''}> ${esc(t)}</label>`
const row=(label,html)=>`<div class="line"><div class="grow">${label}</div>${html}</div>`
const option=(k,t,opts)=>row(t,select('p.'+k,opts,p()[k]))
const toggle=(k,t)=>`<label class="toggle-row"><input name="p.${esc(k)}" type="checkbox" ${p()[k]?'checked':''}><span>${esc(t)}</span></label>`
const number=(k,t,min,max)=>row(t,input('p.'+k,p()[k],'','number',`min="${min}" max="${max}" style="width:108px"`))
const timeField=(k,t)=>row(t,input('p.'+k,p()[k],'','time'))
const nav=['今日','计划','早晚报','健康与成长','设置'],modes=['待办','三日','周','月','课题'],healthPages=['今日习惯','本周进展','日记与练习'],settingsPages=['通用与外观','声音与播报','早晚报','作息提醒','智能管家','连接设置']
let db,tab=0,mode=1,health=0,settings=0,anchor=today(),projectID='',brief=0,allDates=false,showLibrary=false,live={mode:'观察中',active:0,remaining:0},formHandler,chatOpen=false,thread='',voiceState='',query='',draft='',pending=null,working=false,stack=[],redo=[],services=[],hotkeys={},replay='',speaking=false,autoBusy=false
const p=()=>db.prefs
const team=['#a96530','#206b54','#5754af','#aa3562','#ac5028','#126e9f']
function paint(){
 const i=p().theme,style=document.body.style
 const dark=p().dark==='深色'||(p().dark==='跟随系统'&&matchMedia('(prefers-color-scheme: dark)').matches)
 document.body.classList.toggle('dark',dark);document.body.classList.toggle('calm',!p().motion)
 style.setProperty('--action',team[i]);style.setProperty('--brand',dark?['#ffdaac','#a7e4c3','#d2ceff','#ffbdd5','#ffc0a0','#abdeff'][i]:team[i])
 style.setProperty('--rgb',team[i].slice(1).match(/../g).map(x=>parseInt(x,16)).join(' '))
 style.setProperty('--sky',['#fff1dc','#e1efdc','#dcdafb','#ffe0ed','#ffebdd','#d9f1fc'][i])
}
function mascot(i=p().theme){return `<button class="pet ${i===5?'whale':''}" data-a="pet" style="--pos:${i*25}%" aria-label="桌面伙伴"></button>`}
function landscape(i){
 let palette=[['#edd4ac','#d9b781','#b0814e'],['#bddbb5','#84b39b','#43775f'],['#b8b0e7','#8c84ca','#5b549e'],['#efb4cf','#cf86ac','#a4426a'],['#ffc699','#ed9461','#c36034'],['#8edaf1','#59add7','#1d7daf']][i]
 let waves=palette.map((v,j)=>`<path fill="${v}" d="M90 200 Q380 ${120+j*60} 505 ${96+j*40} T736 ${96+j*33} Q930 ${130+j*27} 1100 ${42+j*34}V200Z"/>`).join('')
 let stars=Array.from({length:28},(_,n)=>`<circle cx="${445+n*47%653}" cy="${(n*29)%133}" r="${1+n%4}" fill="#fff" opacity=".74"/>`).join('')
 let tree=Array.from({length:16},(_,n)=>{let x=568+n*36,y=166-14*Math.sin(n),a=28+n*13%64;return `<path d="M${x} ${y} l14 -${a} 14 ${a}Z" fill="#3e785b" opacity=".66"/>`}).join('')
 return `<svg viewBox="0 0 1100 192" class=land preserveAspectRatio="none"><circle cx="749" cy="65" r="36" fill="#fffbdb"/>${i===1?tree:stars}${waves}${i===2?'<ellipse cx="749" cy="65" rx="65" ry="10" fill="none" stroke="white" stroke-width="3" transform="rotate(-14 749 65)"/>':''}</svg>`
}
function sidebar(){
 return `<div class=brand><i class=logo></i><span>鲸鲸有条</span></div>`+nav.map((n,i)=>btn('tab:'+i,ico(n)+'<span>'+n+'</span>','nav '+(i===tab?'on':''),n)).join('')+`<div class=foot><p class=sub>主题 · ${AppI18n.translate(cats[p().theme],p().language)} · ${AppI18n.translate(themes[p().theme],p().language)}</p><div class=row style="margin-top:12px;gap:7px">${cats.map((n,i)=>`<button class="dot ${p().theme===i?'sel':''}" style="--c:${team[i]}" data-a="theme:${i}" title="${n}" aria-label="${n}"></button>`).join('')}</div></div>`
}
function render(keep=true){
 if(typeof DesktopVisual!=='undefined')DesktopVisual.apply();
 const main=$('#view'),y=keep?main.scrollTop:0,grid=$('.daygrid'),top=keep&&grid?grid.scrollTop:null
 paint();$('#nav').innerHTML=sidebar()
 $('#top').innerHTML=`<h1 class=grow>${nav[tab]}</h1>${stack.length?bare('undo','撤销'):''}${redo.length?bare('redo','重做'):''}${btn('model',ico('模型')+'<span class=tabText>选择模型</span>','','选择模型')}${primary('chat',ico('聊')+'随口说')}`
 main.innerHTML=`<div class=content>${[home,planner,briefing,wellness,options][tab]()}</div>`
 main.scrollTop=y
 if($('.daygrid')){$('.daygrid').scrollTop=top??0}
 if(chatOpen)drawChat()
 if(speaking)$('#top').insertAdjacentHTML('afterbegin','<div id=player>'+bare('pauseSpeech','暂停')+bare('resumeSpeech','继续')+bare('stopSpeech','停止')+'</div>')
 updateTime()
}
function task(t,d=t.date||today(),compact=false){
 const done=completed(t,d)
 return `<div class="task ${done?'done':''}" style="--c:${colors[t.domain]}" draggable=true data-id="${t.id}" data-date="${d}"><button title="${done?'重新打开':'完成'}" class=check data-a="check:${t.id}:${d}">${done?'✓':''}</button><div class=grow data-a="edit:${t.id}" style="cursor:pointer"><strong>${userText(t.title)}</strong><div class=sub>${t.date?(d===today()?'今天':d.slice(5))+' '+(t.time?(t.time+' – '+hh(minute(t.time)+t.minutes)):'全天'):'未排期'}${t.repeat&&t.repeat!=='单次'?' · '+esc(t.repeat):''}${t.fixed?' · 固定':''}${t.steps?.length?' · '+t.steps.filter(x=>x.date).length+'/'+t.steps.length+' 步':''}</div></div>${t.url?bare('link:'+t.id,'原文'):''}${!compact&&t.repeat!=='单次'?bare('except:'+t.id+':'+d,'单次'):''}${bare('edit:'+t.id,ico('笔'),'编辑'+t.title)}</div>`
}
function userText(value){return '<span data-user-content>'+esc(value)+'</span>'}
function dateCards(){
 let cards=db.dates.map(x=>({...x,...Whale.countdown(x,today())})).sort((a,b)=>Number(!!b.pinned)-Number(!!a.pinned)||(a.n<0)-(b.n<0)||a.date.localeCompare(b.date))
 return card('倒数日',cards.length?`<div class="three">${cards.slice(0,allDates?undefined:3).map(x=>btn('date:'+x.id,`${ico('日')}<div class=grow><b>${userText(x.title)}${x.pinned?' ·':' '}</b><div class=sub>${x.date.slice(0,x.monthOnly?7:10)}</div></div><span class=sub>${x.n<0?'已过':x.n?'还有':''}</span><strong>${x.n?Math.abs(x.n):'今天'}</strong>${x.n?x.unit:''}`,'datecard')).join('')}</div>`:empty('把毕业、答辩或下一次旅行放在这里。'),`<div class=row>${cards.length>3?bare('moreDates',allDates?'收起':'展开其余 '+(cards.length-3)):''}${btn('date',ico('加')+'添加')}</div>`,'日')
}
function home(){
 let d=today(),list=on(db,d),up=list.filter(x=>!completed(x,d)),done=list.filter(x=>completed(x,d)),g=now().getHours()
 let proposal=Whale.schedule(db,shift(d,1),0,3,1)
 const hero=`<div class=hero>${landscape(p().theme)}<div><strong>${now().toLocaleDateString(p().language==='en'?'en-US':'zh-CN',{month:'long',day:'numeric',weekday:'long'})}</strong><h1>${g<6?'夜深了':g<11?'早上好':g<14?'中午好':g<18?'下午好':'晚上好'}</h1><div class="row wrap">${btn('mode','<span id=mode></span>','status')}<span class=hint>${userText(db.weather?.day===d?db.weather.text:'今天的节奏由你安排')}</span></div></div>${mascot()}</div>`
 const quick=`<div class=search>${ico('搜')}<input id="quick" placeholder="搜索、记待办或问小鲸" value="${esc(query)}"><div class=row id=qbtn>${quickBtns()}</div>${primary('mic',ico('麦'))}</div><div id=results hidden></div>`
 const todayCard=card('今日聚焦',(up.length?up.map(x=>task(x,d,true)).join(''):empty('今天的时间还很充裕，可以把最想推进的一件事排进来。'))+`<div class="bar" style="margin:14px 0">${bare('plan:0','已完成 '+done.length+' · 未排期 '+unplaced().length)}${btn('edit',ico('加')+'新建')}</div>`+(proposal.length?`<div class=stack style="background:var(--soft);padding:14px;border-radius:14px"><div class=bar><b class=accent>明天预排</b>${bare('schedule:tomorrow','查看建议')}</div>${proposal.map(t=>`<div class=hint>${t.time}　${userText(t.title)}</div>`).join('')}</div>`:''),bare('plan:1','打开计划 ↗'),'计划')
 const side=card('工作节奏',`<div class=bar><strong id=worktime class=metric></strong>${btn('focus','<span id=focusText></span>')}</div><div class=progress style="margin:9px 0 13px;--c:var(--brand)"><i id=workbar></i></div><div class="bar">${btn('log:water','喝水 '+tally('water')+'/'+p().water)}${bare('rest',live.remaining>0?'提前结束':'现在休息')}</div>`,bare('set:3','调整'),'钟')+card('早晚报',Whale.summary(db,g>=18).slice(0,2).map(x=>`<p class=hint>${esc(x)}</p>`).join('')+`<div style="margin-top:11px">${bare('readBrief',ico('播')+'收听简报')}</div>`,bare('tab:2','打开早晚报 ↗'),'早晚报')
 return hero+quick+dateCards()+`<div class=two><div class=stack>${todayCard}</div><div class=stack>${side}</div></div>`
}
function quickBtns(){return query?btn('quickAdd','记待办')+btn('lookup','联网查')+btn('ask','问小鲸'):btn('schedule:today','找空档')+btn('schedule:tomorrow','规划明天')}
function unplaced(){return db.tasks.filter(t=>!t.date&&!completed(t,today()))}
function planner(){
 let nav=seg('plan',modes,mode)
 let head=`<div class=bar>${nav}<div class=row>${mode<4?btn('schedule:today','智能排程')+primary('edit','＋ 新建'):primary('project','＋ 新建课题')}</div></div>`
 if(!mode){
  let d=today(),dues=on(db,d).filter(x=>!completed(x,d)),later=[],past=[],closed=[]
  for(let t of db.tasks){
   if(completed(t,d)){closed.push(t);continue}
   if(!t.date||occurs(t,d))continue
   if(t.repeat==='单次'){(t.date<d?past:later).push(t)}
   else later.push(t)
  }
  const group=(title,a)=>a.length?card(title+' · '+a.length,a.map(x=>task(x,x.repeat!=='单次'&&occurs(x,d)?d:x.date||d)).join(''),'','计划'):''
  return head+`<div class=search><input id=planText placeholder="一句话安排，或先记进未排期清单">${btn('addLine','添加')}</div>`+group('今天',dues)+group('尚未完成',past)+group('未排期',unplaced())+group('接下来与重复事项',later.sort((a,b)=>a.date.localeCompare(b.date)))+group('已完成',closed)+(db.tasks.length?'':empty('在上方写下第一件待办，也可以直接说给小鲸听。'))
 }
 if(mode===4)return head+research()
 return head+calendarView()
}

let calendarAxis
function calendarView(){
 let month=mode===3,ds=mode===2?monday(anchor):month?monday(anchor.slice(0,7)+'-01'):anchor
 const dates=Array.from({length:month?42:mode===2?7:3},(_,i)=>shift(ds,i))
 let head=`<div class=bar><div class=row>${btn('move:-1','‹')}<b>${month?anchor.slice(0,7):ds+' 至 '+dates.at(-1).slice(5)}</b>${btn('move:1','›')}${bare('today','今天')}</div><div class=row>${month?'':btn('compactHours',p().compactHours?'舒展视图':'紧凑视图')+btn('fold','折叠时段')+btn('usage:'+anchor,'活动明细')}${btn('ics','日历同步')}</div></div>`
 if(month)return head+`<div class=month>${(p().language==='en'?['Mon','Tue','Wed','Thu','Fri','Sat','Sun']:Array.from('一二三四五六日',s=>'周'+s)).map(s=>'<span>'+s+'</span>').join('')}${dates.map(d=>{let tasks=on(db,d);return btn('day:'+d,'<b>'+Number(d.slice(-2))+'</b>'+tasks.slice(0,2).map(t=>`<small>${esc(t.time)} ${userText(t.title)}</small>`).join('')+(tasks.length>2?'<small>另有 '+(tasks.length-2)+' 项</small>':''),d===today()?'current':d.slice(0,7)===anchor.slice(0,7)?'':'out')}).join('')}</div>`
 let axis=calendarAxis=Whale.axis(db,dates,p().compactHours?50:mode===2?92:112)
 const y=axis.y
 const overlay=p().activity?p().overlay:'仅计划'
 const ruler=Array.from({length:24},(_,i)=>axis.gaps.some(([s,e])=>s<=i*60&&i*60<e)?'':`<div class=hour style="top:${y(i*60)}px">HH${i}HH</div>`).join('')
 const gaps=axis.gaps.map(([s,e])=>`<button class=gap data-a="unfold:${s}:${e}" style="top:${y(s)}px;height:${y(e)-y(s)}px" title="展开 ${hh(s)}–${hh(e)}">${hh(s)}–${hh(e)} · 已折叠</button>`).join('')
 let lanes=dates.map(d=>{
  let blocks=ranges(db,d).filter(([a,b,t])=>t.time)
  let used=overlay==='仅计划'?'':Whale.spans(db.usage,d).map(s=>`<button class=spent data-a="usage:${d}" title="${esc(s.category)} · ${hh(s.start)}–${hh(s.end)}" style="--c:${colors[categoryIndex(s.category)]};top:${y(s.start)}px;height:${Math.max(2,y(s.end)-y(s.start))}px">${s.end-s.start>=18?esc(s.category):''}</button>`).join('')
  let active=[]
  let tasks=overlay==='仅实际'?'':blocks.map(([a,b,t])=>{
   active=active.filter(x=>x.end>a);let col=0;while(active.some(x=>x.col===col))col++
   active.push({end:b,col})
   const count=Math.max(col+1,...blocks.filter(([s,e])=>e>a&&s<b).map(([s])=>blocks.filter(([x,z])=>x<=Math.max(s,a)&&z>Math.max(s,a)).length))
   return `<button draggable=true class=slot data-id="${t.id}" data-date="${d}" data-a="edit:${t.id}" title="${esc(t.title)}" style="--c:${colors[t.domain]};top:${y(a)}px;height:${Math.max(10,y(b)-y(a)-1)}px;left:${col*100/count}%;width:${100/count}%">${completed(t,d)?'✓ ':''}${userText(t.title)}<br>${hh(a)}–${hh(b)}</button>`
  }).join('')
  return `<div class=lane data-lane="${d}">${ruler.replace(/HH\d+HH/g,'')}${gaps}${used}${tasks}${d===today()?`<div class=now style="top:${y(minute(clock()))}px"></div>`:''}</div>`
 }).join('')
 return head+`<div class=bar>${seg('layer',['仅计划','叠加显示','仅实际'],['仅计划','叠加显示','仅实际'].indexOf(overlay))}<span class=sub>${p().activity?'按用途合并活动 · 双击空白新建':'活动记录已关闭 · 拖动日程即可改期'}</span></div>
 <div class=calendar><div class="daygrid grow" style="--days:${dates.length}"><div class=cap>时间</div>${dates.map(d=>`<div class="cap ${today()===d?'current':''}">${bare('usage:'+d,'日一二三四五六'[date(d).getDay()]+' '+d.slice(5))}${on(db,d).filter(t=>!t.time).map(t=>'<small>'+userText(t.title)+'</small>').join('')}</div>`).join('')}
 <div class=lane style="height:${y(1440)}px">${ruler.replace(/HH(\d+)HH/g,(_,v)=>pad(v)+':00')}${gaps}</div>${lanes}</div>
 ${unplaced().length?`<aside class="card pool"><strong>未排期</strong>${unplaced().map(t=>task(t,'',true)).join('')}</aside>`:''}</div>`
}
function research(){
 const active=db.projects.find(t=>t.id===projectID)||db.projects.find(x=>!x.archived)||db.projects[0]
 if(!active)return card('科研档案',empty('新建课题，记录阶段目标、资料来源和下一步。'),'','书')
 projectID=active.id
 const list=db.projects.map(x=>btn('choose:'+x.id,userText(x.title)+(x.archived?' · 已归档':''),x.id===projectID?'primary':'')).join('')
 return `<div class="row wrap">${list}</div>`+card(userText(active.title),
 `<div class=hint>${esc([active.stage,active.from,active.to,active.notes].filter(Boolean).join(' · '))}</div><h3 style="margin-top:16px">研究目标</h3>${Whale.goalRows(active.goals).map(t=>`<div class=planline><span class=pill>${esc(t.timing||'待定')}</span><span>${esc(t.body)}</span></div>`).join('')}
 <div class="row wrap">${btn('editFor:'+active.id,'添加课题事项')}${btn('track','追踪资料')}${btn('digest','科研日报')}</div>`,btn('project:'+active.id,'编辑课题'),'书')+
 card('进展与反馈',`<div class="row wrap">${select('noteKind',['进展','阶段','目标','导师反馈','待解决','下一步'],'进展') }<input id=note class=grow placeholder="给这个课题补一笔">${primary('researchNote','记录')}</div>`+
 (active.records||[]).map(x=>row('<small>'+x.date+' · '+esc(x.kind)+'</small><p>'+userText(x.text)+'</p>',bare('toTask:'+x.id,'转待办')+bare('resolved:'+x.id,x.closed?'已处理':'处理')+bare('deleteNote:'+x.id,ico('叉'),'移除'))).join(''),'','笔')+
 card('关联的事项',db.tasks.filter(x=>x.project===active.id).map(t=>task(t)).join('')||empty('暂未关联事项。'),'','计划')+
 card('资料追踪',(active.sources||[]).map(s=>row(userText(s.title)+'<br><small>'+esc(s.kind)+'</small>',btn('scan:'+s.id,'检查更新')+bare('forgetSource:'+s.id,'移除'))).join('')+library(active.id),btn('track','添加来源'),'书')
}
function library(project){
 let rows=db.library.filter(x=>!project||x.project===project)
 return `<input id=filterShelf placeholder="查标题、摘要、笔记" style="margin:12px 0;width:100%">`+rows.map(x=>`<div class="line shelf"><div class=grow><b>${userText(x.title)}</b><p class=hint>${userText(x.text)}</p></div><div class="row wrap">${x.url?bare('original:'+x.id,'原文'):''}${bare('readTask:'+x.id,'转待办')}${bare('discuss:'+x.id,'追问')}${bare('unsave:'+x.id,'移除')}</div></div>`).join('')+(rows.length?'':empty('收藏资料或记下一段文字，之后可在今日中检索。'))
}
function briefing(){
 if(showLibrary)return card('个人资料库',library(),btn('library','返回新闻')+primary('collect','添加笔记'),'书')
 const evening=brief===1
 return card('',`<div class=bar>${seg('brief',['早报','晚报'],brief)}<div class=row>${bare('set:2','播报设置') }${primary('readBrief',ico('播')+'收听')}</div></div>
 <div style="margin:16px 0">${Whale.summary(db,evening).map(s=>`<p class=planline>${esc(s)}</p>`).join('')}</div>${evening?btn('carry','顺延未完成的事项'):''}`)+
 card('每日新闻',`<div class="bar">${toggle('news','自动采集') }${bare('set:2','调整主题与来源')}</div>`+(!p().news?empty('自动采集已关闭。开启后从所选订阅源读取资讯。'):newsList(db.news)),btn('refresh','刷新')+btn('library','个人资料库'),'早晚报')
}
function newsList(rows){
 return rows.map(x=>`<article class=stack style="gap:6px;border-top:1px solid var(--edge);padding:14px 0"><div class="row wrap"><span class=pill>${esc(x.topic)}</span><small>${esc(x.source)}　${esc(x.time)}</small></div>
 <button class=source data-a="original:${x.id}">${userText(x.title)} ↗</button>
 <p class=hint>${userText(x.text)}</p>
 <div class="row wrap">${bare('readTask:'+x.id,'加入阅读待办') }${bare('saveRef:'+x.id,'收藏') }${bare('discuss:'+x.id,'问小鲸')}${bare('markRead:'+x.id,db.newsRead.includes(x.url)?'已读':'标为已读')}</div></article>`).join('')||empty('暂无近期资讯。可以刷新，或在设置中调整来源。')
}
const tally=(k,d=today())=>db.logs.filter(x=>x.date===d&&x.kind===k).reduce((n,x)=>n+(x.qty||1),0)
function radar(r){
 let xy=(i,a)=>[185+Math.sin(i*2*Math.PI/5)*a,154-Math.cos(i*2*Math.PI/5)*a]
 let poly=(a,col)=>`<polygon points="${a.map((v,i)=>xy(i,v).join(',')).join(' ')}" fill="${col}" stroke="currentColor" stroke-width="1.4"/>`
 return `<svg class=radar viewBox="0 0 370 290" style="color:var(--brand)"><g opacity=".24">${[21,42,63,84,105].map(z=>poly(Array(5).fill(z),'none')).join('')}${domains.map((d,i)=>`<line x1="185" y1="154" x2="${xy(i,105)[0]}" y2="${xy(i,105)[1]}" stroke="currentColor"/>`).join('')}</g>${poly(r.scores.map(x=>x*5.25),'var(--soft)')}${domains.map((d,i)=>`<circle cx="${xy(i,r.scores[i]*5.25)[0]}" cy="${xy(i,r.scores[i]*5.25)[1]}" r="4" fill="${colors[i]}"/><text x="${xy(i,141)[0]}" y="${xy(i,141)[1]+6}" text-anchor="middle" fill="var(--text)" font-size="14">${d}</text>`).join('')}</svg>`
}
function wellness(){
 let html=seg('health',healthPages,health)
 if(health===2)return html+card('睡前微日记',`<div class=stack>${area('journal','','明天首先做哪一件事？')}<div class=row>${primary('diary','保存文字')}${btn('dictate','语音记录')}${btn('note','随手记')}</div></div>`+db.notes.slice(0,50).map(n=>row('<small>'+n.date+' · '+esc(n.kind)+'</small><p>'+userText(n.text)+'</p>',bare('noteTask:'+n.id,'转待办')+bare('deleteJournal:'+n.id,'移除'))).join(''),'','笔')+card('身心练习',`<div class="row wrap">${btn('exercise:0','60 秒微拉伸') }${btn('exercise:1','正念微笑') }${btn('exercise:2','4-7-8 呼吸') }${btn('exercise:3','体态自检')}</div>`,'','健康与成长')
 const r=Whale.progress(db,today())
 const rules=['完成成果计一天，子步骤或 25 分钟有效科研专注各计半天','运动计一天，起身与拉伸累计 '+p().move+' 次计一天','自护 '+p().careKinds+' 类计一天，喝水 '+p().water+' 杯合为一类','放松活动计一天，呼吸或确认休息各计半天','阅读计一天，新闻每篇四分之一天，每日最多两篇']
 html+=card('本周五维雷达',`<div class=two>${radar(r)}<div>${domains.map((n,i)=>row(`<b>${n}</b><p class=sub>${rules[i]}</p>`,`<b style="color:${colors[i]}">${p().goals[i]?r.scores[i].toFixed(1)+' / 20':'仅记录'}</b>`)).join('')}</div></div><div class=bar><span class=hint>每天最多计 1 天，进度按个人周目标折算。</span><b class=metric>${r.total.toFixed(1)} / ${r.cap}</b></div>`,btn('goals','周目标')+btn('manual','＋ 补记'),'图')
 if(health===1)return html+card('本周目标进度',`<p class=sub>${r.start||monday(today())} 起　实心为完成，空心为计划</p>`+domains.map((n,i)=>row(n+'　'+r.matrix[i].reduce((a,b)=>a+b,0).toFixed(2)+' / '+p().goals[i]+' 天',`<div class=dots style="--c:${colors[i]}">${r.matrix[i].map((v,j)=>`<b class="${v?'part':r.plan[i][j]?'future':''}" title="${shift(monday(today()),j)}" style="--part:${v*100}%"></b>`).join('')}</div>`)).join(''),btn('review','本周复盘')+btn('schedule:week','预览下周空档'),'计划')
 const mins=db.logs.filter(l=>l.kind==='sport'&&l.date===today()).reduce((n,x)=>n+x.minutes,0)
 const saved=db.logs.filter(l=>l.kind==='sport').slice(-10).reverse()
 return html+card('今天的习惯',`<div class=three>${[...Object.keys(p().intervals),...p().customHabits].map(k=>btn('log:'+k,esc(names[k]||k)+'　'+tally(k)+(k==='water'?'/'+p().water:'')+' ＋')).join('')}</div>`,btn('customHabit','自定义'),'健康与成长')+
 card('运动记录',`<b>${mins} / ${p().exercise} 分钟</b>　<small>Apple 健康导出 ZIP / XML、GPX、运动 CSV</small>${saved.map(x=>row(userText(x.title),esc(x.date)+' · '+x.minutes+' 分钟')).join('')}`,btn('workout','导入训练')+btn('manual','补记'),'钟')+
 card('今天的节奏',`<div class=bar><span>休息 ${tally('rest')} 次　跳过 ${tally('skip')} 次　专注 ${tally('focus')} 分钟</span>${primary('focus','<span id=focusText></span>')}</div>`,btn('usage:'+today(),'活动明细'),'图')
}

const providers=['OpenAI','DeepSeek','Anthropic','Gemini','OpenRouter','硅基流动','Ollama','自定义']
const voices=['系统默认',...MacContract.voices.map(x=>x.title)]
function options(){
 let h=seg('set',settingsPages,settings)
 switch(settings){
 case 0:return h+card('主题',`<div class=grid6>${cats.map((name,i)=>`<button data-a="theme:${i}" class="choice ${p().theme===i?'sel':''}" style="background:color-mix(in srgb,${team[i]} 13%,var(--solid))">${mascot(i).replaceAll('button','span').replace('data-a="pet"','')}<b>${name} · ${themes[i]}</b></button>`).join('')}</div>`+option('dark','明暗模式',['跟随系统','浅色','深色'])+toggle('motion','动画')+toggle('startup','登录时启动')+row('天气城市',btn('city',esc(p().city||'选择城市'))),'','设置')+
 card('桌面伙伴',option('pet','显示时机',['常驻','仅休息','隐藏'])+number('petSize','大小 %',60,155)+toggle('petSound','互动声音')+number('catVolume','小猫音量 %',0,100)+row('拖动移动，右键可换猫或互动',btn('pet','互动')+bare('resetPet','复位')),'','星')
 case 1:return h+card('声音与播报',`<p class=hint>按设置的静音时段执行。${Date.now()<p().quietTo?'当前手动静音中。':''}</p>`+toggle('speak','日程语音与早晚报')+toggle('careSpeak','休息时语音提示')+toggle('reply','朗读助手回复')+toggle('continuous','回答后再听一句')+toggle('chime','提示音')+option('tone','提醒音',['轻铃','木音','水滴','陶瓷','竖琴'])+number('volume','播报音量 %',0,100)+row('语速',input('p.speed',p().speed,'','number','min=".65" max="1.6" step=".05"'))+option('engine','语音引擎',['系统语音','离线普通话','微软 Edge','Azure'])+option('voice','对话音色',voices)+option('briefVoice','简报音色',['跟随对话',...voices])+row('普通话语音包',btn('runtime','配置语音')+btn('tryVoice','试听'))+row('发音词典',btn('terms','编辑'))+row('临时静音',btn('mute',Date.now()<p().quietTo?'取消静音':'安静到明早')),'','麦')+
 card('语音输入',toggle('automaticVoice','停顿后自动发送')+number('pauseSeconds','停顿秒数',1,10)+option('recordKey','全局录音　'+esc(hotkeys.mic||''),['Ctrl+Shift+R','Ctrl+Alt+R','Ctrl+Shift+Space','关闭'])+option('paletteKey','打开指令栏　'+esc(hotkeys.palette||''),['Ctrl+Shift+K','Ctrl+Alt+K','Alt+Shift+Space','关闭'])+empty('安装中文语音识别语言包并允许桌面应用使用麦克风。全局录音按一次开始，再按一次提交。'),'','麦')
 case 2:return h+card('每日播报',['早报','睡前安排','午间提醒'].map((n,i)=>row(box('p.'+['morning','evening','midday'][i],n,p()[['morning','evening','midday'][i]]),input('p.'+['am','pm','noon'][i],p()[['am','pm','noon'][i]],'','time'))).join('')+number('readLimit','每次最多朗读几条资讯',1,12)+row('早报栏目',btn('order','调整栏目与顺序')),'','钟')+
 card('主题与来源',toggle('news','自动采集每日新闻')+toggle('polish','使用所选 AI 提炼公开标题与摘要')+row('订阅主题',btn('topics','选择主题'))+p().sources.map((x,i)=>row(esc(x.name),bare('dropFeed:'+i,'移除'))).join('')+row('自定义订阅',btn('feed','新增 RSS')+btn('opml','导入 OPML'))+empty('不开启采集也能查看个人简报。AI 提炼会使用你的服务商额度。'),'','早晚报')
 case 3:return h+card('作息与专注',timeField('wake','计划起床')+timeField('start','开始工作')+timeField('sleep','目标入睡')+number('work','连续工作分钟',5,180)+number('rest','起身休息分钟',1,20)+number('grace','休息宽限分钟',1,10)+number('focus','专注分钟',1,180)+number('pause','专注间隔分钟',1,30)+option('noise','专注背景音',['安静','白噪音','系统音乐'])+option('breakMode','休息方式',['普通提醒','主题动画','自动休息'])+row('主题动画',btn('preview','加速预览 12 秒')),'','钟')+
 card('日常提醒',option('care','提醒时机',['智能合并','休息或空闲','只在休息','关闭'])+number('away','闲置几分钟视为离席',1,60)+toggle('autoReset','离席足够久重置本轮')+toggle('autoReturn','休息到点自动返回')+toggle('keepVideo','休息时避开全屏和播放器画面')+number('water','每日喝水目标（杯）',1,24)+number('exercise','每日运动目标（分钟）',1,240)+row('自定义间隔与启用项',btn('care','调整')),'','健康与成长')+
 card('活动时间线',toggle('activity','保存前台应用时段')+number('retain','记录保留天数',1,365)+toggle('attention','专注与切换识别')+number('sensitivity','45 秒内的切换阈值',3,15)+row('只存应用名和分类，不读取窗口标题',btn('privacy','管理记录')),'','图')
 case 4:return h+card('智能管家与自由度',option('execution','执行方式',['自动执行','重排前确认','纯顾问'])+toggle('autoPlan','按空档自动安排未排期待办')+option('learn','习惯学习',['自适应','只观察','关闭'])+number('nudgeLimit','每日主动建议上限',0,8)+toggle('coaching','习惯建议')+row('已学习的时间偏好',btn('patterns','查看或重置'))+row('自动排程记录',btn('history','查看调整')),'','模型')+
 card('记忆本',db.notes.filter(x=>x.kind==='记忆').map(x=>row(userText(x.text),bare('deleteJournal:'+x.id,'删除'))).join('')||empty('保存长期偏好，参与本机检索。'),btn('memory','记一条'),'书')
 case 5:return h+card('模型与密钥',row(esc(p().provider)+' · '+esc(p().model||'尚未选择模型'),btn('model','选择模型'))+toggle('share','对话时附加本地计划摘要和记忆')+empty('计划、提醒和基础口语指令可离线使用。云端对话会发送最近几轮消息。密钥用 Windows 当前账户加密保存。'),'','模型')+
 card('外部连接',toggle('watch','读取本机 ActivityWatch 活跃区间')+row('127.0.0.1:5600',btn('watch','测试连接'))+row('系统日历与任务',btn('ics','导入 / 导出'))+row('手机健康记录',btn('workout','导入运动'))+row('计划、日记、课题与习惯',btn('backup','导出')+btn('restore','导入')),'','日')
 }
}
function searchResults(term){
 const test=x=>String(x).toLowerCase().includes(term.toLowerCase())
 return [
 ...db.tasks.filter(t=>test(t.title+' '+(t.notes||''))).map(t=>['edit:'+t.id,'计划',t.title]),
 ...db.projects.filter(t=>test(t.title+t.goals+(t.records||[]).map(x=>x.text).join(''))).map(t=>['jumpProject:'+t.id,'课题',t.title]),
 ...db.dates.filter(t=>test(t.title)).map(t=>['date:'+t.id,'倒数日',t.title]),
 ...db.notes.filter(t=>test(t.text)).map(t=>['noteTask:'+t.id,t.kind,t.text]),
 ...db.library.filter(t=>test(t.title+t.text)).map(t=>['discuss:'+t.id,'资料',t.title]),
 ...['主题小猫城市开机','提醒声音语速音色快捷键语音','资讯来源订阅早晚报','久坐提醒活动时间线喝水休息','自动排程记忆管家','模型账户密钥连接'].flatMap((s,i)=>test(s)?[['set:'+i,'设置',settingsPages[i]]]:[])
 ].slice(0,12)
}
function messageList(){
 return (db.chats.find(t=>t.id===thread)?.messages||[]).map(m=>`<div class="bubble ${m.user?'you':''}">${userText(m.text)}${m.user?'':`<div class=row>${bare('speak:'+m.id,'朗读')}${bare('copy:'+m.id,'复制')}</div>`}</div>`).join('')
}
function drawChat(){
 const drawer=$('#drawer');drawer.hidden=!chatOpen;if(!chatOpen)return
 const current=$('#draft');if(current)draft=current.value
 const list=messageList()
 drawer.innerHTML=`<div class=bar><h2>随口说</h2><div class=row>${bare('threads','历史') }${bare('newThread',ico('加'),'新对话')}${bare('chat',ico('叉'),'关闭对话')}</div></div>
 <div class=bar>${bare('model',esc((p().model||'选择对话模型').slice(0,27)))}${stack.length?bare('undo','撤销'):''}</div>
 <div id=messages>${list||['今天还有什么安排','规划明天','本周复盘','工作多久了'].map(t=>row(t,btn('say:'+t,'↗'))).join('')}
 ${pending?card('操作预览',esc(pending.label),btn('apply','执行')+bare('reject','取消')):''}
 ${working?row('正在处理…',btn('stop','停止')):''}</div>
 <div class=input><textarea id=draft placeholder="说件事，或输入安排">${esc(draft)}</textarea><div class=bar>${btn('mic',ico('麦')+(voiceState?'结束':'说话'))}${voiceState?bare('cancelRec','丢弃'):bare('hold','按住说话') }${primary('send','发送')}</div></div><small id=recStatus>${esc(voiceState||'回车发送 · Shift + 回车换行')}</small>`
 $('#messages').scrollTop=$('#messages').scrollHeight
}
function updateTime(){
 if($('[data-a=rest]'))$('[data-a=rest]').textContent=live.remaining>0?'提前结束':'现在休息'
 if($('#mode'))$('#mode').textContent=(live.mode||'观察中')+' ⌄'
 if($('#worktime'))$('#worktime').textContent=live.remaining>0?'休息 '+Math.ceil(live.remaining/60)+' 分钟':Math.floor(live.active/60)+' / '+(live.cycle||p().work)+' 分钟'
 if($('#workbar'))$('#workbar').style.width=Math.min(100,live.active/60/(live.cycle||p().work)*100)+'%'
 if($('#focusText'))$('#focusText').textContent=db.focus?(db.focus.rest?'间隔 ':'专注 ')+Math.max(0,Math.ceil((db.focus.end-Date.now())/60000))+' 分 · 结束':'开始专注'
}
