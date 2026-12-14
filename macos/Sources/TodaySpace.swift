import SwiftUI

struct TodaySpace: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var plan:PlanStore
    @ObservedObject private var preferences:LifePreferencesState
    @ObservedObject private var agenda:LifeAgendaState
    @ObservedObject private var rhythm:LifeRhythmState
    @ViewState private var showDone=false

    init(host:LifeHost) {
        self.host=host
        plan=host.planStore;preferences=host.preferencesState;agenda=host.agenda
        rhythm=host.rhythm
    }

    var body:some View {
        TimelineView(.everyMinute) { clock in
            content(at:clock.date)
        }
    }

    @ViewState private var quick=""
    @ViewState private var adding=false

    private func content(at now:Date)->some View {
        let day=host.overview(at:now)
        let news=host.sections()
        let milestones=plan.state.milestones ?? []
        return VStack(alignment:.leading,spacing:WorkspaceLayout.gap) {
            banner(now)
            WorkspaceLookupField(host:host)
            ContextStrip(host:host)
            SmartToday(host:host)
            if !milestones.isEmpty {
                MilestoneCard(host:host,items:milestones,today:agenda.localDay)
            }
            IdleReturnNote(host:host)
            CardRow(minimum:316) {
                schedule(day,at:now)
                headlines(news,kind:day.brief,paired:true)
            }
            DailyControls(host:host)
            if milestones.isEmpty {
                MilestoneCard(host:host,items:[],today:agenda.localDay)
            }
            if let nudge=host.habitSuggestion {
                HStack {
                    Label(nudge.text,systemImage:"figure.walk")
                    Spacer()
                    Button(L("留五分钟")){Task{await host.scheduleSuggestion(nudge)}}
                }.lifeCard(compact:true)
            }
        }
    }

    private func greeting(_ time:Date)->String {
        switch host.engine.cal.component(.hour,from:time) {
        case 0..<6:return "夜深了"
        case 6..<12:return "早上好"
        case 12..<18:return "下午好"
        default:return "晚上好"
        }
    }

    private func banner(_ now:Date)->some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:7) {
                Text(now,format:.dateTime.month().day().weekday().locale(AppStrings.locale))
                    .font(.system(size:15,weight:.medium))
                Text(greeting(now)).font(.system(size:AppTypography.heroTitle,weight:.semibold)).accessibilityAddTraits(.isHeader)
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:12){AttentionBadge(host:host);weather}.fixedSize(horizontal:true,vertical:false)
                    VStack(alignment:.leading,spacing:7){AttentionBadge(host:host);weather}
                }
            }
            Spacer(minLength:0)
            switch host.life.displayAvatar {
            case "theme":ThemeCompanion(theme:host.life.theme,gesture:.wave,motion:host.settings.motion).frame(width:126,height:118)
            case "whale":FluidWhale().frame(width:126,height:118)
            default:EmptyView()
            }
        }.frame(minHeight:118).lifeCard(banner:true,compact:true)
    }

    @ViewBuilder private var weather:some View {
        if let reading=host.life.cachedWeather {
            HStack(alignment:.firstTextBaseline,spacing:8) {
                Image(systemName:reading.symbol).accessibilityHidden(true)
                Text(reading.bannerText).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            }.font(.system(size:15,weight:.medium)).foregroundStyle(.primary)
                .padding(.vertical,7).padding(.horizontal,12)
                .background(.thickMaterial,in:RoundedRectangle(cornerRadius:15,style:.continuous))
                .accessibilityElement(children:.combine).help(host.weatherText(reading))
        } else {
            Button(L("选择天气城市")){host.settingsGroup="通用与外观";host.section = .settings}.buttonStyle(.link)
        }
    }

    private func schedule(_ day:DayOverview,at now:Date)->some View {
        let draft=host.dayDraft(at:now)
        let rows=([day.lead].compactMap{$0}+day.others)
        let dated=rows.filter{row in
            row.kind != .unscheduled || (row.id==day.lead?.id && draft?.items.contains(where:{$0.id==row.task?.id}) != true)
        }
        return VStack(alignment:.leading,spacing:10) {
            CardHeading(title:"今日聚焦",symbol:"checklist"){
                Button(L("打开计划")){host.section = .plan}.buttonStyle(.link)
                    .accessibilityIdentifier("today.plan")
            }
            Divider()
            if let text=day.overlap {
                Button{host.section = .plan}label:{Label(text,systemImage:"exclamationmark.triangle.fill")
                    .lineLimit(2).foregroundStyle(.orange).font(.system(size:13,weight:.medium))}
                    .buttonStyle(.plain).help(text)
            }
            ForEach(dated.prefix(5)){row in
                if let task=row.task {
                    VStack(alignment:.leading,spacing:4) {
                        if row.id==day.lead?.id {
                            Text(day.phase).font(.system(size:12,weight:.semibold)).foregroundStyle(.tint)
                        }
                        TaskLine(host:host,row:task,shortDate:true,occurrence:row.start)
                        if row.kind == .unscheduled {
                            Button(L("排进空档")){Task{await host.placeInOpening(task.id)}}.buttonStyle(.link).padding(.leading,28)
                        }
                    }
                } else {TodayRow(host:host,row:row)}
            }
            if let draft {
                DayDraftView(host:host,draft:draft)
            }
            if dated.isEmpty && draft==nil {
                Text(L(day.kind == .complete ? "今天的安排已完成。":"今天的清单还是空的。")).foregroundStyle(.secondary)
            }
            HStack(spacing:12) {
                if !day.finished.isEmpty {
                    Button{showDone.toggle()} label:{
                        Label(L("已完成 \(day.finished.count)"),systemImage:showDone ? "chevron.up":"chevron.down")
                    }.buttonStyle(.plain)
                }
                if day.unplaced>0 || dated.count>5 {
                    Button {host.showChecklist()}label:{
                        Label(L(day.unplaced>0 ? "未排期 \(day.unplaced) 项":"全部待办"),systemImage:"tray")
                    }.buttonStyle(.link).accessibilityIdentifier("today.checklist")
                }
                Spacer(minLength:0)
                Button{host.modal = .task(nil)}label:{Label(L("新建"),systemImage:"plus")}.buttonStyle(.link)
            }.font(.system(size:13,weight:.medium))
            if showDone {
                ForEach(day.finished){row in
                    TaskLine(host:host,row:row,shortDate:true,occurrence:TaskBuckets.occurrence(row,on:Date(),calendar:host.engine.cal))
                }
            }
            Spacer(minLength:0)
            HStack {
                TextField(L("快速记一件事"),text:$quick).textFieldStyle(.roundedBorder).onSubmit(add)
                Button(L("添加"),action:add).disabled(adding || quick.trimmingCharacters(in:.whitespaces).isEmpty)
            }.frame(minHeight:WorkspaceLayout.footerHeight)
        }.lifeCard(fillRow:true)
    }
    private func add() {
        guard !adding else{return}
        let value=quick
        adding=true
        Task {
            if await host.addQuick(value),quick==value {quick=""}
            adding=false
        }
    }

    private func headlines(_ groups:[BriefSection],kind:RoutineKind,paired:Bool)->some View {
        let news=NewsSelection(sections:groups,readIDs:[])
        let shown=news.highlights+news.additional.prefix(1)
        let morning=kind == .morning
        return VStack(alignment:.leading,spacing:8) {
            CardHeading(title:"早晚报",symbol:"newspaper") {
                Button(L("打开早晚报")){host.showBrief(kind)}
                    .buttonStyle(.link).accessibilityIdentifier("today.allNews")
            }
            Divider()
            if shown.isEmpty {Text(L(host.briefPrefs.collectsNews ? "暂时没有新资讯":"每日新闻已关闭")).foregroundStyle(.secondary)}
            ForEach(shown){item in
                if let url=item.story.link {
                    Link(destination:url) {
                        HStack(alignment:.firstTextBaseline,spacing:10){
                            Text(item.label).font(.system(size:12,weight:.semibold)).foregroundStyle(.tint).lineLimit(1)
                                .frame(width:52,alignment:.leading)
                            Text(item.story.title).font(.system(size:14)).lineLimit(2)
                            Spacer(minLength:0)
                            Image(systemName:"arrow.up.right").font(.system(size:11)).foregroundStyle(.secondary)
                        }.frame(minHeight:26).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(item.story.title+" · "+(url.host ?? ""))
                }
            }
            if paired {Spacer(minLength:0)}
            Button{if host.silent(){host.showBrief(kind)}else{host.playBrief(kind)}}label:{
                Label(L((host.silent() ? "查看":"收听")+(morning ? "早报":"晚报")),systemImage:host.silent() ? "text.alignleft":"play.fill")
            }.buttonStyle(.link).font(.system(size:13,weight:.medium))
        }.lifeCard(fillRow:paired)
    }
}

