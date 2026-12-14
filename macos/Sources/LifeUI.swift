import AppKit
import Charts
import SwiftUI

// Use the property wrapper on Command Line Tools SDKs without SwiftUIMacros.
typealias ViewState<Value> = SwiftUI.State<Value>

struct LifeWorkspace: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection

    var body:some View {
        GeometryReader { geometry in
            let column=WorkspaceLayout.Column(window:geometry.size.width,drawerOpen:host.drawer)
            ZStack(alignment:.trailing) {
                workspace(column).padding(.trailing,column.drawerSpace)
                if host.drawer {
                    if column.drawerSpace == 0 {
                        Color.black.opacity(0.16).contentShape(Rectangle()).onTapGesture {host.drawer=false}
                    }
                    ConversationDrawer(host:host,voice:host.voice)
                        .frame(width:WorkspaceLayout.drawer)
                        .frame(maxHeight:.infinity)
                        .background(LifeGlassBackdrop(material:.sidebar).ignoresSafeArea(.container,edges:.vertical))
                        .overlay(alignment:.leading){Rectangle().fill(.primary.opacity(0.09)).frame(width:1).allowsHitTesting(false)}
                        .transition(.move(edge:.trailing).combined(with:.opacity))
                }
            }
        }
        .background(LifeGlassBackdrop().ignoresSafeArea())
        .foregroundStyle(.primary)
        .font(.system(size:AppTypography.body))
        .symbolRenderingMode(.hierarchical)
        .buttonStyle(WhaleCapsuleButtonStyle())
        .animation(reduceMotion ? nil:LifeMotion.spring,value:host.section)
        .animation(reduceMotion ? nil:LifeMotion.spring,value:host.drawer)
        .environment(\.locale,localization.locale)
        .preferredColorScheme(host.appearance=="light" ? .light : host.appearance=="dark" ? .dark:nil)
        .sheet(item:$host.modal) { item in
            switch item {
            case .task(let row): TaskEditor(host:host,row:row)
            case .models: LifeModelSheet(host:host)
            case .channel(let channel): ChannelEditor(host:host,editing:channel)
            case .habit: HabitEditor(host:host)
            case .milestone(let value): MilestoneEditor(host:host,original:value).id(item.id)
            }
        }
    }

    private func workspace(_ column: WorkspaceLayout.Column) -> some View {
        HStack(spacing:0) {
            sidebar
            Rectangle().fill(.primary.opacity(0.09)).frame(width:WorkspaceLayout.divider).allowsHitTesting(false)
            VStack(spacing:0) {
                HStack {
                    Text(L(host.section.rawValue))
                        .font(.system(size:AppTypography.pageTitle,weight:.semibold)).accessibilityAddTraits(.isHeader)
                        .fixedSize()
                    Spacer(minLength:0)
                    // A transient success message must never push a control out from under the pointer.
                    if !host.toast.isEmpty {
                        HStack(spacing:8) {
                            Text(host.toast).font(.system(size:13,weight:.medium)).lineLimit(2).help(host.toast)
                            if host.toastUndo != nil {
                                Button(L("撤销")){host.undoToastAction()}.buttonStyle(.link).fixedSize()
                                    .accessibilityIdentifier("workspace.undo")
                            }
                        }
                        .padding(.horizontal,12).padding(.vertical,4)
                        .background(.regularMaterial,in:RoundedRectangle(cornerRadius:10))
                        .accessibilityElement(children:.contain)
                        Spacer(minLength:0)
                    }
                    if host.section == .today && !host.drawer {
                        CatMenu(host:host)
                        Button{host.modal = .models}label:{Label(L("选择模型"),systemImage:"cpu")}
                            .accessibilityIdentifier("today.models")
                            .fixedSize()
                    }
                    PaletteButton(host:host,keys:host.shortcuts)
                }
                .frame(height:46)
                .workspaceColumn(column)
                if let reason=host.planStore.readOnlyReason {
                    Label(reason,systemImage:"exclamationmark.triangle")
                        .font(.callout.weight(.medium)).fixedSize(horizontal:false,vertical:true)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .padding(10).background(.thinMaterial,in:RoundedRectangle(cornerRadius:10))
                        .workspaceColumn(column)
                }
                ScrollViewReader {reader in
                    ScrollView {
                        page.workspaceColumn(column).padding(.top,10).padding(.bottom,24)
                            .id("workspace.top")
                    }
                    .onChange(of:host.healthPanel){_,_ in
                        if host.section == .health {reader.scrollTo("workspace.top",anchor:.top)}
                    }
                    .onChange(of:host.settingsGroup){_,_ in
                        if host.section == .settings {reader.scrollTo("workspace.top",anchor:.top)}
                    }
                    .task(id:host.showCareOptions) {
                        if host.showCareOptions && host.section == .settings && host.settingsGroup=="健康与作息" {
                            await Task.yield()
                            if !Task.isCancelled {reader.scrollTo("settings.care",anchor:.top)}
                        }
                    }
                }
                .id(host.section)
                .transition(.offset(x:reduceMotion ? 0:8).combined(with:.opacity))
                PlayerBar(host:host,player:host.speech)
            }
        }
    }

    private var sidebar:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:9) {
                Image(nsImage:CompanionMark.sidebar).resizable().interpolation(.high)
                    .frame(width:31,height:31).accessibilityHidden(true)
                Text(L("鲸鲸有条"))
            }.font(.system(size:AppTypography.brand,weight:.semibold))
                .frame(height:36).padding(.leading,11).padding(.top,8).padding(.bottom,12)
            ForEach(LifeSection.allCases) { section in
                let selected=host.section==section
                Button {
                    if section == .brief && host.section != .brief {host.briefing.selected=host.currentBrief()}
                    host.section=section
                } label:{
                    HStack(spacing:9) {
                        Image(systemName:section.icon).frame(width:19)
                            .foregroundStyle(selected ? Color.accentColor : .secondary)
                        Text(L(section.rawValue))
                    }
                    .font(.system(size:AppTypography.sidebar,weight:selected ? .semibold:.medium))
                    .padding(.horizontal,11).frame(maxWidth:.infinity,minHeight:38,alignment:.leading)
                    .contentShape(Rectangle())
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius:11,style:.continuous)
                                .fill(Color.accentColor.opacity(scheme == .dark ? 0.21:0.14))
                                .overlay {RoundedRectangle(cornerRadius:11).strokeBorder(.white.opacity(0.38),lineWidth:0.5)}
                                .matchedGeometryEffect(id:"sidebarSelection",in:selection)
                                .allowsHitTesting(false)
                        }
                    }
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected:[])
            }
            Spacer(minLength:0)
            ThemeShortcuts(host:host)
        }
        .padding(12).frame(width:WorkspaceLayout.sidebar).frame(maxHeight:.infinity,alignment:.topLeading)
        .background(LifeGlassBackdrop(material:.sidebar).ignoresSafeArea(.container,edges:.vertical))
    }

    @ViewBuilder private var page:some View {
        switch host.section {
        case .today: TodaySpace(host:host)
        case .plan: PlanSpace(host:host)
        case .brief: BriefSpace(host:host)
        case .health: HealthSpace(host:host)
        case .settings: LifeSettingsSpace(host:host)
        }
    }
}

