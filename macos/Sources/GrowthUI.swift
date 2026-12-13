import SwiftUI

struct GrowthSpace: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    @ObservedObject private var voice:VoiceInput
    @ViewState private var notes=""
    @ViewState private var drill:DrillSheetState?
    init(host:LifeHost){self.host=host;voice=host.voice}

    var body:some View {
        VStack(alignment:.leading,spacing:WorkspaceLayout.gap) {
            CardRow(minimum:330) {
                skincare
                exercises
            }
            diary
        }.sheet(item:$drill){run in GrowthGuide(host:host,drill:run.drill)}
    }
    var skincare:some View {
        let skin=host.planStore.state.growth?.skin ?? SkinCycle(anchor:Date())
        let weather=host.life.cachedWeather.flatMap{Date().timeIntervalSince1970-$0.at<5400 ? $0:nil}
        return VStack(alignment:.leading,spacing:8) {
            CardHeading(title:"今天的护肤",symbol:"sparkles") {
                Button(L("调整循环")){host.showCareOptions=true;host.settingsGroup="健康与作息";host.section = .settings}
            }
            Text(L("晨间 · "+skin.morning))
            Text(GrowthPlan.uvText(weather?.uvIndex)).font(.callout).foregroundStyle(.secondary)
            Text(L("晚间 · "+skin.eveningStep(on:Date(),calendar:host.engine.cal)))
        }.lifeCard(fillRow:true)
    }
    var exercises:some View {
        VStack(alignment:.leading,spacing:10) {
            CardHeading(title:"身体和情绪留白",symbol:"figure.mind.and.body") {EmptyView()}
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:8) {
                ForEach([("stretch","60 秒微拉伸"),("posture","体态"),("smile","正念微笑"),("breathing","4-7-8 呼吸")],id:\.0){row in
                    Button {drill=DrillSheetState(drill:GrowthPlan.drill(row.0,at:Date(),calendar:host.engine.cal))}
                    label:{Text(row.1).frame(maxWidth:.infinity)}
                }
            }
        }.lifeCard(fillRow:true)
    }
    var diary:some View {
        VStack(alignment:.leading,spacing:10) {
            CardHeading(title:"睡前微日记",symbol:"moon.stars") {EmptyView()}
            TextField(L("今天想留下哪一件事？"),text:$notes,axis:.vertical).lineLimit(2...4)
            if host.diaryStarted != nil && voice.active {
                Text(voice.words.isEmpty ? voice.status:voice.words).font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button(L(host.diaryStarted != nil && voice.active ? "完成录入":"说一分钟")) {
                    if host.diaryStarted != nil && voice.active {host.endDiary()}
                    else {host.startDiary()}
                }
                Button(L("保存文字")){
                    host.saveDiary(notes);notes=""
                }.disabled(notes.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
            ForEach(Array((host.planStore.state.growth?.diaries ?? []).suffix(3).reversed())){row in
                VStack(alignment:.leading,spacing:2){
                    Text(LocalClock.day(row.at,host.engine.cal)).font(.caption).foregroundStyle(.secondary)
                    Text(row.text).font(.callout).textSelection(.enabled)
                }
            }
        }.lifeCard()
    }
}

private struct DrillSheetState: Identifiable {
    var id=UUID()
    let drill:GrowthDrill
}

private struct GrowthGuide: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    let drill:GrowthDrill
    @Environment(\.dismiss) private var dismiss
    @ViewState private var began=Date()
    @ViewState private var saving=false
    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            Text(drill.title).font(.title2.weight(.semibold))
            Text(drill.text).foregroundStyle(.secondary)
            TimelineView(.periodic(from:.now,by:1)){value in
                let elapsed=max(0,Int(value.date.timeIntervalSince(began)))
                let phase=elapsed%19
                let instruction=phase<4 ? "吸气":phase<11 ? "轻轻停留":"缓慢呼气"
                VStack(alignment:.leading,spacing:8){
                    Text(L(elapsed>=drill.seconds ? "这一轮结束了":drill.breathing ? instruction:"慢慢来"))
                        .font(.headline)
                    ProgressView(value:Double(min(elapsed,drill.seconds)),total:Double(drill.seconds))
                    Text(L("\(max(0,drill.seconds-elapsed)) 秒")).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            HStack {
                Spacer()
                Button(L("关闭窗口")){dismiss()}.keyboardShortcut(.cancelAction)
                Button(L("已完成并记录")){
                    saving=true
                    Task {
                        let stamp=Date()
                        let domain:LifeDomain=drill.breathing || drill.title=="正念微笑" ? .joy:.body
                        let key=drill.breathing ? "breathing":drill.title=="正念微笑" ? "smile":drill.title=="体态检查" ? "posture":"stretch"
                        if await host.changeWeek("已记录"+drill.title,{state in
                            _ = try HabitLedger.record(title:drill.title,key:key,domain:domain,minutes:nil,at:stamp,in:&state)
                        }) {dismiss()}
                        saving=false
                    }
                }.disabled(saving)
            }
        }.padding(22).frame(width:380)
    }
}