struct DailyControls:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var rhythm:LifeRhythmState
    @ObservedObject private var plan:PlanStore
    @ObservedObject private var prefs:LifePreferencesState
    init(host:LifeHost) {
        self.host=host;rhythm=host.rhythm;plan=host.planStore;prefs=host.preferencesState
    }
    var body:some View {
        let water=host.habitCounts(on:host.today)["water"] ?? 0
        let goal=max(1,host.life.hydrateGoal)
        return VStack(alignment:.leading,spacing:9) {
          HStack(spacing:16) {
            HStack(spacing:8) {
                TimelineView(.periodic(from:.now,by:1)){clock in
                    let timing=FocusTiming(host:host,now:clock.date)
                    VStack(alignment:.leading,spacing:6) {
                        HStack(spacing:6){
                            Image(systemName:timing.focus ? "timer":"figure.walk").foregroundStyle(.tint)
                            Text(timing.caption).monospacedDigit().lineLimit(1)
                        }
                        ProgressTrack(fraction:timing.fraction)
                    }
                }
                FocusButton(host:host)
            }.frame(minWidth:0,maxWidth:.infinity)
            Divider().frame(height:36)
            HStack(spacing:10) {
                VStack(alignment:.leading,spacing:6) {
                    Label(L("喝水 \(water) / \(goal) 杯"),systemImage:water>=goal ? "checkmark.circle.fill":"drop.fill")
                        .monospacedDigit().lineLimit(1)
                    ProgressTrack(fraction:min(1,Double(water)/Double(goal)))
                }
                Button(L("记一杯")){host.recordHabit("water")}.accessibilityIdentifier("today.water")
            }.frame(minWidth:0,maxWidth:.infinity)
          }
          TimelineView(.periodic(from:.now,by:5)){clock in
            Button {
                host.settingsGroup="健康与作息";host.section = .settings
            } label:{
                HStack(spacing:7) {
                    Image(systemName:"bell.badge")
                    Text(host.careStatus(at:clock.date.timeIntervalSince1970)).lineLimit(2)
                    Spacer(minLength:0)
                    Image(systemName:"chevron.right").font(.caption)
                }.font(.system(size:13)).foregroundStyle(.secondary).contentShape(Rectangle())
            }.buttonStyle(.plain).help(L("查看日常提醒状态和间隔")).accessibilityIdentifier("today.careStatus")
          }
        }.font(.system(size:14,weight:.medium)).lifeCard(compact:true)
    }
}