struct FocusTiming {
    let focus:Bool
    let caption:String
    let fraction:Double
    @MainActor init(host:LifeHost,now:Date) {
        let state=host.engine.s
        focus=host.focusEnd != nil
        let interval=host.focusRest ? host.life.focusRestMinutes:host.life.focusMinutes
        let total=Double(max(1,focus ? interval:(state.cycleMinutes ?? host.settings.workMinutes)))*60
        let seconds=host.focusEnd.map{$0-now.timeIntervalSince1970} ?? (total-state.desk)
        let left=max(0,Int(ceil(seconds)))
        let formatted=String(format:"%02d:%02d",left/60,left%60)
        if focus {caption=(host.focusRest ? "休息 ":"专注 ")+formatted}
        else if !state.armed {caption="陪伴已暂停"}
        else if state.restStart != nil {caption="正在休息"}
        else if host.engine.inactivity.clockPaused || host.engine.presence.key=="uncertain" {
            caption=host.engine.inactivity.phase == .rested ? "已按休息重置":"久坐计时暂停"
        }
        else if state.due != nil || left==0 {caption="起身时间到了"}
        else {caption="距起身 "+formatted}
        fraction = !focus && !state.armed ? 0:max(0,min(1,1-seconds/total))
    }
}

struct RhythmTime: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    var body:some View {
        TimelineView(.periodic(from:.now,by:1)){clock in
            let timing=FocusTiming(host:host,now:clock.date)
            Label(timing.caption,systemImage:"timer").monospacedDigit()
        }
    }
}

struct FocusButton:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    var compact=false
    @ObservedObject private var rhythm:LifeRhythmState
    init(host:LifeHost,compact:Bool=false) { self.host=host;self.compact=compact;rhythm=host.rhythm }

    var body:some View {
        Button(L(rhythm.focusEnd==nil ? (compact ? "专注":"开始专注"):(host.focusRest ? "结束休息":"结束专注"))) {
            Task {
                if rhythm.focusEnd==nil {await host.startFocus()}
                else {await host.finishFocus()}
            }
        }.buttonStyle(WhaleCapsuleButtonStyle(prominent:!compact))
    }
}

struct BriefSpace: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var history:ForegroundHistory
    @ViewState private var inspecting:UsageInspection?
    @ObservedObject private var status:LifeBriefState
    @ObservedObject private var preferences:LifePreferencesState
    @ObservedObject private var agenda:LifeAgendaState
    @ObservedObject private var plan:PlanStore
    @ObservedObject private var rhythm:LifeRhythmState
    init(host:LifeHost) {
        self.host=host;status=host.briefing;preferences=host.preferencesState;history=host.foreground
        agenda=host.agenda;plan=host.planStore;rhythm=host.rhythm
    }
    var body:some View {
        let kind=status.selected
        let prefs=host.briefPrefs
        // Keep the spoken script intact. Show each news item only once on screen.
        let personal=host.briefParts(kind).filter{$0.storyID == nil}
        let carry=Carryover(at:Date(),items:host.plans,calendar:host.engine.cal)
        return VStack(alignment:.leading,spacing:WorkspaceLayout.gap) {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Image(systemName:kind == .morning ? "sunrise.fill":"moon.stars.fill").font(.system(size:18)).foregroundStyle(.tint)
                    LifeSegments(values:[RoutineKind.morning,.evening],selection:$status.selected,name:{$0 == .morning ? "早报":"晚报"}).frame(maxWidth:198)
                    Spacer()
                    if rhythm.quiet {
                        Label(L("静音中"),systemImage:"speaker.slash").font(.system(size:13,weight:.medium)).foregroundStyle(.secondary)
                    } else {
                        Button{host.playBrief(kind)}label:{Label(L("收听"),systemImage:"play.fill")}
                            .buttonStyle(WhaleCapsuleButtonStyle(prominent:true))
                    }
                }
                ForEach(personal){part in
                    HStack(alignment:.firstTextBaseline,spacing:9) {
                        Image(systemName:"circle.fill").font(.system(size:5)).frame(width:20).foregroundStyle(.tint)
                        Text(part.text).font(.system(size:15)).textSelection(.enabled)
                    }
                }
                if kind == .evening && carry.count>0 {
                    Button(carry.label){host.rollToday(carry)}.buttonStyle(.link)
                }
            }.lifeCard(compact:true)
            if kind == .evening,host.foregroundPrefs.dailySummary,host.foregroundPrefs.enabled,prefs.layout(kind).contains(.review) {
                let day=host.engine.cal.startOfDay(for:host.reviewDate(Date()))
                let stats=history.day(day,calendar:host.engine.cal)
                if !stats.rows.isEmpty {
                    EveningUsageCard(host:host,day:day,stats:stats){
                        inspecting=UsageInspection(day:day,events:host.engine.cal.isDateInToday(day) ? host.agenda.events:[])
                    }
                }
            }
            DailyNewsPanel(host:host,prefs:prefs,
                           sections:BriefingEngine.select(prefs,at:Date(),calendar:host.engine.cal,includeRead:true),
                           loading:status.loading)
        }
        .task(id:prefs.newsKey) {host.loadBrief()}
        .sheet(item:$inspecting){item in UsageInspector(host:host,selection:item).whaleAppearance(host)}
    }
}

