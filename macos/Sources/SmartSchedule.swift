import Foundation

struct SmartPreferences:Codable,Equatable {
    var autoAdjust=true
    var limit=3
    var preferredHour:Int?
    var durations=[String:Int]()
    var learnSince:Date?
    var ignoreTimePattern=false
    var ignoreDurations=false
    var exerciseGoal:Int?
}

struct TaskScheduling:Codable,Equatable {
    var managed=false
    var locked=false
    var deadline:Date?
    var dependsOn:UUID?
    var minutes:Int?
    var goal:String?
    var notBefore:Date?
}

struct SlotState:Codable,Equatable {
    let start:Date?
    let end:Date?
    let meta:TaskScheduling?
    let words:String?
    init(_ row:PlannedItem) {
        start=row.startAt;end=row.endAt;meta=row.scheduling;words=row.reminder.spokenPrompt
    }
    func restore(_ row:inout PlannedItem) {
        row.startAt=start;row.endAt=end;row.scheduling=meta;row.reminder.spokenPrompt=words
    }
}
struct SmartChange:Codable,Equatable,Identifiable {
    let id:UUID
    let title:String
    let reason:String
    let before:SlotState
    let after:SlotState
}

struct SmartRun:Codable,Equatable,Identifiable {
    let id:UUID
    let at:Date
    let changes:[SmartChange]
    var undoneAt:Date?

    func reverse(in state:inout PlanState)throws {
        var value=state
        for change in changes {
            guard let i=value.items.firstIndex(where:{$0.id==change.id}),
                  SlotState(value.items[i])==change.after,
                  SmartBatch.flexible(value.items[i]) else {
                throw DeskError("部分时间已手动修改或已经完成，保留当前安排。")
            }
            change.before.restore(&value.items[i])
        }
        state=value
    }
}

struct SmartBatch:Equatable {
    let at:Date
    let changes:[SmartChange]
    let pending:[String]

    static func flexible(_ row:PlannedItem)->Bool {
        row.kind == .task && !row.isCompleted && row.purpose==nil && row.repeatRule==nil &&
        row.calendarEventID==nil && !row.isAllDay && row.scheduling?.locked != true &&
        row.snoozedUntil==nil && row.suppressOccurrence==nil &&
        (row.startAt==nil || row.scheduling?.managed==true)
    }

    func apply(to state:inout PlanState)throws {
        var next=state
        for change in changes {
            guard let i=next.items.firstIndex(where:{$0.id==change.id}),
                  Self.flexible(next.items[i]),SlotState(next.items[i])==change.before else {
                throw DeskError("任务已修改，已跳过这批排程。")
            }
            change.after.restore(&next.items[i])
        }
        state=next
    }

