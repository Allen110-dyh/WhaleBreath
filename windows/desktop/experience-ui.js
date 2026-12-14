'use strict';
const originalModel=Whale.model;
Whale.model=function(old={},day){
 const db=originalModel(old,day),d=MacContract.defaults,s=d.settings;
 const defaults={
  autoPlan:true,polish:d.briefs.polish,briefLength:'精简',pmOrder:['回顾','待办','日程','天气','下一步'],briefOrder:['日程','待办','天气','资讯'],
  cueVolume:s.volume,alarmSound:s.alarmSound,chime:s.sound,gentleSound:s.gentleSound,restEndSound:s.restEndSound,restMusic:s.restMusic,
  startDashboard:s.startDashboard,armed:s.autoStart,hideTaskbar:false,avatar:'跟随主题',showPetTools:false,catCoat:0,restBackdrop:'深海',forceBreaks:d.life.forceBreaks,
  passive:s.passiveMinutes,switchingHints:true,night:s.night,bedtime:s.bedtime,windDown:s.windDownMinutes,nightMinutes:s.nightMinutes,workCue:s.workCue,wakeAlarm:s.wakeAlarm,
  speechProvider:d.speech.provider,speechEndpoint:d.speech.endpoint,speechModel:d.speech.model,customVoice:d.speech.customVoice,
  bargeIn:d.speech.bargeIn,terms:Object.entries(d.speech.terms).map(([a,b])=>a+'='+b).join('\n'),
  autoAdjust:d.smart.autoAdjust,autoLimit:d.smart.limit,ignoreTimePattern:false,ignoreDurations:false,newsPersonalization:true,completionStyle:'主动补全',coachingTone:'科学',coachingDomains:CrossPlatform.domainIDs.slice(),sprintUntil:0,
  skinMorning:true,skinEvening:true,skinMorningAt:s.wake,skinEveningAt:'23:15',skinCycle:['清洁、保湿','修护','清洁、保湿','修护'],preferredHour:-1,researchMinutes:25,
  onFocusCommand:'',offFocusCommand:'',dailyUsageSummary:true
 };
 for(const [k,v] of Object.entries(defaults))if(db.prefs[k]===undefined)db.prefs[k]=structuredClone(v);
 if(db.prefs.mode!=='自动'&&db.prefs.modeUntil==null)db.prefs.modeUntil=Date.now()+120*60000;
 if(old.version===3&&old.prefs?.fixedDefaults===undefined)db.prefs.fixedDefaults=['work','start'].filter(k=>old.prefs[k]!=null&&old.prefs[k]!==Whale.defaults[k]);
 db.memory??=[];db.nudges??=[];db.routines??=[];db.interests??=[];db.briefHistory??=[];
 return db;
};
const basePaint=paint;
paint=function(){
 basePaint();
 if(NativeArt.avatarWhale)document.body.style.setProperty('--whale','url("'+NativeArt.avatarWhale+'")');
 const theme=p().theme,dark=document.body.classList.contains('dark');
 const table=[
 ['604732','F0CE9F','594433','FBF7EC','292825','E7DDC9','ADA691','52574D'],
 ['136647','95E7C0','186746','F0F7E9','112E28','D0EACA','80B196','22644E'],
 ['6033AB','CEBEFF','6041AF','F1ECFF','201C3D','C6B6FA','9382E8','51439B'],
 ['9A2755','FFB1CB','AC315D','FFF0F3','361D30','F9C3D4','E688A8','AC386A'],
 ['9C431B','FFB18A','A6441E','FFF2DF','40222A','FFC393','F19262','BD5138'],
 ['08639C','85DBFF','096698','E5F6FF','102D46','ACE4F8','70C1E1','2783BB']
 ][theme]||[];
 const st=document.body.style;
 for(const [k,v] of Object.entries({brand:table[dark?1:0],action:table[2],sky:table[dark?4:3],horizon:table[5],far:table[6],near:table[7]}))if(v)st.setProperty('--'+k,'#'+v);
 st.setProperty('--rgb',(table[0]||'136647').match(/../g).map(x=>parseInt(x,16)).join(' '));
 document.body.classList.toggle('drawer-open',chatOpen);
};
const baseMascot=mascot;
mascot=function(i=p().theme){return p().avatar==='隐藏'?'':baseMascot(p().avatar==='流体小鲸'?5:i)};
const onlineVoiceChoices=()=>voices.slice(1).map((value,i)=>[value,p().language==='en'?value:(MacContract.edgeVoices?.[i]?.name||value)]);
function settingChoices(key,title,values){
 return '<div class="setting-choice-row"><span>'+esc(title)+'</span><div class="segment choice-segment" role="radiogroup" aria-label="'+esc(title)+'">'+values.map(item=>{const [value,label]=Array.isArray(item)?item:[item,item];return '<button type="button" role="radio" data-pref="'+key+'" data-value="'+esc(value)+'" aria-checked="'+(p()[key]===value)+'" tabindex="'+(p()[key]===value?0:-1)+'" class="'+(p()[key]===value?'sel':'')+'">'+esc(label)+'</button>'}).join('')+'</div></div>';
}
const settingNumber=(key,title,lo,hi,step=1)=>row(title,input('p.'+key,p()[key],'','number',`min="${lo}" max="${hi}" step="${step}"`));
function themePicker(){
 const scheme=document.body.classList.contains('dark')?'Dark':'Light';
 return '<div class=themegrid>'+cats.map((name,i)=>`<button data-a="theme:${i}" style="--option-rgb:var(--theme-${i})" class="theme-option ${p().theme===i?'selected':''}" aria-label="${name} · ${themes[i]}" aria-pressed="${p().theme===i}"><span class=theme-scene><img alt="" src="${NativeArt['theme'+scheme+i]}"></span><span>${AppI18n.translate(name,p().language)} · ${AppI18n.translate(themes[i],p().language)}</span>${p().theme===i?'<i class=selected-mark>✓</i>':''}</button>`).join('')+'</div>';
}
options=function(){
 const h=seg('set',settingsPages,settings);
 switch(settings){
 case 0:return h+card('主题',themePicker()+empty('选小猫会同步桌面伙伴。鲸娘陪你看今日和休息提醒，桌面保留上一只猫。')+
 '<div class="inner-divider"></div><div class="theme-preferences"><div class="appearance-options">'+
 settingChoices('dark','明暗模式',['跟随系统','浅色','深色'])+settingChoices('avatar','陪伴头像',['跟随主题','流体小鲸','隐藏'])+
 '</div><div class="launch-options">'+toggle('hideTaskbar','隐藏任务栏图标')+toggle('startDashboard','启动时打开主窗口')+toggle('armed','启动时开始陪伴')+'</div></div>','','设置')+
 card('',option('language','界面语言',[['zh','中文'],['en','English']])+empty('更改语言不会翻译或改写你的计划、笔记和对话。'),'','设置')+
 card('桌面小猫',settingChoices('pet','出现时机',[['常驻','桌面常驻'],['仅休息','仅休息时'],['隐藏','隐藏']])+row('选择小猫',btn('catPicker','换只猫'))+
 settingNumber('petSize','大小 %',80,125,5)+toggle('showPetTools','常显互动按钮')+toggle('petSound','小猫声音')+settingNumber('catVolume','小猫音量 %',0,100)+
 empty('点鼻子听猫叫，摸头听呼噜，拖动身体换位置。右键打开换猫面板。')+row('位置',btn('resetPet','移回右下角')),'','星')+
 card('天气与数据',row('天气城市',btn('city',esc(p().city||'搜索城市')))+row('日程与健康记录',btn('calendarImport','导入日历')+btn('workout','导入运动')),'','日')+card('', '<details><summary>更多通用设置</summary>'+toggle('startup','登录时启动')+toggle('motion','动态效果')+'</details>','','设置');
 case 1:return h+card('定时静音',row(Date.now()<p().quietTo?'当前临时静音中':'按本机时间执行',btn('mute',Date.now()<p().quietTo?'结束临时静音':'临时静音'))+
 toggle('quietEnabled','启用定时静音')+'<div class="quiet-clocks">'+field('开始',input('p.quietStart',p().quietStart,'','time'))+field('结束',input('p.quietEnd',p().quietEnd,'','time'))+'</div>'+empty('静音优先于闹钟、语音播报、提示音和小猫叫声；文字提醒保留。')+empty('支持跨夜；开始和结束相同表示全天静音。临时静音独立生效。')+toggle('speak','日程语音提醒和定时播报')+toggle('careSpeak','休息时语音提醒喝水、护眼等')+toggle('reply','朗读小鲸的回答')+toggle('continuous','连续对话，答完后再听一句'),'','麦')+
 card('语音输入',option('recordKey','全局录音　'+esc(hotkeys.mic||''),['Ctrl+Shift+R','Ctrl+Alt+R','Ctrl+Shift+Space','关闭'])+option('paletteKey','指令条　'+esc(hotkeys.palette||''),['Ctrl+Shift+K','Ctrl+Alt+K','Alt+Shift+Space','关闭'])+
 toggle('automaticVoice','停顿后自动发送')+settingNumber('pauseSeconds','等候停顿（秒）',1,10,.5)+row('默认等候 3.5 秒，可随时手动发送',btn('resetTiming','恢复默认'))+
 toggle('bargeIn','语音对话中允许说「暂停播报」或「下一条」'),'','麦')+
 card('自然语音',empty('默认在线晓晓，无需 API 密钥。朗读文字会发送到微软，也可以按需选择离线语音。')+option('engine','语音引擎',['自动选择自然语音','离线普通话','本机 Qwen','在线自然语音','系统语音','微软 Edge','Azure'])+
 option('voice','对话与提醒音色',p().engine==='系统语音'?voices:((p().engine==='微软 Edge'||p().engine==='自动选择自然语音'||p().engine==='在线自然语音'&&p().speechProvider==='edge')?onlineVoiceChoices():voices.slice(1)))+option('briefVoice','早晚报音色',['跟随对话',...voices.slice(1)])+
 settingNumber('speed','语速',.65,1.7,.05)+settingNumber('volume','播报音量 %',0,100)+row('语音配置',btn('voiceService','配置语音服务')+btn('runtime','离线与免费普通话')+btn('tryVoice','试听'))+
 empty('一次播报使用固定音色和语速。合成失败会明确提示，不会中途换成另一种声音。')+row('术语词典',btn('terms','编辑读音')),'','麦')+
 card('提示音',toggle('alarmSound','事项只显示文字时播放提示音')+toggle('chime','休息到点提示音')+toggle('gentleSound','日常轻提醒提示音')+toggle('restEndSound','休息结束提示音')+
 option('tone','活动提示音',['轻铃','木音','水滴','陶瓷','竖琴'])+settingNumber('cueVolume','提示音量 %',0,100),'','钟');
 case 2:return h+card('每日播报',['早报','睡前安排','午间提醒'].map((n,i)=>row(box('p.'+['morning','evening','midday'][i],n,p()[['morning','evening','midday'][i]]),input('p.'+['am','pm','noon'][i],p()[['am','pm','noon'][i]],'','time'))).join('')+
 option('briefLength','播报长度',['精简','展开'])+settingNumber('readLimit','资讯条数上限',1,12)+row('播报顺序',btn('briefOrder:am','早报栏目')+btn('briefOrder:pm','晚报栏目')),'','钟')+
 card('主题与来源',toggle('news','自动采集每日新闻')+toggle('polish','AI 提炼关键事实')+toggle('newsPersonalization','根据主动阅读与收藏调整排序')+
 row('资讯来源',btn('topics','订阅主题')+btn('feed','新增 RSS')+btn('opml','导入 OPML'))+
 p().sources.map((x,i)=>row(esc(x.name),bare('dropFeed:'+i,'移除'))).join('')+
 empty('关闭采集后仍可查看个人安排。AI 提炼使用当前所选模型。每条资讯保留来源和日期。'),'','早晚报');
 case 3:return h+card('作息与专注',timeField('wake','计划起床')+timeField('start','开始工作')+timeField('sleep','目标入睡')+
 settingNumber('work','久坐提醒（分钟）',5,180)+settingNumber('rest','起身休息（分钟）',1,20)+settingNumber('focus','专注（分钟）',1,180)+settingNumber('pause','专注间隔（分钟）',1,30)+
 option('noise','专注背景音',['安静','白噪音','系统音乐'])+row('专注开始与结束动作',btn('focusCommands','设置本机动作')),'','钟')+
 card('休息提醒',toggle('forceBreaks','宽限结束直接进入呼吸休息页')+option('restBackdrop','休息页背景',['深海','夜色','暮雾'])+
 option('breakMode','主题干扰',['普通提醒','主题动画','自动休息'])+settingNumber('grace','休息宽限（分钟）',1,10)+toggle('keepVideo','视频继续播放时保留原画面')+toggle('autoReturn','主动休息到点自动返回')+row('桌面主题动画',btn('preview','加速预览 12 秒')),'','钟')+
 card('情境识别',toggle('autoReset','较长时间没有交互时自动重置久坐计时')+settingNumber('away','无操作后判断可能离席（分钟）',2,30)+settingNumber('passive','连续播放观察（分钟）',15,180)+
 toggle('attention','自动识别专注、切换与娱乐')+toggle('switchingHints','频繁切换时给出轻提示')+settingNumber('sensitivity','45 秒内的切换阈值',3,15),'','图')+
 card('日常提醒',option('care','提醒时机',['智能合并','休息或空闲','只在休息','关闭'])+
 settingNumber('water','每天喝水目标（杯）',1,20)+settingNumber('exercise','每天运动目标（分钟）',5,240)+row('喝水、护眼、拉伸与微笑',btn('care','调整间隔与开关'))+
 toggle('bedtime','睡前收尾')+toggle('night','午夜后看屏提醒')+toggle('skinMorning','晨间护肤')+toggle('skinEvening','晚间护肤')+
 row('护理清单',btn('skinCycle','调整护肤循环'))+row('长期习惯',btn('habitEditor','添加服药或自定义习惯')+btn('routines','管理定时任务')),'','健康与成长')+
 card('前台活动时间线',toggle('activity','保存前台应用时段')+settingNumber('retain','保留天数',1,365)+toggle('dailyUsageSummary','晚报回顾应用使用情况')+row('应用分类与排除项',btn('privacy','管理记录')),'','图');
 case 4:return h+card('智能管家与自由度',toggle('autoPlan','根据空档安排待办')+option('execution','执行方式',['自动执行','重排前确认','纯顾问'])+
 option('completionStyle','缺少时间时',['主动补全','缺少细节时询问'])+toggle('coaching','主动改善生活节律')+
 option('coachingTone','提醒语气',['温和','科学','直接'])+settingNumber('nudgeLimit','每天主动建议上限',0,8)+
 row('参与陪伴的分域',btn('coachingDomains','选择分域'))+row('赶稿免打扰',btn('sprint',p().sprintUntil>Date.now()?'结束免打扰':'免打扰 1 小时')),'','模型')+
 card('习惯学习',option('learn','学习方式',['自适应','只观察','关闭'])+toggle('autoAdjust','自动调整仍可移动的安排')+
 settingNumber('autoLimit','每次最多调整几项',1,8)+option('preferredHour','深度工作偏好',[[-1,'按实际记录'],[-2,'不限制'],...Array.from({length:18},(_,i)=>[i+6,(i+6)+' 点'])])+
 toggle('ignoreTimePattern','不从历史记录学习时间偏好')+toggle('ignoreDurations','不从历史记录学习任务用时')+
 row('观察结果与撤销',btn('patterns','已学习的偏好')+btn('history','自动调整记录')),'','图')+memoryCard();
 default:return h+card('连接设置',row('对话模型',btn('model',esc(p().provider+' · '+(p().model||'选择模型'))))+
 toggle('share','对话时附加计划摘要和偏好记忆')+toggle('watch','连接本机 ActivityWatch')+row('ActivityWatch',btn('watch','测试连接'))+
 row('本地数据',btn('backup','导出')+btn('restore','导入'))+row('运动与日程',btn('workout','导入运动')+btn('calendarImport','导入日历'))+
 empty('密钥只在当前 Windows 账户加密保存。对话模型与语音服务独立选择。'),'','模型');
 }
};
function memoryCard(){
 const kinds={profile:'个人资料',energyCurve:'精力节律',activeProject:'进行中的课题',habitPattern:'习惯',preference:'偏好',boundary:'边界'};
 let rows='';
 for(const [title,filter] of [['个人资料与边界',x=>x.pinned||['profile','boundary'].includes(x.category)],['对话里记下的事',x=>!x.pinned&&!['profile','boundary'].includes(x.category)&&x.source!=='行为学习'],['习惯观察',x=>!x.pinned&&x.source==='行为学习']]){
  const list=(db.memory||[]).filter(filter);if(!list.length)continue;
  rows+='<h3>'+title+'</h3>'+list.map(x=>row('<p>'+userText(x.content)+'</p><small>'+esc(kinds[x.category]||x.category)+' · '+esc(x.source)+'</small>',bare('editMemory:'+x.id,'编辑')+bare('pinMemory:'+x.id,x.pinned?'解锁':'锁定')+bare('removeMemory:'+x.id,'删除'))).join('');
 }
 return card('记忆本',rows||empty('有特别的时间偏好，可以在这里记下。'),btn('editMemory','记一条'),'书');
}
function memoryEditor(id){
 const m=db.memory.find(x=>x.id===id)||{id:uid(),category:'preference',content:'',source:'用户口述'};
 dialog('偏好记忆',field('用途',select('category',[['profile','个人资料'],['energyCurve','精力节律'],['activeProject','进行中的课题'],['habitPattern','习惯'],['preference','偏好'],['boundary','边界']],m.category))+
 field('内容',area('content',m.content,'例如 上午 10 点前不排深度科研'))+box('pinned','锁定这条记忆',m.pinned),'保存',f=>change('已保存记忆',()=>{Object.assign(m,{content:f.content.trim(),category:f.category,pinned:!!f.pinned,updatedAt:Date.now()});if(!id)db.memory.push(m)}));
}
function routineEditor(id){
 const a=DesktopAutomation.routines(db).find(x=>x.id===id)||{id:uid(),purpose:'wellbeing',title:'',time:'09:00',enabled:true};
 dialog('定时习惯',field('名称',input('title',a.title,'例如 服药','text','required'))+field('用途',select('purpose',[['wellbeing','自定义习惯'],['skinMorning','晨间护肤'],['skinEvening','晚间护肤'],['weeklyReflection','周复盘'],['miniDiary','微日记']],a.purpose))+
 field('每天',input('time',a.time,'','time','required'))+box('enabled','开启提醒',a.enabled)+box('voice','语音念出',a.voice)+field('提醒内容',area('prompt',a.prompt||'')),'保存',f=>change('已保存定时习惯',()=>{Object.assign(a,f,{enabled:!!f.enabled,voice:!!f.voice});if(!db.routines.some(x=>x.id===a.id))db.routines.push(a)}),id?bare('dropRoutine:'+id,'移除'):'');
}
function routinesDialog(){
 dialog('定时任务',DesktopAutomation.routines(db).map(x=>row(userText(x.time+' '+x.title),btn('routine:'+x.id,'编辑'))).join('')+btn('habitEditor','添加习惯'));
}
const uiRun=run;
run=async function(name,el){
 const [a,id]=name.split(':');
 const set=(label,fn)=>change(label,fn);
 if(a==='editMemory')return memoryEditor(id);
 if(a==='pinMemory')return set('已更新记忆锁定',()=>{let m=db.memory.find(x=>x.id===id);if(m)m.pinned=!m.pinned});
 if(a==='removeMemory')return set('已移除记忆',()=>db.memory=db.memory.filter(x=>x.id!==id));
 if(a==='sprint')return set('已更新免打扰',()=>p().sprintUntil=p().sprintUntil>Date.now()?0:Date.now()+3600000);
 if(a==='resetTiming')return set('已恢复默认停顿',()=>p().pauseSeconds=3.5);
 if(a==='habitEditor')return routineEditor();
 if(a==='routine')return routineEditor(id);
 if(a==='dropRoutine'){set('已移除定时习惯',()=>db.routines=db.routines.filter(x=>x.id!==id));return routinesDialog()}
 if(a==='routines')return routinesDialog();
 if(a==='coachingDomains')return dialog('陪伴分域',CrossPlatform.domainIDs.map((d,i)=>box(d,domains[i],p().coachingDomains.includes(d))).join(''),'保存',f=>set('已更新陪伴分域',()=>p().coachingDomains=CrossPlatform.domainIDs.filter(d=>f[d])));
 if(a==='catPicker')return dialog('换只猫','<div class=themegrid>'+cats.slice(0,5).map((n,i)=>btn('pickCoat:'+i,baseMascot(i).replaceAll('button','span')+'<b>'+n+'</b>','choice')).join('')+'</div>');
 if(a==='pickCoat'){set('已换小猫',()=>{p().catCoat=+id;if(p().theme!==5)p().theme=+id});return closeDialog()}
 if(a==='voiceService')return voiceServiceDialog();
 if(a==='focusCommands')return dialog('专注本机动作',field('开始专注时运行',input('on',p().onFocusCommand,'选择已保存的本机命令或快捷方式路径'))+field('结束专注时运行',input('off',p().offFocusCommand)),'保存',f=>set('已保存专注动作',()=>{p().onFocusCommand=f.on;p().offFocusCommand=f.off}));
 if(a==='briefOrder')return briefingOrderDialog(id);
 return uiRun(name,el);
};
function voiceServiceDialog(){
 const providers=MacContract.speechProviders.map(x=>[x.id,x.title]);
 dialog('语音服务',field('提供商',select('service',providers,p().speechProvider))+
 field('Azure 区域',input('region',p().region))+
 field('兼容或本机 Qwen 地址',input('endpoint',p().speechEndpoint,'https://example.com/v1/audio/speech'))+
 field('模型',input('model',p().speechModel))+field('专属音色 ID（可选）',input('voice',p().customVoice))+
 field('语音专用密钥 · 留空沿用',input('key','','仅保存在本机','password','autocomplete=off')),'保存',async f=>{
  const service=f.service,scope=service==='azure'?f.region:f.endpoint;
  if(f.key)services=await api('credentials',{provider:service==='azure'?'Azure':'Speech:'+service,endpoint:scope,key:f.key});
  change('已更新语音服务',()=>Object.assign(p(),{speechProvider:service,region:f.region,speechEndpoint:f.endpoint,speechModel:f.model,customVoice:f.voice}));
 });
}
function briefingOrderDialog(kind){
 const key=kind==='pm'?'pmOrder':'briefOrder',all=['日程','待办','天气','资讯','回顾','下一步'];
 dialog(kind==='pm'?'晚报栏目与顺序':'早报栏目与顺序',all.map(x=>box('b'+x,x,p()[key].includes(x))).join('')+field('顺序 · 用逗号分隔',input('order',p()[key].join('，'))),'保存',f=>{
  const order=f.order.split(/[，,、]/).map(x=>x.trim()).filter(x=>all.includes(x)&&f['b'+x]);
  for(const x of all)if(f['b'+x]&&!order.includes(x))order.push(x);
  change('已更新播报栏目',()=>p()[key]=[...new Set(order)]);
 });
}
const originalDrawChat=drawChat;
drawChat=function(){
 const focus=$('#draft')===document.activeElement,selection=$('#draft')?[ $('#draft').selectionStart,$('#draft').selectionEnd ]:null;
 const old=$('#messages'),atBottom=!old||old.scrollHeight-old.scrollTop-old.clientHeight<40,scroll=old?.scrollTop;
 originalDrawChat();
 if(!chatOpen)return;
 const t=threadObject();
 if(!t.messages.length){
  const labels=p().language==='en'?['Review today','Review tomorrow']:['今天管家简报','明天管家简报'];
  $('#messages').insertAdjacentHTML('beforeend','<div class="row wrap">'+
   btn('butlerReview:today',labels[0])+btn('butlerReview:tomorrow',labels[1])+'</div>');
 }
 if(working&&t.processing)$('#messages').insertAdjacentHTML('beforeend','<p class=processing role=status>'+esc(t.processing)+'</p>');
 if(t.toolCalls?.length)$('#messages').insertAdjacentHTML('beforeend','<details class=tools-used><summary>本次处理了 '+t.toolCalls.length+' 步</summary>'+t.toolCalls.map(x=>'<p>'+esc(MacContract.agentTools.find(a=>a.name===x.name)?.description.slice(0,25)||x.name)+' · '+esc(x.result)+'</p>').join('')+'</details>');
 if(!atBottom&&old)$('#messages').scrollTop=scroll;else $('#messages').scrollTop=$('#messages').scrollHeight;
 if(focus&&selection){$('#draft').focus();$('#draft').setSelectionRange(...selection)}
};