struct HealthSpace: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    @ObservedObject private var preferences:LifePreferencesState
    @ObservedObject private var plan:PlanStore
    @ObservedObject private var rhythm:LifeRhythmState
    @ViewState private var note=""
    @ViewState private var measure="自动专注"
    @ObservedObject private var live:LiveAttentionState
    init(host:LifeHost) {self.host=host;preferences=host.preferencesState;plan=host.planStore;rhythm=host.rhythm;live=host.attentionState}
    var body:some View {
        VStack(alignment:.leading,spacing:WorkspaceLayout.gap) {
            HStack(spacing:8) {
                LifeSegments(values:HealthPanel.allCases,selection:$host.healthPanel,name:{$0.rawValue})
                    .frame(maxWidth:380).accessibilityIdentifier("health.pages")
                Spacer(minLength:4)
                Menu {
                    Button(L("安静到早上")){host.quietTonight()}
                    Button(L("调整作息提醒")){host.settingsGroup="健康与作息";host.section = .settings}
                }label:{Image(systemName:"ellipsis.circle")}.fixedSize().accessibilityLabel(L("更多健康操作"))
            }
            switch host.healthPanel {
            case .today:
                BalanceRadarCard(host:host)
                todayHabits
                WorkoutImportCard(host:host)
                HStack {
                    RhythmTime(host:host)
                    Spacer()
                    FocusButton(host:host)
                    Button(L("回顾今天")){host.drawer=true;host.submit("今天的习惯怎么样")}
                }.lifeCard(compact:true)
                CardRow(minimum:320) {
                    AttentionDetails(host:host).lifeCard(fillRow:true)
                    weeklyChart
                }
            case .week:
                BalanceRadarCard(host:host)
                WeekBoard(host:host)
            case .journal:
                GrowthSpace(host:host)
                notes
            }
        }
    }
    private var notes:some View {
            VStack(alignment:.leading,spacing:10) {
                CardHeading(title:"随手记",symbol:"square.and.pencil") {EmptyView()}
                HStack {
                    TextField(L("把想到的事留在这里"),text:$note).onSubmit(saveNote)
                    Button(L("记下"),action:saveNote).disabled(note.trimmingCharacters(in:.whitespaces).isEmpty)
                }
                ForEach(host.life.notes){item in
                    HStack{Text(item.text);Spacer();Button(role:.destructive){host.removeNote(item.id)}label:{Image(systemName:"trash")}.buttonStyle(.plain)}
                }
            }.lifeCard()
    }

    private var todayHabits:some View {
        let counts=host.habitCounts(on:host.today)
        let defaults=[("water","喝水","drop"),("eye","远眺","eye"),("move","起身活动","figure.walk"),
                      ("stretch","颈肩拉伸","figure.flexibility"),("skinAM","晨间护肤","sunrise"),("skinPM","晚间护肤","moon.stars"),
                      ("meds","服药或补剂","pills"),("sleep","睡眠目标","bed.double")]
        let habits=defaults+host.habits.map{($0.id.uuidString,$0.title,"checkmark.circle")}
        return VStack(alignment:.leading,spacing:12) {
            CardHeading(title:"今天的习惯",symbol:"checkmark.circle") {
                Text(L("已记录 \(counts.values.filter{$0>0}.count) 类")).font(.system(size:13)).foregroundStyle(.secondary)
                Button(L("新增习惯")){host.modal = .habit}
            }
            ViewThatFits(in:.horizontal) {
                habitGrid(habits,counts:counts,columns:4).frame(minWidth:600)
                habitGrid(habits,counts:counts,columns:2)
            }
        }.lifeCard()
    }

    private func habitGrid(_ rows:[(String,String,String)],counts:[String:Int],columns:Int) -> some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(minimum:0),spacing:10),count:columns),spacing:10) {
            ForEach(rows,id:\.0) { item in
                let count=counts[item.0] ?? 0
                Button {host.recordHabit(item.0)} label:{
                    HStack(spacing:8) {
                        Image(systemName:item.2).frame(width:18).foregroundStyle(.tint)
                        Text(item.1).font(.system(size:14,weight:.medium)).lineLimit(1)
                        Spacer(minLength:3)
                        if item.0=="water" {
                            Text("\(count)/\(host.life.hydrateGoal)").monospacedDigit().foregroundStyle(.tint)
                        } else if count>0 {
                            Text("\(count)").monospacedDigit().foregroundStyle(.tint)
                        } else {Image(systemName:"plus").font(.system(size:12)).foregroundStyle(.secondary)}
                    }
                    .padding(.horizontal,12).frame(maxWidth:.infinity,minHeight:42)
                    .background(Color.accentColor.opacity(count>0 ? 0.13:0.045),in:RoundedRectangle(cornerRadius:10))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).help(L("记录"+item.1))
            }
        }
    }

    private var weeklyChart:some View {
        let days=(-6...0).compactMap{host.engine.cal.date(byAdding:.day,value:$0,to:Date())}.map{host.engine.day($0.timeIntervalSince1970)}
        let values=days.map{reading($0)}
        let total=values.reduce(0,+)
        return VStack(alignment:.leading,spacing:10) {
            CardHeading(title:"最近七天",symbol:"chart.bar") {
                Picker(L("图表内容"),selection:$measure) {
                    ForEach(["自动专注","频繁切换","娱乐时长","番茄专注","夜间用屏","喝水达成"],id:\.self){Text($0)}
                }.pickerStyle(.menu).labelsHidden().frame(width:108)
            }
            if values.filter({$0>0}).count>=2 {
                Chart {
                    ForEach(days.indices,id:\.self){ i in
                        BarMark(x:.value("日期",String(days[i].suffix(5))),y:.value(measure,values[i]))
                            .cornerRadius(3).foregroundStyle(Color.accentColor.opacity(i==days.count-1 ? 1:0.5))
                    }
                }.frame(height:102).accessibilityLabel(L("最近七天"+measure))
                if measure=="喝水达成" {
                    Text(L("最近七天有 \(values.filter{$0>=100}.count) 天达到喝水目标。"))
                        .font(.system(size:13)).foregroundStyle(.secondary)
                } else {
                    Text(L("累计 \(total) 分钟 · 今天 \(values.last ?? 0) 分钟"))
                        .font(.system(size:13)).foregroundStyle(.secondary)
                }
            } else if let i=values.firstIndex(where:{$0>0}) {
                let label=days[i]==host.today ? "今天":String(days[i].suffix(5))
                Text(L(label+" · "+String(values[i])+(measure=="喝水达成" ? "%":" 分钟")))
                    .font(.system(size:18,weight:.semibold)).monospacedDigit()
            } else {
                Text(L("最近七天暂无「\(measure)」记录。")).font(.system(size:13)).foregroundStyle(.secondary)
            }
        }.lifeCard(fillRow:true)
    }
    private func reading(_ key:String)->Int {
        let totals=host.engine.data.days[key]?.attention
        switch measure {
        case "自动专注": return key==host.today ? live.snapshot.focusMinutes:Int((totals?.focused ?? 0)/60)
        case "频繁切换": return key==host.today ? live.snapshot.switchingMinutes:Int((totals?.switching ?? 0)/60)
        case "娱乐时长": return key==host.today ? live.snapshot.leisureMinutes:Int((totals?.leisure ?? 0)/60)
        case "夜间用屏": return rhythm.nightMinutes[key] ?? Int((host.engine.data.days[key]?.night ?? 0)/60)
        case "喝水达成": return min(100,(host.habitCounts(on:key)["water"] ?? 0)*100/max(1,host.life.hydrateGoal))
        default:return (host.life.focusTimeByDay?[key] ?? 0)/60
        }
    }
    private func saveNote(){host.addNote(note);note=""}
}

