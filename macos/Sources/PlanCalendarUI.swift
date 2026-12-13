import SwiftUI
import UniformTypeIdentifiers

struct PlanSpace: View {
    @ObservedObject private var localization=AppLanguageState.shared
    private struct CalendarQuery: Equatable {
        let days:[Date]
        let revision:Int
    }

    @ObservedObject var host: LifeHost
    @ObservedObject private var plan: PlanStore
    @ObservedObject private var agenda: LifeAgendaState
    @ObservedObject private var preferences: LifePreferencesState
    @ViewState private var editingFold=false
    @ViewState private var showFullDay=false
    @ViewState private var mode=PlanCalendarMode.three
    @ViewState private var anchor=Date()
    @ViewState private var showPool=true
    @ViewState private var locateTime=0
    @ViewState private var input=""
    @ViewState private var inlinePreview:String?
    @ViewState private var project:LifeProject?
    @ViewState private var researchTab=0
    @ViewState private var eventsByDay:[Date:[CalendarItem]] = [:]
    @ViewState private var timelineWidth:CGFloat?
    @ObservedObject private var history:ForegroundHistory
    @ViewState private var historyDays:[Date:[ForegroundSpan]]=[:]
    @ViewState private var inspecting:UsageInspection?
    @ViewState private var showPrivacy=false
    @ViewState private var compactHours=false
    private var layer:CalendarLayer {host.foregroundPrefs.layer}
    private var historyKey:String {
        guard mode == .three || mode == .week,layer != .plans else{return ""}
        return "\(mode.rawValue)|\(visible.first?.timeIntervalSince1970 ?? 0)|\(history.revision)"
    }
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var layout:PlanningCalendar {PlanningCalendar(calendar:host.engine.cal)}
    private var unplaced:[PlannedItem] {
        plan.state.items.filter{$0.startAt==nil && !$0.isCompleted && $0.purpose==nil}
            .sorted(by:DayAgenda.precedes)
    }
    private var visible:[Date] {layout.days(mode,around:anchor)}
    private var calendarQuery:CalendarQuery? {
        guard mode == .three || mode == .week else { return nil }
        return CalendarQuery(days: visible, revision: agenda.revision)
    }
    init(host:LifeHost,initialMode:PlanCalendarMode = .three,initialDate:Date = Date()) {
        self.host=host
        plan=host.planStore;agenda=host.agenda;preferences=host.preferencesState
        history=host.foreground
        _mode=ViewState(initialValue:initialMode);_anchor=ViewState(initialValue:initialDate)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:WorkspaceLayout.gap){
            controlBar
            HStack(spacing:8) {
                TextField(L("一句话安排，或先记进未排期清单"),text:$input).textFieldStyle(.roundedBorder).onSubmit(add)
                Button(L("添加"),action:add).buttonStyle(WhaleCapsuleButtonStyle(prominent:true))
                    .disabled(input.trimmingCharacters(in:.whitespaces).isEmpty)
            }
            if let preview=inlinePreview {
                Label(preview,systemImage:"calendar.badge.clock").font(.callout).foregroundStyle(.tint)
            }
            if mode == .list {
                Checklist(host:host)
            } else {
              CardRow(minimum:mode == .three ? 476:570,rail:214) {
                calendarContent.id(mode)
                    .transition(.opacity.combined(with:.offset(y:reduceMotion ? 0:5)))
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                if showPool && !unplaced.isEmpty && mode != .projects {pool}
              }
            }
        }
        .sheet(item:$project){item in ProjectEditor(host:host,initial:item)}
        .sheet(item:$inspecting){selection in
            UsageInspector(host:host,selection:selection).whaleAppearance(host)
        }
        .sheet(isPresented:$showPrivacy){UsagePrivacy(host:host).whaleAppearance(host)}
        .task(id:historyKey) {
            guard !historyKey.isEmpty,let first=visible.first,let last=visible.last,
                  let end=layout.calendar.date(byAdding:.day,value:1,to:last) else{historyDays=[:];return}
            let rows=await history.fetch(DateInterval(start:first,end:end),calendar:layout.calendar)
            guard !Task.isCancelled else{return}
            historyDays=Dictionary(grouping:rows,by:{layout.calendar.startOfDay(for:$0.start)})
        }
        .onAppear{openWeekJump();openProjectJump();openRequestedMode()}
        .onChange(of:host.requestedPlanMode){_,_ in openRequestedMode()}
        .onChange(of:preferences.life.calendarFold){_,_ in showFullDay=false}
        .onChange(of:host.planJump){_,_ in openWeekJump()}
        .onChange(of:visible){_,_ in showFullDay=false}
        .onChange(of:host.projectJump){_,_ in openProjectJump()}
        .animation(reduceMotion ? nil:LifeMotion.spring,value:mode)
        .task(id:input) {
            inlinePreview=nil
            try? await Task.sleep(for:.milliseconds(140))
            guard !Task.isCancelled else{return}
            let result=await host.previewQuick(input)
            if !Task.isCancelled {inlinePreview=result}
        }
        .task(id: calendarQuery) {
            guard let query = calendarQuery else { return }
            let incoming = await host.systemEvents(on: query.days)
            if !Task.isCancelled { eventsByDay = incoming }
        }
    }
    @ViewBuilder private var calendarContent:some View {
        switch mode {
        case .list: EmptyView()
        case .projects: projectTracks
        case .month: monthGrid
        case .three,.week: timeline
        }
    }
    var controlBar:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                LifeSegments(values:PlanCalendarMode.allCases,selection:$mode,name:{ $0.title })
                    .frame(maxWidth:340).accessibilityElement(children:.contain).accessibilityLabel(L("计划视图"))
                Spacer()
                if mode != .list && mode != .projects && !unplaced.isEmpty {
                    Button{showPool.toggle()}label:{Label(L("未排期 \(unplaced.count)"),systemImage:showPool ? "sidebar.right":"sidebar.trailing")}
                        .fixedSize()
                }
                if mode == .projects {
                    Button{project=LifeProject(title:"",domain:.research,colorHex:LifeDomain.research.colorHex,startDate:nil,endDate:nil)}
                        label:{Label(L("新建课题"),systemImage:"plus")}.buttonStyle(WhaleCapsuleButtonStyle(prominent:true))
                }else{
                    Button{host.modal = .task(nil)}label:{Label(L("新建"),systemImage:"plus")}.buttonStyle(WhaleCapsuleButtonStyle(prominent:true))
                }
            }
            if mode == .projects {
                HStack {
                    let count=plan.state.projects.filter{!$0.isArchived}.count
                    Text(L("进行中 \(count) 项")).font(.headline)
                    Spacer()
                    if let undo=plan.latestUndo {
                        Button(L("撤销"+undo.caption)){host.undoPlan()}.buttonStyle(.link)
                    }
                }
            } else if mode != .list {
            HStack {
                Button{move(-1)}label:{Image(systemName:"chevron.left")}.accessibilityLabel(L("上一个时间段"))
                Text(rangeLabel).font(.headline).accessibilityAddTraits(.isHeader)
                Button{move(1)}label:{Image(systemName:"chevron.right")}.accessibilityLabel(L("下一个时间段"))
                Button(L("今天")){anchor=Date();locateTime+=1}
                Spacer()
                if mode == .three && layer != .plans {
                    Button {
                        anchor=layout.calendar.date(byAdding:.day,value:-2,to:Date()) ?? Date()
                        locateTime+=1
                    }label:{
                        Image(systemName:"clock.arrow.circlepath").frame(width:23,height:22)
                    }.help(L("回看最近三天")).accessibilityLabel(L("回看最近三天"))
                }
                if mode == .three || mode == .week {
                    if showFullDay {
                        Button(L("重新折叠")){showFullDay=false}.fixedSize()
                    }
                    Button {editingFold=true} label:{
                        Label(L("折叠时段"),systemImage:"moon.zzz").fixedSize()
                    }.accessibilityIdentifier("plan.fold.edit")
                        .popover(isPresented:$editingFold) {
                            CalendarFoldEditor(settings:Binding(
                                get:{host.life.calendarFold ?? CalendarFold()},
                                set:{new in showFullDay=false;host.editLife{$0.calendarFold=new}}
                            )).whaleAppearance(host)
                        }
                }
                if host.planStore.latestUndo != nil {Button(L("撤销")){host.undoPlan()}}
            }.buttonStyle(.borderless)
            } else if host.planStore.latestUndo != nil {
                Button(L("撤销上次修改")){host.undoPlan()}.buttonStyle(.link)
            }
        }
    }
    var timeline:some View {
        let timed=host.plans.filter{$0.purpose==nil && !$0.isAllDay}
        let days=visible.map{TimelineDay(day:$0,layout:layout,items:layer == .usage ? []:timed,events:layer == .usage ? []:eventsByDay[$0] ?? [],includeCompleted:true)}
        let axis=CalendarAxis(folding:preferences.life.calendarFold ?? CalendarFold(),
                              busy:days.flatMap(\.busy),expanded:showFullDay,
                              pointsPerHour:compactHours ? CalendarAxis.hourHeight:(mode == .week ? 92:112))
        return VStack(alignment:.leading,spacing:5) {
            UsageToolbar(host:host,showPrivacy:$showPrivacy,compact:$compactHours)
            Divider()
            // Date captions, all-day events and project spans share the scrolled grid's
            // actual width, including when macOS reserves space for a scroll bar.
            VStack(alignment:.leading,spacing:5) {
                HStack(spacing:0){
                    ForEach(visible,id:\.self){day in
                        Button{inspect(day)}label:{
                            DayCaption(day:day,anchor:anchor,calendar:host.engine.cal)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).allowsHitTesting(layer != .plans)
                        .help(L(layer == .plans ? "日期":"查看当天的活动和计划时段"))
                    }
                }.frame(height:34)
                if layer != .usage {
                    ProjectStripe(spans:layout.packedProjects(host.planStore.state.projects,days:visible), count:visible.count) {project=$0}
                    allDayStrip
                }
            }.padding(.leading,CalendarAxis.rulerWidth).frame(maxWidth:timelineWidth ?? .infinity,alignment:.leading)
            ScrollViewReader { reader in
                ScrollView(.vertical) {
                    HStack(alignment:.top,spacing:0) {
                        CalendarRuler(axis:axis)
                        ForEach(days){day in
                            PlanDayColumn(host:host,layout:layout,dayData:day,axis:axis,expand:expandForEdit,
                                          layer:layer,records:layer == .plans ? []:historyDays[day.day] ?? [],
                                          inspect:{inspect(day.day,focus:$0)})
                                .frame(maxWidth:.infinity)
                        }
                    }
                    .overlay(alignment:.topLeading){FoldMarks(axis:axis,used:foldedUsage(axis)){showFullDay=true}}
                    .onGeometryChange(for:CGFloat.self,of:{$0.size.width}) { width in
                        if width > 0 { timelineWidth=width }
                    }
                }.frame(height:min(425,axis.height))
                .task(id:visible) {
                    await Task.yield()
                    guard !Task.isCancelled else{return}
                    position(reader,axis:axis,days:days)
                }
                .onChange(of:locateTime){_,_ in position(reader,axis:axis,days:days)}
                .onChange(of:compactHours){_,_ in position(reader,axis:axis,days:days)}
            }
            if layer != .plans {
                UsageFootnote(host:host,day:layout.calendar.startOfDay(for:anchor),
                              records:historyDays[layout.calendar.startOfDay(for:anchor)] ?? []) {
                    inspect(layout.calendar.startOfDay(for:anchor))
                }
            }
            if mode == .week && layer != .usage {WeekBalance(host:host,layout:layout,anchor:anchor,days:visible)}
        }.lifeCard(fillRow:true)
    }
    private func foldedUsage(_ axis:CalendarAxis)->Set<Range<Int>>{
        guard layer != .plans,!axis.bands.isEmpty else{return []}
        var result=Set<Range<Int>>()
        for day in visible {
            for row in historyDays[day] ?? [] where !row.app.kind.absent {
                let a=layout.minute(of:row.start,relativeTo:day),b=layout.minute(of:row.end,relativeTo:day)
                for band in axis.bands where a<Double(band.range.upperBound) && b>Double(band.range.lowerBound) {result.insert(band.id)}
            }
        }
        return result
    }
    private func inspect(_ day:Date,focus:ForegroundSpan?=nil){
        inspecting=UsageInspection(day:day,events:eventsByDay[day] ?? [],focus:focus)
    }
    private func position(_ proxy:ScrollViewProxy,axis:CalendarAxis,days:[TimelineDay]) {
        let now=Date(),calendar=host.engine.cal
        let hour:Int
        if days.contains(where:{calendar.isDate($0.day,inSameDayAs:now)}) {
            hour=calendar.component(.hour,from:now)
        } else {
            let dates=days.flatMap{$0.placements.map(\.start)+$0.events.compactMap(\.start)}
            hour=dates.map{calendar.component(.hour,from:$0)}.min() ?? 8
        }
        let past=days.last.map{calendar.startOfDay(for:$0.day)<calendar.startOfDay(for:now)} ?? false
        let target=past ? hour:hour-1
        let start=axis.hours.last(where:{$0<=target}) ?? axis.hours.first
        if let start {
            if axis.y(Double(start*60)) < 95 {proxy.scrollTo("topOfDay",anchor:.top)}
            else {proxy.scrollTo(start,anchor:.top)}
        }
    }
    private func expandForEdit() {
        showFullDay=true
        host.report("已展开折叠时段，请在完整时间轴上安排。")
    }
    var allDayStrip:some View {
        HStack(alignment:.top,spacing:0) {
            ForEach(visible,id:\.self){day in
                VStack(alignment:.leading,spacing:2){
                    ForEach(layout.items(on:day,in:host.plans).filter{$0.item.isAllDay}.prefix(2)){row in
                        Button{host.modal = .task(row.item)}label:{Text(row.item.title).font(.caption).lineLimit(1)}
                            .buttonStyle(.plain).foregroundStyle(row.item.domain.ink(scheme))
                            .help(row.item.title)
                    }
                }.frame(minWidth:0,maxWidth:.infinity,alignment:.leading)
            }
        }
    }
    var monthGrid:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:2) {
                ForEach((0..<7).map{($0+host.engine.cal.firstWeekday-1)%7},id:\.self){index in
                    Text(["日","一","二","三","四","五","六"][index]).padding(.leading,5)
                        .frame(minWidth:0,maxWidth:.infinity,alignment:.leading).font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(layout.weeks(around:anchor),id:\.self){week in
                ProjectStripe(spans:layout.packedProjects(host.planStore.state.projects,days:week),count:week.count){project=$0}
                HStack(alignment:.top,spacing:2) {
                    ForEach(week,id:\.self){day in
                        VStack(alignment:.leading,spacing:4){
                            Button {
                                anchor=day;mode = .three
                            }label:{Text(String(host.engine.cal.component(.day,from:day))).font(.callout.weight(.semibold))}
                                .buttonStyle(.plain).foregroundStyle(host.engine.cal.isDate(day,equalTo:anchor,toGranularity:.month) ? Color.primary:.secondary)
                            let rows=layout.items(on:day,in:host.plans.filter{$0.purpose==nil})
                            ForEach(rows.prefix(3)){entry in
                                Button{host.modal = .task(entry.item)}label:{Text(entry.item.title).lineLimit(1).font(.caption)}
                                    .buttonStyle(.plain).foregroundStyle(entry.item.domain.ink(scheme))
                                    .help(entry.item.title)
                            }
                            if rows.count>3 {Text(L("另有 \(rows.count-3) 项")).font(.caption2).foregroundStyle(.secondary)}
                        }.padding(5).frame(minWidth:0,maxWidth:.infinity,minHeight:94,maxHeight:.infinity,alignment:.topLeading)
                        .background(.thinMaterial,in:RoundedRectangle(cornerRadius:6))
                        .overlay {
                            if host.engine.cal.isDateInToday(day) {
                                RoundedRectangle(cornerRadius:6).strokeBorder(Color.accentColor.opacity(0.58),lineWidth:1)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }
            }
        }.lifeCard(fillRow:true)
    }
    var projectTracks:some View {
        VStack(alignment:.leading,spacing:WorkspaceLayout.gap) {
            let projects=ResearchJournal.projects(plan.state)
            let selected=projects.first{$0.id==preferences.life.research?.selected} ?? projects.first
            if let selected {
                VStack(alignment:.leading,spacing:10) {
                    ResearchDesk(host:host,project:selected,tab:$researchTab,edit:{project=selected})
                    if researchTab==0 {
                        Divider()
                        projectDetails(selected,primary:true)
                    }
                }.lifeCard(fillRow:true)
            }
            if plan.state.projects.isEmpty {
                Text(L("点「新建课题」，或告诉小鲸“我的研究课题是……”。还没定时间也能保存。")).foregroundStyle(.secondary).lifeCard(fillRow:true)
            }
            ForEach(plan.state.projects.filter{researchTab != 0 || $0.id != selected?.id}){row in
                VStack(alignment:.leading,spacing:8) {
                    HStack {
                        Label(row.title,systemImage:row.domain.icon).font(.system(size:16,weight:.semibold))
                            .foregroundStyle(scheme == .dark ? row.domain.ink(scheme):Color(hex:row.colorHex))
                        if row.isArchived {
                            Text(L("已归档")).font(.callout).foregroundStyle(.secondary)
                        } else if row.priority==1 {
                            Text(L("第一优先级")).font(.system(size:13,weight:.medium))
                                .padding(.horizontal,9).padding(.vertical,4)
                                .background(.orange.opacity(0.16),in:Capsule())
                        }
                        Spacer()
                        Button(L("编辑课题")){project=row}
                    }
                    projectDetails(row,primary:false)
                }.lifeCard(fillRow:true)
            }
        }
    }

    @ViewBuilder private func projectDetails(_ row:LifeProject,primary:Bool)->some View {
        if primary && row.priority==1 {Label(L("第一优先级"),systemImage:"star.fill").font(.callout)}
        HStack(spacing:11) {
            if let stage=row.stage,!host.plans.contains(where:{$0.projectID==row.id && $0.title==stage}) {
                Label(stage+(row.revisionRound.map{"  R\($0)"} ?? ""),systemImage:"flag")
            }
            if let start=row.startDate,let end=row.endDate {
                Label(LocalClock.day(start,host.engine.cal)+" 至 "+LocalClock.day(end,host.engine.cal),systemImage:"calendar")
            } else if row.goal?.isEmpty != false {Label(L("未排期"),systemImage:"calendar")}
        }.font(.system(size:14)).foregroundStyle(.secondary)
        if !primary {
            ResearchGoalTimeline(rows:ResearchGoalLine.lines(row.goal))
        }
        if let notes=row.notes,!notes.isEmpty, !primary || notes.count>100 || host.researchPrefs.records.contains(where:{$0.project==row.id && $0.kind == .progress && $0.resolved==nil}) {
            Label(notes,systemImage:"note.text").font(.system(size:14)).textSelection(.enabled)
        }
        ForEach(row.revisionChecklist){subtask in
            Button{
                host.changePlan("更新课题清单"){state in
                    guard let index=state.projects.firstIndex(where:{$0.id==row.id}),
                          let child=state.projects[index].revisionChecklist.firstIndex(where:{$0.id==subtask.id}) else{return}
                    state.projects[index].revisionChecklist[child].isCompleted.toggle()
                }
            }label:{Label(subtask.title,systemImage:subtask.isCompleted ? "checkmark.square":"square")}
                .buttonStyle(.plain)
        }
        ForEach(host.plans.filter{$0.projectID==row.id}){item in TaskLine(host:host,row:item)}
        Button(L("添加课题事项")){
            host.modal = .task(PlannedItem(title:"",domain:row.domain,projectID:row.id))
        }.buttonStyle(.link)
    }
    var pool:some View {
        VStack(alignment:.leading,spacing:9) {
            let rows=unplaced
            CardHeading(title:"未排期",symbol:"tray") {
                Text(String(rows.count)).monospacedDigit().foregroundStyle(.secondary)
            }
            Divider()
            if rows.isEmpty {Text(L("还没有未排期事项。")).font(.caption).foregroundStyle(.secondary)}
            ForEach(rows) { item in
                HStack(spacing: 4) {
                    Button {host.modal = .task(item)} label:{
                        HStack {
                            Image(systemName:item.domain.icon).foregroundStyle(item.domain.ink(scheme))
                            Text(item.title).lineLimit(2)
                        }
                        .frame(maxWidth:.infinity,minHeight:24,alignment:.leading)
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button{Task{await host.placeInOpening(item.id)}}label:{Image(systemName:"calendar.badge.clock")}
                        .buttonStyle(.plain).help(L("排进最近的空档")).accessibilityLabel(L("将"+item.title+"排进空档"))
                    PlanDragHandle(id: item.id)
                }
                .padding(6).background(.thinMaterial,in:RoundedRectangle(cornerRadius:6))
                .contextMenu{Button(L("拆成下一步")){host.breakDown(item)}}
            }
            if !rows.isEmpty && (mode == .three || mode == .week) {
                Spacer(minLength:0)
                Label(L("拖到想安排的时间"),systemImage:"hand.draw").font(.caption).foregroundStyle(.secondary)
            }
        }.lifeCard(fillRow:true)
    }
    private var rangeLabel:String {
        if mode == .month {return String(LocalClock.day(anchor,host.engine.cal).prefix(7))}
        guard let first=visible.first,let last=visible.last else{return "计划"}
        return LocalClock.day(first,host.engine.cal)+" – "+String(LocalClock.day(last,host.engine.cal).suffix(5))
    }
    private func move(_ direction:Int){anchor=layout.replacingDay(anchor,offset:direction,mode:mode)}
    private func add(){
        let value=input
        Task{if await host.addQuick(value),input==value {input=""}}
    }
    private func openRequestedMode() {
        guard let target=host.requestedPlanMode else{return}
        mode=target
        host.requestedPlanMode=nil
    }
    private func openProjectJump() {
        guard let id=host.projectJump else{return}
        mode = .projects;project=host.planStore.state.projects.first(where:{$0.id==id});host.projectJump=nil
    }
    private func openWeekJump() {
        guard let date=host.planJump else{return}
        anchor=date;mode = .week;host.planJump=nil
    }
}

private struct DayCaption: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let day:Date
    let anchor:Date
    let calendar:Calendar
    var body:some View {
        let weekday=max(0,min(6,calendar.component(.weekday,from:day)-1))
        HStack(spacing:4) {
            Text(["日","一","二","三","四","五","六"][weekday]).font(.system(size:13)).foregroundStyle(.secondary)
            Text(String(calendar.component(.day,from:day))).font(.system(size:15,weight:.semibold))
                .foregroundStyle(calendar.isDateInToday(day) ? Color.accentColor:.primary)
        }.frame(maxWidth:.infinity,minHeight:31)
    }
}

private struct ProjectStripe: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let spans:[ProjectSpan]
    let count:Int
    let action:(LifeProject)->Void
    var body:some View {
        if !spans.isEmpty && count>0 {
            GeometryReader { geometry in
                let unit=geometry.size.width/Double(count)
                ForEach(spans){span in
                    Button{action(span.project)}label:{
                        HStack(spacing:3){
                            if span.entersFromEarlier {Image(systemName:"chevron.left").font(.system(size:8))}
                            Text(span.project.title).font(.caption.weight(.medium)).lineLimit(1)
                            if span.continuesLater {Image(systemName:"chevron.right").font(.system(size:8))}
                        }.padding(.horizontal,6).frame(maxWidth:.infinity,alignment:.leading)
                            .background(Color(hex:span.project.colorHex).opacity(0.2),in:RoundedRectangle(cornerRadius:5))
                    }.buttonStyle(.plain)
                        .frame(width:max(0,unit*Double(span.last-span.first+1)-3),height:20)
                        .offset(x:unit*Double(span.first),y:Double(span.lane*23))
                }
            }.frame(height:Double(((spans.map(\.lane).max() ?? 0)+1)*23))
        }
    }
}

private struct PlanDayColumn: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    let layout:PlanningCalendar
    let dayData:TimelineDay
    let axis:CalendarAxis
    let expand:()->Void
    let layer:CalendarLayer
    let records:[ForegroundSpan]
    let inspect:(ForegroundSpan)->Void
    private var day:Date {dayData.day}
    @ViewState private var selected:ClosedRange<Double>?
    var body:some View {
        GeometryReader { geometry in
            let width=geometry.size.width
            let grouped=ActivityBlock.group(records,pointsPerHour:axis.pointsPerHour)
            ZStack(alignment:.topLeading) {
                Canvas{ctx,size in
                    var lines=Path()
                    for hour in axis.hours {
                        let y=axis.y(Double(hour*60))
                        lines.move(to:CGPoint(x:0,y:y));lines.addLine(to:CGPoint(x:size.width,y:y))
                    }
                    lines.move(to:.zero);lines.addLine(to:CGPoint(x:0,y:size.height))
                    ctx.stroke(lines,with:.color(.secondary.opacity(0.16)),lineWidth:1)
                    if let selected {
                        let rect=CGRect(x:2,y:selected.lowerBound,width:max(0,size.width-5),height:max(10,selected.upperBound-selected.lowerBound))
                        ctx.fill(Path(roundedRect:rect,cornerRadius:4),with:.color(.accentColor.opacity(0.15)))
                    }
                }
                .allowsHitTesting(false)
                if layer != .usage {
                    CalendarDragSurface(update:{selected=$0}){start,end in
                        guard !axis.crossesFold(start,end),let a=axis.minute(start),let b=axis.minute(end) else{expand();return}
                        let from=layout.snap(on:day,minute:a)
                        let to=max(from.addingTimeInterval(900),layout.snap(on:day,minute:b))
                        host.modal = .task(PlannedItem(title:"",domain:.selfCare,startAt:from,endAt:to))
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                }
                if !records.isEmpty {
                    UsagePaint(blocks:grouped,day:dayData,layout:layout,axis:axis,labels:false,inspect:inspect)
                        .allowsHitTesting(false)
                }
            VStack(spacing:0){
                TimelineView(.everyMinute){clock in
                    if layout.calendar.isDate(day,inSameDayAs:clock.date) {
                        let minute=layout.minute(of:clock.date,relativeTo:day)
                        if !axis.bands.contains(where:{$0.range.contains(Int(minute))}) {
                            Rectangle().fill(Color.accentColor.opacity(0.68)).frame(height:1)
                                .overlay(alignment:.leading){Circle().fill(Color.accentColor).frame(width:6,height:6)}
                                .offset(y:axis.y(minute))
                        }
                    }
                }.allowsHitTesting(false).accessibilityHidden(true)
            }.frame(maxHeight:.infinity,alignment:.top).allowsHitTesting(false)
                ForEach(dayData.events){event in
                    if let start=event.start {
                        let y=axis.y(layout.minute(of:start,relativeTo:day))
                        let height=axis.y(layout.minute(of:event.end ?? start.addingTimeInterval(1800),relativeTo:day))-y
                        Label(event.title,systemImage:"calendar").lineLimit(2).font(.system(size:13,weight:.medium))
                            .padding(3).frame(width:max(0,width-5),height:max(18,height),alignment:.topLeading)
                            .background(.secondary.opacity(0.12),in:RoundedRectangle(cornerRadius:5)).offset(x:2,y:y)
                            .allowsHitTesting(false)
                    }
                }
                ForEach(dayData.placements){entry in
                    let y=axis.y(layout.minute(of:entry.start,relativeTo:day))
                    let end=axis.y(layout.minute(of:entry.end,relativeTo:day))
                    let unit=max(1,width/Double(entry.totalLanes))
                    let width=max(1,unit-4)
                    TimelineBlock(host:host,entry:entry,height:max(19,end-y),width:width,endY:end,axis:axis,expand:expand,overlay:layer == .overlay)
                        .frame(width:width).offset(x:Double(entry.lane)*unit+2,y:y)
                }
                if !records.isEmpty {
                    UsagePaint(blocks:grouped,day:dayData,layout:layout,axis:axis,labels:true,inspect:inspect)
                }
            }
            .dropDestination(for:String.self){rows,point in
                guard layer != .usage else{return false}
                guard let id=rows.first.flatMap(UUID.init(uuidString:)),host.plans.contains(where:{$0.id==id}) else{return false}
                guard let minute=axis.minute(point.y) else{expand();return false}
                host.movePlan(id,to:layout.snap(on:day,minute:minute))
                return true
            }
        }.frame(height:axis.height)

    }
}

private struct TimelineBlock: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    let entry:CalendarPlacement
    let height:Double
    let width:Double
    let endY:Double
    let axis:CalendarAxis
    let expand:()->Void
    let overlay:Bool
    @GestureState private var adjustment=0.0
    var body:some View {
        let tint=Color(hex:entry.item.domain.colorHex)
        VStack(alignment:.leading,spacing:0){
            HStack(alignment: .top, spacing: 2) {
                Button{host.modal = .task(entry.item)}label:{
                    VStack(alignment:.leading,spacing:1){
                        Text((entry.item.done(on:entry.start,calendar:host.engine.cal) ? "✓ ":"")+entry.item.title).font(.system(size:13,weight:.semibold)).lineLimit(width<60 || height<65 || overlay ? 1:2)
                        if height>=42 && width>=60 {
                            Text(String(PlanClock.stamp(entry.start,calendar:host.engine.cal).suffix(5))).font(.system(size:12)).lineLimit(1)
                        }
                    }
                    .frame(maxWidth:.infinity,minHeight:15,alignment:.leading)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                PlanDragHandle(id:entry.item.id,width:width<60 ? 10:15)
            }
            if height>23 {
                Spacer(minLength:0)
                Capsule().fill(tint.opacity(0.65)).frame(width:20,height:3)
                    .frame(maxWidth:.infinity,minHeight:8)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:2)
                        .updating($adjustment){gesture,state,_ in state=gesture.translation.height}
                        .onEnded{drag in
                            if axis.crossesFold(endY,endY+drag.translation.height) {expand();return}
                            host.resizePlan(entry.item.id,byMinutes:drag.translation.height*60/axis.pointsPerHour)
                        })
                    .accessibilityLabel(L("拖动调整结束时间"))
            }
        }
        .padding(.horizontal,4).padding(.top,2)
        .frame(height:max(15,height+adjustment),alignment:.topLeading)
        .background(tint.opacity(overlay ? 0.12:0.24),in:RoundedRectangle(cornerRadius:5))
        .overlay{RoundedRectangle(cornerRadius:5).strokeBorder(tint.opacity(overlay ? 0.72:0),lineWidth:1.2).allowsHitTesting(false)}
        .help(entry.item.title+" · "+PlanClock.stamp(entry.start,calendar:host.engine.cal))
        .overlay(alignment:.leading){
            RoundedRectangle(cornerRadius:3).fill(tint).frame(width:2).allowsHitTesting(false)
        }
    }
}