Whale.summary=(db,evening,at)=>DesktopBrief.build(db,evening,at).map(x=>x.text);
const originalBriefing=briefing;
briefing=function(){
 if(showLibrary)return originalBriefing();
 const parts=DesktopBrief.build(db,brief===1),list=DesktopBrief.newsOrder(db),read=db.news.filter(x=>db.newsRead.includes(x.url));
 return card('早晚报','<div class=bar>'+seg('brief',['早报','晚报'],brief)+'<div class=row>'+bare('set:2','播报设置')+primary('readBrief',ico('播')+'收听')+'</div></div>'+
 '<div class=brief-parts>'+parts.map(x=>'<article><small>'+userText(x.title)+'</small><p>'+userText(x.text)+'</p></article>').join('')+'</div>'+
 (brief===1?btn('carry','顺延未完成的事项'):''),'','早晚报')+
 card('每日新闻','<div class=bar>'+toggle('news','自动采集')+bare('set:2','调整主题与来源')+'</div>'+
 (p().news?newsList(list.slice(0,3))+(list.length>3?'<details class=news-more><summary>更多资讯 · '+(list.length-3)+'</summary>'+newsList(list.slice(3))+'</details>':'')+
 (read.length?'<details class=news-more><summary>已读 · '+read.length+'</summary>'+newsList(read)+'</details>':''):empty('每日新闻已关闭。'))+
 (newsError?'<p class=warn>'+esc(newsError)+'</p>':''),btn('refresh',fetching?'正在更新…':'刷新')+btn('library','个人资料库'),'早晚报');
};

