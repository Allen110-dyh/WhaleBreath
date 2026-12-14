import Foundation
import AppKit
import SwiftUI
import ImageIO

// Exports production rules without opening the user's archive or credentials.
// All records here are synthetic and contain no local paths or personal content.
@main struct ParityExport {
 @MainActor static func main() async throws {
  if CommandLine.arguments.count>=4,CommandLine.arguments[1]=="--live-deepseek" {
   try await liveDeepSeek(URL(fileURLWithPath:CommandLine.arguments[2]),model:CommandLine.arguments[3]);return
  }
  let out=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
  let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys,.prettyPrinted]
  func object<T:Encodable>(_ value:T)throws->Any {try JSONSerialization.jsonObject(with:encoder.encode(value))}
  let defaults:[String:Any]=[
   "settings":try object(Settings()),"life":try object(LifeSettings()),
   "speech":try object(SpeechPreferences()),"briefs":try object(BriefPreferences()),
   "autonomy":try object(AgentAutonomySettings()),"smart":try object(SmartPreferences()),
   "fold":try object(CalendarFold()),"foreground":try object(ForegroundPreferences())
  ]
  var records:[[String:Any]]=[]
  let keys=["water","skinAM","skinPM","eye","sleep","posture","smile","breathing","confirmedRest","move","stretch","exercise","other"]
  for domain in LifeDomain.reviewOrder {
   for kind in ["task","step","habit","movement","studyFocus","article"] {
    for key in keys {
     for count in [1,2,3,8] {
      let source:WeekRecord.Source=switch kind {case "task":.task;case "step":.step;case "movement":.movement;case "studyFocus":.studyFocus;case "article":.article;default:.habit}
      let row=WeekRecord(day:0,title:"Sample",source:source,count:count,minutes:count*5,key:key)
      let rule=WeekRules(movement:[0:3],careKinds:2,waterGoal:8,researchMinutes:25)
      records.append(["domain":domain.rawValue,"source":kind,"key":key,"count":count,"minutes":count*5,
       "credit":rule.credit(domain,day:0,records:[row])])
     }
    }
   }
  }

  var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(secondsFromGMT:8*3600)!
  let now=PlanClock.date("2030-05-10 10:00",calendar:calendar)!
  var toolTests=[[String:Any]]()
  func canonical(_ state:PlanState)->[[String:Any]] {
   state.items.filter{$0.purpose==nil}.sorted{$0.title<$1.title}.map { t in
    ["title":t.title,"domain":t.domain.rawValue,
     "start":t.startAt.map{PlanClock.stamp($0,calendar:calendar)} as Any? ?? NSNull(),
     "end":t.endAt.map{PlanClock.stamp($0,calendar:calendar)} as Any? ?? NSNull(),
     "done":t.isCompleted,"steps":t.subtasks.map{["title":$0.title,"done":$0.isCompleted]},
     "alert":t.reminder.isEnabled]
   }
  }
  func scenario(_ title:String,_ calls:[[String:Any]],state:PlanState=PlanState()) {
   var run=AgentToolRun(state:state,now:now,calendar:calendar);run.userRequest="请安排这些事项，按要求修改"
   var steps=[[String:Any]]()
   for call in calls {
    let name=call["name"] as! String
    var args=call["arguments"] as! [String:Any]
    if args["id"] as? String=="$first" {args["id"]=run.state.items.first?.id.uuidString}
    if let changes=args["changes"] as? [[String:Any]] {
     args["changes"]=changes.map{row in var row=row;if row["id"] as? String=="$first" {row["id"]=run.state.items.first?.id.uuidString};return row}
    }
    do{_ = try run.call(name,args);steps.append(["call":call,"failed":false,"tasks":canonical(run.state)])}
    catch{steps.append(["call":call,"failed":true,"tasks":canonical(run.state)])}
   }
   toolTests.append(["title":title,"steps":steps])
  }
  func schedule(_ blocks:[[String:Any]])->[String:Any]{["name":"schedule_time_blocks","arguments":["blocks":blocks]]}
  for (i,title) in ["写论文","科研工作","组会","跑步","看电影","阅读文献","护肤","洗衣服","家务","英语学习"].enumerated() {
   let block:[String:Any]=["title":title,"start_at":"2030-05-10 14:00","domain":NSNull()]
   scenario("default-"+String(i),[schedule([block])])
  }
  scenario("adjacent",[schedule([["title":"科研工作","start_at":"2030-05-10 14:00"],["title":"跑步","start_at":"2030-05-10 15:00"]])])
  scenario("explicitOverlap",[schedule([["title":"科研工作","start_at":"2030-05-10 14:00","end_at":"2030-05-10 16:00"],["title":"跑步","start_at":"2030-05-10 15:00"]])])
  scenario("continuation",[
   schedule([["title":"写论文","start_at":NSNull()]]),
   schedule([["title":"写论文","start_at":"2030-05-10 14:00"]]),
   ["name":"set_task_steps","arguments":["id":"$first","steps":["分析数据","调整图表"]]],
   ["name":"reschedule_or_rebalance","arguments":["changes":[["id":"$first","start_at":"2030-05-11 16:00","end_at":NSNull()]]]],
   ["name":"set_task_completion","arguments":["id":"$first","completed":true]],
   ["name":"set_task_completion","arguments":["id":"$first","completed":false]]
  ])
  scenario("shift",[
   schedule([["title":"科研工作","start_at":"2030-05-10 14:00"],["title":"护肤","start_at":"2030-05-10 19:00"]]),
   ["name":"shift_unfinished_tasks","arguments":["from_day":"2030-05-10 00:00","to_day":"2030-05-11 00:00"]]
  ])


