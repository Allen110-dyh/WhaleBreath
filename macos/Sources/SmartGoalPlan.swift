import Foundation

struct SmartGoalPlan {
    var created=[PlannedItem]()
    var reused=[UUID:PlannedItem]()
    var duplicates=0
    var skippedExerciseDays=0
    var calendarCovered=false
    var delivery=false
    var pending:[PlannedItem] {created.filter{$0.startAt==nil}}
    var scheduled:[PlannedItem] {created.filter{$0.startAt != nil}}

    func apply(to state:inout PlanState)throws {
        var next=state
        for item in created {
            if let existing=reused[item.id] {
                guard let i=next.items.firstIndex(where:{$0.id==item.id}),next.items[i]==existing else {
                    throw DeskError("有待办刚刚发生变化，已保留原计划。")
                }
                next.items[i]=item
            } else {
                guard !next.items.contains(where:{$0.id==item.id}) else{throw DeskError("这组目标已在计划里。")}
                next.items.append(item)
            }
        }
        state=next
    }

    func summary(advice:Bool,calendar:Calendar)->String {
        if created.isEmpty && skippedExerciseDays==0 {return "这组目标已在计划里，未重复添加。"}
        let sorted=scheduled.sorted{($0.startAt ?? .distantFuture)<($1.startAt ?? .distantFuture)}
        var lines=[advice ? "建议安排，未写入计划。" : "已排入 \(sorted.count) 项。"]
        for item in sorted.filter({$0.domain != .body}).prefix(10) {
            if let start=item.startAt {
                lines.append(String(PlanClock.stamp(start,calendar:calendar).dropFirst(5))+"  "+item.title)
            }
        }
        let exercise=sorted.filter{$0.domain == .body}
        if let first=exercise.first {
            lines.append("\(first.title)共 \(exercise.count) 天，每次 \(Int(first.duration/60)) 分钟。")
        }
        if !pending.isEmpty {
            let names=pending.prefix(4).map(\.title).joined(separator:"、")
            lines.append("截止时间已过或可用时间不足，\(names)" + (advice ? "暂时排不下。":"已留在未排期。"))
        }
        if skippedExerciseDays>0 {lines.append("\(skippedExerciseDays) 天没有合适的运动空档。")}
        if duplicates>0 {lines.append("保留原有安排 \(duplicates) 项。")}
        if delivery {lines.append("提交或发送由你亲自完成。")}
        if !calendarCovered {lines.append("仅按小鲸已知日程避让。")}
        return lines.joined(separator:"\n")
    }
}