const legacyLandscape=landscape;
landscape=function(i){
 const scheme=document.body.classList.contains('dark')?'Dark':'Light',url=NativeArt['scene'+scheme+i];
 return url?'<img class=land alt="" src="'+url+'">':legacyLandscape(i);
};

let showTodayDone=false;
home=function(){
 const d=today(),g=now().getHours(),report=CrossPlatform.overview(db,now(),Whale),lead=report.lead;
 const hero='<div class=hero>'+landscape(p().theme)+'<div><strong>'+now().toLocaleDateString(p().language==='en'?'en-US':'zh-CN',{month:'long',day:'numeric',weekday:'long'})+'</strong><h1>'+(g<6?'夜深了':g<11?'早上好':g<14?'中午好':g<18?'下午好':'晚上好')+'</h1><div class="row wrap">'+btn('mode','<span id=mode></span>','status')+(db.weather?.day===d?'<span class=weather>'+userText(db.weather.text)+'</span>':bare('city','选择天气城市'))+'</div></div>'+mascot()+'</div>';
 const search='<div class=search>'+ico('搜')+'<input id=quick placeholder="搜索、记待办或问小鲸" value="'+esc(query)+'"><div class=row id=qbtn>'+quickBtns()+'</div>'+primary('mic',ico('麦'))+'</div><div id=results hidden></div>';
 let context='';
 if(p().activity&&p().attention&&p().learn==='自适应'&&p().coaching&&p().sprintUntil<Date.now()&&live.mode==='频繁切换')context=card('',row('最近切换较多，先收拢到眼前这一步。',lead?btn('edit:'+lead.id,'查看任务'):bare('plan:0','待办清单')));
 const latest=db.autoHistory[0];if(latest&&latest.at.startsWith(d))context+=card('',row('小鲸已安排 '+latest.items.length+' 项',btn('history','查看调整')+bare('unschedule:'+latest.id,'撤销')));
 const rows=[lead,...report.rows].filter(Boolean).filter(x=>x.date||x===lead).slice(0,5);
 const proposal=Whale.schedule(db,shift(d,1),0,3,1);
 const left=card('今日聚焦',(lead?'<small class=accent>'+report.phase+'</small>':empty(report.phase))+
 rows.map(x=>task(x,x.date||d,true)).join('')+
 (lead&&!lead.date?bare('placeOne:'+lead.id,'排进空档'):'')+
 (proposal.length?'<div class=next-plan><div class=bar><b>明天预排</b>'+bare('schedule:tomorrow','查看建议')+'</div>'+proposal.map(t=>'<p>'+t.time+'–'+hh(minute(t.time)+t.minutes)+'　'+userText(t.title)+'</p>').join('')+'</div>':'')+
 '<div class=bar>'+bare('todayDone','已完成 '+report.finished.length+'　未排期 '+report.unplaced)+bare('edit',ico('加')+'新建')+'</div>'+
 (showTodayDone?report.finished.map(t=>task(t,d,true)).join(''):'')+
 '<div class=quick-note><input id=todayQuick placeholder="快速记一件事">'+bare('todayAdd','添加')+'</div>',bare('plan:1','打开计划'),'计划');
 const headlines=DesktopBrief.newsOrder(db).slice(0,4);
 const right=card('早晚报',(headlines.length?headlines.map(x=>'<div class=headline><small class=accent>'+esc(x.topic||'资讯')+'</small>'+bare('original:'+x.id,userText(x.title)+' ↗')+'</div>').join(''):empty(p().news?'暂时没有新资讯':'每日新闻已关闭'))+
 '<div class=grow></div>'+bare('readBrief',(Whale.quiet(p(),now())||p().quietTo>Date.now()?'查看':'收听')+(g>=18||g<6?'晚报':'早报')),bare('tab:2','打开早晚报'),'早晚报');
 const controls=card('', '<div class=two><div><div class=bar><b id=worktime></b>'+btn('focus','<span id=focusText></span>')+'</div><div class=progress><i id=workbar></i></div></div><div><div class=bar><b>喝水 '+tally('water')+' / '+p().water+' 杯</b>'+btn('log:water','记一杯')+'</div><div class=progress><i style="width:'+Math.min(100,tally('water')/p().water*100)+'%"></i></div></div></div>'+
 '<div class=bar style="margin-top:12px">'+bare('set:3','查看与调整作息提醒')+bare('rest',live.remaining>0?'提前结束':'现在休息')+'</div>');
 return hero+search+context+(db.dates.length?dateCards():'')+'<div class="two today-pair">'+left+right+'</div>'+controls+(!db.dates.length?dateCards():'');
};
const homeRun=run;
run=async function(name,el){
 const [a,id]=name.split(':');
 if(a==='todayDone'){showTodayDone=!showTodayDone;return render()}
 if(a==='todayAdd'){
  const v=$('#todayQuick').value.trim();if(!v)return;
  const r=Butler.parse(v,now());change('已记入待办',()=>db.tasks.push(makeTask({...r,title:r.title||v})));return;
 }
 if(a==='placeOne'){
  const t=db.tasks.find(t=>t.id===id);if(!t)return;
  const slots=DesktopAgent.slots(db,today(),t.minutes,CrossPlatform.domainIDs[t.domain],now());
  if(!slots.length)return toast('今天没有合适的连续空档');
  return reschedule(t,today(),slots[0].start_at.slice(11));
 }
 return homeRun(name,el);
};
document.addEventListener('keydown',e=>{
 if(e.key==='Enter'&&e.target.id==='todayQuick'){e.preventDefault();run('todayAdd').catch(issue)}
});

