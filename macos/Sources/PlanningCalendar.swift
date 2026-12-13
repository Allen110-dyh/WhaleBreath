import Foundation

enum PlanCalendarMode: String, CaseIterable, Identifiable {
    case list, three, week, month, projects
    var id: Self { self }
    var title: String {
        switch self {
        case .list:return "待办"
        case .three:return "三日"
        case .week:return "周"
        case .month:return "月"
        case .projects:return "课题"
        }
    }
}

struct ProjectSpan: Identifiable, Equatable {
    var id: UUID { project.id }
    var project: LifeProject
    var lane: Int
    var first: Int
    var last: Int
    var entersFromEarlier: Bool
    var continuesLater: Bool
}

struct CalendarPlacement: Identifiable, Equatable {
    var id: String { item.id.uuidString + "|" + String(Int(start.timeIntervalSince1970)) }
    var item: PlannedItem
    var start: Date
    var end: Date
    var lane: Int = 0
    var totalLanes: Int = 1
}

struct PlanningCalendar {
    let calendar: Calendar

    func days(_ mode: PlanCalendarMode, around anchor: Date) -> [Date] {
        let start = calendar.startOfDay(for: anchor)
        switch mode {
        case .list, .three:
            return days(starting: start, count: 3)
        case .week, .projects:
            return days(starting: WeekProgress.start(for:start,calendar:calendar), count: 7)
        case .month:
            guard let month = calendar.dateInterval(of: .month, for: start),
                  let first = calendar.dateInterval(of: .weekOfYear, for: month.start)?.start,
                  let final = calendar.dateInterval(of: .weekOfYear, for: month.end.addingTimeInterval(-1))?.end
            else { return [] }
            return days(starting: first, count: calendar.dateComponents([.day], from: first, to: final).day ?? 0)
        }
    }

    func weeks(around date: Date) -> [[Date]] {
        let dates = days(.month, around: date)
        return stride(from: 0, to: dates.count, by: 7).map { Array(dates[$0..<min($0+7,dates.count)]) }
    }