  var cancellationCases=[[String:Any]]()
  for variant in 0..<10 {
   let start=now.addingTimeInterval(86400)
   let a=PlannedItem(title:"课程甲",domain:.horizon,startAt:start,endAt:start.addingTimeInterval(3600))
   var b=PlannedItem(title:"课程乙",domain:.horizon,startAt:start,endAt:start.addingTimeInterval(3600))
   if variant==1{b.scheduling=TaskScheduling(locked:true)}
   if variant==2{b.isCompleted=true}
   if (3...5).contains(variant){b.repeatRule=RepeatRule(pattern:.daily)}
   if variant==6 || variant==7{b.scheduling=TaskScheduling(dependsOn:a.id)}
   let initial=PlanState(items:[a,b])
   let input=initial.items.map{t -> [String:Any] in
    ["id":t.id.uuidString,"title":t.title,"notes":t.notes,"domain":4,
     "date":t.startAt.map{LocalClock.day($0,calendar)} ?? "","time":"10:00","minutes":60,
     "repeat":t.repeatRule==nil ? "单次":"每天","fixed":t.scheduling?.locked==true,
     "done":t.isCompleted ? ["2030-05-10"]:[],"skip":[],
     "dependsOn":t.scheduling?.dependsOn?.uuidString as Any? ?? NSNull(),"steps":[]]
   }
   var targets:[[String:Any]]=[["id":a.id.uuidString,"scope":"item","occurrence_day":NSNull()]]
   if variant != 6 {targets.append(["id":b.id.uuidString,"scope":variant==4 ? "occurrence":variant==5 ? "series":"item","occurrence_day":variant==4 ? "2030-05-11" as Any:NSNull()])}
   if variant==8{targets=[targets[0],targets[0]]}
   if variant==9{targets[1]["id"]=UUID().uuidString}
   let args:[String:Any]=["targets":targets,"include_completed":false]
   var run=AgentToolRun(state:initial,now:now,calendar:calendar);run.userRequest="删除这些课程安排"
   var failed=false
   do{_=try run.call("cancel_tasks",args)}catch{failed=true}
   cancellationCases.append(["variant":variant,"input":input,"args":args,"failed":failed,
    "remaining":run.state.items.map{["id":$0.id.uuidString,"skip":Array($0.skippedDays ?? []).sorted()] as [String:Any]}])
  }
  var assistantCases=[[String:Any]]()
  func assistantSnapshot(_ state:PlanState)->[[String:Any]] {
   state.items.map{t -> [String:Any] in
    ["title":t.title,"notes":t.notes,"start":t.startAt.map{PlanClock.stamp($0,calendar:calendar)} as Any? ?? NSNull(),
     "minutes":Int(t.duration/60),"priority":t.priority,"starred":t.starred,"done":t.isCompleted,
     "rule":t.repeatRule?.pattern.rawValue as Any? ?? NSNull(),"weekdays":Array(t.repeatRule?.weekdays ?? []).sorted(),
     "skip":Array(t.skippedDays ?? []).sorted(),"steps":t.subtasks.map{["title":$0.title,"done":$0.isCompleted]},
     "reminder":["enabled":t.reminder.isEnabled,"voice":t.reminder.voiceEnabled,"offset":t.reminder.triggerOffsetMinutes,"chime":t.reminder.chimeStyle,"warning":t.reminder.endWarningMinutes as Any? ?? NSNull(),"level":t.reminder.popupLevel]]
   }
  }
  for variant in 0..<13 {
   let start=PlanClock.date("2030-05-11 10:00",calendar:calendar)!
   var a=PlannedItem(title:"课程甲",notes:"原备注",domain:.horizon,startAt:start,endAt:start.addingTimeInterval(3600),subtasks:[SubtaskItem(title:"准备")])
   let b=PlannedItem(title:"课程乙",notes:"乙备注",domain:.horizon,startAt:start.addingTimeInterval(7200),endAt:start.addingTimeInterval(10800))
   if variant==2 || variant==3{a.scheduling=TaskScheduling(locked:true)}
   if (4...7).contains(variant){a.repeatRule=RepeatRule(pattern:.daily)}
   if variant==10{a.startAt=nil;a.endAt=nil;a.reminder.isEnabled=false}
   let initial=PlanState(items:variant==8 || variant==9 ? []:[a,b])
   let input=initial.items.map{t -> [String:Any] in
    ["id":t.id.uuidString,"title":t.title,"notes":t.notes,"domain":4,"date":t.startAt.map{LocalClock.day($0,calendar)} ?? "",
     "time":t.startAt.map{PlanClock.stamp($0,calendar:calendar).suffix(5).description} ?? "","minutes":Int(t.duration/60),
     "repeat":t.repeatRule?.pattern.title ?? "单次","fixed":t.scheduling?.locked==true,"starred":t.starred,
     "done":[],"skip":[],"steps":t.subtasks.map{["id":$0.id.uuidString,"title":$0.title,"date":""]},
     "alert":t.reminder.isEnabled,"voice":t.reminder.voiceEnabled,"lead":-t.reminder.triggerOffsetMinutes,
     "chime":t.reminder.chimeStyle,"level":t.reminder.popupLevel==2 ? "提醒卡":"轻提醒"]
   }
   var calls=[[String:Any]]()
   var change:[String:Any]=["id":a.id.uuidString,"scope":"item","notes":"补充材料","priority":1,"voice_enabled":false,"trigger_offset_minutes":-10]
   if variant==1{calls=[["name":"update_tasks","args":["changes":[change,["id":b.id.uuidString,"scope":"item","minutes":-1]]]]]}
   if variant==2{change=["id":a.id.uuidString,"scope":"item","minutes":30]}
   if variant==3{change=["id":a.id.uuidString,"scope":"item","notes":"固定事项也可补文字"] }
   if variant==4{change=["id":a.id.uuidString,"scope":"occurrence","occurrence_day":"2030-05-12","notes":"只改这次"]}
   if (5...7).contains(variant){
    var row:[String:Any]=["id":a.id.uuidString,"start_at":"2030-05-13 17:00","end_at":NSNull()]
    if variant==6{row["scope"]="occurrence";row["occurrence_day"]="2030-05-12"}
    if variant==7{row["scope"]="series"}
    calls=[["name":"reschedule_or_rebalance","args":["changes":[row]]]]
   }
   if variant==8 || variant==9 || variant==10 {
    let block:[String:Any]=["title":a.title,"start_at":"2030-05-11 10:00","end_at":"2030-05-11 11:00","domain":"horizon","repeat_rule":"custom","repeat_weekdays":[2,4,6]]
    calls=[["name":"schedule_time_blocks","args":["blocks":[block]]]]
    if variant==9{calls+=calls}
   }
   if variant==11{change=["id":b.id.uuidString,"scope":"item","notes":"不得改乙"]}
   if variant==12{change=["id":a.id.uuidString,"scope":"item","step_completion":[["id":a.subtasks[0].id.uuidString,"completed":true]]]}
   if calls.isEmpty{calls=[["name":"update_tasks","args":["changes":[change]]]]}
   let request=variant==11 ? "把课程甲改一下，课程乙别动":"请修改这些课程的安排"
   var run=AgentToolRun(state:initial,now:now,calendar:calendar);run.userRequest=request
   var failed=false
   do{for call in calls{_=try run.call(call["name"] as! String,call["args"] as! [String:Any])}}catch{failed=true}
   let days=(0..<14).map{LocalClock.day(start.addingTimeInterval(Double($0*86400)),calendar)}
   let occurrences=days.map{day -> Int in
    let lower=PlanClock.date(day+" 00:00",calendar:calendar)!,upper=lower.addingTimeInterval(86400)
    return run.state.items.reduce(0){$0+$1.starts(between:lower,and:upper,calendar:calendar).count}
   }
   assistantCases.append(["variant":variant,"input":input,"calls":calls,"request":request,"failed":failed,
                          "remaining":assistantSnapshot(run.state),"days":days,"occurrences":occurrences])
  }
  let goals=["三月底完成初稿；三月上旬完成仿真；六月之前交稿","第二阶段 试验；第一阶段 调研；结束后 写总结","2027年3月20日前初稿；2月10日对比；3月5日校验","先写方法（3月20日前）；4月 投稿","3月10日 完成初稿，初稿完成后 投稿，2月20日 校验","5月下旬 复核；5月中旬 分析；5月底 总结","2028年2月29日 收尾；2027年2月29日 无效日期","第3步 投稿；第1步 仿真；第2步 检查"]
  let goalCases=goals.map{["raw":$0,"rows":ResearchGoalLine.lines($0).map{["raw":$0.raw,"timing":$0.timing,"body":$0.body]}] as [String:Any]}
  var axisCases=[[String:Any]]()
  for height in [50.0,92,112] {
   for spans in [[(0,480)],[(1320,420)],[(60,180),(120,300)]] {
    for occupied in [[],[(120,180)],[(0,60),(210,300)]] {
     let prefs=CalendarFold(enabled:true,periods:spans.map{CalendarFold.Period(start:$0.0,end:$0.1)})
     let axis=CalendarAxis(folding:prefs,busy:occupied.map{$0.0..<$0.1},pointsPerHour:height)
     axisCases.append(["height":height,"periods":spans.map{[$0.0,$0.1]},"busy":occupied.map{[$0.0,$0.1]},
       "total":axis.height,"points":stride(from:0,to:1441,by:15).map{["minute":Double($0),"y":axis.y(Double($0))]}])
    }
   }
  }