private struct PlanDragHandle: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let id:UUID
    var width:Double = 15

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 8, weight: .semibold)).foregroundStyle(.secondary)
            .frame(width:width,height:15)
            .contentShape(Rectangle())
            .onDrag { NSItemProvider(object: id.uuidString as NSString) }
            .help(L("拖动安排时间"))
            .accessibilityLabel(L("拖动安排时间"))
    }
}

private struct WeekBalance: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var host:LifeHost
    let layout:PlanningCalendar
    let anchor:Date
    let days:[Date]
    var body:some View {
        let values=layout.ratios(host.plans,around:anchor)
        let total=values.values.reduce(0,+)
        VStack(alignment:.leading,spacing:7){
            HStack {
                Text(L("已安排时长")).font(.headline)
                Spacer()
                Button(L("检查本周排期")){host.rebalanceWeek(days)}.disabled(total==0)
            }
            GeometryReader{geo in
                HStack(spacing:0){
                    ForEach(LifeDomain.allCases){domain in
                        domain.ink(scheme).opacity(0.78)
                            .frame(width:geo.size.width*(total>0 ? (values[domain] ?? 0)/total : 0))
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).background(.secondary.opacity(0.1)).clipShape(Capsule())
            }.frame(height:8).accessibilityLabel(L("各类别已安排的时间"))
            HStack(spacing:9) {
                ForEach(LifeDomain.allCases){domain in
                    Label(domain.title+" "+String(Int(values[domain] ?? 0))+" 分",systemImage:"circle.fill")
                        .font(.caption2).foregroundStyle(domain.ink(scheme))
                }
            }
        }.padding(.top,6)
    }
}