const oldSchedule=Whale.schedule;
Whale.schedule=(db,day,after=0,limit=3,span=3)=>DesktopAutomation.schedule(db,day,after,limit,span);
const beforeAutoPulse=pulse;
let autoPlanAt=0,lastAutoKey='';
pulse=function(value){
 beforeAutoPulse(value);
 const eligible=!value.protected&&!value.locked&&!voiceState&&!working&&!$('#dialog').open;
 if(eligible){
  const due=DesktopAutomation.dueRoutines(db,now());
  if(due.length){
   for(const r of due)db.reminded['routine'+r.id+today()]=today();
   const text=due.map(r=>r.title+'，'+(r.tonight?.date===today()?r.tonight.text:r.prompt||r.title)).join('。');
   api('notify',{text});if(p().speak&&due.some(r=>r.voice))readAloud(text);
   save();
  }
 }
 if(!eligible||!p().autoPlan||!p().autoAdjust||p().execution!=='自动执行'||p().completionStyle!=='主动补全'||p().sprintUntil>Date.now()||Date.now()<db.planPause||minute(clock())<minute(p().start))return;
 const signature=JSON.stringify([today(),db.tasks.map(x=>[x.id,x.date,x.time,x.auto,x.done]),p().start,p().sleep]);
 if(signature===lastAutoKey||Date.now()-autoPlanAt<60000)return;
 autoPlanAt=Date.now();lastAutoKey=signature;
 const changes=DesktopAutomation.schedule(db,today(),minute(clock())+5,p().autoLimit||3,3);
 if(!changes.length)return;
 change('小鲸已安排 '+changes.length+' 项',()=>{
  for(const slot of changes){const task=db.tasks.find(t=>t.id===slot.id);if(task)Object.assign(task,{date:slot.date,time:slot.time,minutes:slot.minutes,auto:true})}
  db.autoHistory.unshift({id:uid(),at:today()+' '+clock(),items:changes,changes});db.autoHistory=db.autoHistory.slice(0,40);
 });
};
const beforeRoutineRun=run;
run=async function(name,el){
 const [a,id]=name.split(':');
 if(a==='skinCycle'){
  return dialog('护肤清单与循环',field('晨间清单',area('morning',p().skinMorningText||'按晨间护理清单走一遍'))+field('晚间循环 · 每行一轮',area('steps',(p().skinCycle||[]).join('\n')))+field('仅今晚调整（可选）',input('tonight',p().skinTonight?.date===today()?p().skinTonight.text:'')),'保存',f=>change('已更新护理清单',()=>{p().skinMorningText=f.morning;p().skinCycle=f.steps.split('\n').map(x=>x.trim()).filter(Boolean);p().skinAnchor??=today();p().skinTonight=f.tonight?{date:today(),text:f.tonight}:null}));
 }
 if(a==='unschedule'){
  const history=db.autoHistory.find(x=>x.id===id);
  if(history?.changes){
   if(history.changes.some(c=>{const t=db.tasks.find(t=>t.id===c.id);return !t||!t.auto||t.date!==c.date||t.time!==c.time||t.done?.length}))return toast('部分事项已手动修改或完成，保留当前安排。');
   return change('已撤销自动排程',()=>{for(const c of history.changes)Object.assign(db.tasks.find(t=>t.id===c.id),c.before);db.autoHistory=db.autoHistory.filter(x=>x!==history);db.planPause=Date.now()+86400000});
  }
 }
 return beforeRoutineRun(name,el);
};

