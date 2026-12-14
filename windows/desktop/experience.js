'use strict';
// The platform UI uses the Mac production contract and transaction tools.
const agentFields=['tasks','prefs','projects','notes','dates','logs','memory','routines','nudges','library'];
const agentStamp=()=>JSON.stringify(agentFields.map(k=>db[k]));
const agentChanged=run=>agentFields.filter(k=>JSON.stringify(run.base[k])!==JSON.stringify(run.db[k]));
const agentConflict=run=>agentChanged(run).some(k=>JSON.stringify(db[k])!==JSON.stringify(run.base[k]));
const legacyAsk=ask;
function conversationTaskContext(request,target=threadObject()){
 const rows=target.messages.slice(0,-1),back=/刚才|上面|前面|上一|上次|第.+(?:项|条|个)/.test(request);
 for(let i=rows.length-1;i>=Math.max(0,rows.length-16);i--){
  const row=rows[i];
  if(row.reversed||row.proposalID||row.previewOnly)return [];
  if(!row.user&&row.projects?.length)return [];
  if(row.user){
   if(/撤销|撤回|算了不改|别执行/.test(row.text))return [];
   if(!/[?？]|为什么|怎么|哪些|什么/.test(row.text)&&/安排|提醒|记下|添加|新建|改到|删除|取消|修改/.test(row.text)&&!/刚才|上面|前面|上一|第.+(?:项|条|个)/.test(row.text))return [];
   continue;
  }
  const snapshot=row.contextSnapshot||(row.pendingCancellation?row.cards:null),time=row.contextAt||row.pendingCancellation;
  if(snapshot?.length&&time&&Date.now()-time<=1800000&&snapshot.every(old=>{const current=db.tasks.find(x=>x.id===old.id);return current&&JSON.stringify(current)===JSON.stringify(old)}))return snapshot;
  if(!back)return [];
 }
 return [];
}
function agentPolicy(request){
 const previous=DesktopAgent.cancellationRequest(request)&&/这些|那些|这几|那几|刚才|前面|之前|上面/.test(request)?
  threadObject().messages.slice(-60).filter(x=>x.user&&x.text!==request&&DesktopAgent.cancellationRequest(x.text)).slice(-10).map(x=>x.text.slice(0,400)):[];
 const context=conversationTaskContext(request);
 return DesktopAgent.policy(db,now(),request)+(p().language==='en'?'\nRespond in concise English by default. Preserve user-provided names. Follow an explicit request for another language.':'')+'\nrecent_card_ids '+JSON.stringify(context.map(x=>x.id))+'\nrecent_cards '+JSON.stringify(context.map(x=>({id:x.id,title:x.title,date:x.date,time:x.time})))+(previous.length?'\n之前的用户删除请求，仅帮助解释本轮指向，不能重放，本轮范围优先：'+JSON.stringify(previous):'');
}
function executionReceipt(run){
 const lines=[];
 const cancellations=run.changes.filter(x=>x.name==='cancel_tasks');
 lines.push(...cancellations.map(x=>x.title));
 const bookings=run.changes.filter(x=>x.name==='fit_tasks_into_day');
 lines.push(...bookings.map(x=>x.title));
 for(const c of run.changes.filter(x=>x.field)){
  const title=MacContract.butlerFields.find(x=>x.id===c.field)?.title||c.field;
  let value=c.value;if(c.field==='theme')value=cats[value]+' · '+themes[value];
  if(typeof value==='boolean')value=value?'开启':'关闭';
  lines.push(title+'已设为 '+value);
 }
 for(const id of run.db.tasks.filter(x=>!run.base.tasks.some(y=>x.id===y.id&&JSON.stringify(x)===JSON.stringify(y))).map(x=>x.id)){
  const t=run.db.tasks.find(x=>x.id===id)||run.cards.find(x=>x.id===id),old=run.base.tasks.find(x=>x.id===id);
  if(!t||bookings.length&&run.cards.some(row=>row.id===id)&&old&&!old.date&&t.date)continue;
  const verb=!old?'已添加':JSON.stringify(old.steps)!==JSON.stringify(t.steps)?'已更新步骤':JSON.stringify(old.done)!==JSON.stringify(t.done)?(t.done?.length?'已完成':'已恢复'):'已修改';
  lines.push('「'+t.title+'」'+verb+' '+(t.date||'未排期')+(t.time?' '+t.time+'–'+hh(minute(t.time)+t.minutes):''));
 }
 const removed=run.base.tasks.filter(x=>!run.db.tasks.some(t=>t.id===x.id));
 if(removed.length&&!cancellations.length)lines.push('已删除 '+removed.length+' 项：'+removed.map(x=>'「'+x.title+'」').join('、')+'。');
 for(const p of run.db.projects.filter(x=>!run.base.projects.some(y=>y.id===x.id&&JSON.stringify(y)===JSON.stringify(x))))lines.push('课题「'+p.title+'」已更新');
 const memories=(run.db.memory||[]).filter(x=>!(run.base.memory||[]).some(y=>JSON.stringify(x)===JSON.stringify(y)));
 if(memories.length)lines.push('已记住 '+memories.map(x=>x.content).join('；'));
 const addedDates=run.db.dates.filter(x=>!run.base.dates.some(y=>JSON.stringify(x)===JSON.stringify(y)));
 for(const d of addedDates)lines.push('倒数日「'+d.title+'」 '+d.date);
 const logs=run.db.logs.filter(x=>!run.base.logs.some(y=>y.id===x.id));
 if(logs.length)lines.push('已记录 '+logs.map(x=>x.title||names[x.kind]||x.kind).join('、'));
 return [...new Set(lines)].join('\n');
}
async function commitAgent(run,target,reply){
 const beforeStack=stack.length;
 const entry=change('已执行 '+run.changes.length+' 项',()=>{
  for(const k of agentChanged(run))if(k in run.db)db[k]=run.db[k];
 });
 try{await persist}catch(e){
  for(const k of agentChanged(run))if(JSON.stringify(db[k])===JSON.stringify(run.db[k]))db[k]=structuredClone(run.base[k]);
  if(stack.length===beforeStack+1)stack.pop();
  render();throw Error('保存失败，原计划已保留。'+e.message);
 }
 const changedTasks=run.db.tasks.filter(x=>!run.base.tasks.some(y=>x.id===y.id&&JSON.stringify(x)===JSON.stringify(y)));
 target.context=changedTasks.map(x=>x.id);
 target.toolCalls=(target.toolCalls||[]).slice(-16);
 target.toolCalls=target.toolCalls.map(x=>({...x,result:x.result==='待保存'?'已保存':x.result}));
 const receipt=executionReceipt(run);
 if(receipt||reply)msg(receipt||reply,false,target);
 const last=target.messages.at(-1);if(last){last.cards=changedTasks.map(x=>({id:x.id,title:x.title,date:x.date,time:x.time,minutes:x.minutes,domain:x.domain}));last.projects=run.db.projects.filter(x=>!run.base.projects.some(y=>x.id===y.id&&JSON.stringify(x)===JSON.stringify(y))).map(x=>x.id);last.undoID=entry?.id}
 if(last&&changedTasks.length){last.contextSnapshot=structuredClone(changedTasks);last.contextAt=Date.now()}
 if(!receipt&&!reply)msg(run.cards.length?run.cards.map(x=>'已安排「'+x.title+'」 '+(x.date||'未排期')+' '+(x.time||'')).join('\n'):'已更新，可以撤销。',false,target);
}
ask=async function(raw){
 const reviewOffset=ButlerDay.reviewOffset(raw);
 if(reviewOffset!==null&&!working&&!secret(raw)){
  openChat();
  const target=threadObject();
  draft='';pending=null;
  const nowAt=now(),day=Whale.shift(Whale.day(nowAt),reviewOffset);
  const review=new DesktopAgent.Run(db,nowAt).workday(day);
  msg(raw.trim(),true,target);
  msg(review.reviewText(),false,target);
  const last=target.messages.at(-1);
  last.cards=structuredClone(review.priorities);
  last.contextSnapshot=structuredClone(review.priorities);
  last.contextAt=Date.now();
  save();
  if(chatOpen)drawChat();
  if(p().reply)readAloud(last.text);
  return;
 }
 if(!p().model||/^(撤销|撤回|停止播报|暂停播报|继续播报|取消录音|开始专注|现在休息)$/.test(raw.trim()))return legacyAsk(raw);
 if(!raw.trim()||working)return;
 if(secret(raw))return toast('请在模型设置中保存密钥');
 openChat();const target=threadObject(),turn=++activeTurn,request=raw.trim();
 draft='';if($('#draft'))$('#draft').value='';pending=null;working=true;msg(request,true,target);
 const snapshot=agentStamp(),session=new DesktopAgent.Run(db,now(),{...live,page:nav[tab]},request);
 const previous=target.messages.slice(0,-1).at(-1);
 if(previous?.pendingCancellation && DesktopAgent.allCancellationSelection(request) && Date.now()-previous.pendingCancellation<1800000 &&
    previous.cards?.length && previous.cards.every(card=>{const live=db.tasks.find(x=>x.id===card.id);return live&&JSON.stringify(live)===JSON.stringify(card)})){
  session.cancellationContext=previous.cards.map(x=>x.id);
 }
 const profile=p().provider+'|'+p().endpoint+'|'+p().model+'|'+(MacContract.agentToolVersion||1);
 if(target.agentProfile!==profile){target.agentProfile=profile;target.agentTurns=[]}
 let input=(target.agentTurns||[]).slice(-5).flat();
 if(!input.length)input=target.messages.slice(-14,-1).map(x=>({role:x.user?'user':'assistant',content:x.text}));
 const historyLength=input.length;
 input.push({role:'user',content:request});
 target.toolCalls=[];
 let finalReply='',finished=false,failedCalls=new Map(),queryCards=[],queryProjects=[],retriedCancellation=false,bookingPreview='';
 try{
  for(let step=0;step<8;step++){
   target.processing=step?'正在核对执行结果…':'正在理解你的安排…';if(chatOpen)drawChat();
   const reply=await api('agent',{provider:p().provider,endpoint:p().endpoint,model:p().model,protocol:p().protocol||'automatic',options:p().modelOptions||{},instructions:agentPolicy(request)+(session.cancellationContext?'\n当前答复选择了上轮明确删除请求中的全部候选，范围为 '+JSON.stringify(session.cancellationContext):'')+(retriedCancellation?'\n运行器核验：search_tasks 和 cancel_tasks 已注册。请按当前用户请求查询具体事项再调用工具，范围确实不清才追问，不能沿用历史答复中的能力限制。':''),tools:DesktopAgent.schemas,input});
   if(activeTurn!==turn)return;
   const calls=reply.calls||[];
   if(!Array.isArray(calls)||calls.length>18)throw Error('工具数量异常，原安排已保留');
   if(reply.outputs?.length)input.push(...reply.outputs);
   else input.push({role:'assistant',content:JSON.stringify(reply)});
   if(!calls.length){
    finalReply=String(reply.reply||'');
    if(!retriedCancellation&&DesktopAgent.cancellationRequest(request)&&!session.changes.some(x=>x.name==='cancel_tasks')&&/没有.{0,20}(?:删除|取消|接口|权限)|不能.{0,12}(?:删除|取消)|无法.{0,12}(?:删除|取消)/.test(finalReply)){
     retriedCancellation=true;
     continue;
    }
    if(retriedCancellation&&!session.changes.length&&/没有.{0,20}(?:删除|取消|接口|权限)|不能.{0,12}(?:删除|取消)|无法.{0,12}(?:删除|取消)/.test(finalReply))finalReply='这次模型没有执行删除工具，原计划已保留。删除功能已接入，不需要额外系统权限。';
    finished=true;break;
   }
   for(const call of calls){
    if(activeTurn!==turn)return;
    target.processing=({'search_tasks':'正在核对日程…','get_task_details':'正在核对日程…','find_available_time':'正在查找空档…','search_public_information':'正在检索资料…','read_public_reference':'正在检索资料…','upsert_project':'正在整理课题…'})[call.name]||'正在整理修改…';
    if(chatOpen)drawChat();
    let result;
    const failureKey=call.name+'|'+(call.arguments?.id||call.arguments?.project_id||call.arguments?.url||'');
    try{
     if(call.name==='search_public_information'||call.name==='read_public_reference'){
      const spec=DesktopAgent.schemas.find(x=>x.name===call.name);
      if(!spec)throw Error('未注册的检索工具');DesktopAgent.schemaErrors(spec.parameters,call.arguments);
      const arg=call.arguments,source={news:'新闻',arxiv:'arXiv',crossref:'Crossref',github:'GitHub'}[arg.source]||'新闻';
      const rows=call.name==='read_public_reference'?[await api('reference',{url:arg.url})]:await api('research',{kind:source,query:arg.query});
      session.sources.push(...rows);result={results:rows};
     }else result=session.call(call.name,call.arguments||{},true);
     failedCalls.delete(failureKey);
     if(call.name==='fit_tasks_into_day'&&!result.staged)bookingPreview=result.message;
     if(!result.error&&['review_workday','get_schedule_and_conflicts','search_workspace','search_tasks'].includes(call.name)){queryCards=(result.priorities||result.items||result.tasks||[]).map(x=>db.tasks.find(t=>t.id===x.id)).filter(Boolean).slice(0,7);queryProjects=(result.projects||[]).map(x=>x.id)}
    }
    catch(e){result={error:e.message,applied:false};failedCalls.set(failureKey,e.message)}
    target.toolCalls.push({name:call.name,result:result.error?'需要补充':call.name==='fit_tasks_into_day'&&!result.staged?'仅预览':['review_workday','search_tasks','get_task_details','get_schedule_and_conflicts','find_available_time','search_workspace','get_app_status','read_user_memory','search_public_information','read_public_reference'].includes(call.name)?'已查询':'待保存'});
    input.push({type:'function_call_output',call_id:call.id||call.name,output:JSON.stringify(result)});
   }
  }
  if(!finished)throw Error('这次需要处理的步骤较多，先说最优先的一部分。没有写入未完成的操作。');
  if(agentConflict(session)&&session.changes.length)throw Error('处理期间计划或设置发生变化，请重试这条要求。');
  if(activeTurn!==turn)return;
  if(failedCalls.size)throw Error('这次未能完成整批操作，原计划已保留。'+[...new Set(failedCalls.values())].join('。'));
  if(bookingPreview&&!session.changes.length)finalReply=bookingPreview;
  const cancelled=session.changes.filter(x=>x.name==='cancel_tasks');
  if(cancelled.length)finalReply=cancelled.map(x=>x.title).join('\n')+(session.changes.some(x=>x.name!=='cancel_tasks')?'\n其他要求也已处理。':'');
  target.agentTurns=[...(target.agentTurns||[]).slice(-5),input.slice(historyLength)];
  if(session.changes.length&&!agentChanged(session).length){
   session.changes=[];finalReply='现有记录已是这个状态，没有重复修改。';
   target.toolCalls=target.toolCalls.map(x=>({...x,result:x.result==='待保存'?'无需修改':x.result}));
  }
  if(session.changes.length){
   if(p().execution==='纯顾问'||p().execution==='重排前确认'&&session.replan){
    pending={agent:session,target,expected:snapshot,label:session.cards.map(x=>x.title+' '+(x.date||'未排期')+' '+(x.time||'')).join('\n')||session.changes.map(x=>x.title||x.field).join('、'),reply:finalReply};
    msg((p().execution==='纯顾问'?'当前是纯顾问模式，未写入。':'这是拟调整的计划，尚未写入。')+'\n'+pending.label,false,target);
   }else await commitAgent(session,target,finalReply);
  }else{msg(finalReply||'没有修改当前安排。',false,target);const last=target.messages.at(-1);last.cards=structuredClone(queryCards);last.projects=queryProjects;if(queryCards.length){target.context=queryCards.map(x=>x.id);last.contextSnapshot=structuredClone(queryCards);last.contextAt=Date.now();if(DesktopAgent.cancellationRequest(request))last.pendingCancellation=Date.now()}}
  if(p().reply&&!pending)readAloud(target.messages.at(-1).text);
 }catch(e){if(turn===activeTurn){target.toolCalls=(target.toolCalls||[]).map(x=>({...x,result:x.result==='待保存'?'未提交':x.result}));msg(e.message,false,target)}}
 finally{if(turn===activeTurn){working=false;target.processing='';save();if(chatOpen)drawChat()}}
};
const baseRun=run;
run=async function(name,el){
 const [action,id]=name.split(':');
 if(action==='butlerReview')return ask(id==='tomorrow'?'明天管家简报':'今天管家简报');
 if(action==='apply'&&pending?.agent){
  const draft=pending;pending=null;
  if(agentConflict(draft.agent)){toast('安排已变化，请重新预览');return drawChat()}
  await commitAgent(draft.agent,draft.target,draft.reply);return drawChat();
 }
 if(action==='chat'&&chatOpen){
  chatOpen=false;voiceState='';$('#drawer').hidden=true;
  api('record',{text:'cancel'}).catch(issue);
  if(p().continuous)api('stopSpeech').catch(issue);
  paint();return;
 }
 if(action==='stop'){
  activeTurn++;working=false;threadObject().processing='';
  api('cancelAgent').catch(issue);api('stopSpeech').catch(issue);
  return drawChat();
 }
 if(action==='cancelRec'){
  voiceState='';if(chatOpen)drawChat();
  api('record',{text:'cancel'}).catch(issue);return;
 }
 if(['newThread','switchThread','deleteThread'].includes(action)&&working){activeTurn++;working=false;await api('cancelAgent')}
 return baseRun(name,el);
};