private struct ProjectEditor: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    let initial:LifeProject
    @Environment(\.dismiss) private var dismiss
    @ViewState private var title=""
    @ViewState private var domain=LifeDomain.research
    @ViewState private var dates=(start:Date(),end:Date())
    @ViewState private var scheduled=false
    @ViewState private var priority=false
    @ViewState private var goals=ResearchGoalDraft()
    @ViewState private var existing=false
    @ViewState private var saving=false
    @ViewState private var loaded=false
    @ViewState private var notes=""
    @ViewState private var stage=""
    @ViewState private var round=0
    @ViewState private var steps=""
    @ViewState private var archive=false
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(L("课题轨道")).font(.title2.bold())
            Form{
                TextField(L("课题标题"),text:$title)
                Picker(L("分域"),selection:$domain){ForEach(LifeDomain.allCases){Text($0.title).tag($0)}}
                Toggle(L("第一优先级"),isOn:$priority)
                ResearchGoalEditor(draft:$goals)
                TextField(L("进展或备注"),text:$notes,axis:.vertical).lineLimit(1...3)
                Toggle(L("安排起止日期"),isOn:$scheduled)
                if scheduled {
                    DatePicker(L("开始日期"),selection:$dates.start,displayedComponents:.date)
                    DatePicker(L("结束日期"),selection:$dates.end,displayedComponents:.date)
                }
                Picker(L("阶段"),selection:$stage){
                    Text(L("未选择")).tag("")
                    ForEach(["调研","仿真","初稿","修改论文","导师修改","在审","返修","录用"],id:\.self){Text($0).tag($0)}
                    if !stage.isEmpty && !["调研","仿真","初稿","修改论文","导师修改","在审","返修","录用"].contains(stage){Text(stage).tag(stage)}
                }
                if stage=="返修" {Stepper(L("返修 R\(round)"),value:$round,in:1...12)}
                TextField(L("修改清单，每行一项"),text:$steps,axis:.vertical).lineLimit(3...5)
                Toggle(L("归档课题"),isOn:$archive)
            }.formStyle(.grouped)
            HStack{
                Spacer();Button(L("取消")){dismiss()}.keyboardShortcut(.cancelAction)
                Button(L("保存"),action:save).buttonStyle(WhaleCapsuleButtonStyle(prominent:true)).keyboardShortcut(.defaultAction)
                    .disabled(saving || title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(18).frame(width:550,height:530).onAppear{
            guard !loaded else{return}
            loaded=true
            existing=host.planStore.state.projects.contains{$0.id==initial.id}
            title=initial.title;domain=initial.domain
            scheduled=initial.startDate != nil && initial.endDate != nil
            dates=(initial.startDate ?? Date(),initial.endDate ?? Date())
            priority=initial.priority==1;goals=ResearchGoalDraft(initial.goal);notes=initial.notes ?? ""
            stage=initial.stage ?? "";round=initial.revisionRound ?? 1
            steps=initial.revisionChecklist.map(\.title).joined(separator:"\n");archive=initial.isArchived
        }
    }
    private func save(){
        guard !saving else{return}
        saving=true
        var value=initial
        value.title=title.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.domain != domain {value.domain=domain;value.colorHex=domain.colorHex}
        if scheduled {
            if dates.start != initial.startDate {value.startDate=host.engine.cal.startOfDay(for:dates.start)}
            if dates.end != initial.endDate {value.endDate=host.engine.cal.startOfDay(for:dates.end)}
        } else if initial.startDate != nil && initial.endDate != nil {
            value.startDate=nil;value.endDate=nil
        }
        if priority != (initial.priority==1) {value.priority=priority ? 1:nil}
        value.goal=goals.value
        value.notes=notes.isEmpty ? nil:notes
        value.stage=stage.isEmpty ? nil:stage;value.revisionRound=stage=="返修" ? round:nil;value.isArchived=archive
        if steps != initial.revisionChecklist.map(\.title).joined(separator:"\n") {
            value.revisionChecklist=SubtaskItem.edited(steps,keeping:initial.revisionChecklist)
        }
        Task {
            let saved=await host.commitPlan("保存课题"){state in
                if let index=state.projects.firstIndex(where:{$0.id==value.id}),state.projects[index]==initial {
                    state.projects[index]=value
                } else if !existing && !state.projects.contains(where:{$0.id==value.id}) {
                    state.projects.append(value)
                } else {throw DeskError("课题已变化，请重新打开后再编辑。没有覆盖已有内容。")}
            }
            saving=false
            if saved {dismiss()}
        }
    }
}