struct PlayerBar: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject var player:SpeechPlayer

    var body:some View {
        if player.current != nil || player.needsRepair {
            HStack(spacing:10){
                if player.loading {ProgressView().controlSize(.small)}
                if !player.progress.isEmpty {Text(player.progress).monospacedDigit().fixedSize()}
                VStack(alignment:.leading,spacing:3){
                    if let item=player.current {Text(item.title).font(.system(size:14,weight:.medium)).lineLimit(1)}
                    if player.loading {Text(L("正在准备语音…")).font(.system(size:13))}
                    else if !player.engineName.isEmpty {Text(player.engineName).font(.system(size:13)).lineLimit(1)}
                    if player.needsRepair {
                        Button(player.status+" 查看语音设置"){host.openSpeechSettings()}
                            .buttonStyle(.link).font(.caption).lineLimit(2)
                    }
                }
                Spacer()
                if player.current != nil {
                    Button{player.previous()}label:{Image(systemName:"backward.end.fill")}.accessibilityLabel(L("上一条")).disabled(player.loading)
                    Button{player.toggle()}label:{Image(systemName:player.playing ? "pause.fill":"play.fill")}.accessibilityLabel(L(player.playing ? "暂停":"继续")).disabled(player.loading)
                    Button{player.next()}label:{Image(systemName:"forward.end.fill")}.accessibilityLabel(L("下一条")).disabled(player.loading)
                    if player.playing && (host.life.speech?.bargeIn ?? true) {
                        Button{host.voice.start(interrupt:true)}label:{Image(systemName:"mic")}.accessibilityLabel(L("用语音暂停或切换"))
                    }
                    Menu(String(format:"%.1f×",player.rate)){
                        ForEach([0.8,1,1.2,1.5],id:\.self){value in Button(String(format:"%.1f 倍",value)){player.setRate(value)}}
                    }.fixedSize()
                }
                Button{host.stopSpeech()}label:{Image(systemName:"stop.fill")}.accessibilityLabel(L("停止播报"))
            }.padding(.horizontal,18).padding(.vertical,10).background(.thinMaterial)
        }
    }
}

struct ConversationDrawer: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    let voice:VoiceInput
    @ObservedObject private var assistant:DeskAssistant
    @ObservedObject private var preferences:LifePreferencesState
    @ObservedObject private var rhythm:LifeRhythmState
    init(host:LifeHost,voice:VoiceInput) {
        self.host=host;self.voice=voice;assistant=host.assistant;rhythm=host.rhythm;preferences=host.preferencesState
    }
    private var suggestions:[String] {
        switch host.section {
        case .today:return ["今天管家简报","看看待办","找今天30分钟空档","规划明天","小鲸能帮我改哪些设置"]
        case .plan:return ["明天管家简报","找今天30分钟空档","打开周视图","规划明天"]
        case .brief:return ["查看早报","查看晚报","打开订阅设置","查看当前设置"]
        case .health:return ["本周复盘","我现在专注吗","今天专注了多久","今天切换了多少次窗口","今天休息了几次"]
        case .settings:return ["查看当前设置","选择模型","打开语音设置","打开订阅设置"]
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Label(L("随口说"),systemImage:"bubble.left.and.text.bubble.right").font(.headline)
                Spacer()
                Menu {ForEach(assistant.conversations.reversed()){row in Button(row.title){host.endConversation();assistant.openConversation(row.id)}}}
                label:{Image(systemName:"clock.arrow.circlepath")}.accessibilityLabel(L("历史对话")).fixedSize()
                Button{host.endConversation();assistant.newConversation()}label:{Image(systemName:"plus.bubble")}.accessibilityLabel(L("新对话"))
                Button{host.drawer=false}label:{Image(systemName:"xmark").frame(width:16,height:16)}
                    .accessibilityLabel(L("关闭随口说")).help(L("关闭随口说并停止语音"))
            }
            Button{host.modal = .models} label:{
                HStack(spacing:7) {
                    Image(systemName:"cpu").foregroundStyle(.tint)
                    Text(preferences.settings.cloudEnabled ? assistant.service.title+" · "+preferences.settings.assistantModel:"选择对话模型")
                        .font(.system(size:13,weight:.medium)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength:4)
                    Image(systemName:"chevron.up.chevron.down")
                }.padding(.horizontal,10).frame(minHeight:32).contentShape(Rectangle())
                    .background(.thinMaterial,in:RoundedRectangle(cornerRadius:9))
            }.buttonStyle(.plain).help(L("选择对话模型")).accessibilityIdentifier("chat.models")
            if assistant.messages.isEmpty {
                VStack(alignment:.leading,spacing:10) {
                    ForEach(suggestions,id:\.self){ suggestion in
                        Button {host.submit(suggestion)} label: {
                            HStack {
                                Text(L(suggestion))
                                Spacer()
                                Image(systemName:"arrow.up.right").font(.caption)
                            }.frame(minHeight:23)
                        }
                    }
                }.padding(.top,8)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:13) {
                            ForEach(assistant.messages) { message in
                                AssistantBubble(host:host,assistant:assistant,plan:host.planStore,message:message)
                                    .id(message.id)
                            }
                        }
                    }.onChange(of:assistant.messages.last?.id,initial:true){_,id in
                        if let id {proxy.scrollTo(id,anchor:.bottom)}
                    }
                }
            }
            VoiceTurnControls(host:host)
            if rhythm.quiet {Text(L("当前静音，回复以文字显示。")).font(.caption).foregroundStyle(.secondary)}
            ConversationInput(host:host,voice:voice,assistant:assistant)
                .id(assistant.selectedConversation)
        }.padding(14).onExitCommand {
            if voice.active || assistant.busy || host.speech.isVoiceReply {host.cancelTurn()}
            else {host.drawer=false}
        }
    }
}