const calendarRun=run;
run=async function(name,el){
 const [a,x,y]=name.split(':');
 if(a==='unfold'){p().expandedFolds??=[];p().expandedFolds.push([+x,+y]);return render()}
 if(a==='compactHours')return change('已调整时间轴密度',()=>p().compactHours=!p().compactHours);
 return calendarRun(name,el);
};

const stylePaint=paint;
let lastNativeDark;
paint=function(){
 stylePaint();
 const dark=document.body.classList.contains('dark');
 if(lastNativeDark!==dark){lastNativeDark=dark;api('appearance',{enabled:dark}).catch(()=>{})}
};
matchMedia('(prefers-color-scheme: dark)').addEventListener('change',()=>{if(db)paint()});

let voiceReading=null,voiceWaiting=[];
readAloud=function(text,briefing=false,automatic=false){
 if(Whale.quiet(p(),now())||p().quietTo>Date.now())return toast('静音时段，保留文字');
 const parts=String(text).split(/\n+/).map(DesktopBrief.clean).filter(x=>/[\p{L}\p{N}]/u.test(x));
 if(!parts.length)return;
 const kind=briefing?'brief':automatic?'reminder':chatOpen&&p().reply?'reply':'user';
 if(automatic&&(speaking||voiceState||working)){
  voiceWaiting.push({text,briefing,at:Date.now()});voiceWaiting=voiceWaiting.slice(-4);return;
 }
 replay=text;window.speechKind=kind;
 voiceReading={parts,index:0,count:parts.length,loading:true,paused:false,voice:briefing&&p().briefVoice!=='跟随对话'?p().briefVoice:p().voice};
 drawReading();
 api('speak',{text:parts.join('\n'),parts,kind,voice:voiceReading.voice}).catch(e=>{voiceReading=null;drawReading();issue(e)});
};
function drawReading(){
 $('#player')?.remove();$('#readingBar')?.remove();
 if(!voiceReading||!speaking&&!voiceReading.loading)return;
 const r=voiceReading;
 const label=r.loading?'正在准备声音':r.paused?'已暂停':'正在朗读';
 const button=(a,title,disabled)=>'<button type=button data-a="'+a+'" '+(disabled?'disabled':'')+'>'+title+'</button>';
 $('#workspace').insertAdjacentHTML('beforeend','<footer id=readingBar><div class=grow><small>'+label+' · '+esc(r.voice)+' · '+(r.index+1)+' / '+r.count+'</small><p>'+esc(r.parts[r.index]||'').slice(0,80)+'</p></div><div class=row>'+
 button('prevSpeech','上一条',r.loading||r.index===0)+button('toggleSpeech',r.paused?'继续':'暂停',r.loading)+button('nextSpeech','下一条',r.loading||r.index+1>=r.count)+button('stopSpeech','停止',false)+'</div></footer>');
}
const beforeReadingDeliver=window.deliver;
window.deliver=function(event,value){
 beforeReadingDeliver(event,value);
 if(event==='speechPaused'&&voiceReading){voiceReading.paused=value;drawReading()}
 if(event==='speechProgress'&&voiceReading){voiceReading.loading=false;voiceReading.index=value.index;voiceReading.count=value.count;drawReading()}
 if(event==='speaking'){
  if(!value)voiceReading=null;
  drawReading();
 }
 if(event==='speechEnd'&&voiceWaiting.length&&!voiceState&&window.speechKind!=='reply'){
  const pending=voiceWaiting.filter(x=>Date.now()-x.at<10*60000);voiceWaiting=[];
  if(pending.length)readAloud(pending.map(x=>x.text).join('\n'),pending.every(x=>x.briefing),true);
 }
 if(event==='transcript'&&!voiceState&&!working&&voiceWaiting.length&&!chatOpen){
  const item=voiceWaiting.shift();if(Date.now()-item.at<600000)readAloud(item.text,item.briefing,true);
 }
};
const beforeReadingRender=render;
render=function(...args){beforeReadingRender(...args);drawReading()};
const readingRun=run;
run=async function(name,el){
 if(name==='stopSpeech'){voiceReading=null;voiceWaiting=[];drawReading();return api('stopSpeech')}
 if(name==='prevSpeech'||name==='nextSpeech')return api('voiceControl',{text:name==='prevSpeech'?'上一条':'下一条'});
 if(name==='toggleSpeech'){if(!voiceReading)return;voiceReading.paused=!voiceReading.paused;drawReading();return api('voiceControl',{text:voiceReading.paused?'暂停':'继续'})}
 return readingRun(name,el);
};

