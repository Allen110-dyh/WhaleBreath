import Foundation

extension AgendaDialogue {
    func create(_ speech:AgendaSpeech,inherit:Date?=nil)throws->AgentOutcome? {
        let raw=speech.original,s=speech.text
        guard !s.isEmpty,!speech.readOnly,!speech.withdrawn,!WorkspaceIntents.forbidsWrites(raw),
              !s.agendaHas(#"空档|什么时候|几条|几点|应该|取消|删|关掉|别|没完成|还没|写完了吗|安排得|未排期|找时间|工作时长|下次|已经|刚才|推迟|提前到|改为|改期|改到|改成|调整|挪到|移动|之前|改一下时间|不是凌晨|提醒过|凌晨.*不可能|一共.*任务|之后再|改时间|原来的|怎么|如何|请问|定时任务|笔记|收藏|查一下|我的计划|喝水目标|规划|刚刚|(?<!不)为什么|会怎么样|冲突|时区|搜索|帮我查|用什么|重要吗|建议|或者|挪一下|待办[：:]|发邮件给我|活动时间线|早晚报|倒计时"#) else{return nil}
        let reminder=raw.agendaHas("提醒我|提醒一下|记得叫我|叫我|通知我|到点提醒|设个提醒|加个提醒|设一个提醒")
        let verb=raw.agendaHas("安排|记一下|记个|添加|新建|记下|加一个|加个|建一个|建个|加一条|添个|加条|排个|定个|排一下|给我记|记到|我想要|我要")
        if !reminder && s.agendaHas("看看|查看|还有|有哪些|清单|待办[，,、]|[，,、].*[，,、].*待办") {return nil}
        let timeCue=s.agendaHas("[0-9零〇一二两三四五六七八九十][点时:]|小时后|分钟后|全天|每周|每天|工作日|每月|上午|下午|明早|明晚|早上|晚上")
        guard (verb || reminder || timeCue) && (timeCue || reminder || s.agendaHas("待办|日程|任务")) else{return nil}
        if raw.agendaHas("时间不定|这周|本周|下周|月底|明年") && !timeCue {return nil}
        if s.agendaHas(#"还[有要]|顺便|以及|另外|还有|并且|带上|记得带|讲讲|告诉我"#) {return nil}
        if s.agendaHas(#"三点的时候|[0-9一二三四五六七八九十]点"#) && s.agendaHas("不是|不可能|不要再建") && !s.agendaHas("不对|说错") {return nil}

        var source=s
        var advance:Int?
        if let g=s.agendaMatch("[,，]?提前("+AgendaSpeech.duration+")(?:提醒我|叫我|提醒)$"),
           let n=DeskLanguage().duration(g[1]),n<=1440 {
            source=String(s.dropLast(g[0].count));advance=n
        }
        // Leave free-form itineraries to the existing sequential parser.
        let count=ReminderTiming.clock.numberOfMatches(in:source,range:NSRange(source.startIndex...,in:source))
        if count>1 && !source.agendaHas(#"到|至|[~—–-]|不对|说错了|改口|应该是|我是说|还是"#) {return nil}
        var (slot,title)=try AgendaTime.parse(source,now:now,cal:calendar,allowRepeat:true)
        if slot.day==nil,let inherit {
            slot.day=calendar.startOfDay(for:inherit)
            if slot.period==nil,calendar.component(.hour,from:inherit)>=12 {slot.period="下午"}
        }
        let unscheduled=source.agendaHas("待办|任务") && !slot.specified
        if slot.rule != nil && slot.time==nil && !reminder && !verb {return nil}
        if !slot.specified && !unscheduled && !reminder {return nil}
        let lead=#"^(?:(?:我|要|得|就|然后|还有|请|帮我|给我|提醒一下我|提醒我|提醒一下|叫我|通知我|到点提醒|设一个|设个|新建|添加|安排一下|安排|排一下|加一个|加个|加条|加一条|建一个|建个|记一下|记下|记个|记得|定个|排个|设定|日程|待办事项|待办|任务|事件|提醒|在|从|一个|一条|个|是|的|来个|开始|有一个|有个|有一场|有|[,，:：\s])+)"#
        title=title.agendaDrop(lead).agendaDrop(#"(?:的?时候|的时候提醒我|这件事|这个事|那个事|提醒我一下|记一下|帮我记得|给我记上|安排一下|帮我安排|一下就好|从|在|的|[,，])+$"#).agendaTrim
        if title.agendaHas(#"^(?:的时候|哪里|多少|什么|干什么|干啥|有没有|要不要|是吗|还|哪一|的安排|有空|对不对|时间|那|它|会不会|未完成|今天|明天|运动了)"#) {return nil}
        if !verb && !reminder && !slot.hasTime {return nil}
        if !verb && !reminder && !title.agendaHas(#"^(?:去|买|开|写|整理|做|健身|跑|查|接|打|交|拿|改|上课|组会|看|复习|阅读|取|洗|吃|记录|备份|约|实验|练|喝|运动|见|提交|参加|演示|讨论|准备|学习|出发|出门|校对|见面|约会|上班|工作|开会|论文|上机|拍|复诊|回|午饭|晚饭|汇报|答辩|发|培训)"#) {return nil}
        if !slot.specified && (title.contains("、") || title.contains("，") || title.contains(",")) {return nil}
        if title.contains("，") || title.contains(",") {return nil}
        if title.isEmpty && !reminder && !verb {return nil}
        if title.count>94 || title.contains("点钟") {return nil}
        if !slot.hasTime && !unscheduled {
            var ticket=AgendaTicket(action:.create,slot:.time,at:now,target:slot,argument:title,amount:advance ?? 0,reminder:reminder)
            if title.isEmpty {ticket.slot = .title}
            return read(title.isEmpty ? "要记什么事？":"「"+title+"」定在几点？",ticket:ticket)
        }
        let ticket=AgendaTicket(action:.create,slot:.title,at:now,target:slot,argument:title,amount:advance ?? 0,reminder:reminder)
        return try add(ticket)
    }

    func add(_ ticket:AgendaTicket)throws->AgentOutcome {
        var title=ticket.argument.agendaTrim
        if title.isEmpty {
            var pending=ticket;pending.slot = .title
            return read("要提醒你做什么？",ticket:pending)
        }
        if ticket.reminder {
            title=title.agendaDrop(#"^去(?=洗|写|改|做|交|收|取|买|喝|吃|查|读|看|打扫|整理|运动|跑步)"#)
        }
        let interval=try ticket.target.interval(now:now,calendar:calendar)
        if interval==nil && (ticket.reminder || ticket.target.specified) {
            var pending=ticket;pending.slot = .time
            return read("「"+title+"」具体几点开始？",ticket:pending)
        }
        let start=interval?.0
        let same=state.items.filter{!$0.isCompleted && $0.purpose==nil && ReminderTiming.key($0.title)==ReminderTiming.key(title)}
        if let existing=same.first(where:{$0.startAt==start && $0.repeatRule==ticket.target.rule}) {
            return read("「"+existing.title+"」已经在计划里，没有重复添加。",[existing])
        }
        var next=state
        let rule=ticket.target.rule
        let blank=same.filter{$0.startAt==nil && $0.repeatRule==nil}
        if start != nil,rule==nil,!blank.isEmpty && !ticket.target.allDay {
            return try commit(AgendaTicket(action:.move,at:now,target:ticket.target,argument:ticket.amount>0 ? String(ticket.amount):""),
                              rows:blank)
        }
        var reminder=ReminderPolicy()
        reminder.triggerOffsetMinutes = -ticket.amount
        reminder.isEnabled=start != nil && !ticket.target.allDay
        let kind:PlannedItem.Kind = rule != nil ? .routine:start==nil ? .task:ticket.reminder ? .reminder:.event
        let block=AgentTimeBlock(title:title,startAt:start,endAt:interval?.1,kind:kind,
                                 isAllDay:ticket.target.allDay,reminder:reminder,repeatRule:rule)
        let row=try AgentPlanning.make([block],state:state,calendar:calendar)[0]
        next.items.append(row)
        let when=row.startAt.map{ticket.target.allDay ? LocalClock.day($0,calendar)+"全天":ReminderTiming.relativeTime($0,now:now,calendar:calendar)}
        var text=when.map{$0+"，"+title+"。"} ?? "已将「"+title+"」加入待办。"
        if rule != nil {text="重复日程已添加，首次在"+text}
        if let start,QuietHours.contains(start.timeIntervalSince1970,calendar:calendar) {text+="静音时段只显示文字。"}
        return AgentOutcome(state:next,text:text,cards:[row])
    }

    func query(_ speech:AgendaSpeech)throws->AgentOutcome? {
        let raw=speech.original,s=speech.text
        if s.agendaHas(#"有空|没空|空闲|空余|空档|可用时间|腾出|空着|什么时候空|哪段时间空"#),
           !s.agendaHas("加到|挪到|排到|排进|帮我排|改到|提醒|设定|安排到|空档里|规划|放到|调整|留个|留出|挪出|帮我约|直接安排|之前|之后|后面|点后|点前|明天.*后天") {
            return try openings(s)
        }
        if raw.agendaHas(#"改期|挪到|是不是可以|删|取消|帮我把|先别|有没有冲突|是否合适|要不要|适合|如果|改成|改到|规划|排进|排到|提醒我|倒数|纪念日|喝水几|订阅|安排一个|习惯|明天先做什么|今天先做什么|今天的重点|怎么排|怎么安排|先做哪|用了多久|多少分钟|使用时间|科研多久|多久时间|工作状态|切换|空档|空闲|有空"#) {return nil}
        let lookup=raw.agendaHas(#"有什么|有啥|有哪些|还剩|还有啥|还有什么|还要做|做什么|做啥|干嘛|干啥|排了|忙什么|查一下|查查|看下|看看|列出|列一下|告诉我|说说|过一遍|给我看|日程表|安排表|几点|啥时候|什么时候|都有什么|还有哪|有几个|有几项|有几场|有没有|完成了哪些|做完了哪些"#)
        let dated=s.agendaHas(AgendaTime.dayPattern+"|本周|下周|这周|昨天|今天|今晚|上午|下午|晚上|明早")
        let schedule=s.agendaHas("日程|安排|计划|待办|任务|提醒|开会|组会|上课|会议|行程|活动|做啥|干嘛|干啥|要做|排了")
        if !lookup && !s.agendaHas(#"^(?:我)?(?:今天|明天|后天|周[一二三四五六日天]|下周|本周|这周)(?:的)?(?:日程|行程|计划|安排|待办|任务)$"#) {return nil}
        if !schedule && !dated && !s.agendaHas("几点|什么时候|啥时候") {return nil}
        if s.agendaHas("待办") && !dated && !s.agendaHas("几点|什么时候|啥时候") {return nil}
        let (filters,other)=try AgendaTime.parse(s,now:now,cal:calendar)
        let rangeStart:Date,days:Int
        if let day=filters.day {rangeStart=day;days=1}
        else if s.agendaHas("本周|这周|下周") {
            let weekday=(calendar.component(.weekday,from:today)+5)%7
            rangeStart=calendar.date(byAdding:.day,value:(s.contains("下周") ? 7:0)-weekday,to:today) ?? today
            days=7
        } else if s.contains("昨天") {rangeStart=calendar.date(byAdding:.day,value:-1,to:today) ?? today;days=1}
        else {rangeStart=today;days=s.agendaHas("几点|什么时候|啥时候|哪天") ? 30:1}
        guard let end=calendar.date(byAdding:.day,value:days,to:rangeStart) else{return nil}
        let key=other.agendaDrop(#"给我|查一下|看一下|看看|查查|能不能|看下|还有|还剩|有多少|有几个|有几项|几场|已完成|没完成|未完成|有没有|完成了哪些|做完了哪些|我|待办|任务|有些|都|哪些|什么时候|几点(?:开始|结束|钟)?|排了|些什么|的安排|日程表|日程|安排|行程|的计划|计划|那条|那个|这条|定在|啥时候|是什么|是|提醒|的|吗|呀|呢|昨天|本周|下周|这周|什么|还有啥|有啥|活动|有|[，,。]"#).agendaTrim
        let names=state.items.filter{row in
            let name=ReminderTiming.key(row.title)
            return row.purpose==nil && name.count>=2 && (key.contains(name) || (key.count>=2 && name.contains(key)))
        }
        if !dated && !schedule && names.isEmpty {return nil}
        let pending=s.agendaHas(#"未完成|没完成|待办|还剩|还有|还要做"#)
        let completed=s.agendaHas(#"已完成|完成了哪些|做完了哪些"#)
        let ids=Set(names.map(\.id))
        let specific = !ids.isEmpty || s.agendaHas("组会|开会|上课|会议|跑步|健身")
        var rows=[PlannedItem]()
        for item in state.items where item.purpose==nil && (!specific || ids.contains(item.id) || s.contains(item.title)) {
            let span=item.duration
            let starts=item.starts(between:rangeStart.addingTimeInterval(-min(span,86400)),and:end,calendar:calendar)
            for start in starts where start>=rangeStart || start.addingTimeInterval(span)>rangeStart {
                if let period=filters.period,!Self.matches(period,at:start,calendar:calendar) {continue}
                if let time=filters.time,let exact=ReminderTiming.changeClock((filters.period ?? "")+time,base:start,now:today,calendar:calendar,atEnd:true),
                   LocalClock.minute(exact.date,calendar) != LocalClock.minute(start,calendar) {continue}
                let done=item.done(on:start,calendar:calendar)
                if completed != done {continue}
                if pending && start.addingTimeInterval(max(60,span))<now {continue}
                var card=item
                card.startAt=start
                if card.endAt != nil {card.endAt=start.addingTimeInterval(span)}
                rows.append(card)
                if days>7 {break}
            }
        }
        rows.sort{($0.startAt ?? .distantFuture,$0.title)<($1.startAt ?? .distantFuture,$1.title)}
        var lines=[String]()
        if !specific && !completed && names.isEmpty {
            for event in context.calendarItems where event.overlaps(rangeStart,end) {
                guard let start=event.start,filters.period.map({Self.matches($0,at:start,calendar:calendar)}) ?? true else{continue}
                if !state.items.contains(where:{$0.calendarEventID==event.id}) {lines.append("日历 · "+PlanClock.stamp(start,calendar:calendar)+" "+event.title)}
            }
        }
        let cards=Array(rows.prefix(12))
        let anchor=s.agendaMatch(AgendaTime.dayPattern+"|昨天|本周|下周|这周")?.first ?? "今天"
        let browse=AgendaTicket(action:.browse,slot:.browse,at:now,target:filters,argument:anchor)
        let count=rows.count+lines.count
        let requested=DateInterval(start:rangeStart,end:end)
        if count==0 {
            var result=read("这段时间没有找到符合条件的安排。",ticket:browse)
            if !completed && !specific {result.calendarWindow=requested}
            return result
        }
        let sample=cards.prefix(3).map{card in
            let time=card.startAt.map{ReminderTiming.relativeTime($0,now:now,calendar:calendar)} ?? ""
            return time+" "+card.title
        }
        var result=read((["找到 \(count) 项。"]+sample+lines.prefix(3)).joined(separator:"\n"),cards,ticket:browse)
        result.localOnly = !lines.isEmpty
        if !completed && !specific {result.calendarWindow=requested}
        return result
    }

    private func openings(_ s:String)throws->AgentOutcome? {
        let units=s.agendaMatch(AgendaSpeech.duration)?.first
        let length=units.flatMap{DeskLanguage().duration($0)} ?? 30
        guard (5...480).contains(length) else{return read("可以查 5 分钟到 8 小时的空档。")}
        let (filter,_)=try AgendaTime.parse(s,now:now,cal:calendar)
        let day=filter.day ?? today
        if filter.day==nil && s.agendaHas("上周|下周|本周|这周|周末|昨天") {return nil}
        let grid=DayAgenda(on:day,state:state,context:context,calendar:calendar)
        var start=max(day,now),stop=grid.end
        func at(_ h:Int)->Date{calendar.date(bySettingHour:h,minute:0,second:0,of:day) ?? day}
        switch filter.period {
        case "早上","清晨","上午":stop=at(12)
        case "中午":start=max(start,at(11));stop=at(14)
        case "下午","午后":start=max(start,at(12));stop=at(18)
        case "晚上","傍晚","今晚","明晚":start=max(start,at(18))
        default:break
        }
        var minutes=length
        let exact=try filter.interval(now:now,calendar:calendar)
        if let exact {
            start=max(start,exact.0)
            if let end=exact.1 {minutes=max(1,Int(end.timeIntervalSince(exact.0)/60))}
            stop=min(stop,exact.0.addingTimeInterval(Double(minutes*60)))
        }
        let slots=grid.openings(minutes:minutes,after:start,state:state,context:context,domain:.research)
            .filter{$0.end<=stop}
        let label=calendar.isDate(day,inSameDayAs:today) ? "今天":LocalClock.day(day,calendar)
        let scope=context.calendarRange.map{$0.start<=day && $0.end>=grid.end}==true ? "":"（按小鲸计划）"
        let times=slots.map{grid.time($0.start)+"–"+grid.time($0.end)}.joined(separator:"、")
        let message=slots.isEmpty ? "未找到 \(minutes) 分钟的连续空档":"可选 "+times
        let anchor=s.agendaMatch(AgendaTime.dayPattern)?.first ?? "今天"
        var result=read(label+message+scope+"。",ticket:AgendaTicket(action:.browse,slot:.browse,at:now,target:filter,argument:anchor,amount:minutes))
        result.calendarWindow=DateInterval(start:day,end:grid.end)
        result.localOnly=true
        return result
    }
}