    static func make(state:PlanState,context:PlannerContext,runs:[SmartRun],prefs:SmartPreferences,
                     now:Date,calendar:Calendar,protected:Set<UUID>=[],learning:Bool=true,
                     needsCalendar:Bool=false,availability:Date?=nil)->Self {
        let today=calendar.startOfDay(for:now)
        let tomorrow=calendar.date(byAdding:.day,value:1,to:today)!
        let days=calendar.component(.hour,from:now)>=18 ? [tomorrow]:[today,tomorrow]
        let recent=runs.filter{$0.at>max(now.addingTimeInterval(-7*86400),prefs.learnSince ?? .distantPast)}
        let declines=learning ? recent.filter{$0.undoneAt != nil}.count:0
        let capacity=max(1,min(5,prefs.limit)-(declines>=2 ? 2:0))
        let excluded=Set(runs.filter{($0.undoneAt ?? .distantPast)>now.addingTimeInterval(-86400)}.flatMap{$0.changes.map(\.id)})
        let lastMoves=Set(runs.filter{$0.at>=today}.flatMap{$0.changes.filter{$0.before.start != nil}.map(\.id)})
        var remaining=capacity,changes=[SmartChange](),pending=[String]()
        var work=state
        let earliest=now.addingTimeInterval(300)
        // Never infer that an unfinished item is actually complete. Only move a
        // time that the planner owns and the user hasn't already corrected.
        func deadline(_ row:PlannedItem)->Date {
            let end=state.projects.first(where:{$0.id==row.projectID})?.endDate
            let boundary=end.flatMap{calendar.dateInterval(of:.day,for:$0)?.end}
            return min(row.scheduling?.deadline ?? .distantFuture,boundary ?? .distantFuture)
        }
        func permit(_ row:PlannedItem)->Bool {
            guard flexible(row),!excluded.contains(row.id),!protected.contains(row.id) else{return false}
            if let id=row.projectID,let project=state.projects.first(where:{$0.id==id}),project.isArchived {return false}
            if row.startAt != nil && (!prefs.autoAdjust || lastMoves.contains(row.id)) {return false}
            return true
        }
        func cause(_ row:PlannedItem)->String? {
            guard let start=row.startAt,let end=row.endAt else{return "未排期"}
            if end<now.addingTimeInterval(-36*3600) {return nil}
            if end<=now.addingTimeInterval(-600) {return "原时段已过，尚未完成"}
            if let first=availability,start<first.addingTimeInterval(-900),start<=now,end>now,
               calendar.isDate(start,inSameDayAs:now),row.domain == .research || row.domain == .horizon {
                return "首段电脑活动较晚，补足工作时间"
            }
            guard start>now else{return nil}
            if let id=row.scheduling?.dependsOn,let prior=work.items.first(where:{$0.id==id}),!prior.isCompleted,
               (prior.endAt ?? .distantFuture)>start {return "前置任务已调整"}
            let day=DayAgenda(on:start,state:work,context:context,calendar:calendar)
            if day.entries.contains(where:{$0.blocksTime && $0.task?.id != row.id && $0.start<end && start<$0.end}) {
                return "与新日程冲突"
            }
            return nil
        }
        let eligible=state.items.filter(permit).sorted{a,b in
            if (a.startAt != nil) != (b.startAt != nil) {return a.startAt != nil}
            if a.starred != b.starred {return a.starred}
            if deadline(a) != deadline(b) {return deadline(a)<deadline(b)}
            return DayAgenda.precedes(a,b)
        }
        var queue=Array(eligible.prefix(48))
        var processed=Set<UUID>()
        for _ in 0..<capacity where !queue.isEmpty && remaining>0 {
            let oldCount=queue.count
            var postponed=[PlannedItem]()
            for row in queue where remaining>0 {
                guard let i=work.items.firstIndex(where:{$0.id==row.id}) else{continue}
                var cursor=max(earliest,availability ?? now,row.scheduling?.notBefore ?? now)
                if let project=state.projects.first(where:{$0.id==row.projectID}),let begins=project.startDate {
                    cursor=max(cursor,begins)
                }
                if let id=row.scheduling?.dependsOn {
                    guard let prior=work.items.first(where:{$0.id==id}) else{pending.append(row.title);continue}
                    if !prior.isCompleted {
                        if !processed.contains(id) && queue.contains(where:{$0.id==id}) {postponed.append(row);continue}
                        guard let end=prior.endAt,end>now else{pending.append(row.title);continue}
                        cursor=max(cursor,end.addingTimeInterval(300))
                    }
                }
                processed.insert(row.id)
                guard let reason=cause(row) else{continue}
                let duration=row.scheduling?.minutes ?? (row.duration>0 ? Int(ceil(row.duration/60)) : OpeningPlanner.estimate(row,context:context))
                guard (5...480).contains(duration) else{pending.append(row.title);continue}
                let misses=learning ? recent.filter{$0.undoneAt==nil}.flatMap(\.changes)
                    .filter{$0.id==row.id && $0.reason.contains("尚未完成")}.compactMap(\.before.start):[]
                let missedHours=Set(Dictionary(grouping:misses,by:{calendar.component(.hour,from:$0)/2})
                    .filter{$0.value.count>=2}.keys)
                var avoidedRepeat=false
                var candidates=work
                candidates.items.remove(at:i)
                // Existing dependents, especially locked appointments, are hard boundaries.
                let nextFixed=work.items.lazy.filter{!$0.isCompleted && $0.scheduling?.dependsOn==row.id}
                    .compactMap{$0.startAt}.filter{$0>now}.min()
                let limit=min(deadline(row),nextFixed?.addingTimeInterval(-300) ?? .distantFuture)
                var chosen:DateInterval?
                for day in days {
                    let agenda=DayAgenda(on:day,state:candidates,context:context,calendar:calendar)
                    guard cursor<agenda.end,day<limit else{continue}
                    if needsCalendar && !(context.calendarRange.map{$0.start<=day && $0.end>=agenda.end} ?? false) {continue}
                    let planned=agenda.entries.filter{$0.task?.scheduling?.managed==true && $0.start>=now}.count
                    guard planned<capacity else{continue}
                    let best=OpeningPlanner.bestSlot(row,minutes:duration,agenda:agenda,after:cursor,state:candidates,
                                                     context:context,spaceAroundEvents:true)
                    if let best,best.end<=limit {
                        let h=calendar.component(.hour,from:best.start)/2
                        if prefs.preferredHour==nil,missedHours.contains(h),h<11,
                           let alternative=calendar.date(bySettingHour:(h+1)*2,minute:0,second:0,of:day),
                           let open=agenda.openings(minutes:duration,after:max(cursor,alternative),state:candidates,
                                                    context:context,domain:row.domain,spaceAroundEvents:true)
                            .first(where:{$0.end<=limit && !missedHours.contains(calendar.component(.hour,from:$0.start)/2)}) {
                            chosen=open;avoidedRepeat=true;break
                        }
                        chosen=best;break
                    }
                    if let early=agenda.openings(minutes:duration,after:cursor,state:candidates,context:context,
                                                 domain:row.domain,spaceAroundEvents:true).first,early.end<=limit {
                        chosen=early;break
                    }
                }
                guard let slot=chosen else{pending.append(row.title);continue}
                guard slot.start != row.startAt || slot.end != row.endAt else{continue}
                var adjusted=row
                adjusted.startAt=slot.start;adjusted.endAt=slot.end
                adjusted.refreshReminder(after:row,calendar:calendar)
                var meta=row.scheduling ?? TaskScheduling()
                meta.managed=true
                adjusted.scheduling=meta
                work.items[i]=adjusted
                let learned=context.localPattern.hour.map{($0..<$0+2).contains(calendar.component(.hour,from:slot.start))} ?? false
                let note=reason+(row.starred ? " · 已标星":"")+(avoidedRepeat ? " · 避开多次未完成的时段" :
                    ((learned && row.domain == .research) ? " · 科研常用时段":""))
                changes.append(SmartChange(id:row.id,title:row.title,reason:note,before:SlotState(row),after:SlotState(adjusted)))
                remaining-=1
            }
            queue=postponed
            if queue.count==oldCount {break}
        }
        return Self(at:now,changes:changes,pending:pending+queue.map(\.title))
    }
}