async function learnNewsInterest(row,weight){
 if(!row||!p().news||p().learn!=='自适应'||!p().newsPersonalization||!row.topic||!row.time||Date.now()-new Date(row.time)>36*3600000)return;
 const fingerprint=row.title.toLowerCase().replace(/[\s\p{P}]/gu,'');
 const bytes=await crypto.subtle.digest('SHA-256',new TextEncoder().encode(fingerprint));
 const event=Array.from(new Uint8Array(bytes).slice(0,16),b=>b.toString(16).padStart(2,'0')).join('');
 const recent=db.interests.filter(x=>Date.now()-x.at<28*86400000),old=recent.find(x=>x.event===event);
 if(old&&old.weight>=weight)return;
 if(old)recent.splice(recent.indexOf(old),1);
 recent.push({event,topic:row.topic,weight,at:Date.now()});db.interests=recent.slice(-96);save();
}
const newsInterestRun=run;
run=async function(name,el){
 const [a,id]=name.split(':'),rank={original:1,markRead:2,discuss:3,saveRef:4,readTask:5}[a];
 if(rank)learnNewsInterest(ref(id),rank).catch(()=>{});
 return newsInterestRun(name,el);
};

const listTask=task;
task=function(t,d=t.date||today(),compact=false){
 let row=listTask(t,d,compact);
 const marker=bare('edit:'+t.id,ico('笔'),'编辑'+t.title);
 row=row.replace(marker,bare('starTask:'+t.id,t.star?'★':'☆','标星')+marker);
 if(t.steps?.length&&!completed(t,d))row='<div class=task-with-steps>'+row+'<div class=subtasks>'+t.steps.map((step,i)=>'<button type=button class=bare data-a="stepTask:'+t.id+':'+i+'" aria-pressed="'+!!step.date+'"><span class=small-check>'+(step.date?'✓':'')+'</span><span style="'+(step.date?'text-decoration:line-through;opacity:.65':'')+'">'+userText(step.title)+'</span></button>').join('')+'</div></div>';
 return row;
};
const detailRun=run;
run=async function(name,el){
 const [a,id,index]=name.split(':');
 if(a==='starTask')return change('已更新标星',()=>{const t=db.tasks.find(t=>t.id===id);if(t)t.star=!t.star});
 if(a==='stepTask')return change('已更新子步骤',()=>{const t=db.tasks.find(t=>t.id===id),s=t?.steps?.[+index];if(s)s.date=s.date?'':today()});
 return detailRun(name,el);
};