struct GrowthSettings:View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    @ViewState private var morning=""
    @ViewState private var cycle=""
    @ViewState private var anchor=Date()
    @ViewState private var routineKind=PlannedPurpose.microStretch
    @ViewState private var time=Date()
    var body:some View {
        InlineDetails("护肤循环、日记与练习提醒",isExpanded:$host.showCareOptions) {
          VStack(alignment:.leading,spacing:12){
            routine(.skinMorning,"晨间护肤")
            routine(.skinEvening,"晚间护肤")
            routine(.miniDiary,"睡前微日记")
            routine(.weeklyReflection,"周日晚间复盘")
            TextField(L("晨间步骤"),text:$morning)
            TextField(L("晚间循环，每天一行"),text:$cycle,axis:.vertical).lineLimit(3...5)
            DatePicker(L("循环第 1 天"),selection:$anchor,displayedComponents:.date)
            Button(L("保存护肤循环")){
                let steps=cycle.split(whereSeparator:\.isNewline).map(String.init)
                host.changePlan("调整护肤循环"){state in
                    var growth=state.growth ?? GrowthState(),skin=growth.skin ?? SkinCycle(anchor:anchor)
                    skin.morning=try PlanClock.text(morning,limit:180)
                    guard !steps.isEmpty else{throw DeskError("请填写至少一天的晚间步骤。")}
                    skin.evening=try steps.map{try PlanClock.text($0,limit:180)}
                    skin.anchor=host.engine.cal.startOfDay(for:anchor)
                    growth.skin=skin;state.growth=growth
                }
            }
            HStack{
                Picker(L("动作"),selection:$routineKind){
                    Text(L("微拉伸")).tag(PlannedPurpose.microStretch)
                    Text(L("体态")).tag(PlannedPurpose.posture)
                    Text(L("正念微笑")).tag(PlannedPurpose.mindfulSmile)
                    Text(L("呼吸")).tag(PlannedPurpose.breathing)
                }.frame(width:160)
                DatePicker(L("时间"),selection:$time,displayedComponents:.hourAndMinute)
                Button(L("设为每日提醒")){
                    host.updateRoutine(routineKind,clock:String(PlanClock.stamp(time,calendar:host.engine.cal).suffix(5)),enabled:true)
                }
            }
            ForEach(host.plans.filter{[.microStretch,.posture,.mindfulSmile,.breathing].contains($0.purpose)}){item in
                HStack {
                    Text(item.title+"  "+host.routineClock(item.purpose ?? .microStretch));Spacer()
                    Button(L(item.reminder.isEnabled ? "暂停":"启用")){
                        host.changePlan("更新提醒开关"){state in
                            if let index=state.items.firstIndex(where:{$0.id==item.id}) {state.items[index].reminder.isEnabled.toggle()}
                        }
                    }
                }
            }
          }.padding(.top,10)
        }.lifeCard(compact:true).onAppear{
            let skin=host.planStore.state.growth?.skin ?? SkinCycle(anchor:Date())
            morning=skin.morning;cycle=skin.evening.joined(separator:"\n");anchor=skin.anchor
        }
    }
    private func routine(_ purpose:PlannedPurpose,_ title:String)->some View {
        HStack{
            Toggle(title,isOn:Binding(get:{host.routine(purpose)?.reminder.isEnabled ?? false},set:{host.updateRoutine(purpose,enabled:$0)}))
            DatePicker(L("时间"),selection:Binding(get:{
                PlanClock.date(host.today+" "+host.routineClock(purpose),calendar:host.engine.cal) ?? Date()
            },set:{host.updateRoutine(purpose,clock:String(PlanClock.stamp($0,calendar:host.engine.cal).suffix(5)))}),displayedComponents:.hourAndMinute)
        }
    }
}
