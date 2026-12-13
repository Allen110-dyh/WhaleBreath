'use strict'
const Butler=(()=>{
 const {day,shift,date,hh,minute,uid,monday}=Whale
 const digits='零一二三四五六七八九'
 function cn(s){
  return s.replace(/([一二两三四五六七八九十零]{1,3})(?=点|时|分|月|号|日|分钟)/g,a=>{
   const v=a.replaceAll('两','二'),f=v.split('十')
   return f.length>1?String(10*(f[0]?digits.indexOf(f[0]):1)+(f[1]?digits.indexOf(f[1]):0)):String(+Array.from(v,c=>digits.indexOf(c)).join(''))
  })
 }
 function parse(raw,now){
  const today=day(now)
  let s=cn(raw.replaceAll('：',':').replace(/(今晚|今天|今早)(.+)到(明天|次日)/,'$1$2到')).replace(/(\d)点半/g,'$1:30'),d='',end=0
  const offset=s.match(/(\d+)(分钟|小时)后/)
  if(offset){
   let t=new Date(+now+(+offset[1])*(offset[2]==='小时'?3600:60)*1000)
   return {date:day(t),time:hh(t.getHours()*60+t.getMinutes()),title:s.replace(offset[0],'').replace(/^.*?(提醒我|叫我)/,''),minutes:30}
  }
  s=s.replace(/(?:(\d{4})[年/-])?(\d{1,2})[月/-](\d{1,2})[日号]?/,(_,y,m,n)=>{
    d=(y||today.slice(0,4))+'-'+Whale.pad(m)+'-'+Whale.pad(n)
    if(!y&&d<today)d=Number(today.slice(0,4))+1+d.slice(4)
    return ''
  }).replace(/大后天|后天|明天|明早|明晚|今天|今晚|今早/,a=>{
    d=shift(today,({大后天:3,后天:2,明天:1,明早:1,明晚:1})[a]||0)
    return a.endsWith('晚')?'晚上':a.endsWith('早')?'上午':''
  }).replace(/(下下|下|本|这)?(?:周|星期|礼拜)([一二三四五六日天])/,(_,lead,w)=>{
    d=shift(monday(today),('一二三四五六日'.indexOf(w==='天'?'日':w))+({下下:14,下:7}[lead]||0))
    if(!lead&&d<today)d=shift(d,7)
    return ''
  })
  let times=[],pm=false
  s=s.replace(/(凌晨|早上|清晨|上午|中午|下午|傍晚|晚上)?\s*(\d{1,2})(?:[:](\d\d)|[点时](?:(\d{1,2})分?)?)/g,(_,part,h,m,n)=>{
   let hour=+h,min=+(m||n||0)
   if(hour>23||min>59)throw Error('请核对时刻')
   if(part)pm=/下午|晚上|傍晚/.test(part)||part==='中午'&&hour<11
   if(!part&&!times.length&&hour>0&&hour<=6)pm=true
   if(hour<12&&pm)hour+=12
   if(part==='凌晨'&&hour===12)hour=0
   times.push(hour*60+min);return '@'
  })
  let repeat=/每天|每日/.test(s)?'每天':/工作日/.test(s)?'工作日':/每周/.test(s)?'每周':'单次'
  if(!d&&times.length){d=today;if(times[0]<now.getHours()*60+now.getMinutes()&&repeat==='单次')d=shift(today,1)}
  if(!d&&repeat!=='单次')d=today
  let duration=s.match(/(\d+)(分钟|小时)/)
  let minutes=times.length>1?((times[1]-times[0]+1440)%1440||1440):duration?+duration[1]*(duration[2]==='小时'?60:1):null
  let title=s.replace(/@(?:到|至|-|~)@/g,'').replaceAll('@','').replace(/(\d+)(分钟|小时)/,'')
    .replace(/^(?:好[的吧]?|麻烦你|请|给我|帮我|记得|我想|我需要|我要|把|将|每天|每周|每日|工作日|提醒我|提醒|叫我|记一下|记下|记个|添加|新增|新建|安排一下|安排|设置|一个|一条|待办|任务|日程|的?时候|那个|这[个条项]|在|到|[，,、：: ]|去(?=去))+/,'')
    .replace(/(?:改到|改成|移到|推到|挪到|调到|提前到|调整到|推迟到|换到|吧|一下|就好|[，,。！？? ])+$/,'').trim()
  return {date:d,time:times.length?hh(times[0]):'',title,minutes,repeat}
 }
 const settingKeys={音量:'volume',播报音量:'volume',语速:'speed',工作时间:'work',工作时长:'work',久坐:'work',休息时间:'rest',休息时长:'rest',专注时长:'focus',喝水目标:'water',起床:'wake',入睡:'sleep',睡觉:'sleep',开始工作:'start',早报:'am',晚报:'pm',停顿:'pauseSeconds',音色:'voice',声音:'voice'}
 function local(input,state,ctx,now){
  let s=input.trim().replace(/[。！]+$/,'').replace(/[，, ]*(?:请|帮我|给我)?(?:加入|加进|放到|记入)(?:我的)?(?:计划|日程|待办)(?:里|中)?$/,'')
  const dateNow=day(now)
  if(/^(取消|算了|别改了|不用了|不要了)$/.test(s))return {answer:'好的，保留当前安排。'}
  if(/不要|假如|假设|别动|先别|先不|不用|只是问|仅讨论|只想问/.test(s))return {answer:'没有修改。你可以继续讨论这个安排。'}
  if(/^(撤销|撤回|回退|恢复上一[步次]|算了撤销)/.test(s))return {command:'undo'}
  if(/(工作多久|专注多久|下次休息|切换.*次)/.test(s))return {command:'status'}
  if(/(本周复盘|周总结|回顾这周)/.test(s))return {command:'review'}
  if(/^(帮我)?(规划|安排一下|预排)(今天|明天|下周)(的计划)?$/.test(s))return {command:'schedule:'+(/下周/.test(s)?'week':/明天/.test(s)?'tomorrow':'today')}
  if(/^(?:帮我)?(?:联网搜[索一下]*|联网查|搜集|查资料|搜索)/.test(s))return {command:'lookup',query:s.replace(/^.*?(联网搜[索一下]*|联网查|搜集|查资料|搜索)/,'')}
  if(/^(查找|找一下|检索|查笔记)/.test(s))return {command:'find',query:s.replace(/^(查找|找一下|检索|查笔记)/,'')}
  const question=/[?？]|为什么|怎么办|如何|怎么样|要不要|好不好|是否|多少/.test(s)&&!/(能不能|可不可以).*(帮我|改到|提醒我|移到)/.test(s)
  if(/(安排|计划|日程|待办|有啥|要做|做什么|有什么|空档|几点)/.test(s)&&(/查|哪些|有什么|什么|几点|空档|有啥|看看|列出|有没有/.test(s)||question)&&!/改到|移到|安排到/.test(s)){
    let arg=parse(s,now),d=arg.date||dateNow
    if(/空档/.test(s)){
     let temp={...state,tasks:[...state.tasks.filter(t=>t.date),{id:'temp',title:'空档',minutes:arg.minutes||30}]}
     let slot=Whale.schedule(temp,d,d===dateNow?now.getHours()*60+now.getMinutes()+1:0,1,1)[0]
     return {answer:slot?d+' '+slot.time+' 有 '+slot.minutes+' 分钟空档。':'当天没有匹配的空档。'}
    }
    const rows=/未排期/.test(s)?state.tasks.filter(t=>!t.date&&!t.done?.length):Whale.on(state,d)
    return {answer:(/未排期/.test(s)?'未排期':d)+'\n'+(rows.map((t,i)=>(i+1)+'. '+(t.time||'')+' '+t.title+(Whale.completed(t,d)?' ✓':'')).join('\n')||'暂时没有安排。'),context:rows.map(x=>x.id)}
  }
  if(question)return null
  const parts=s.split(/[；;\n]|[，,](?=(?:然后|另外|再|明天|后天|下周|今天|每天|上午|下午|晚上|[零一二三四五六七八九十两]+点|\d|把|将|提醒|打开|关闭|改成|换成|顺便))/).map(x=>x.replace(/^(然后|另外|顺便|再帮我)/,'').trim()).filter(Boolean)
  if(parts.length>1){
    let previous=''
    const results=parts.map(part=>{
      let explicit=part.match(/明天|今天|后天|下周[一二三四五六日天]|周[一二三四五六日天]/)?.[0]
      if(!explicit&&/^(上午|下午|晚上|早上|[\d零一二三四五六七八九十两]+点)/.test(part))part=previous+part
      if(explicit)previous=explicit
      return local(part,state,ctx,now)
    })
    if(results.every(x=>x?.actions))return {actions:results.flatMap(x=>x.actions)}
    if(results.some(x=>x?.actions)||parts.some(x=>/改|删|取消/.test(x)))return null
  }
  const one=x=>({actions:[x]})
  if(/^(?:帮我)?(?:开始|进入|开个)(?:一轮|一次)?专注/.test(s))return {command:'focus'}
  if(/^(现在休息|开始休息|歇会儿|我要休息)$/.test(s))return {command:'rest'}
  if(/^(暂停|继续|停止)(播报|朗读|阅读)?$/.test(s))return {command:'playback',control:s.slice(0,2)}
  if(/^(?:记录|记下|我)?(?:喝了水|喝水|喝了一杯水|拉伸|运动了|远眺|护肤|微笑)/.test(s)&&!s.includes('提醒')){
   for(let [k,n] of Object.entries(Whale.names))if(s.includes(n)||k==='water'&&s.includes('喝')||k==='stretch'&&s.includes('拉伸'))return one({op:'log',key:k,minutes:parse(s,now).minutes||0})
  }
  if(/^(?:帮我)?(?:记住|记录偏好|笔记|随手记|写日记)/.test(s))return one({op:'note',title:s.replace(/^.*?(记住|记录偏好|笔记|随手记|写日记)[：: ]?/,''),kind:s.includes('记住')?'记忆':s.includes('日记')?'日记':'随手记'})
  if(/(课题|研究方向|我要研究|我在研究)/.test(s)&&!/安排|改到|提醒/.test(s)){
    let title=s.replace(/^(?:我想|我要|我在|请|帮我|新建|记录|添加|我的|研究的|研究方向|研究课题|课题|是|为|研究|[：: ]+)+/,'')
    let a=title.split(/(?:的?研究)?目标[是为：:]?/)
    return one({op:'project',title:a[0].replace(/[，,。 ]+$/,''),goals:a[1]||''})
  }
  if(/^(?:导师反馈|科研进展|实验进展|课题进展|科研卡点|下一步[：:])/ .test(s))return one({op:'record',title:s.replace(/^[^：:，,]{3,5}[：:，,]?/,''),kind:s.slice(0,4)})
  const choice=Whale.cats.findIndex((k,i)=>s.includes(k)||s.includes(Whale.themes[i])||i===5&&s.includes('鲸娘'))
  if(choice>=0&&/换|改|切|用|主题/.test(s))return one({op:'setting',key:'theme',value:choice})
  if(/深色|浅色/.test(s))return one({op:'setting',key:'dark',value:s.includes('深色')?'深色':'浅色'})
  for(let [k,v] of Object.entries({自动排程:'autoPlan',新闻采集:'news',自动采集:'news',休息语音:'careSpeak',语音提醒:'speak',小猫声音:'petSound',提示音:'chime',连续对话:'continuous',早报:'morning',晚报:'evening'})){
    if(s.includes(k)&&/打开|开启|停用|关闭/.test(s))return one({op:'setting',key:v,value:/打开|开启/.test(s)})
  }
  if(/调小|调大|小一点|大一点|轻一点|响一点/.test(s))return one({op:'setting',key:'volume',value:Math.max(0,Math.min(100,state.prefs.volume+(/小|轻/.test(s)?-10:10)))})
  let voice=s.match(/(男|女)声([一二三123])?/)
  if(voice)return one({op:'setting',key:/早报|晚报/.test(s)?'briefVoice':'voice',value:(voice[1]==='男'?4:1)+Math.max(0,'一二三'.indexOf(voice[2])>=0?'一二三'.indexOf(voice[2]):Number(voice[2]||1)-1)})
  for(let [k,key] of Object.entries(settingKeys)){
   if(!s.includes(k)||!/调|改|换|设|变|每次/.test(s))continue
   if(['wake','sleep','start','am','pm'].includes(key)){
    let value=parse(s,now).time
    if(value)return one({op:'setting',key,value})
   }else{
    let n=cn(s.replace(/百分之([一二三四五六七八九十]+)/,'$1分')).match(/\d+(?:\.\d+)?/)
    if(n)return one({op:'setting',key,value:Number(n[0])})
   }
  }
  let when=parse(s,now)
  if(/倒数日|纪念日/.test(s)&&when.date)return one({op:'date',title:when.title.replace(/倒数日|纪念日|设为|设置为/g,'').trim(),date:when.date})
  const del=/删除|删掉|取消|移除/.test(s)
  const done=/已完成|做完了|标为完成|标记完成|完成了/.test(s)
  const delta=cn(s.replace(/半个?小时/,'30分钟')).match(/(推迟|延后|后移|提前|往后推|往前挪|推后|晚|早)(\d+)(分钟|小时)/)
  const move=!!delta||/改到|移到|调到|改成|挪到|换到|提前到|推迟到|顺延|往后推|往前挪|重新安排/.test(s)
  const num=s.match(/第([一二三四五六七八九\d])个/)
  let hit=state.tasks.filter(t=>s.includes(t.title)&&!Whale.completed(t,dateNow))
  if(hit.length>1)hit=hit.filter(a=>!hit.some(b=>b.title!==a.title&&b.title.includes(a.title)))
  const pronoun=!!delta||/刚才|上一个|这条|它|那个|这一项|这个|第.个/.test(s)||when.title.length<2
  if(move||del||done||pronoun&&(when.date||when.time)){
   let id=num?ctx[Number(num[1]||0)-1]||ctx[digits.indexOf(num[1])-1]:hit.length===1?hit[0].id:pronoun&&ctx.length===1?ctx[0]:null
   if(!id){
    let opts=hit.length?hit:state.tasks.filter(x=>ctx.includes(x.id))
    if(opts.length>1)return {answer:'要改哪一项？请说序号。\n'+opts.map((t,i)=>(i+1)+'. '+t.title+' '+(t.date||'')).join('\n'),context:opts.map(x=>x.id),follow:s}
    return null
   }
   let row=state.tasks.find(x=>x.id===id)
   if(!row)return null
   if(delta){
    if(!row.date||!row.time)return {answer:'这项还没有时间，请给出具体开始时刻。',context:[id]}
    const minutes=+delta[2]*(delta[3]==='小时'?60:1)*(/提前|往前|早/.test(delta[1])?-1:1)
    const stamp=new Date(row.date+'T'+row.time);stamp.setMinutes(stamp.getMinutes()+minutes)
    return one({op:'move',id,date:day(stamp),time:hh(stamp.getHours()*60+stamp.getMinutes())})
   }
   if(!/今天|明天|后天|今早|今晚|明早|明晚|周|星期|月|号|日|\d{4}-/.test(s)&&row.date)when.date=row.date
   if(del||done)return one({op:del?'delete':'complete',id})
   return one({op:'move',id,date:when.date,time:when.time,minutes:when.minutes})
  }
  if(/改|移到|调整|删除|取消|稍后|推迟|提前|挪|替换/.test(s)&&hit.length)return null
  if(when.title&&(when.date||/提醒我|记下|新增|新建|待办|添加|安排一下|帮我安排/.test(s))){
   if(hit.length===1&&!hit[0].date&&when.date)return one({op:'move',id:hit[0].id,date:when.date,time:when.time})
   return one({op:'add',...when,minutes:when.minutes||60})
  }
  return null
 }
 return {parse,local}
})()
if(typeof module!=='undefined')module.exports=Butler