const habitFlow=new HabitLearning.ResearchFlow();
let lastLearningPulse=null,pendingInputPause=null,lockedLearning=null,learningStart=null,learningStartDay='',policyStamp='';
function habitScene(role){return ({literature:'document',simulation:'development',coding:'development',video:'player'})[role]||role||'other'}
function recordHabitEvidence(topic,answer,moment,extra={}){
 if(p().learn==='关闭'||p().armed===false)return false;
 db.habitMemory??={events:[]};
 const saved=HabitLearning.record(db.habitMemory,{moment,topic,answer,...extra},Date.now()/1000);if(saved)save();return saved;
}
const beforeLearningPulse=pulse;
pulse=function(value){
 const t=Date.now()/1000,scene=habitScene(value.kind),previous=lastLearningPulse;
 db.habitMemory??={events:[]};p().fixedDefaults??=[];
 if(value.locked){
  if(!lockedLearning&&previous)lockedLearning={at:t,scene:habitScene(previous.kind),desk:previous.active||0,natural:!previous.protected&&!previous.prompt&&previous.remaining<=0,engaged:(previous.active||0)>=Math.min(600,p().work*30)};
 }else{
  if(lockedLearning&&previous&&value.idle<=30){
   const gap=lockedLearning;lockedLearning=null;
   if(gap.engaged&&gap.natural&&t-gap.at>=p().rest*60&&t-gap.at<=1800)recordHabitEvidence('screenGap','observed',HabitLearning.moment(gap.at,gap.scene),{seconds:Math.round(gap.desk)});
  }
  const eligible=!value.protected&&!value.prompt&&value.remaining<=0&&p().learn!=='关闭';
  if(eligible&&previous&&t-previous.at<=6&&previous.kind===value.kind&&!value.changed){
   if(previous.idle<60&&value.idle>=60&&value.idle<66&&value.active-value.idle>=300)pendingInputPause={moment:HabitLearning.moment(t-value.idle,scene),seconds:Math.round(value.active-value.idle)};
   if(pendingInputPause&&t-pendingInputPause.moment.at>600)pendingInputPause=null;
   if(pendingInputPause&&value.idle<=3){recordHabitEvidence('inputPause','observed',pendingInputPause.moment,{seconds:pendingInputPause.seconds});pendingInputPause=null}
  }else pendingInputPause=null;
  const minute=now().getHours()*60+now().getMinutes();
  if(eligible&&['ai','document','development'].includes(scene)&&value.idle<=90&&Math.abs(minute-Whale.minute(p().start))<=120&&learningStartDay!==today()){
   if(!learningStart)learningStart={at:t,minute};
   if(t-learningStart.at>=300){recordHabitEvidence('dayStart','observed',HabitLearning.moment(learningStart.at,scene),{seconds:learningStart.minute*60});learningStartDay=today();learningStart=null}
  }else learningStart=null;
 }
 const policy=HabitLearning.plan(db.habitMemory,HabitLearning.moment(t,scene),value.app||'',Object.keys(p().intervals).filter(k=>p().intervals[k]>0));
 db.learnedProfile=policy;
 const stamp=JSON.stringify([Math.floor(t/60),value.app,p().learn,p().work,p().fixedDefaults,policy.screenMinute,policy.startMinute,policy.action,policy.inferredMode]);
 if(stamp!==policyStamp){
  policyStamp=stamp;
  api('behaviorProfile',{work:HabitLearning.cycle(p(),policy),text:p().learn==='自适应'?policy.action||'':'',kind:p().learn==='自适应'?policy.inferredMode||'':'',app:value.app||''}).catch(()=>{});
 }
 const planned=on(db,today()).some(x=>x.domain===0&&x.time&&minute>=Whale.minute(x.time)&&minute<Whale.minute(x.time)+x.minutes);
 if(habitFlow.update({role:value.kind,idle:value.idle||0,audio:value.category==='娱乐',video:value.category==='娱乐',transitions:value.changed?1:0,planned,enabled:p().activity&&p().attention&&p().learn==='自适应'},t)&&value.mode==='频繁切换')value={...value,mode:'科研资料切换'};
 lastLearningPulse={...value,at:t};
 beforeLearningPulse(value);
};
const beforeLearningDeliver=window.deliver;
window.deliver=function(event,value){
 if(event==='event'){
  const t=Date.now()/1000,m=HabitLearning.moment(t,habitScene(live.kind));
  if(value==='skip')recordHabitEvidence('move','declined',m);
  if(value==='complete')recordHabitEvidence('move','completed',m);
 }
 beforeLearningDeliver(event,value);
};
document.addEventListener('change',e=>{
 const key=e.target.name?.replace(/^p\./,'');
 if(['work','start'].includes(key)){p().fixedDefaults??=[];if(!p().fixedDefaults.includes(key))p().fixedDefaults.push(key);save()}
 if(key==='mode'&&p().mode!=='自动'){
  const label=({工作:'work',阅读:'course',娱乐:'leisure',会议:'meeting'})[p().mode];
  if(label)recordHabitEvidence('label','labeled',HabitLearning.moment(Date.now()/1000,habitScene(live.kind)),{app:live.app,label});
 }
});
const profileRun=run;
run=async function(name,el){
 if(name==='patterns'){
  const h=db.learnedProfile||HabitLearning.plan(db.habitMemory||{},HabitLearning.moment(Date.now()/1000,'other'),live.app||'');
  return dialog('习惯学习',row('已有记录',h.records+' 条 · '+h.days+' 天')+
   row('当前时段',esc(h.timeRange+' · '+h.scene))+
   row('稳定工作节奏',h.screenMinute!=null?h.screenMinute+' 分钟 · '+h.screenDays+' 天样本':'样本不足，沿用默认间隔')+
   row('开始工作的规律',h.startMinute!=null?hh(h.startMinute)+' · '+h.startDays+' 天样本':'继续观察')+
   row('熟悉的休息动作',esc(h.action?names[h.action]:'继续观察'))+
   row('本轮建议间隔',HabitLearning.cycle(p(),h)+' 分钟')+
   row('自动学习',btn('unlockLearning','允许调整默认间隔与开始时间')+btn('clearLearning','重置观察'))+
   empty('至少跨三天的记录形成证据后再调整。手动设定的间隔保持锁定，观察模式只记录。'));
 }
 if(name==='unlockLearning')return change('已允许按习惯调整',()=>p().fixedDefaults=[]);
 if(name==='clearLearning')return change('已重置行为学习',()=>{db.habitMemory={events:[],since:Date.now()/1000};db.patterns={};db.learnedProfile=null});
 return profileRun(name,el);
};