private struct ConversationInput: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject var voice:VoiceInput
    @ObservedObject var assistant:DeskAssistant
    @ViewState private var input=""
    @FocusState private var focused:Bool
    var body:some View {
        VStack(spacing:8) {
            HStack(alignment:.bottom,spacing:7) {
                TextField(L("说件事，或输入安排"),text:Binding(get:{input},set:{text in input=text;assistant.draft=text}),axis:.vertical)
                    .textFieldStyle(.plain).lineLimit(1...5)
                    .padding(.horizontal,9).padding(.vertical,7)
                    .background(.background.opacity(0.55),in:RoundedRectangle(cornerRadius:10))
                    .onSubmit(send).focused($focused)
                    .onKeyPress(.return,phases:.down) { key in
                        if !key.modifiers.intersection([.shift,.option,.control]).isEmpty {return .ignored}
                        if (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText()==true {return .ignored}
                        send()
                        return .handled
                    }
                VoiceButton(host:host,voice:voice,assistant:assistant)
                Button(action:send) {Image(systemName:"arrow.up").frame(width:15,height:18)}
                    .buttonStyle(WhaleCapsuleButtonStyle(prominent:true))
                    .accessibilityLabel(L("发送")).help(L("发送"))
                    .disabled(input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || assistant.busy || voice.active)
            }
            HoldToTalk(host:host,voice:voice,assistant:assistant)
        }.onAppear {input=assistant.draft; focused = !voice.active}
    }
    private func send() {
        guard !assistant.busy,!voice.active,!input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        host.submit(input)
        input="";assistant.draft=""
    }
}

private struct AssistantBubble: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject var assistant:DeskAssistant
    @ObservedObject var plan:PlanStore
    let message:DeskMessage
    private var myMessage:Bool {message.role == "user"}
    private var latest:Bool {message.id == assistant.messages.last?.id}
    @ViewState private var pendingGoal:LifeProject?
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Text(message.text).textSelection(.enabled)
                .fixedSize(horizontal:false,vertical:true).lineSpacing(2)
            ForEach(Array(message.items.enumerated()),id:\.offset) {item in Label(item.element,systemImage:"checkmark.circle")}
            if message.reversed {Text(L("已撤销")).font(.caption).foregroundStyle(.secondary)}
            if latest,!assistant.busy,let project=pendingGoal,let goal=project.goal {
                VStack(alignment:.leading,spacing:8){
                    Label(L("上次未保存的目标"),systemImage:"target").font(.headline)
                    Text(project.title).font(.callout.weight(.medium))
                    ResearchGoalTimeline(rows:ResearchGoalLine.lines(goal),compact:true)
                    Button(L(plan.state.autonomy.executionMode == .adviseOnly ? "预览目标":"写入课题目标")){
                        let current=ProjectGoalFlow.pendingRecovery(assistant.messages,state:plan.state,now:Date(),calendar:host.engine.cal)
                        guard current==project else{pendingGoal=nil;return}
                        host.submit("补写上次目标")
                    }.buttonStyle(WhaleCapsuleButtonStyle(prominent:true)).accessibilityIdentifier("project.recover")
                }.padding(10).background(Color.accentColor.opacity(0.08),in:RoundedRectangle(cornerRadius:10))
            }
            if latest,!assistant.busy,let question=message.projectGoalQuestion {
                ForEach(Array(question.snapshots.enumerated()),id:\.element.id){index,project in
                    Button("\(index+1) · "+project.title){host.submit("第\(index+1)个")}
                        .accessibilityLabel(L("写入课题"+project.title))
                }
            }
            if let rows=message.cards,!rows.isEmpty {
                ForEach(Array(rows.enumerated()),id:\.offset) { position, item in
                    row(item,position:rows.count>1 ? position+1:nil)
                }
            }
            if latest,!assistant.busy,let ticket=message.agendaTicket,ticket.slot != .browse {
                HStack(spacing:6) {
                    Image(systemName:"bubble.left.and.bubble.right")
                    Text(L(ticket.slot == .choose ? "说序号或点选一项":ticket.slot == .time ? "直接说时间即可":"直接说事项名称"))
                    Spacer(minLength:0)
                    Button(L("算了")){host.submit("取消本次操作")}.buttonStyle(.link)
                }.font(.callout).foregroundStyle(.secondary)
            }
            if let matches=message.matches,message.projectGoalQuestion==nil {
                ForEach(matches){hit in LookupRow(host:host,hit:hit)}
            }
            if let links=message.references,!links.isEmpty {
                ForEach(links.prefix(5)){item in ReferenceActions(host:host,reference:item,origin:"对话资料")}
            }
            if latest, let recovery=assistant.recovery, recovery.messageID == message.id {
                Button(L("授权并重试")){assistant.authorizeAndRetry(message.id)}.disabled(assistant.busy)
            }
            if let id=message.proposalID,assistant.canConfirm(id) {
                HStack {
                    Button(L("确认调整")){Task{await assistant.confirmProposal(id)}}
                    Button(L("保留原计划")){assistant.discardProposal()}
                }.font(.caption)
            }
            if message.outlineDay != nil, latest, !assistant.busy,plan.state.autonomy.executionMode != .adviseOnly {
                Button(L("按此安排")){host.submit("按这份计划安排")}
                    .buttonStyle(WhaleCapsuleButtonStyle(prominent:true))
            }
            if !myMessage {
                HStack(spacing:12) {
                    if let id=message.operationID,!message.reversed,assistant.canUndo(id) {
                        Button(L("撤销")){Task{await assistant.undo(id)}}.disabled(assistant.busy)
                    }
                    Spacer()
                    ReplyPlayback(host:host,message:message,player:host.speech,rhythm:host.rhythm)
                        .disabled(assistant.busy)
                    Button {
                        let board=NSPasteboard.general
                        board.clearContents()
                        board.setString(([message.text]+message.items).joined(separator:"\n"),forType:.string)
                    } label:{Image(systemName:"doc.on.doc")}.accessibilityLabel(L("复制答复")).help(L("复制答复"))
                }.font(.callout).buttonStyle(.borderless)
            }
        }
        .padding(11)
        .frame(maxWidth:.infinity,alignment:.leading)
        .background(myMessage ? Color.accentColor.opacity(0.13):Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:14))
        .padding(.leading,myMessage ? 20:0)
        .task(id:"\(latest)-\(plan.revision)-\(message.id)") {
            guard latest,!myMessage else{pendingGoal=nil;return}
            let log=Array(assistant.messages.suffix(8)),value=plan.state,calendar=host.engine.cal
            let result=await Task.detached(priority:.utility) {
                ProjectGoalFlow.pendingRecovery(log,state:value,now:Date(),calendar:calendar)
            }.value
            if !Task.isCancelled {pendingGoal=result}
        }
    }

    private func row(_ snapshot:PlannedItem,position:Int?) -> some View {
        let live=plan.state.items.first(where:{$0.id==snapshot.id})
        let draft=message.outlineDay != nil || message.proposalID != nil || message.previewOnly==true
        let removed = !draft && live == nil && (message.operationID != nil || message.agendaTicket != nil)
        let choosing=latest && message.agendaTicket?.slot == .choose
        let item=draft ? snapshot : live ?? snapshot
        let occurrence=item.repeatRule != nil ? snapshot.startAt:TaskBuckets.occurrence(item,on:Date(),calendar:host.engine.cal)
        let checked=item.done(on:occurrence ?? Date(),calendar:host.engine.cal)
        return HStack(spacing:8) {
            if let position {Text("\(position)").monospacedDigit().font(.caption.weight(.medium)).foregroundStyle(.secondary)}
            if let live,!draft,!choosing,live.kind == .task {
                Button{host.toggleTask(live,occurrence:occurrence)}label:{Image(systemName:checked ? "checkmark.circle.fill":"circle")}
                    .disabled(live.repeatRule != nil && occurrence==nil)
                    .buttonStyle(.plain).foregroundStyle(.tint)
                    .help(L(checked ? "标为未完成":"完成任务"))
                    .accessibilityLabel(checked ? "标为未完成":"完成"+live.title)
            } else { Image(systemName:item.domain.icon).foregroundStyle(.tint) }
            VStack(alignment:.leading,spacing:2) {
                Text(removed ? ReminderTiming.cleanTitle(item.title):item.title)
                    .fontWeight(.medium).lineLimit(2).strikethrough(checked)
                Text(L(removed ? (message.reversed ? "已撤销":"已移除") : detail(item,occurrence:occurrence,checked:checked)))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength:2)
            if choosing {
                Button(L("选这项")){host.submit("第"+String(position ?? 1)+"项")}
                    .buttonStyle(.borderless).disabled(removed || assistant.busy)
                    .accessibilityLabel(L("选择第\(position ?? 1)项"+item.title))
            } else if let live,!draft {
                if live.startAt==nil,!live.isCompleted {
                    Button {Task{await host.placeInOpening(live.id)}} label:{Image(systemName:"calendar.badge.plus")}
                        .help(L("排进最近空档")).accessibilityLabel(L("排进最近空档")).buttonStyle(.borderless)
                }
                Button(L("修改")){host.modal = .task(live)}.buttonStyle(.borderless)
            }
        }.padding(8).background(.thinMaterial,in:RoundedRectangle(cornerRadius:9))
            .opacity(removed ? 0.65:1)
    }

    private func detail(_ item:PlannedItem,occurrence:Date?,checked:Bool) -> String {
        if checked && item.repeatRule==nil {return "已完成"}
        guard let start=occurrence else{return item.repeatRule==nil ? "未排期":"请检查重复日期"}
        let stamp=PlanClock.stamp(start,calendar:host.engine.cal)
        if checked {return stamp+" · 已完成"}
        let end=start.addingTimeInterval(item.duration)
        if item.endAt != nil,host.engine.cal.isDate(start,inSameDayAs:end) {
            return stamp+"–"+String(PlanClock.stamp(end,calendar:host.engine.cal).suffix(5))
        }
        return stamp
    }
}