  var weekCases=[[String:Any]]()
  for variant in 0..<12 {
   var state=PlanState()
   let day=PlanClock.date("2030-05-10 09:00",calendar:calendar)!
   if variant<4 || variant==8 || variant==9 || variant==10 {
    let names=["论文图校验","喝水","拉伸","会议"]
    let title=variant<4 ? names[variant]:"Sample"
    let domain:LifeDomain=variant==1 || variant==2 ? .selfCare:.research
    var task=PlannedItem(title:title,domain:domain,startAt:day,endAt:day.addingTimeInterval(3600))
    task.isCompleted=true
    task.completedAt=variant==0 ? day.addingTimeInterval(-2*86400):variant==10 ? day.addingTimeInterval(86400):day
    if variant==3{task.kind = .event}
    if variant==8{task.startAt=day.addingTimeInterval(2*86400);task.endAt=task.startAt?.addingTimeInterval(3600)}
    if variant==9{task.isCompleted=false;task.completedAt=nil;task.subtasks=[SubtaskItem(title:"Step A",isCompleted:true,completedAt:day),SubtaskItem(title:"Step B",isCompleted:true,completedAt:day)]}
    state.items=[task]
   }else if variant==7 {
    var task=PlannedItem(title:"读书",domain:.horizon,startAt:day,endAt:day.addingTimeInterval(3600),repeatRule:RepeatRule(pattern:.daily))
    task.completionHistory=["2030-05-08":day.addingTimeInterval(-2*86400),"2030-05-10":day]
    state.items=[task]
   }else {
    let values:[(LifeDomain,String,String)]=variant==4 ? [(.selfCare,"体态检查","posture")]:variant==5 ? [(.joy,"微笑","smile")]:variant==6 ? [(.selfCare,"晨间护肤","skinAM"),(.selfCare,"晚间护肤","skinPM")]:[(.selfCare,"服药或补剂","meds")]
    for (domain,title,key) in values{state.wellbeing.append(WellbeingEvent(domain:domain,title:title,at:day,minutes:nil,habitKey:key))}
   }
   let report=WeekProgress(state:state,at:now,calendar:calendar)
   let tasks=state.items.map {t -> [String:Any] in
    let completed=t.completedAt.map{LocalClock.day($0,calendar)};let history=t.completionHistory ?? [:]
    var done=history.keys.sorted();if let completed{done.append(completed)}
    return ["id":t.id.uuidString,"title":t.title,"domain":LifeDomain.reviewOrder.firstIndex(of:t.domain)!,"kind":t.kind.rawValue,
     "date":t.startAt.map{LocalClock.day($0,calendar)} ?? "","time":"09:00","minutes":60,"repeat":t.repeatRule==nil ? "单次":"每天","done":done,
     "completions":history.mapValues{LocalClock.day($0,calendar)}.merging(completed.map{[$0:$0]} ?? [:]){$1},
     "steps":t.subtasks.map{["title":$0.title,"date":$0.completedAt.map{LocalClock.day($0,calendar)} ?? ""]}]
   }
   let logs=state.wellbeing.map{e -> [String:Any] in ["id":e.id.uuidString,"title":e.title,"kind":e.habitKey ?? "manual","domain":LifeDomain.reviewOrder.firstIndex(of:e.domain)!,"date":LocalClock.day(e.at,calendar),"at":e.at.timeIntervalSince1970*1000]}
   weekCases.append(["variant":variant,"tasks":tasks,"logs":logs,"scores":report.rows.map{$0.points ?? 0},"matrix":report.rows.map(\.credits)])
  }