private struct ProgressTrack:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let fraction:Double
    var body:some View {
        GeometryReader{proxy in
            Capsule().fill(Color.secondary.opacity(0.15))
                .overlay(alignment:.leading){
                    Capsule().fill(Color.accentColor.opacity(0.85)).frame(width:proxy.size.width*fraction)
                }
        }.frame(height:5).accessibilityHidden(true)
    }
}

private struct TodayRow:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    let row:DayOverview.Row
    private var label:String {
        if row.allDay {return "全天"}
        if row.kind == .check {return "待核对"}
        guard let start=row.start else{return "未排期"}
        return String(PlanClock.stamp(start,calendar:host.engine.cal).suffix(5))
    }
    var body:some View {
        HStack(spacing:9) {
            Text(label).monospacedDigit().font(.system(size:13,weight:.medium))
                .foregroundStyle(row.kind == .check ? Color.orange:.secondary)
                .frame(width:51,alignment:.leading)
            if let task=row.task {
                Button{host.modal = .task(task)} label:{
                    HStack(spacing:6) {
                        Text(row.title).lineLimit(1).font(.system(size:14,weight:.medium))
                        if task.starred {Image(systemName:"star.fill").foregroundStyle(.orange).font(.caption)}
                        Spacer(minLength:0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(L("修改 · "+row.title))
                if task.repeatRule==nil {
                    Button{host.toggleTask(task)}label:{
                        Image(systemName:"circle").frame(width:23,height:24).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(L("完成"+row.title))
                }
            } else {
                Text(row.title).font(.system(size:14,weight:.medium)).lineLimit(1)
                Spacer(minLength:0)
                Image(systemName:"calendar").foregroundStyle(.secondary)
            }
        }.frame(minHeight:26)
    }
}