private struct ReplyPlayback:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    let message:DeskMessage
    @ObservedObject var player:SpeechPlayer
    @ObservedObject var rhythm:LifeRhythmState
    var body:some View {
        let reading=player.replyID==message.id
        Button {host.replayReply(message)} label:{
            Image(systemName:reading ? "stop.fill":"speaker.wave.2")
        }.help(L(reading ? "停止":"朗读答复"))
            .accessibilityLabel(L(reading ? "停止":"朗读答复")).disabled(rhythm.quiet)
    }
}

private struct HoldToTalk: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject var voice:VoiceInput
    @ObservedObject var assistant:DeskAssistant
    @ViewState private var holding=false

    var body:some View {
        Text(L(holding && voice.held ? "松开发送" : "按住说话"))
            .font(.callout.weight(.medium)).foregroundStyle(.secondary)
            .frame(maxWidth:.infinity,minHeight:28).background(.thinMaterial,in:Capsule())
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance:0).onChanged { _ in
                guard !holding,!voice.active,!assistant.busy else{return}
                holding=true
                host.mic(hold:true)
            }.onEnded { _ in
                defer {holding=false}
                if holding && voice.held {voice.finishTurn()}
            })
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {host.mic()}
    }
}

private struct VoiceButton:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject var voice:VoiceInput
    @ObservedObject var assistant:DeskAssistant

    var body:some View {
        Button {host.mic(continuing:!voice.unsent.isEmpty)} label:{
            Image(systemName:voice.active ? "stop.fill":"mic.fill")
                .foregroundStyle(voice.active ? Color.red:Color.primary)
                .frame(width:16,height:18)
        }
        .disabled(assistant.busy && !voice.active)
        .help(L(voice.active ? "停止并取消本次录音":!voice.unsent.isEmpty ? "继续刚才没说完的话":"点一下开始语音输入"))
        .accessibilityLabel(L(voice.active ? "取消录音":"语音输入"))
    }
}

private struct VoiceMeter: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let voice:VoiceInput
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body:some View {
        TimelineView(.periodic(from:.now,by:reduceMotion ? 0.5:0.1)){_ in
            HStack(spacing:6) {
                ZStack {
                    Circle().stroke(Color.accentColor.opacity(0.15),lineWidth:2)
                    Circle().trim(from:0,to:voice.silenceProgress)
                        .stroke(Color.accentColor,style:StrokeStyle(lineWidth:2,lineCap:.round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName:"waveform").font(.system(size:11,weight:.medium))
                        .foregroundStyle(.tint).scaleEffect(reduceMotion ? 1:1+voice.level*0.45)
                }.frame(width:25,height:25)
                Text(String(format:"%d:%02d",Int(voice.elapsed)/60,Int(voice.elapsed)%60))
                    .font(.system(size:13).monospacedDigit()).foregroundStyle(.secondary)
                if let remaining=voice.remaining {
                    Text(String(format:"再等 %.1f 秒",remaining)).monospacedDigit().foregroundStyle(.tint)
                } else if !voice.held && !voice.interrupting {
                    Text(L(voice.manual ? "手动发送":"正在听")).foregroundStyle(.secondary)
                }
            }
        }.accessibilityLabel(L("正在录音"))
    }
}

