import Foundation

/// A task marked complete is evidence. The duration of a scheduled block, or
/// merely having an application open, cannot establish completion or exercise.
struct BriefDayReview {
    let completed:[PlannedItem]
    let expected:Int
    let finished:Int
    let pending:[PlannedItem]
    let exerciseMinutes:Int

    init(state:PlanState,day:Date,now:Date,calendar:Calendar) {
        let key=LocalClock.day(day,calendar)
        let start=calendar.startOfDay(for:day)
        let end=calendar.date(byAdding:.day,value:1,to:start) ?? day
        let tasks=state.items.filter{$0.purpose==nil && $0.kind == .task}
        let placements=PlanningCalendar(calendar:calendar).items(on:start,in:tasks,includeCompleted:true)
        // A task that crosses midnight belongs to the date of its start.
        let today=placements.filter{start<=$0.start && $0.start<end}
        let markers=Set(today.filter{$0.item.done(on:$0.start,calendar:calendar)}.map{$0.item.id})
        let due=today.filter{row in
            if markers.contains(row.item.id) {return true}
            if row.item.isAllDay {return now>=end}
            return (row.item.duration>0 ? row.end : row.start)<=now
        }
        expected=due.count
        finished=markers.count
        pending=due.filter{!markers.contains($0.item.id)}.map(\.item).sorted(by:DayAgenda.precedes)
        completed=tasks.filter{item in
            if item.repeatRule != nil {
                if let timestamp=item.completionHistory?[key] {return timestamp<=now}
                guard let done=item.lastCompletion,done<=now else{return false}
                return calendar.isDate(item.suppressOccurrence ?? done,inSameDayAs:start)
            }
            guard item.isCompleted,let done=item.completedAt,done<=now else{return false}
            return calendar.isDate(done,inSameDayAs:start)
        }.sorted(by:DayAgenda.precedes)
        exerciseMinutes=state.wellbeing.reduce(0){sum,event in
            guard event.domain == .body,start<=event.at,event.at<end,event.at<=now,
                  let minutes=event.minutes,(1...1440).contains(minutes) else{return sum}
            return sum+minutes
        }
    }

    func summary(dayName:String)->String? {
        var facts=[String]()
        if let detail=completed.first,expected==0 || completed.count != finished {
            var line=dayName+"完成"+String(completed.count)+"项"
            if expected==0 {line+="，包括"+BriefCopy.title(detail.title,limit:19)}
            facts.append(line)
        }
        if expected>0 {
            let prefix=facts.isEmpty ? dayName:""
            facts.append(prefix+"到期"+String(expected)+"项，已完成"+String(finished)+"项")
        }
        return facts.isEmpty ? nil:facts.joined(separator:"，")
    }
}

extension ConciseBrief {
    func nextDeadline(on day:Date)->(text:String,days:Int)? {
        let from=calendar.startOfDay(for:day)
        let rows=state.projects.compactMap{project -> (String,Int)? in
            guard !project.isArchived,let end=project.endDate,
                  let distance=calendar.dateComponents([.day],from:from,to:calendar.startOfDay(for:end)).day,
                  (0...14).contains(distance) else{return nil}
            return (project.title,distance)
        }
        guard let row=rows.min(by:{($0.1,$0.0)<($1.1,$1.0)}) else{return nil}
        let title=BriefCopy.title(row.0,limit:21)
        let text=row.1==0 ? title+"今天到期":title+"还有"+String(row.1)+"天到期"
        return (text,row.1)
    }

    func countdown(on day:Date)->String? {
        let dayStamp=MilestoneDate(day,calendar:calendar)
        let candidates=Milestone.ordered(state.milestones ?? [],on:dayStamp)
        guard let row=candidates.first(where:{entry in
            let count=entry.count
            guard count.amount>=0 else{return false}
            return entry.item.pinned || entry.item.title.contains("毕业") ||
                count.amount==0 || (count.unit=="天" && count.amount<=7)
        }) else{return nil}
        let title=BriefCopy.title(row.item.title,limit:18)
        if row.count.amount==0 {return title+(row.count.unit=="天" ? "就在今天":"就在本月")}
        return "距离"+title+row.count.text.replacingOccurrences(of:" ",with:"")
    }
}
