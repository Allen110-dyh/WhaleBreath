import SwiftUI

struct WeekBoard:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var store:PlanStore
    @ObservedObject private var prefs:LifePreferencesState
    @ObservedObject private var live:LiveAttentionState
    @Environment(\.colorScheme) private var scheme
    @ViewState private var expanded:LifeDomain?
    @ViewState private var editGoals=false
    @ViewState private var log:LifeDomain?
    @ViewState private var nextWeek=false

    init(host:LifeHost) {
        self.host=host;store=host.planStore;prefs=host.preferencesState;live=host.attentionState
    }

    var body:some View {
        let report=host.weekProgress()
        let policy=store.state.autonomy
        return VStack(alignment:.leading,spacing:12) {
            CardHeading(title:"本周目标进度",symbol:"chart.bar.xaxis") {
                Button(L("周目标")){editGoals=true}.accessibilityIdentifier("week.goals")
                Button{log=expanded ?? .research} label:{Label(L("补记"),systemImage:"plus")}
                    .accessibilityIdentifier("week.log")
            }
            HStack {
                Text(report.rangeTitle).monospacedDigit()
                Spacer()
                Label(L("已完成"),systemImage:"capsule.fill").foregroundStyle(.tint)
                Label(L("已排期"),systemImage:"capsule")
                Text(L("空白待记录"))
            }.font(.system(size:12,weight:.medium)).foregroundStyle(.secondary)
            VStack(spacing:0) {
                ForEach(report.rows){row in
                    Divider()
                    button(row,report:report)
                    if expanded==row.domain {detail(row,report:report)}
                }
                Divider()
            }
            Text(L("每项每天最多计 1 天。周进度 = 累计有效天数 ÷ 个人周目标，上限 100%。点开可看明细。"))
                .font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if !report.contextLine.isEmpty {
                Text(report.contextLine).font(.system(size:13,weight:.medium))
                    .fixedSize(horizontal:false,vertical:true)
                    .help(L("专注识别和番茄计时可能重合。自动用屏记录单独展示，不用于推断科研成果或情绪。"))
            }
            if let task=report.nextStep(policy:policy) {
                taskLine(task,highlight:true).padding(12)
                    .background(Color.accentColor.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
            }
            HStack {
                Button(L("本周复盘")){host.drawer=true;host.submit("本周复盘")}.buttonStyle(.link)
                Spacer()
                if policy.enableHabitCoaching && policy.maxDailyProactiveNudges>0 &&
                    (policy.sprintMuteUntil ?? .distantPast)<=report.now &&
                    store.state.growth?.reviewedWeeks.contains(LocalClock.day(report.nextWeek,report.calendar)) != true &&
                    report.rows.contains(where:{row in row.goal != nil && policy.coachingDimensions.contains(row.domain) &&
                        row.pending.contains(where:{$0.date==nil && $0.item.repeatRule==nil})}) {
                    Button(L("预览下周空档")){nextWeek=true}
                }
            }
        }.lifeCard()
            .sheet(isPresented:$editGoals){WeekGoalEditor(host:host)}
            .sheet(item:$log){domain in WeekRecordEditor(host:host,domain:domain)}
            .sheet(isPresented:$nextWeek){NextWeekPreview(host:host)}
    }


    private func button(_ row:WeekRow,report:WeekProgress)->some View {
        let label=[row.domain.reviewTitle,row.progress,row.goalLabel,row.detail].joined(separator:"，")
        return Button {
            expanded = expanded==row.domain ? nil:row.domain
        } label:{
            buttonLabel(row,report:report)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityHint("查看计算依据、记录与安排")
        .accessibilityIdentifier("week."+row.domain.rawValue)
    }

    private func buttonLabel(_ row:WeekRow,report:WeekProgress)->some View {
        let description=row.detail
        return ViewThatFits(in:.horizontal){
            HStack(spacing:14){
                name(row).frame(width:122,alignment:.leading)
                Text(description).font(.system(size:13)).lineLimit(2)
                    .frame(minWidth:150,maxWidth:.infinity,alignment:.leading)
                strip(row,report:report)
                score(row)
            }.frame(minWidth:610)
            VStack(alignment:.leading,spacing:6) {
                HStack{ name(row);Spacer();score(row) }
                HStack(spacing:12) {
                    strip(row,report:report)
                    Text(description).font(.system(size:12)).lineLimit(2)
                }
            }
        }.padding(.vertical,9).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
    }

    private func name(_ row:WeekRow)->some View {
        HStack(spacing:7) {
            Image(systemName:row.domain.icon).frame(width:20).foregroundStyle(row.domain.ink(scheme))
            VStack(alignment:.leading,spacing:3) {
                Text(row.domain.reviewTitle).font(.system(size:14,weight:.semibold))
                Text(row.goalLabel).font(.system(size:12)).monospacedDigit().foregroundStyle(.secondary)
            }
        }.fixedSize()
    }

    private func strip(_ row:WeekRow,report:WeekProgress)->some View {
        let color=row.domain.ink(scheme)
        return HStack(spacing:6) {
            ForEach(0..<7,id:\.self){day in
                let fraction=row.credits[day]
                let planned=row.planned.contains(day)
                VStack(spacing:5) {
                    Text(["一","二","三","四","五","六","日"][day])
                        .font(.system(size:12,weight:day==report.todayIndex ? .bold:.regular))
                        .foregroundStyle(day==report.todayIndex ? Color.primary:Color.secondary)
                    ZStack(alignment:.leading) {
                        Capsule().fill(Color.secondary.opacity(day<=report.todayIndex ? 0.16:0.06))
                        Capsule().fill(color).frame(width:22*fraction)
                        Capsule().strokeBorder(planned && fraction<1 ? color.opacity(0.9):.clear,lineWidth:1)
                    }.frame(width:22,height:8)
                }
                .help(L(LocalClock.day(report.dates[day],report.calendar)+" · "+(fraction>0 ? "计 "+WeekRow.amount(fraction)+" 天":planned ? "有安排":"暂无完成记录")))
            }
        }.fixedSize()
    }
    private func score(_ row:WeekRow)->some View {
        HStack(spacing:8) {
            Text(row.progress).monospacedDigit().font(.system(size:row.percent==nil ? 13:18,weight:.semibold))
                .foregroundStyle(row.percent==nil ? Color.secondary:row.domain.ink(scheme))
                .frame(width:58,alignment:.trailing)
            Image(systemName:expanded==row.domain ? "chevron.up":"chevron.down")
                .font(.system(size:12,weight:.medium)).foregroundStyle(.secondary).frame(width:13)
        }.fixedSize()
    }
    private func detail(_ row:WeekRow,report:WeekProgress)->some View {
        VStack(alignment:.leading,spacing:9) {
            Text(row.domain.explanation).fixedSize(horizontal:false,vertical:true)
            if let goal=row.goal {
                if row.domain == .body {
                    Text(L("今天的活动目标为 \(row.rules.movement[report.todayIndex] ?? 3) 次。"))
                }
                if row.domain == .selfCare {Text(L("一天完成 \(row.rules.careKinds) 类计满，少于目标按比例计算。"))}
                if let percent=row.percent {
                    Text(L("本周折合 \(WeekRow.amount(row.total)) 天，目标 \(goal) 天，进度 \(percent)%。")).fontWeight(.semibold)
                } else {Text(L("暂无完成记录，暂不计算进度。")).fontWeight(.medium)}
            }
            if let line=row.comparison {Text(line).foregroundStyle(.secondary)}
            ForEach(Array(row.days.sorted(by:>)),id:\.self){day in
                HStack(alignment:.top,spacing:12){
                    Text(String(LocalClock.day(report.dates[day],report.calendar).suffix(5))).monospacedDigit()
                    Text(row.recordNames(day:day)).frame(maxWidth:.infinity,alignment:.leading)
                    Text(L("计 "+WeekRow.amount(row.credits[day])+" 天")).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            ForEach(row.pending.prefix(5)){task in taskLine(task,highlight:false)}
            if row.pending.count>5 {Button(L("其余 \(row.pending.count-5) 项，去计划查看")){host.section = .plan}.buttonStyle(.link)}
            Button(L("补记"+row.domain.reviewTitle)){log=row.domain}.buttonStyle(.link)
        }.font(.system(size:13)).padding(12).frame(maxWidth:.infinity,alignment:.leading)
            .background(.thinMaterial,in:RoundedRectangle(cornerRadius:11)).padding(.bottom,10)
    }
    private func taskLine(_ task:WeekTask,highlight:Bool)->some View {
        let row=task.item
        let stamp=task.date.map{String(PlanClock.stamp($0,calendar:host.engine.cal).suffix(11))} ?? "未排期"
        return HStack(spacing:8) {
            VStack(alignment:.leading,spacing:4) {
                Text(L((highlight ? (task.ended ? "待核对 · ":"下一步 · "):"")+stamp))
                    .font(.system(size:12,weight:.medium)).foregroundStyle(.secondary)
                Text(row.title).font(.system(size:14,weight:.semibold)).lineLimit(2)
                if let step=row.subtasks.first(where:{!$0.isCompleted}) {
                    Text(L("先做 · "+step.title)).font(.callout).lineLimit(2)
                }
            }
            Spacer(minLength:6)
            if task.ended && row.repeatRule==nil {
                Button(L("当天完成")){Task{await host.completeWeekTask(row)}}.fixedSize()
                    .help(L("按原定日期记录完成，可撤销"))
            } else if task.date==nil {
                Button(L("排进空档")){Task{await host.placeInOpening(row.id)}}.fixedSize()
            }
            Button(L("修改")){host.modal = .task(row)}.buttonStyle(.link).fixedSize()
        }
    }
}