private struct VoiceTurnControls: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var voice:VoiceInput
    @ObservedObject private var assistant:DeskAssistant
    @ObservedObject private var player:SpeechPlayer

    init(host:LifeHost) {
        self.host=host;voice=host.voice;assistant=host.assistant;player=host.speech
    }

    var body:some View {
        if voice.active {
            VStack(alignment:.leading,spacing:6) {
                if !voice.words.isEmpty {
                    Text(voice.words).font(.callout).lineLimit(3).fixedSize(horizontal:false,vertical:true)
                }
                HStack(spacing:8) {
                    if voice.phase == .listening {VoiceMeter(voice:voice)}
                    else {ProgressView().controlSize(.small)}
                    if voice.phase != .listening || voice.held || voice.interrupting {
                        Text(voice.status).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength:0)
                    if voice.phase == .listening && !voice.interrupting && !voice.held {
                        Button(L("说完了")){voice.finishTurn()}.help(L("停止录音并发送"))
                    }
                    Button(L("取消")){host.endConversation()}
                }
            }
        } else if assistant.busy || player.isVoiceReply {
            HStack(spacing:8) {
                if assistant.busy || player.loading {ProgressView().controlSize(.small)}
                Text(L(assistant.busy ? (assistant.processing.isEmpty ? "正在处理…":assistant.processing) : player.loading ? "正在合成语音…" : player.playing ? "正在回答" : "已暂停"))
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(L("停止")){host.cancelTurn()}
            }
        } else if !voice.unsent.isEmpty {
            VStack(alignment:.leading,spacing:6) {
                Text(voice.status).font(.callout).foregroundStyle(.secondary)
                ScrollView{Text(voice.unsent).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}.frame(maxHeight:75)
                HStack {
                    Button(L("继续说")){host.mic(continuing:true)}.buttonStyle(WhaleCapsuleButtonStyle(prominent:true))
                    Button(L("就这样发")){voice.sendUnfinished()}
                    Button(L("丢弃")){host.endConversation()}
                }
            }
        } else if !voice.status.isEmpty {
            Text(voice.status).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        } else if player.needsRepair {
            Text(player.status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
    }
}

struct CommandPalette: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var assistant:DeskAssistant
    @ObservedObject private var plan:PlanStore
    @ObservedObject private var voice:VoiceInput
    @ViewState private var draft=""
    @ViewState private var preview:String?
    @ViewState private var hits:[WorkspaceHit]=[]
    @FocusState private var focused:Bool
    init(host:LifeHost) {self.host=host;assistant=host.assistant;plan=host.planStore;voice=host.voice}
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField(L("随口说"),text:$draft).font(.title2).textFieldStyle(.plain).focused($focused).onSubmit(commit)
                VoiceButton(host:host,voice:voice,assistant:assistant)
            }
            VoiceTurnControls(host:host)
            if !voice.active {
                ScrollView {
                    VStack(alignment:.leading,spacing:6) {
                        if let preview {Label(preview,systemImage:"calendar.badge.clock").foregroundStyle(.tint)}
                        ForEach(SettingsDestination.matches(draft)){target in DestinationRow(host:host,target:target)}
                        ForEach(hits){hit in LookupRow(host:host,hit:hit)}
                        if hits.isEmpty,let message=host.assistant.messages.last,message.role=="assistant" {
                            Text(message.items.isEmpty ? message.text : message.items.joined(separator:"\n")).lineLimit(3)
                            if assistant.recovery?.messageID==message.id {
                                Button(L("授权并重试")){assistant.authorizeAndRetry(message.id)}.disabled(assistant.busy)
                            }
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
            } else {
                Spacer(minLength:0)
            }
            HStack {
                Button(L("完整对话")){host.closeCommand();host.drawer=true;host.open()}
                Spacer()
                Button(L("关闭窗口")){host.closeCommand()}.keyboardShortcut(.cancelAction)
                Button(L("发送"),action:commit).disabled(voice.active || assistant.busy || draft.isEmpty)
            }
        }.padding(22).frame(width:580,height:240)
         .background(LifeGlassBackdrop().ignoresSafeArea()).buttonStyle(WhaleCapsuleButtonStyle())
         .symbolRenderingMode(.hierarchical)
         .onAppear{focused=true}
         .task(id:draft) {
             preview=nil
             try? await Task.sleep(for:.milliseconds(140))
             guard !Task.isCancelled else{return}
             let result=await host.previewQuick(draft)
             let found=await host.findInWorkspace(draft,limit:3)
             if !Task.isCancelled {preview=result;hits=found}
         }
    }
    private func commit(){guard !assistant.busy,!voice.active,!draft.isEmpty else{return};host.submit(draft);draft=""}
}

struct LifeMenu: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var plan:PlanStore
    @ObservedObject private var preferences:LifePreferencesState
    @ObservedObject private var agenda:LifeAgendaState
    @ObservedObject private var rhythm:LifeRhythmState
    init(host:LifeHost) {self.host=host;preferences=host.preferencesState;agenda=host.agenda;rhythm=host.rhythm;plan=host.planStore}
    var body:some View {
        let day=host.overview(at:Date())
        return VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(L("鲸鲸有条")).font(.headline)
                Spacer()
                if host.silent(){Label(L("静音中"),systemImage:"speaker.slash").font(.callout).foregroundStyle(.secondary)}
            }
            AttentionBadge(host:host)
            if let weather=host.life.cachedWeather {
                Label(weather.city+" · "+weather.conditions+" "+String(Int(weather.temperature.rounded()))+"°",systemImage:weather.symbol)
                    .font(.system(size:13,weight:.medium))
            }
            if let row=day.lead {
                Button{host.open(.today)}label:{
                    VStack(alignment:.leading,spacing:5) {
                        Text(day.phase+(row.start.map{" · "+String(PlanClock.stamp($0,calendar:host.engine.cal).suffix(5))} ?? ""))
                            .foregroundStyle(.secondary).font(.callout)
                        Text(day.title).font(.system(size:15,weight:.semibold)).lineLimit(2)
                    }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            RhythmTime(host:host)
            CatMenu(host:host)
            RecordingMenuButton(host:host)
            HStack {
                Button(L("喝水 \(host.habitCounts(on:host.today)["water"] ?? 0)/\(host.life.hydrateGoal)")){host.recordHabit("water")}
                FocusButton(host:host,compact:true)
                Button(L("随口说")){host.showCommand()}
            }
            HStack {
                Button(L((host.silent() ? "查看":"播放")+(day.brief == .morning ? "早报":"晚报"))){
                    if host.silent(){host.showBrief(day.brief)}else{host.playBrief(day.brief)}
                }
                Button(L("安静到早上")){host.quietTonight()}
            }
            Divider()
            HStack {Button(L("打开小鲸")){host.open()}.buttonStyle(WhaleCapsuleButtonStyle(prominent:true));Spacer();Button(L("退出")){NSApp.terminate(nil)}}
        }.padding(15).frame(width:330).buttonStyle(WhaleCapsuleButtonStyle())
    }
}

@MainActor final class LifeNoticeMotion: ObservableObject {
    @Published var visible = false
}

struct LifeNoticeSurface: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    let item:RestPresentation
    @ObservedObject var motion:LifeNoticeMotion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body:some View {
        ZStack {
            if motion.visible {
                LifeNoticeView(host:host,item:item).id(item.id)
                    .transition(.offset(x:reduceMotion ? 0:12,y:reduceMotion ? 0:-7).combined(with:.opacity))
            }
        }
        .frame(width:item.windowSize.width,height:item.windowSize.height)
        .ignoresSafeArea(.container,edges:.top)
        .animation(reduceMotion ? nil:LifeMotion.spring,value:motion.visible)
        .whaleAppearance(host)
    }
}