  var learningCases=[[String:Any]]()
  let learningNow=PlanClock.date("2030-05-10 14:30",calendar:calendar)!
  for variant in 0..<16{
   var memory=HabitMemory()
   let days=variant%6+1
   for offset in -days ... -1{
    let date=calendar.date(byAdding:.day,value:offset,to:learningNow)!
    let m=HabitMoment(date.timeIntervalSince1970,category:variant%3==0 ? "document":"ai",calendar:calendar)
    let screen=variant%2==0 ? [41,42,43,42,41,42][offset+days]:[15,30,55,80,20,65][offset+days]
    memory.record(HabitFeedback(moment:m,topic:"screenGap",answer:.observed,seconds:screen*60),resolvedAt:m.at+150)
    memory.record(HabitFeedback(moment:m,topic:"inputPause",answer:.observed,seconds:40*60),resolvedAt:m.at+150)
    memory.record(HabitFeedback(moment:m,topic:"dayStart",answer:.observed,seconds:(570+offset%2*5)*60),resolvedAt:m.at+150)
    memory.record(HabitFeedback(moment:m,topic:"move",answer:variant%5==0 ? .completed:.declined),resolvedAt:m.at+150)
    memory.record(HabitFeedback(moment:m,topic:"water",answer:.completed),resolvedAt:m.at+150)
    memory.record(HabitFeedback(moment:m,topic:"browserVisit",answer:variant%4==0 ? .differentExit:.observed),resolvedAt:m.at+150)
    memory.record(HabitFeedback(moment:m,topic:"label",answer:.labeled,app:"fixture.browser",label:variant%2==0 ? "work":"leisure"),resolvedAt:m.at+150)
    if variant%3==0{memory.record(HabitFeedback(moment:m,topic:"voluntary",answer:.completed,lead:180+offset*5),resolvedAt:m.at+150)}
    if variant%4==0{memory.record(HabitFeedback(moment:m,topic:"early",answer:.declined),resolvedAt:m.at+150)}
   }
   let m=HabitMoment(learningNow.timeIntervalSince1970,category:"ai",calendar:calendar)
   let policy=memory.plan(for:m,app:"fixture.browser",allowedActions:Set(["water","eye","stretch"]))
   learningCases.append(["memory":try object(memory),"moment":try object(m),"app":"fixture.browser","expected":try object(policy)])
  }
  var flowCases=[[String:Any]]()
  for roles in [["document","literature","document"],["ai","browser","ai"],["document","ai","coding"],["literature","ai","browser"],["simulation","coding","ai"]]{
   for planned in [false,true]{
    for rapid in [false,true]{
     var flow=ContextFlow(),steps=[[String:Any]]()
     for (i,role) in roles.enumerated(){
      let app=role=="coding" || role=="simulation" ? "development":role=="literature" ? "document":role
      let bundle=role=="literature" ? "org.zotero":role=="simulation" ? "com.comsol":"fixture."+role
      let sample=ActivitySample(app:app,idle:0,bundle:bundle)
      let at=Double(i*(rapid ? 1:20))
      flow.update(sample,presence:Presence(key:"work",label:"",reason:"",screen:true,work:true),timestamp:at,planned:planned,transitions:i==0 ? 0:1,enabled:true)
      steps.append(["role":role,"time":at,"planned":planned,"transitions":i==0 ? 0:1,"related":flow.related])
     }
     flowCases.append(["steps":steps])
    }
   }
  }
  var briefCases=[[String:Any]]()
  for at in ["2030-05-10 09:30","2030-05-10 21:30","2030-05-11 00:00","2030-05-11 09:30"] {
   for variant in 0..<5 {
    var state=PlanState()
    if variant>0 {
     for (i,title) in ["改论文","跑步","读书"].enumerated(){
      let start=variant==1 ? nil:PlanClock.date("2030-05-10 "+["14:00","16:00","20:00"][i],calendar:calendar)
      var item=PlannedItem(title:title,domain:[.research,.body,.horizon][i],startAt:start,endAt:start?.addingTimeInterval(3600))
      if variant==3 {item.isCompleted=true;item.completedAt=PlanClock.date("2030-05-10 20:30",calendar:calendar)}
      if variant==4 {item.subtasks=[SubtaskItem(title:"检查第一段")]}
      state.items.append(item)
     }
    }
    for evening in [false,true] {
     let clock=PlanClock.date(at,calendar:calendar)!
     let output=ConciseBrief(now:clock,calendar:calendar,state:state,context:PlannerContext(),life:LifeSettings(),prefs:BriefPreferences(),sections:[]).parts(evening ? .evening:.morning)
     briefCases.append(["at":at,"evening":evening,"input":canonical(state),"output":output.map{["title":$0.title,"text":$0.text]}])
    }
   }
  }
  let speechCases=["# 早报\\n- 09:30 改论文！","[论文](https://example.com/a) 读完再休息","14:05 | 护眼 · 喝水","你好！！！\\n下一件事","COMSOL 结果为 3.5 dB。"].map{["raw":$0,"clean":SpeechCopy.cleaned($0)]}
  let contract:[String:Any]=["version":1,"defaults":defaults,
    "domains":LifeDomain.reviewOrder.map{["id":$0.rawValue,"title":$0.reviewTitle,"explanation":$0.explanation]},
    "settingsTabs":SettingsDestination.tabs.map{["id":$0.rawValue,"label":SettingsDestination.label($0.rawValue)]},
    "edgeVoices":VoicePersona.allCases.map{let p=EdgeVoice.profile($0);return ["id":$0.rawValue,"name":p.name,"neural":p.id,"pace":p.pace] as [String:Any]},
    "voices":VoicePersona.allCases.map{["id":$0.rawValue,"title":$0.title,"openai":$0.openAI]},
    "speechProviders":SpeechProvider.allCases.map{["id":$0.rawValue,"title":$0.title,"endpoint":$0.defaults.0,"model":$0.defaults.1]},
    "butlerFields":ButlerField.allCases.map{["id":$0.rawValue,"title":$0.title]},
    "agentTools":AgentTools.functions+[AgentTools.preferences],"agentInstructions":LifePlanAgent.contract,
    "modelProtocols":ModelWire.allCases.map{["id":$0.rawValue,"title":$0.title]},
    "typography":AppTypography.exported,
    "palettes":WhaleTheme.allCases.map{theme -> [String:Any] in
      func colors(_ scheme:ColorScheme)->[String:String] {
       let p=theme.colors(scheme)
       func hex(_ color:Color)->String {
        let c=NSColor(color).usingColorSpace(.sRGB)!
        return String(format:"#%02X%02X%02X",Int((c.redComponent*255).rounded()),Int((c.greenComponent*255).rounded()),Int((c.blueComponent*255).rounded()))
       }
       return ["accent":hex(p.accent),"button":hex(p.button),"sky":hex(p.sky),"horizon":hex(p.horizon)]
      }
      return ["id":theme.rawValue,"light":colors(.light),"dark":colors(.dark)]
    },
    "layout":["sidebar":170,"drawer":344,"dockedWidth":1040,"maxContent":1100,"margin":24,"gap":16,"inset":18,"radius":16],
    "assistantCases":assistantCases,"agentToolVersion":3,"cancellationCases":cancellationCases,"radar":records,"toolCases":toolTests,"briefCases":briefCases,"speechCases":speechCases,"goalCases":goalCases,"axisCases":axisCases,"weekCases":weekCases,"learningCases":learningCases,"flowCases":flowCases]
  try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
  let bytes=try JSONSerialization.data(withJSONObject:contract,options:[.prettyPrinted,.sortedKeys])
  try bytes.write(to:out.appendingPathComponent("mac-contract.json"),options:.atomic)
  _=NSApplication.shared.setActivationPolicy(.prohibited)
  func png<V:View>(_ view:V,_ name:String) throws {
   let renderer=ImageRenderer(content:view)
   renderer.scale=2
   guard let image=renderer.cgImage,
     let dst=CGImageDestinationCreateWithURL(out.appendingPathComponent(name+".png") as CFURL,"public.png" as CFString,1,nil) else {throw CocoaError(.fileWriteUnknown)}
   CGImageDestinationAddImage(dst,image,nil)
   guard CGImageDestinationFinalize(dst) else {throw CocoaError(.fileWriteUnknown)}
  }
  for (i,theme) in WhaleTheme.allCases.enumerated(){
   for (suffix,scheme) in [("Light",ColorScheme.light),("Dark",ColorScheme.dark)]{
    try png(ThemeScenery(theme:theme,miniature:true).frame(width:170,height:65)
     .overlay{ThemeCompanion(theme:theme,gesture:.wave,preview:true,motion:false).frame(width:74,height:65).offset(y:1)}
     .environment(\.colorScheme,scheme),"theme"+suffix+String(i))
    try png(ThemeScenery(theme:theme).frame(width:1100,height:168).environment(\.colorScheme,scheme),"scene"+suffix+String(i))
   }
  }
  try png(FluidWhale(motion:false).frame(width:126,height:118),"avatarWhale")
  print("PASS exported production defaults and",records.count,"radar cases")

 }
 @MainActor static func liveDeepSeek(_ file:URL,model:String)async throws{
  let key=try String(contentsOf:file,encoding:.utf8).trimmingCharacters(in:.whitespacesAndNewlines)
  let access=ModelAccess(model:model,key:key,endpoint:try ModelEndpoint(.deepseek))
  var cal=Calendar(identifier:.gregorian);cal.timeZone=TimeZone(secondsFromGMT:8*3600)!
  let now=PlanClock.date("2030-05-10 10:00",calendar:cal)!
  let agent=LifePlanAgent()
  var state=PlanState(),history=[DeskMessage](),context=PlannerContext()
  context.controls=ButlerProfile(LifeSettings(),Settings())
  for (i,text) in ["明天下午两点到三点，帮我安排整理论文方法部分","再往后推半小时吧","把播报音量调到40，主题换成墨玉"].enumerated(){
   let result=try await agent.respond(text,state:state,now:now,calendar:cal,access:access,history:history,context:context)
   state=result.state
   history.append(DeskMessage(role:"user",source:"测试",text:text))
   history.append(DeskMessage(role:"assistant",source:"测试",text:result.text,cards:result.cards))
   if i==0{precondition(state.items.count==1 && PlanClock.stamp(state.items[0].startAt!,calendar:cal)=="2030-05-11 14:00")}
   if i==1{precondition(state.items.count==1 && PlanClock.stamp(state.items[0].startAt!,calendar:cal)=="2030-05-11 14:30" && state.items[0].duration==3600)}
   if i==2{precondition(result.preferencePatch?.after.numeric(.speechVolume)==40 && result.preferencePatch?.after.themeName=="cosmos")}
   print("PASS Mac live DeepSeek turn",i+1);fflush(stdout)
  }
 }
}
