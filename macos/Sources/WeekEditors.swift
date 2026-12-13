import SwiftUI

struct WeekGoalEditor:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @Environment(\.dismiss) private var dismiss
    @ViewState private var goals:[String:Int]
    @ViewState private var kinds:Int
    @ViewState private var movement:Int
    @ViewState private var busy=false

    init(host:LifeHost) {
        self.host=host
        let growth=host.planStore.state.growth
        _goals=ViewState(initialValue:growth?.weeklyGoals ?? [:])
        _kinds=ViewState(initialValue:growth?.careKinds ?? 2)
        _movement=ViewState(initialValue:growth?.movementTarget ?? host.settings.moveGoal)
    }

    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(L("每周目标")).font(.title2.bold())
            Text(L("每项 20 分，共 100 分。每天最多获得 20 分除以目标天数的分值。选「仅记录」后，该项不再计入总分和满分。"))
                .font(.system(size:13)).fixedSize(horizontal:false,vertical:true)
            ForEach(LifeDomain.reviewOrder){domain in
                HStack {
                    Image(systemName:domain.icon).frame(width:20).foregroundStyle(.tint)
                    Text(domain.reviewTitle).font(.system(size:14,weight:.medium))
                    Spacer()
                    Picker(domain.reviewTitle,selection:Binding(get:{goals[domain.rawValue] ?? WeekRules.defaultDays},
                                                                set:{goals[domain.rawValue]=$0})) {
                        Text(L("仅记录")).tag(0)
                        ForEach(1...7,id:\.self){n in Text(L("每周 \(n) 天")).tag(n)}
                    }.labelsHidden().frame(width:148)
                }
            }
            Divider()
            Stepper(L("起身或拉伸每天 \(movement) 次计满"),value:$movement,in:1...12)
            Stepper(L("自护每天完成 \(kinds) 类计满"),value:$kinds,in:1...5)
            Text(L("完成一次运动也能计满当天。修改后按新目标重新计算进度，原始记录保留。"))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button(L("恢复默认")){goals=[:];kinds=2;movement=host.settings.moveGoal}.buttonStyle(.link)
                Spacer()
                Button(L("取消")){dismiss()}.keyboardShortcut(.cancelAction)
                Button(L("保存")){
                    let values=goals,threshold=kinds,activity=movement==host.settings.moveGoal ? nil:movement
                    busy=true
                    Task {
                        if await host.changeWeek("已更新周目标",{state in
                            var growth=state.growth ?? GrowthState()
                            growth.weeklyGoals=values
                            growth.careKinds=threshold
                            growth.movementTarget=activity
                            state.growth=growth
                        }) {dismiss()}
                        busy=false
                    }
                }.keyboardShortcut(.defaultAction)
            }.disabled(busy)
        }.frame(width:392).padding(22)
    }
}

struct WeekRecordEditor:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @Environment(\.dismiss) private var dismiss
    @ViewState var domain:LifeDomain
    @ViewState private var title=""
    @ViewState private var date=Date()
    @ViewState private var minutes=0
    @ViewState private var error=""
    @ViewState private var busy=false
    var body:some View {
        let limits=WeekProgress.start(for:Date(),calendar:host.engine.cal)...Date()
        return VStack(alignment:.leading,spacing:14) {
            Text(L("补记已做的事")).font(.title2.bold())
            HStack {
                Picker(L("类别"),selection:$domain){
                    ForEach(LifeDomain.reviewOrder){row in Text(row.reviewTitle).tag(row)}
                }
                DatePicker(L("日期"),selection:$date,in:limits,displayedComponents:.date).environment(\.locale,AppStrings.locale)
            }
            TextField(domain.recordHint,text:$title,axis:.vertical).lineLimit(2...4)
            Stepper(L(minutes == 0 ? "时长可选":"实际用了 \(minutes) 分钟"),value:$minutes,in:0...1440,step:5)
            Text(L("同一事项已在计划中勾选完成时，无需再补记。"))
                .font(.callout).foregroundStyle(.secondary)
            if !error.isEmpty {Text(L(error)).foregroundStyle(.orange)}
            HStack {
                Spacer()
                Button(L("取消")){dismiss()}.keyboardShortcut(.cancelAction)
                Button(L("记录")){save()}.keyboardShortcut(.defaultAction)
                    .disabled(title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }.disabled(busy)
        }.frame(width:402).padding(22)
    }
    private func save() {
        let label=title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard (try? PlanClock.text(label,limit:160)) != nil else{error="请填写 160 字以内的实际进展。";return}
        let cal=host.engine.cal,now=Date()
        let stamp=cal.isDate(date,inSameDayAs:now) ? now:date
        let group=domain,duration=minutes
        busy=true
        Task {
            let ok=await host.changeWeek("已补记"+group.reviewTitle) {state in
                let key=group == .selfCare || group == .body ? HabitLedger.key(label):nil
                guard try HabitLedger.record(title:label,key:key,domain:group,minutes:duration>0 ? duration:nil,
                                             at:stamp,in:&state) else{throw DeskError("刚才已经记录过这件事。")}
            }
            if ok {dismiss()} else {error=host.toast}
            busy=false
        }
    }
}

struct NextWeekPreview:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @Environment(\.dismiss) private var dismiss
    @ViewState private var review:WeekReflection?
    @ViewState private var loading=true
    @ViewState private var calendarIncluded=false
    @ViewState private var saving=false
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(L("下周空档")).font(.title2.bold())
            if loading {ProgressView(L("核对日程…"))}
            else if let review,!review.proposals.isEmpty {
                Text(L("只安排已有的未排期待办。"+(calendarIncluded ? "已核对小鲸计划和系统日历。":"仅依据小鲸计划和作息查找空档。")))
                    .fixedSize(horizontal:false,vertical:true)
                ForEach(review.proposals){task in
                    VStack(alignment:.leading,spacing:4) {
                        Text(task.title).font(.headline)
                        if let start=task.startAt,let end=task.endAt {
                            Text(PlanClock.stamp(start,calendar:host.engine.cal)+" – "+String(PlanClock.stamp(end,calendar:host.engine.cal).suffix(5)))
                                .monospacedDigit()
                        }
                    }
                }
            } else {Text(L("暂时没有合适的待办和连续空档，原计划保持不变。"))}
            HStack {
                Spacer()
                Button(L("关闭窗口")){dismiss()}.keyboardShortcut(.cancelAction)
                if let review,!review.proposals.isEmpty {
                    Button(L("排入下周")){
                        saving=true
                        Task{await host.acceptReview(review,apply:true);dismiss()}
                    }.keyboardShortcut(.defaultAction)
                }
            }.disabled(saving)
        }.padding(22).frame(width:415)
            .task {
                let week=host.weekProgress()
                let context=await host.weekContext(start:week.nextWeek)
                guard !Task.isCancelled else{return}
                calendarIncluded=context.calendarRange.map{$0.contains(week.nextWeek.addingTimeInterval(6*86400))} ?? false
                review=GrowthPlan.review(state:host.planStore.state,at:week.now,calendar:week.calendar,
                                         progress:week,context:context,userRequested:true)
                loading=false
            }
    }
}