struct LifeNoticeView: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var rhythm:LifeRhythmState
    @ObservedObject private var preferences:LifePreferencesState
    @ViewState private var recorded=Set<String>()
    let item:RestPresentation

    init(host:LifeHost,item:RestPresentation) {
        self.host=host;self.item=item;rhythm=host.rhythm;preferences=host.preferencesState
    }

    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Label(item.title,systemImage:item.kind == .attention ? "scope":item.kind == .notice ? "bell":"wind")
                    .font(item.kind == .rest ? .title2.weight(.semibold):.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if item.kind != .rest {
                    Button{host.handleNotice(item.kind == .reminder && item.plan == nil ? "delay":"close")}label:{
                        Image(systemName:"xmark.circle.fill").frame(width:22,height:22)
                    }.buttonStyle(.plain).accessibilityLabel(L("关闭提醒"))
                }
            }
            Text(item.text).font(.system(size:14)).foregroundStyle(.secondary).lineLimit(2)
            if !item.care.isEmpty {
                HStack(spacing:6){
                    Text(L("记下")).font(.system(size:13)).foregroundStyle(.secondary)
                    ForEach(item.care,id:\.self){key in
                        Button((recorded.contains(key) ? "✓":"")+(CareWindow.names[key] ?? key)){
                            guard !recorded.contains(key) else{return}
                            recorded.insert(key);host.recordHabit(key)
                        }.buttonStyle(.plain).font(.system(size:13,weight:.medium)).disabled(recorded.contains(key))
                            .padding(.horizontal,6).padding(.vertical,5).background(.thinMaterial,in:Capsule())
                    }
                }
            }
            if item.plan != nil {
                HStack {
                    if [.morningBrief,.middayBrief,.eveningBrief].contains(item.plan?.item.purpose) {
                        Button(L("看要点")){host.showBrief(item.plan?.item.purpose == .eveningBrief ? .evening:.morning);host.handleNotice("close")}
                    }
                    if item.plan?.item.purpose == .weeklyReflection || item.plan?.item.purpose == .miniDiary {
                        Button(L("查看")){
                            host.healthPanel=item.plan?.item.purpose == .weeklyReflection ? .week:.journal
                            host.open(.health);host.handleNotice("close")
                        }
                    }
                    Button(L("完成")){host.handleNotice("done")}.buttonStyle(WhaleCapsuleButtonStyle(prominent:true))
                    Button(L("顺延 10 分钟")){host.handleNotice("snooze")}
                }
            } else if item.kind == .rest && item.id.hasPrefix("end-") {
                HStack {
                    Button(L("已休息，继续工作")){host.handleNotice("finish")}.keyboardShortcut(.defaultAction)
                    Button(L("也起身活动了")){host.handleNotice("moved")}
                }
            } else if item.kind == .rest {
                breathing
                HStack {
                    if !rhythm.quiet {
                        Button(L("白噪音")){host.restAudio("noise")}
                        Button(L("音乐")){host.restAudio("music")}
                    }
                    Spacer();Button(L("提前结束")){host.handleNotice("finish")}.keyboardShortcut(.cancelAction)
                }
            } else if item.kind == .reminder {
                HStack {
                    Button(L("休息 \(host.settings.restMinutes) 分钟")){host.handleNotice("rest")}
                        .buttonStyle(WhaleCapsuleButtonStyle(prominent:true))
                    Button(L("推迟 5 分钟")){host.handleNotice("delay")}
                    Button(L("紧急跳过")){host.handleNotice("skip")}.buttonStyle(.plain)
                }
            } else if item.kind != .attention && item.care.isEmpty {
                HStack {
                    Button(L("完成")){host.handleNotice("done")}.buttonStyle(WhaleCapsuleButtonStyle(prominent:true))
                    Button(L("10 分钟后再说")){host.handleNotice("snooze")}
                }
            }
        }
        .padding(item.kind == .notice ? 13:17)
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
        .background {
            LifeGlassBackdrop(material:scheme == .dark ? .hudWindow:.underWindowBackground)
                .overlay {
                    if item.kind == .rest {
                        (host.life.restBackdrop=="mist" ? Color.indigo:Color.accentColor)
                            .opacity(host.life.restBackdrop=="night" ? 0.15:0.08)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
        }
        .overlay {
            RoundedRectangle(cornerRadius:18,style:.continuous).strokeBorder(.white.opacity(0.32),lineWidth:0.5)
                .allowsHitTesting(false)
        }
        .symbolRenderingMode(.hierarchical)
        .buttonStyle(WhaleCapsuleButtonStyle())
        .onHover { host.hoverNotice($0) }
    }

    private var breathing:some View {
        HStack(spacing:24) {
            Spacer(minLength:0)
            ZStack {
                TimelineView(.animation(minimumInterval:1.0/15.0,paused:reduceMotion)) { timeline in
                    Canvas { context,size in
                        let center=CGPoint(x:size.width/2,y:size.height/2)
                        let time=timeline.date.timeIntervalSinceReferenceDate
                        let pulse=reduceMotion ? 1:1+0.055*sin(time*Double.pi/2.8)
                        let radius=80*pulse
                        let halo=Path(ellipseIn:CGRect(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2))
                        context.fill(halo,with:.radialGradient(
                            Gradient(colors:[Color.accentColor.opacity(0.16),.clear]),center:center,startRadius:18,endRadius:radius))
                        for (size,opacity) in [(66.0,0.43),(74.0,0.26),(81.0,0.15)] {
                            let r=size*pulse
                            let circle=Path(ellipseIn:CGRect(x:center.x-r,y:center.y-r,width:r*2,height:r*2))
                            context.stroke(circle,with:.color(Color.accentColor.opacity(opacity)),lineWidth:1)
                        }
                    }
                }
                switch host.life.displayAvatar {
                case "theme":ThemeCompanion(theme:host.life.theme,gesture:.stretch,motion:host.settings.motion).frame(width:138,height:143)
                case "whale":FluidWhale().frame(width:138,height:143)
                default:Image(systemName:"wind").font(.largeTitle.weight(.light)).foregroundStyle(.tint)
                }
            }.frame(width:184,height:180).clipped()
            TimelineView(.periodic(from:.now,by:1)){timeline in
                let seconds=max(0,Int(ceil(item.at-timeline.date.timeIntervalSince1970)))
                Text(String(format:"%02d:%02d",seconds/60,seconds%60))
                    .font(.system(size:40,weight:.light,design:.rounded)).monospacedDigit()
            }
            Spacer(minLength:0)
        }.accessibilityElement(children:.combine)
    }
}