const catalogRun=run;
run=async function(name,el){
 if(name==='importCatalog'){
  const items=await api('chooseFolder',{text:'catalog'});
  if(!Array.isArray(items)||!items.length)return;
  catalogItems=items;catalogFor=formValue('provider')+formValue('endpoint')+(formValue('protocol')||'automatic');filterCatalog();
  if($('#catalogInfo'))$('#catalogInfo').textContent='已导入 '+items.length+' 个模型，可以从列表选择。';
  return;
 }
 return catalogRun(name,el);
};

const focusSafeRender=render;
render=function(...args){
 const active=document.activeElement;
 let draftState=null;
 if(active?.closest('#view')&&(active.tagName==='TEXTAREA'||active.tagName==='INPUT'&&['text','search','number'].includes(active.type))){
  const selector=active.id?'#'+CSS.escape(active.id):active.name?'[name="'+CSS.escape(active.name)+'"]':null;
  if(selector)draftState={selector,value:active.value,start:active.selectionStart,end:active.selectionEnd};
 }
 focusSafeRender(...args);
 if(draftState){
  const replacement=$(draftState.selector);
  if(replacement){replacement.value=draftState.value;replacement.focus({preventScroll:true});if(typeof draftState.start==='number')try{replacement.setSelectionRange(draftState.start,draftState.end)}catch{}}
 }
};

messageList=function(){
 return (db.chats.find(t=>t.id===thread)?.messages||[]).map(m=>{
  const buttons=m.user?'':'<div class=row>'+bare('speak:'+m.id,'朗读')+bare('copy:'+m.id,'复制')+(m.undoID&&!m.reversed?bare('undoMessage:'+m.id,'撤销本次'):'')+'</div>';
  const cards=(m.cards||[]).map(snapshot=>{
   const current=db.tasks.find(t=>t.id===snapshot.id);
   if(!current)return '<div class=removed-card>'+userText(snapshot.title)+' · 已移除</div>';
   return '<div class=chat-task-card>'+task(current,current.date||today(),true)+'</div>';
  }).join('');
  const projects=(m.projects||[]).map(id=>{
   const project=db.projects.find(p=>p.id===id);return project?'<div class=chat-task-card><div class=bar><b>'+userText(project.title)+'</b>'+bare('jumpProject:'+id,'打开课题')+'</div>'+Whale.goalRows(project.goals).slice(0,4).map(x=>'<p><small>'+esc(x.timing)+'</small> '+esc(x.body)+'</p>').join('')+'</div>':'';
  }).join('');
  return '<div class="bubble '+(m.user?'you':'')+'">'+userText(m.text)+(m.reversed?'<small> · 已撤销</small>':'')+buttons+'</div>'+cards+projects;
 }).join('');
};
function reversedField(current,before,after){
 if(Array.isArray(before)&&Array.isArray(after)&&Array.isArray(current)&&before.concat(after).every(x=>x&&typeof x==='object')){
  const key=x=>x.id||x.kind+'|'+x.date;
  const prev=new Map(before.map(x=>[key(x),x])),next=new Map(after.map(x=>[key(x),x])),now=new Map(current.map(x=>[key(x),x]));
  const touched=[...new Set([...prev.keys(),...next.keys()])].filter(id=>JSON.stringify(prev.get(id))!==JSON.stringify(next.get(id)));
  for(const id of touched)if(JSON.stringify(now.get(id))!==JSON.stringify(next.get(id)))throw Error('这项内容后来已修改，保留当前状态。');
  const result=current.filter(x=>!touched.includes(key(x)));
  for(const id of touched)if(prev.has(id))result.push(prev.get(id));
  return result;
 }
 if(before&&after&&current&&!Array.isArray(before)&&typeof before==='object'){
  const result=structuredClone(current),keys=[...new Set([...Object.keys(before),...Object.keys(after)])].filter(k=>JSON.stringify(before[k])!==JSON.stringify(after[k]));
  for(const k of keys){if(JSON.stringify(current[k])!==JSON.stringify(after[k]))throw Error('这个设置后来已修改，保留当前状态。');if(k in before)result[k]=before[k];else delete result[k]}
  return result;
 }
 if(JSON.stringify(current)!==JSON.stringify(after))throw Error('之后已有相关修改，保留当前状态。');
 return before;
}
const messageRun=run;
run=async function(name,el){
 const [a,id]=name.split(':');
 if(a==='undoMessage'){
  const owner=db.chats.find(t=>t.messages.some(m=>m.id===id)),message=owner?.messages.find(m=>m.id===id),entry=stack.find(x=>x.id===message?.undoID);
  if(!entry||!entry.after)return toast('这次操作已撤销或无法继续撤销。');
  const next={};for(const [field,before] of Object.entries(entry.diff))next[field]=reversedField(db[field],JSON.parse(before),JSON.parse(entry.after[field]));
  change('已撤销本次操作',()=>{for(const [field,value] of Object.entries(next))db[field]=value});
  message.reversed=true;owner.context=(owner.context||[]).filter(id=>db.tasks.some(t=>t.id===id));owner.agentTurns=[];save();drawChat();return;
 }
 return messageRun(name,el);
};
