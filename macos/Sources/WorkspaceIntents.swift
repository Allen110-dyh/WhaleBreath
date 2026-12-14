import Foundation

enum WorkspaceIntents {
    static func forbidsWrites(_ input:String)->Bool {
        if input.range(of:#"(?:不要|不用|无需|不必|先别|暂时不|别|不需要)(?:再|帮我|给我|替我)?(?:在)?(?:今天|明天|后天)?(?:凌晨|上午|下午|晚上)?\s*(?:[零一二三四五六七八九十两0-9]+(?:[:：点时][0-9一二三四五六七八九十半分]*))?\s*(?:的?时候)?(?:提醒|改动|改到|改成|修改|移动|调到|调整|动我|改时间)"#,options:.regularExpression) != nil {return true}
        return input.range(of:#"(?:不想|不要|不用|无需|先别|别|暂时不|不需要|不必)\s*(?:帮我|替我|自动|实际|真的)?(?:保存|收藏|新建|创建|添加|加入|安排|排期|修改|删除|写入|标为|记录)"#,options:.regularExpression) != nil
    }
    static func evaluate(_ text:String,state:PlanState,context:PlannerContext,history:[DeskMessage],now:Date,calendar:Calendar)throws ->AgentOutcome? {
        if let offset=ButlerDay.reviewOffset(text),let day=calendar.date(byAdding:.day,value:offset,to:now) {
            let review=ButlerDay(on:day,state:state,context:context,now:now,calendar:calendar)
            return AgentOutcome(state:state,text:review.reviewText(),cards:review.priorities,
                                calendarWindow:review.window)
        }
        if let outcome=try ProjectGoalFlow.evaluate(text,state:state,history:history,now:now,calendar:calendar) {return outcome}
        if let result=try ProjectIntents.handle(text,state:state,history:history){return result}
        if let answer=AttentionHint.answer(text,snapshot:context.attention) {
            return AgentOutcome(state:state,text:answer,cards:[],localOnly:true)
        }
        if let query=WorkspaceLookup.localQuery(text) {
            guard !query.isEmpty else{return AgentOutcome(state:state,text:"要找哪个关键词？",cards:[])}
            let hits=WorkspaceLookup.search(query,state:state,context:context,category:WorkspaceLookup.category(text))
            let reply=hits.isEmpty ? "没有找到含「"+query+"」的本机记录。" : "找到"+String(hits.count)+"条记录。"
            return AgentOutcome(state:state,text:reply,cards:[],matches:hits)
        }
        if let outcome = try MilestoneIntents.evaluate(text, state: state, history: history, now: now, calendar: calendar) {
            return outcome
        }
        if let result=try AgendaDialogue(state:state,context:context,history:history,now:now,calendar:calendar).evaluate(text) {
            return result
        }
        let dialogue=TaskDialogue(state:state,context:context,history:history,now:now,calendar:calendar)
        if let result=try dialogue.evaluate(text) {return result}
        if let reminder = try ReminderTiming.evaluate(text,state:state,history:history,now:now,calendar:calendar) {
            return AgentOutcome(state:reminder.state,text:reminder.text,cards:reminder.items,replan:reminder.replan)
        }
        if !forbidsWrites(text),text.contains("空档"),["刚才","这条","这个","这项"].contains(where:text.contains),
           ["排到","排进","安排到","放到"].contains(where:text.contains),
           let recent=AgendaDialogue.current(history,now:now),
           let cards=recent.cards {
            guard cards.count == 1, let card=cards.first else {
                return AgentOutcome(state:state,text:"刚才有多项待办，请点要安排的那一项。",cards:cards)
            }
            var next=state
            let day=text.contains("明天") ? calendar.date(byAdding:.day,value:1,to:now) ?? now:now
            let row=try OpeningPlanner.place(card.id,from:day,at:now,calendar:calendar,context:context,
                                             includeFollowingDay:!text.contains("今天") && !text.contains("明天"),state:&next)
            return AgentOutcome(state:next,text:"排在"+PlanClock.stamp(row.startAt!,calendar:calendar)+"。",cards:[row],replan:true)
        }
        if let followup=try referenceFollowup(text,state:state,history:history,now:now,calendar:calendar) {return followup}
        if ["喝水了","记一杯水","我喝水了","喝了一杯水","我喝了一杯水"].contains(text) {
            var next=state
            let added=try HabitLedger.record(title:"喝水",key:"water",domain:.selfCare,minutes:nil,at:now,in:&next)
            return AgentOutcome(state:next,text:added ? "记下一杯水。":"这一杯已记过。",cards:[])
        }
        let tomorrow=text.contains("明天")
        let day=calendar.date(byAdding:.day,value:tomorrow ? 1:0,to:calendar.startOfDay(for:now)) ?? now
        let prefix=tomorrow ? "明天":"今天"
        if ["今天的习惯怎么样","回顾今天的习惯","我今天的工作节奏","今天什么时候歇一会儿"].contains(text.trimmingCharacters(in:.punctuationCharacters)) {
            var facts:[String]=[]
            if context.deskMinutes>0 {facts.append("在桌约"+String(context.deskMinutes)+"分钟")}
            if let active=context.activeInputMinutes {facts.append("键鼠活跃约"+String(active)+"分钟")}
            if let estimate=context.attention, estimate.focusMinutes>0 {
                facts.append("自动专注\(estimate.focusMinutes)分钟")
            } else if context.focusMinutes>0 {facts.append("专注"+String(context.focusMinutes)+"分钟")}
            if let estimate=context.attention,estimate.bursts>0 {facts.append("频繁切换\(estimate.bursts)段")}
            if context.breaks>0 {facts.append("记录休息"+String(context.breaks)+"次")}
            if let n=context.habitCounts["water"],n>0 {facts.append("喝水"+String(n)+"杯")}
            var note=facts.isEmpty ? "今天还没有工作或习惯记录。" : "今天"+facts.joined(separator:"，")+"。"
            if state.autonomy.enableHabitCoaching,state.autonomy.coachingDimensions.contains(.body),
               (state.autonomy.sprintMuteUntil ?? .distantPast)<=now {
                let agenda=DayAgenda(on:now,state:state,context:context,calendar:calendar)
                if let slot=agenda.openings(minutes:5,after:now,state:state,context:context,domain:.body).first {
                    note+=" "+agenda.time(slot.start)+"–"+agenda.time(slot.end)+"有空，可以起身走一走。"
                }
            }
            return AgentOutcome(state:state,text:note,cards:[],localOnly:true)
        }
        let overview=["今天先做什么","接下来做什么","我现在先做什么","明天先做什么","今天的重点","今日日程","今天日程","我今天有什么安排","今天有哪些冲突","明天有哪些冲突","我明天有什么安排",
                      "我接下来做什么","我现在该做什么","我接下来干什么","接下来干嘛","下一步做什么","今天做什么","今天有什么安排","明天有什么安排","明天日程","我接下来该干嘛","现在该干什么","下一件事是什么"]
        if overview.contains(text.trimmingCharacters(in:.punctuationCharacters)) {
            let agenda=DayAgenda(on:day,state:state,context:context,calendar:calendar)
            var lines:[String]=[]
            if let clash=agenda.conflict(after:max(day,now)) {
                lines.append(agenda.time(max(clash.0.start,clash.1.start))+"有冲突，"+clash.0.title+"和"+clash.1.title+"重叠。")
            }
            if let next=agenda.next(at:max(day,now)) {
                lines.append(agenda.time(next.start)+" "+next.title+"。")
            }
            if let task=agenda.priority() ?? agenda.pool.first {
                let step=task.subtasks.first(where:{!$0.isCompleted})?.title
                let heading=task.startAt==nil ? "未排期，":"重点，"
                if !(lines.last?.contains(task.title) ?? false) {lines.append(heading+task.title+"。")}
                if let step {lines.append("先"+step+"。")}
            }
            if lines.isEmpty {lines.append(prefix+"没有待处理的日程。")}
            let rows = [agenda.next(at:max(day,now))?.task,agenda.priority() ?? agenda.pool.first].compactMap{$0}
            var seen=Set<UUID>()
            return AgentOutcome(state:state,text:lines.joined(separator:"\n"),cards:rows.filter{seen.insert($0.id).inserted})
        }
        if text.range(of:#"^(?:请|帮我|看看|查一下|找一段|找个|找|我|有|今|明).*(?:空档|可用时间|空闲时段|空余时间)"#,options:.regularExpression) != nil,
           !["下周","本周","周一","周二","周三","周四","周五","周六","周日","后天","月底","安排","排入","排进","排到","添加","创建","点后","点前","点到","下个月"].contains(where:text.contains),
           text.range(of:#"\d{1,2}[:：时点月日号]"#,options:.regularExpression)==nil {
            let value=text.range(of:#"\d{1,3}(?=\s*分钟)"#,options:.regularExpression).flatMap{Int(text[$0])}
            let minutes=value ?? (text.contains("一小时") || text.contains("1小时") ? 60:30)
            let agenda=DayAgenda(on:day,state:state,context:context,calendar:calendar)
            var lower=max(now,day),upper=agenda.end
            if text.contains("下午"){lower=max(lower,day.addingTimeInterval(12*3600));upper=min(upper,day.addingTimeInterval(18*3600))}
            if text.contains("上午"){upper=min(upper,day.addingTimeInterval(12*3600))}
            if text.contains("晚上"){lower=max(lower,day.addingTimeInterval(18*3600))}
            let slots=agenda.openings(minutes:minutes,after:lower,state:state,context:context,domain:.research).filter{$0.end<=upper}
            let times=slots.map{agenda.time($0.start)+"–"+agenda.time($0.end)}.joined(separator:"、")
            let scope=context.calendarRange.map{$0.start<=agenda.day && $0.end>=agenda.end}==true ? "":"（按小鲸计划）"
            return AgentOutcome(state:state,text:times.isEmpty ? prefix+"未找到"+String(minutes)+"分钟的连续空档"+scope+"。" :
                                    prefix+"可选 "+times+scope+"。",cards:[])
        }
        return nil
    }

    private static func referenceFollowup(_ text:String,state:PlanState,history:[DeskMessage],now:Date,calendar:Calendar)throws->AgentOutcome? {
        guard !forbidsWrites(text),["第一条","第二条","第三条","第1条","第2条","第3条","这条","这些资料","这些来源","刚才的资料","刚才的来源","全部来源"].contains(where:text.contains),
              ["收藏","保存","阅读待办","阅读清单","加入待办"].contains(where:text.contains),
              !["明天","后天","点","分钟","小时","下周"].contains(where:text.contains),
              let refs=history.reversed().compactMap({$0.role=="assistant" ? $0.references:nil}).first(where:{!$0.isEmpty}) else{return nil}
        let selected=selectedReferences(refs,in:text,defaultFirst:false)
        guard !selected.isEmpty else{return AgentOutcome(state:state,text:"请选择这次结果中的第 1 至 "+String(refs.count)+" 条。",cards:[])}
        let reading=["待办","阅读清单"].contains(where:text.contains),save=["收藏","保存"].contains(where:text.contains)
        return try collect(selected,save:save,reading:reading,state:state,now:now,calendar:calendar)
    }

    static func selectedReferences(_ refs:[AgentReference],in text:String,defaultFirst:Bool)->[AgentReference] {
        if ["全部","这些","都"].contains(where:text.contains) {return Array(refs.prefix(5))}
        let labels=[["第一条","第1条"],["第二条","第2条"],["第三条","第3条"],["第四条","第4条"],["第五条","第5条"]]
        let index=labels.firstIndex(where:{$0.contains(where:text.contains)}) ?? (refs.count==1 || defaultFirst ? 0:-1)
        return refs.indices.contains(index) ? [refs[index]]:[]
    }
    static func collect(_ refs:[AgentReference],save:Bool,reading:Bool,state:PlanState,now:Date,calendar:Calendar)throws->AgentOutcome {
        var next=state,cards:[PlannedItem]=[]
        for ref in refs {
            if save {_=try ReferenceShelf.save(ref,summary:ref.summary ?? "",origin:"联网资料",at:now,calendar:calendar,state:&next)}
            if reading {cards.append(try ReferenceShelf.reading(ref,summary:ref.summary ?? "",state:&next,calendar:calendar))}
        }
        let whereTo=cards.allSatisfy{$0.startAt==nil} ? "阅读事项在未排期清单。":"阅读事项已在计划里。"
        let message=(save ? "资料已收藏。":"")+(reading ? whereTo:"")
        return AgentOutcome(state:next,text:message,cards:cards,references:refs)
    }
}
