import Foundation

/// Planning and follow-ups that can be resolved from the local workspace.
/// Changes are returned as a draft so the existing execution mode and undo transaction apply.
struct TaskDialogue {
    let state: PlanState
    let context: PlannerContext
    let history: [DeskMessage]
    let now: Date
    let calendar: Calendar

    func evaluate(_ input: String) throws -> AgentOutcome? {
        if let move=try ScheduleMove.evaluate(input,state:state,history:history,now:now,calendar:calendar) {return move}
        let text = input.folding(options: .widthInsensitive, locale:nil)
            .trimmingCharacters(in:.whitespacesAndNewlines.union(.punctuationCharacters))
        let compact = text.replacingOccurrences(of:" ",with:"")
        if ["待办","待办清单","我的待办","未排期","还有哪些待办","还有什么没做","还有什么没完成","我还有哪些任务","查看待办","看看待办"].contains(compact) {
            let rows = state.items.filter { !$0.isCompleted && $0.purpose == nil && $0.kind == .task &&
                (compact != "未排期" || $0.startAt == nil) }.sorted(by:DayAgenda.precedes)
            if rows.isEmpty {return read("当前清单已经清空。")}
            let prefix = compact == "未排期" ? "还有 \(rows.count) 项未排期。" : "还有 \(rows.count) 项待办。"
            return read(prefix + (rows.count > 8 ? "先列出优先级最高的 8 项。" : ""), cards:Array(rows.prefix(8)))
        }

        if let day = planDay(compact) {
            let agenda = DayAgenda(on:day,state:state,context:context,calendar:calendar)
            let preview = propose(agenda)
            let execute = compact.contains("排进") || compact.contains("排到") || compact.contains("直接安排")
            if execute && !input.contains("?") && !input.contains("？") && !preview.cards.isEmpty {
                return try schedule(preview.cards,on:day)
            }
            return preview
        }
        guard !WorkspaceIntents.forbidsWrites(input),
              !DeskLanguage().asksForInformation(input),
              compact.range(of:#"还没|没做完|没完成|未完成|并未|不要|先别|别把|不想|不用|暂时别|假设|取消删除"#,options:.regularExpression)==nil else{return nil}

        if ["按这份计划安排","就按这个安排","按这个排","按你说的安排","就这么安排","按此安排"].contains(compact),
           let previous=history.last, previous.role=="assistant",let stamp=previous.outlineDay,
           let day=PlanClock.date(stamp,calendar:calendar),let proposed=previous.cards,!proposed.isEmpty {
            return try schedule(proposed,on:day)
        }

        if let batch=try captureList(text) {return batch}
        return nil
    }

    private func read(_ text:String,cards:[PlannedItem]=[]) -> AgentOutcome {
        AgentOutcome(state:state,text:text,cards:cards)
    }

    private func planDay(_ text:String) -> Date? {
        let command = #"^(?:请|小鲸)?(?:帮我|替我|给我)?(?:规划(?:一下)?(?:今天|明天)(?:的)?(?:安排|日程|工作|任务|待办|计划)?|(?:今天|明天)(?:的)?(?:工作|待办|时间|任务|日程)?怎么(?:排|安排|规划)|(?:请)?把(?:我的|所有)?(?:未排期的?)?待办(?:安排|排)(?:进|到)(?:今天|明天)|直接安排(?:今天|明天)的待办)$"#
        guard text.range(of:command,options:.regularExpression) != nil else {return nil}
        let tomorrow=text.contains("明天")
        return calendar.date(byAdding:.day,value:tomorrow ? 1:0,to:calendar.startOfDay(for:now))
    }

    func propose(_ agenda:DayAgenda,automatic:Bool=false) -> AgentOutcome {
        let day=agenda.day
        let name=calendar.isDate(day,inSameDayAs:now) ? "今天":"明天"
        var next=state, cursor=max(now,day), proposed:[PlannedItem]=[]
        var notes:[String]=[]
        if let clash=agenda.conflict(after:cursor) {
            notes.append("\(agenda.time(max(clash.0.start,clash.1.start))) 有日程冲突，先核对「\(clash.0.title)」和「\(clash.1.title)」。")
        } else if let fixed=agenda.next(at:cursor) {
            notes.append("\(name)\(agenda.time(fixed.start)) 有「\(fixed.title)」。")
        }
        let pool=agenda.pool.filter{ReminderTiming.isEditable($0) && $0.kind == .task && $0.scheduling?.locked != true && $0.calendarEventID==nil && $0.scheduling?.dependsOn==nil && $0.scheduling?.deadline==nil}
        for task in pool.prefix(24) where proposed.count < 3 {
            // Try the next task if a long one cannot fit. Never displace fixed events.
            guard let index=next.items.firstIndex(where:{$0.id==task.id}) else {continue}
            let minutes=OpeningPlanner.estimate(task,context:context)
            let schedule=DayAgenda(on:day,state:next,context:context,calendar:calendar)
            guard let slot=OpeningPlanner.bestSlot(task,minutes:minutes,agenda:schedule,after:cursor,state:next,context:context,
                                                  spaceAroundEvents:automatic) else {continue}
            let row=ReminderTiming.retimed(task,to:slot.start,end:slot.end,calendar:calendar)
            next.items[index]=row
            proposed.append(row)
            // In an automatic draft, also consider earlier gaps for shorter tasks.
            // Already selected slots are protected by the same calendar as fixed items.
            if !automatic {cursor=slot.end.addingTimeInterval(minutes>=50 ? 600:300)}
        }
        if automatic {proposed.sort{($0.startAt ?? .distantFuture)<($1.startAt ?? .distantFuture)}}
        if let first=proposed.first,let start=first.startAt {
            notes.append("建议\(name)\(agenda.time(start))先做「\(first.title)」。")
            if let step=first.subtasks.first(where:{!$0.isCompleted}) {notes.append("先\(step.title)。")}
            if proposed.count>1 {notes.append("任务之间留了休息时间。")}
            if pool.count>proposed.count {notes.append("另有 \(pool.count-proposed.count) 项留在未排期。")}
        } else if pool.isEmpty {
            notes.append("没有待排期的任务。")
        } else {
            notes.append("\(name)剩余空档放不下这些任务，原有安排已保留。")
        }
        if context.calendarRange.map({$0.start<=day && $0.end>=agenda.end}) != true {
            notes.append("按小鲸里的安排估算。")
        }
        return AgentOutcome(state:state,text:notes.joined(separator:"\n"),cards:proposed,
                            outlineDay:proposed.isEmpty ? nil:LocalClock.day(day,calendar))
    }

    private func schedule(_ rows:[PlannedItem],on day:Date) throws -> AgentOutcome {
        guard day>=calendar.startOfDay(for:now) else {return read("这份计划已经过期。可以重新说「规划今天」。")}
        let refreshed=propose(DayAgenda(on:day,state:state,context:context,calendar:calendar))
        guard rows==refreshed.cards else {
            var reply=refreshed
            reply.text="可用时间或待办刚有变化，已重新计算。\n"+reply.text
            return reply
        }
        var next=state
        for row in rows {
            guard let i=next.items.firstIndex(where:{$0.id==row.id && $0.startAt==nil && !$0.isCompleted}) else {
                throw DeskError("这项待办已更新，请重新规划。")
            }
            next.items[i]=row
        }
        let label=calendar.isDate(day,inSameDayAs:now) ? "今天":"明天"
        return AgentOutcome(state:next,text:"已把 \(rows.count) 项待办排进\(label)，到点提醒你。",cards:rows,replan:true)
    }

    private func captureList(_ text:String) throws -> AgentOutcome? {
        guard let prefix=text.range(of:#"^(?:请)?(?:帮我)?(?:记下|添加|新建|记一下)(?:这些|以下|几个)?(?:待办|任务)(?:事项)?[：:,，\s]*"#,options:.regularExpression) else {return nil}
        let body=String(text[prefix.upperBound...])
        guard body.range(of:#"今天|明天|后天|每周|下周|每天|提醒我|(?:[0-9一二三四五六七八九十]+)(?:[:：点时月日号])"#,options:.regularExpression)==nil else{return nil}
        let parts=body.components(separatedBy:CharacterSet(charactersIn:"、，,;；\n"))
            .map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty}
        guard (1...20).contains(parts.count) else{return nil}
        var next=state, rows:[PlannedItem]=[], seen=Set<String>()
        for raw in parts {
            let title=try PlanClock.text(raw,limit:160)
            let key=ReminderTiming.key(title)
            guard seen.insert(key).inserted else {continue}
            if let existing=state.items.first(where:{ReminderTiming.isEditable($0) && ReminderTiming.key($0.title)==key}) {
                rows.append(existing)
            } else {
                let row=PlannedItem(title:title,domain:LifeDomain.classify(title),reminder:ReminderPolicy(isEnabled:false))
                rows.append(row)
                next.items.append(row)
            }
        }
        let count=next.items.count-state.items.count
        return AgentOutcome(state:next,text:count==0 ? "这些事项已在清单里。":"已记下 \(count) 项待办。",cards:rows)
    }

    static func ordinal(_ text:String) -> Int? {
        guard text.range(of:#"^第[一二三四五六七八九十0-9]+[项个条件]$"#,options:.regularExpression) != nil,
              let n=DeskLanguage.number(String(text.dropFirst().dropLast())),n>0 else{return nil}
        return n-1
    }
}