/// The grid handles mouse drags in its own local, flipped coordinates. No global
/// mouse monitor or accessibility permission is needed.
private struct CalendarDragSurface:NSViewRepresentable {
    let update:(ClosedRange<Double>?)->Void
    let commit:(CGFloat,CGFloat)->Void
    final class Grid:NSView {
        var update:((ClosedRange<Double>?)->Void)?
        var commit:((CGFloat,CGFloat)->Void)?
        var down:Double?
        override var isFlipped:Bool {true}
        override var mouseDownCanMoveWindow:Bool {false}
        override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
        private func position(_ event:NSEvent)->Double {
            max(0,min(bounds.height,convert(event.locationInWindow,from:nil).y))
        }
        override func mouseDown(with event:NSEvent){down=position(event)}
        override func mouseDragged(with event:NSEvent){
            guard let down else{return}
            let y=position(event)
            update?(abs(y-down)>=4 ? min(y,down)...max(y,down):nil)
        }
        override func mouseUp(with event:NSEvent){
            guard let down else{return}
            self.down=nil;update?(nil)
            let y=position(event)
            if abs(y-down)>=4 {commit?(min(y,down),max(y,down))}
        }
        override func scrollWheel(with event:NSEvent){nextResponder?.scrollWheel(with:event)}
    }
    func makeNSView(context:Context)->Grid {Grid()}
    func updateNSView(_ view:Grid,context:Context){view.update=update;view.commit=commit}
    static func dismantleNSView(_ view:Grid,coordinator:()){view.update=nil;view.commit=nil}
}
