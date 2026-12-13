import SwiftUI
import Charts

struct SmartToday:View {
    let host:LifeHost
    @ObservedObject private var store:PlanStore
    @ObservedObject private var planner:SmartPlanner
    @ViewState private var expanded=false
    init(host:LifeHost) {self.host=host;store=host.planStore;planner=host.smartPlanner}
    var body:some View {
        if let run=store.automaticRuns.last,run.undoneAt==nil,
           Date().timeIntervalSince(run.at)<86400 {
            VStack(alignment:.leading,spacing:10) {
                HStack {
                    Image(systemName:"calendar.badge.clock").foregroundStyle(.tint)
                    Text("小鲸已安排 \(run.changes.count) 项").font(.headline)
                    Spacer()
                    Button(expanded ? "收起":"查看调整"){expanded.toggle()}
                    Button("撤销"){host.undoAutomatic(run)}
                }
                if expanded {RunDetails(host:host,run:run)}
            }.lifeCard(compact:true)
        } else if !planner.note.isEmpty && !planner.pending.isEmpty && host.canPlanAutomatically {
            Label(planner.note,systemImage:"calendar.badge.exclamationmark").font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct RunDetails:View {
    let host:LifeHost
    let run:SmartRun
    private func when(_ slot:SlotState)->String {
        guard let start=slot.start else{return "未排期"}
        let label=String(PlanClock.stamp(start,calendar:host.engine.cal).dropFirst(5))
        if let end=slot.end {return label+"–"+UsageFormat.time(end,host.engine.cal)}
        return label
    }
    var body:some View {
        ForEach(run.changes){change in
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Text(change.title).font(.system(size:14,weight:.medium)).lineLimit(2)
                    Spacer(minLength:4)
                    Text(change.reason).font(.callout).foregroundStyle(.secondary)
                }
                Text(when(change.before)+"  →  "+when(change.after)).font(.callout.monospacedDigit())
            }.frame(maxWidth:.infinity,alignment:.leading)
        }
    }
}

struct SmartHistory:View {
    let host:LifeHost
    @ObservedObject private var store:PlanStore
    @ObservedObject private var planner:SmartPlanner
    @ViewState private var expanded=false
    init(host:LifeHost) {self.host=host;store=host.planStore;planner=host.smartPlanner}
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label("自动排程记录",systemImage:"clock.arrow.circlepath").font(.headline)
                Spacer()
                if host.canPlanAutomatically {
                    Button(planner.running ? "正在排程…":"现在排一次"){planner.start(host:host)}
                        .disabled(planner.running).accessibilityIdentifier("smart.arrange")
                }
            }
            if !planner.note.isEmpty {Text(planner.note).font(.callout).foregroundStyle(.secondary)}
            if !planner.pending.isEmpty {
                Text("待找空档 · "+planner.pending.prefix(3).joined(separator:"、")).font(.callout)
            }
            if store.automaticRuns.isEmpty {
                Text("暂无自动调整。小鲸会记住每次变动的原因，撤销后 24 小时内不再安排同一批任务。")
                    .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            } else {
                ForEach(Array(store.automaticRuns.reversed().prefix(expanded ? 32:2))){run in
                    Divider()
                    HStack {
                        Text(PlanClock.stamp(run.at,calendar:host.engine.cal)).font(.callout.monospacedDigit())
                        Spacer()
                        if run.undoneAt != nil {Text("已撤销").foregroundStyle(.secondary)}
                        else {Button("撤销这批"){host.undoAutomatic(run)}}
                    }
                    RunDetails(host:host,run:run)
                }
                if store.automaticRuns.count>2 {Button(expanded ? "收起":"查看更早记录"){expanded.toggle()}}
            }
        }.lifeCard()
    }
}