extension SmartGoal {
    func plan(in state:PlanState,context:PlannerContext,at now:Date,calendar:Calendar)->SmartGoalPlan {
        var result=SmartGoalPlan(),work=state
        result.calendarCovered=context.calendarRange.map{$0.start<=firstDay && $0.end>=end} ?? false
        result.delivery=steps.contains(where:\.delivery)
        let earliest=now.addingTimeInterval(300)
        let days=(0..<7).compactMap{calendar.date(byAdding:.day,value:$0,to:firstDay)}.filter{$0<end}
        func key(_ text:String)->String {
            text.filter{!$0.isWhitespace}.lowercased()
                .replacingOccurrences(of:#"^(?:完成|跑完|做完|把)(?=.{2,})"#,with:"",options:.regularExpression)
        }
        func record(_ row:PlannedItem) {
            if let index=work.items.firstIndex(where:{$0.id==row.id}) {
                result.reused[row.id]=work.items[index]
                work.items[index]=row
            } else {work.items.append(row)}
            result.created.append(row)
        }
        func bestSlot(_ row:PlannedItem,length:Int,after start:Date,before latest:Date,
                      day:Date,evening:Bool=false)->DateInterval? {
            let agenda=DayAgenda(on:day,state:work,context:context,calendar:calendar)
            guard start<agenda.end,agenda.day<latest else{return nil}
            let after=max(start,day)
            if evening,let eveningStart=calendar.date(bySettingHour:18,minute:0,second:0,of:day),
               let slot=agenda.openings(minutes:length,after:max(after,eveningStart),state:work,
                   context:context,domain:.body,spaceAroundEvents:true).first,slot.end<=latest {return slot}
            if let best=OpeningPlanner.bestSlot(row,minutes:length,agenda:agenda,after:after,state:work,
                context:context,spaceAroundEvents:true),best.end<=latest {return best}
            return agenda.openings(minutes:length,after:after,state:work,context:context,domain:row.domain,
                spaceAroundEvents:true).first{$0.end<=latest}
        }
        // Only order ready nodes by deadline. A dependent task with no room
        // for its prerequisite stays unscheduled, even if it is very short.
        var ready=Array(steps.indices)
        var assigned=[Int:PlannedItem]()
        while !ready.isEmpty {
            let candidates=ready.filter{i in steps[i].dependency.map{assigned[$0] != nil} ?? true}
            guard let next=candidates.min(by:{a,b in
                (steps[a].deadline,steps[a].priority,a)<(steps[b].deadline,steps[b].priority,b)
            }) else{break}
            ready.removeAll{$0==next}
            let step=steps[next]
            let target=key(step.title)
            let matching=work.items.filter{row in
                key(row.title)==target && row.kind == .task && row.purpose==nil
            }
            if let existing=matching.first(where:{row in
                row.scheduling?.goal==goal || (!row.isCompleted &&
                    (row.startAt.map{$0>=firstDay && $0<end} ?? !SmartBatch.flexible(row)))
            }) {
                assigned[next]=existing;result.duplicates+=1;continue
            }
            let reusable=matching.first{$0.startAt==nil && SmartBatch.flexible($0)}
            var row=reusable ?? PlannedItem(title:step.title,domain:step.domain,priority:step.priority)
            let previous=step.dependency.flatMap{assigned[$0]} ??
                work.items.first(where:{$0.id==row.scheduling?.dependsOn})
            let notBefore=max(step.after,row.scheduling?.notBefore ?? step.after)
            let deadline=min(step.deadline,row.scheduling?.deadline ?? step.deadline)
            let slotStart=max(earliest,notBefore)
            let after=previous.flatMap{item ->Date? in
                if item.isCompleted {return slotStart}
                guard let end=item.endAt,end>now else{return .distantFuture}
                return max(slotStart,end.addingTimeInterval(300))
            } ?? slotStart
            if row.subtasks.isEmpty {row.subtasks=step.subtasks.map{SubtaskItem(title:$0)}}
            if step.delivery && row.reminder.spokenPrompt==nil {
                row.reminder.spokenPrompt="请核对内容，亲自完成「"+row.title+"」。"
            }
            let duration=max(5,min(480,step.minutes ?? row.scheduling?.minutes ?? OpeningPlanner.estimate(row,context:context)))
            row.scheduling=TaskScheduling(managed:true,deadline:deadline,dependsOn:previous?.id,minutes:duration,goal:goal,notBefore:notBefore)
            for day in days where day<deadline {
                if let slot=bestSlot(row,length:duration,after:after,before:deadline,day:day) {
                    row.startAt=slot.start;row.endAt=slot.end;break
                }
            }
            assigned[next]=row
            record(row)
        }
        if let daily {
            for day in days {
                guard let boundary=calendar.dateInterval(of:.day,for:day)?.end else{continue}
                let duplicate=work.items.contains{item in
                    item.domain == .body && item.purpose==nil && (item.title==daily.title ||
                       (daily.title=="运动" && ["运动","跑步","健身","骑行","游泳","锻炼"].contains(where:item.title.contains))) &&
                    !item.starts(between:day,and:boundary,calendar:calendar).isEmpty
                }
                if duplicate {result.duplicates+=1;continue}
                var row=work.items.first(where:{$0.domain == .body && $0.title == daily.title && $0.startAt==nil && SmartBatch.flexible($0)}) ??
                    PlannedItem(title:daily.title,domain:.body)
                guard let slot=bestSlot(row,length:daily.minutes,after:earliest,before:boundary,day:day,evening:true) else {
                    result.skippedExerciseDays+=1;continue
                }
                row.scheduling=TaskScheduling(managed:true,deadline:boundary,minutes:daily.minutes,goal:goal,notBefore:day)
                row.startAt=slot.start;row.endAt=slot.end
                record(row)
            }
        }
        return result
    }
}

@MainActor extension LifeHost {
    func submitSmartGoal(_ text:String)->Bool {
        let now=Date(),calendar=engine.cal
        guard let goal=SmartGoal.parse(text,now:now,calendar:calendar) else{return false}
        let conversation=assistant.selectedConversation
        Task { [weak self] in
            guard let self else{return}
            let context=await weekContext(start:goal.firstDay)
            guard assistant.selectedConversation==conversation,!Task.isCancelled else{return}
            let revision=planStore.revision,state=planStore.state
            let advice=goal.wantsAdvice || state.autonomy.executionMode != .autoExecute ||
                state.autonomy.completionStyle == .askWhenMissing
            let result=goal.plan(in:state,context:context,at:Date(),calendar:calendar)
            var operation:UUID?
            var answer=result.summary(advice:advice,calendar:calendar)
            if !advice && !result.created.isEmpty {
                do {
                    let token=try await planStore.apply("安排一周目标",expectedRevision:revision){
                        try result.apply(to:&$0)
                    }
                    operation=token
                    if token != nil {reportPlanChange("目标已拆成 \(result.created.count) 项，\(result.scheduled.count) 项已排期。",undo:token)}
                } catch {answer="没有更改原计划。"+error.localizedDescription}
            }
            guard assistant.selectedConversation==conversation else{return}
            assistant.showAgendaResult(answer,request:text,localOnly:true,operation:operation)
            if quickRecording.visible {quickRecording.flash(String(answer.prefix(42)),seconds:5)}
        }
        return true
    }
}