    func days(starting start: Date, count: Int) -> [Date] {
        guard count >= 0 else { return [] }
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    func replacingDay(_ date: Date, offset: Int, mode: PlanCalendarMode) -> Date {
        calendar.date(byAdding: mode == .month ? .month : .day,
                      value: offset * (mode == .month ? 1 : mode == .three ? 3 : 7), to: date) ?? date
    }

    func packedProjects(_ projects: [LifeProject], days: [Date]) -> [ProjectSpan] {
        guard let firstDay=days.first,let lastDay=days.last else{return []}
        let visible=projects.filter{project in
            guard !project.isArchived,let a=project.startDate,let b=project.endDate else{return false}
            return calendar.startOfDay(for:a)<=lastDay && calendar.startOfDay(for:b)>=firstDay
        }.sorted { ($0.startDate ?? .distantFuture,$0.endDate ?? .distantFuture,$0.id.uuidString)<($1.startDate ?? .distantFuture,$1.endDate ?? .distantFuture,$1.id.uuidString) }
        var tails: [Int] = []
        return visible.compactMap { project in
            guard let a=project.startDate,let b=project.endDate else{return nil}
            let start=calendar.startOfDay(for:a),end=calendar.startOfDay(for:b)
            guard let left=days.firstIndex(where:{$0>=start}),let right=days.lastIndex(where:{$0<=end}),left<=right else{return nil}
            let lane=tails.firstIndex(where:{$0<left}) ?? tails.count
            if lane==tails.count {tails.append(right)} else {tails[lane]=right}
            return ProjectSpan(project:project,lane:lane,first:left,last:right,entersFromEarlier:start<firstDay,continuesLater:end>lastDay)
        }
    }

    func items(on day: Date, in items: [PlannedItem],includeCompleted:Bool=false) -> [CalendarPlacement] {
        let start=calendar.startOfDay(for:day)
        guard let end=calendar.date(byAdding:.day,value:1,to:start) else{return []}
        let active=items.filter{(includeCompleted || !$0.isCompleted) && $0.startAt != nil}
        return active.flatMap { item -> [CalendarPlacement] in
            item.starts(between:start.addingTimeInterval(-max(item.duration, 1)),and:end,calendar:calendar).compactMap { occurrence in
                let limit=occurrence.addingTimeInterval(item.duration > 0 ? item.duration : 900)
                guard limit>start, occurrence<end,
                      includeCompleted || !item.done(on:occurrence,calendar:calendar) else{return nil}
                return CalendarPlacement(item:item,start:occurrence,end:limit)
            }
        }.sorted{($0.start,$0.end)<($1.start,$1.end)}
    }

    func timedPlacements(on day: Date, items rows: [PlannedItem],includeCompleted:Bool=false) -> [CalendarPlacement] {
        var placements=items(on:day,in:rows,includeCompleted:includeCompleted).filter{!$0.item.isAllDay}
        var clusterStart=0, clusterEnd=Date.distantPast, tails:[Date]=[]
        func finish(_ i:Int) {
            for index in clusterStart..<i {placements[index].totalLanes=max(1,tails.count)}
        }
        for index in placements.indices {
            let item=placements[index]
            if item.start>=clusterEnd {
                finish(index)
                clusterStart=index;clusterEnd=item.end;tails=[]
            } else {clusterEnd=max(clusterEnd,item.end)}
            let lane=tails.firstIndex(where:{$0<=item.start}) ?? tails.count
            if lane==tails.count {tails.append(item.end)} else {tails[lane]=item.end}
            placements[index].lane=lane
        }
        finish(placements.count)
        return placements
    }

    func snap(on day: Date, minute: Double) -> Date {
        let steps=max(0,min(95,Int((minute/15).rounded())))
        let total=steps*15
        return calendar.date(bySettingHour:total/60,minute:total%60,second:0,of:day)
            ?? calendar.startOfDay(for:day).addingTimeInterval(Double(total*60))
    }
    func minute(of date: Date, relativeTo day: Date) -> Double {
        let base=calendar.startOfDay(for:day)
        let next=calendar.date(byAdding:.day,value:1,to:base) ?? base.addingTimeInterval(86400)
        if date<base {return 0}
        if date>=next {return 1440}
        let components=calendar.dateComponents([.hour,.minute,.second],from:date)
        return Double((components.hour ?? 0)*60+(components.minute ?? 0)) + Double(components.second ?? 0)/60
    }
    func relocated(_ item: PlannedItem, to target: Date) -> PlannedItem {
        var row=item
        let exact=snap(on:target,minute:minute(of:target,relativeTo:target))
        row.startAt=exact
        let duration=item.duration>0 ? item.duration:Double(item.domain.defaultMinutes(for:item.title)*60)
        row.endAt=exact.addingTimeInterval(duration)
        row.isAllDay=false
        row.reminder.isEnabled=true
        row.reminder.spokenPrompt=nil
        row.reminder.spokenPrompt=row.spoken(at:exact,calendar:calendar)
        row.snoozedUntil=nil;row.suppressOccurrence=nil
        return row
    }
    func resized(_ item: PlannedItem, byMinutes minutes: Double) -> PlannedItem {
        guard let start=item.startAt else{return item}
        var row=item
        let seconds=max(15*60,item.duration+Double(Int((minutes/15).rounded())*15*60))
        row.endAt=start.addingTimeInterval(seconds)
        return row
    }
    func ratios(_ items: [PlannedItem], around anchor:Date) -> [LifeDomain:Double] {
        let week=days(.week,around:anchor)
        guard let start=week.first,let last=week.last,let end=calendar.date(byAdding:.day,value:1,to:last) else{return [:]}
        var ratio:[LifeDomain:Double]=[:]
        for item in items where !item.isAllDay && item.purpose==nil && item.duration>0 {
            for occurrence in item.starts(between:start.addingTimeInterval(-item.duration),and:end,calendar:calendar) {
                let lower=max(start,occurrence),upper=min(end,occurrence.addingTimeInterval(item.duration))
                ratio[item.domain,default:0]+=max(0,upper.timeIntervalSince(lower))/60
            }
        }
        return ratio
    }
}

extension LifeHost {
    func movePlan(_ id:UUID,to date:Date) {
        let calendar=PlanningCalendar(calendar:engine.cal)
        changePlan("移动事项") {state in
            if let index=state.items.firstIndex(where:{$0.id==id}) {
                state.items[index]=calendar.relocated(state.items[index],to:date)
            }
        }
    }
    func resizePlan(_ id:UUID,byMinutes minutes:Double) {
        let calendar=PlanningCalendar(calendar:engine.cal)
        changePlan("调整事项时长") {state in
            if let index=state.items.firstIndex(where:{$0.id==id}) {
                state.items[index]=calendar.resized(state.items[index],byMinutes:minutes)
            }
        }
    }
    func systemEvents(on days:[Date]) async -> [Date:[CalendarItem]] {
        let calendar = engine.cal
        guard let start = days.first, let last = days.last,
              let end = calendar.date(byAdding: .day, value: 1, to: last) else { return [:] }
        let rows = await calendarStore.events(from: start, to: end)
        guard !Task.isCancelled else { return [:] }
        var byDay: [Date:[CalendarItem]] = [:]
        for day in days {
            if let next = calendar.date(byAdding: .day, value: 1, to: day) {
                byDay[day] = rows.filter { $0.overlaps(day, next) }
            }
        }
        return byDay
    }
    func rebalanceWeek(_ week:[Date]) {
        guard let first=week.first,let last=week.last else{return}
        drawer=true
        let begin=LocalClock.day(first,engine.cal),end=LocalClock.day(last,engine.cal)
        submit("请只检查 \(begin) 到 \(end) 的日程与冲突，给出一条有具体时段的建议。依据已排事项、截止时间和个人偏好，不要修改计划，不需要平均分配时间。")
    }
}