struct SmartProfile:View {
    let host:LifeHost
    @ObservedObject private var prefs:LifePreferencesState
    @ObservedObject private var history:ForegroundHistory
    @ObservedObject private var plan:PlanStore
    @ViewState private var details=false
    @ViewState private var clear=false
    init(host:LifeHost){self.host=host;prefs=host.preferencesState;history=host.foreground;plan=host.planStore}
    private var policy:SmartPreferences {prefs.life.smartPreferences ?? SmartPreferences()}
    private func setting<T>(_ path:WritableKeyPath<SmartPreferences,T>)->Binding<T> {
        Binding(get:{policy[keyPath:path]},set:{v in host.setSmart{$0[keyPath:path]=v}})
    }
    private var adapting:Bool {prefs.settings.learningMode == .adaptive}
    private var stage:String {
        if !adapting {return prefs.settings.learningMode == .observe ? "仅观察":"已停用"}
        switch history.pattern.daysObserved {
        case 0...3:return "观察期"
        case 4...7:return "初步适应"
        case 8...27:return "按近期习惯调整"
        default:return "持续学习"
        }
    }
    private var rhythmText:String {
        let now=Date().timeIntervalSince1970
        let learn=host.engine.learningPlan(now)
        let start=host.engine.workStartMinute(now)
        let minutes=host.engine.suggestedCycle(now)
        let clock=String(format:"%02d:%02d",start/60,start%60)
        let cues=learn.coolingDown ? " · 正在减少被忽略的提醒":""
        return "工作起点 "+clock+" · 每轮约 \(minutes) 分钟"+cues
    }
    var body:some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Label("小鲸对我的了解",systemImage:"person.text.rectangle").font(.headline)
                Spacer()
                Text(stage).font(.callout.weight(.medium)).foregroundStyle(.tint)
            }
            Text(host.learningDescription).fixedSize(horizontal:false,vertical:true)
            if adapting && host.foregroundPrefs.enabled && !history.pattern.minutesByHour.isEmpty {
                Chart(Array(stride(from:6,to:24,by:2)),id:\.self){hour in
                    BarMark(x:.value("小时",String(hour)+"时"),y:.value("科研分钟",history.pattern.minutesByHour[hour] ?? 0))
                        .foregroundStyle(Color.accentColor.opacity(host.learnedUsage.hour==hour ? 1:0.44))
                        .cornerRadius(4)
                }.frame(height:105).accessibilityLabel("近期科研活动时段")
                Text("近 28 天各时段的科研分钟数。未记录的时间不计入。").font(.callout).foregroundStyle(.secondary)
            }
            Text(rhythmText).monospacedDigit()
            Text(host.learnedNewsSummary).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if adapting {
                let since=max(Date().addingTimeInterval(-7*86400),policy.learnSince ?? .distantPast)
                let reversals=plan.automaticRuns.filter{$0.at>=since && $0.undoneAt != nil}.count
                if reversals>0 {Text("近 7 天撤销 \(reversals) 批。"+(reversals>=2 ? "暂时减少自动排入的任务。":"已暂停重复排入这些任务。"))}
            }
            Divider()
            Toggle("时间冲突或任务超时后，重新安排弹性任务",isOn:setting(\.autoAdjust))
            Stepper("每天同时保留至多 \(policy.limit) 个自动安排的时段",value:setting(\.limit),in:1...5)
            DisclosureGroup("修正与管理学习结果",isExpanded:$details){
                VStack(alignment:.leading,spacing:11){
                    Picker("科研时段",selection:Binding(get:{policy.ignoreTimePattern ? -2:policy.preferredHour ?? -1},set:{v in
                        host.setSmart{$0.preferredHour=v>=0 ? v:nil;$0.ignoreTimePattern=v == -2}
                    })){
                        Text("自动学习").tag(-1)
                        Text("不指定").tag(-2)
                        ForEach(6..<23,id:\.self){n in Text("\(n) 点开始").tag(n)}
                    }.frame(maxWidth:300)
                    ForEach(["写作","仿真与编程","文献"],id:\.self){name in
                        HStack {
                            Text(name)
                            if let days=history.pattern.samplesByTask[name],adapting,!policy.ignoreDurations {
                                Text("\(days) 天样本").foregroundStyle(.secondary).font(.callout)
                            }
                            Spacer()
                            Picker("估计用时",selection:Binding(get:{policy.durations[name] ?? 0},set:{v in
                                host.setSmart{$0.durations[name]=v>0 ? v:nil}
                            })) {
                                let automatic=adapting && !policy.ignoreDurations ? history.pattern.minutesByTask[name]:nil
                                Text(automatic.map{"自动 · \($0) 分钟"} ?? "自动估计").tag(0)
                                ForEach([15,30,45,60,90,120,150,180],id:\.self){n in Text("\(n) 分钟").tag(n)}
                            }.labelsHidden().frame(width:160)
                        }
                    }
                    Toggle("不从历史记录学习任务用时",isOn:setting(\.ignoreDurations))
                    Toggle("根据主动阅读和收藏调整新闻顺序",isOn:Binding(get:{host.newsLearningEnabled},set:{host.setNewsLearning($0)}))
                    HStack{
                        Button("清除新闻兴趣"){host.forgetNewsLearning()}
                        Button("重置行为学习",role:.destructive){clear=true}
                    }
                }.padding(.top,8)
            }
        }.lifeCard()
        .confirmationDialog("重置行为学习？",isPresented:$clear) {
            Button("重置行为学习",role:.destructive){host.clearSmartLearning()}
            Button("取消",role:.cancel){}
        } message:{Text("会清除习惯反馈和新闻兴趣，并从现在起重新学习。任务、手动偏好和活动时间线会保留。")}
    }
}
