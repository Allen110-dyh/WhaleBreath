import Foundation

extension PlannedItem {
    func done(on occurrence:Date,calendar:Calendar)->Bool {
        if repeatRule==nil {return isCompleted}
        return completionHistory?[LocalClock.day(occurrence,calendar)] != nil ||
            suppressOccurrence.map{calendar.isDate($0,inSameDayAs:occurrence)} == true
    }
}

/// Home and the menu bar must agree about which item matters now.
/// System events keep their own identity; they cannot be completed as local tasks.
struct DayOverview {
    enum Kind { case current, upcoming, today, unscheduled, check, complete, empty }
    struct Row:Identifiable {
        var id:String
        let title:String
        let start:Date?
        let end:Date?
        let task:PlannedItem?
        let allDay:Bool
        let kind:Kind
        var firstStep:SubtaskItem? {task?.subtasks.first(where:{!$0.isCompleted})}
    }

    let lead:Row?
    let kind:Kind
    let others:[Row]
    let finished:[PlannedItem]
    let remaining:Int
    let unplaced:Int
    let overlap:String?
    let brief:RoutineKind

    static func briefing(at time:Date,calendar:Calendar,wake:String)->RoutineKind {
        let minute=LocalClock.minute(time,calendar)
        let morning=min(360,LocalClock.minutes(wake) ?? 360)
        return minute>=18*60 || minute<morning ? .evening:.morning
    }

    init(now:Date,state:PlanState,context:PlannerContext,calendar:Calendar,wake:String) {
        // The focus timer can run over the task it belongs to. It must not
        // displace that task or generate a calendar conflict with it.
        var schedule=state
        schedule.items.removeAll{$0.purpose != nil}
        let agenda=DayAgenda(on:now,state:schedule,context:context,calendar:calendar)
        let dayKey=LocalClock.day(now,calendar)
        brief=Self.briefing(at:now,calendar:calendar,wake:wake)
        var active=[Row](),future=[Row](),anytime=[Row](),past=[Row]()
        for entry in agenda.entries {
            if let item=entry.task {
                guard item.purpose==nil,
                      item.completionHistory?[LocalClock.day(entry.start,calendar)]==nil else{continue}
            }
            let type:Kind
            if entry.allDay {type = .today}
            else if entry.start>now {type = .upcoming}
            else if entry.end>now || (entry.end==entry.start && now.timeIntervalSince(entry.start)<60) {type = .current}
            else {type = .check}
            let row=Row(id:entry.id,title:entry.title,start:entry.start,end:entry.end,task:entry.task,allDay:entry.allDay,kind:type)
            switch type {
            case .current:active.append(row)
            case .upcoming:future.append(row)
            case .today:anytime.append(row)
            case .check:
                if entry.task != nil {past.append(row)}
            default:break
            }
        }
        let pool=agenda.pool.map{Row(id:"pool|"+$0.id.uuidString,title:$0.title,start:nil,end:nil,task:$0,allDay:false,kind:.unscheduled)}
        let soon=future.first.map{($0.start ?? .distantFuture).timeIntervalSince(now)<=3600} ?? false
        let priority=(anytime+pool).filter{$0.task?.starred==true || $0.task?.priority==1}
            .sorted { a,b in
                guard let first=a.task,let second=b.task else{return a.task != nil}
                return DayAgenda.precedes(first,second)
            }.first
        let scheduled=active+future+anytime
        let selection=active.first ?? (soon ? future.first:priority) ?? future.first ?? anytime.first ?? past.last ?? pool.first
        lead=selection
        others=(scheduled+past.reversed()+pool).filter{$0.id != selection?.id}
        unplaced=pool.count
        remaining=scheduled.count+past.count
        finished=state.items.filter { item in
            guard item.purpose==nil else{return false}
            if item.completionHistory?[dayKey] != nil {return true}
            guard let when=item.isCompleted ? (item.completedAt ?? item.startAt):item.lastCompletion else{return false}
            return when<=now && calendar.isDate(when,inSameDayAs:now)
        }.sorted{($0.completedAt ?? $0.lastCompletion ?? .distantPast)>($1.completedAt ?? $1.lastCompletion ?? .distantPast)}
        kind=selection?.kind ?? (finished.isEmpty ? .empty:.complete)
        if let conflict=agenda.conflict(after:now) {
            overlap=agenda.time(max(conflict.0.start,conflict.1.start))+" 时间重叠 · "+conflict.0.title+" / "+conflict.1.title
        } else {overlap=nil}
    }

    var title:String {
        if let lead {return lead.title}
        return kind == .complete ? "今天的安排已完成":"今天暂无安排"
    }

    var phase:String {
        switch kind {
        case .current:return "进行中"
        case .upcoming:return "下一项"
        case .today:return "今天"
        case .unscheduled:return "未排期"
        case .check:return "时间已过 · 待核对"
        case .complete:return "已完成 \(finished.count) 项"
        case .empty:return "今日计划"
        }
    }
}

struct Carryover {
    let source:Date
    let destination:Date
    let count:Int
    let label:String
    init(at now:Date,items:[PlannedItem],calendar:Calendar) {
        let early=QuietHours.contains(now.timeIntervalSince1970,calendar:calendar)
        let today=calendar.startOfDay(for:now)
        let from=early ? (calendar.date(byAdding:.day,value:-1,to:today) ?? today):today
        source=from
        destination=calendar.date(byAdding:.day,value:1,to:from) ?? today
        count=items.filter{item in
            item.kind == .task && item.purpose==nil && !item.isCompleted && item.repeatRule==nil &&
                item.scheduling?.locked != true && item.calendarEventID==nil &&
                item.scheduling?.deadline==nil && item.scheduling?.dependsOn==nil &&
                item.startAt.map{calendar.isDate($0,inSameDayAs:from)}==true
        }.count
        label="将 \(count) 项待办顺延至"+(early ? "今天":"明天")
    }
}

extension LifeHost {
    func overview(at now:Date)->DayOverview {
        DayOverview(now:now,state:planStore.state,context:plannerContext,calendar:engine.cal,wake:settings.wake)
    }
    func currentBrief(at date:Date=Date())->RoutineKind {
        DayOverview.briefing(at:date,calendar:engine.cal,wake:settings.wake)
    }
    func showChecklist() {
        requestedPlanMode = .list
        section = .plan
    }
}
