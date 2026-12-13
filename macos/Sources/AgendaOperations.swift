import Foundation

extension AgendaDialogue {
    func edit(_ speech:AgendaSpeech)throws->AgentOutcome? {
        let text=speech.text
        guard !text.isEmpty,text.count<=190,!text.agendaHas(#"批量安排|先帮我规划|另一条提醒|再建|另建|再添加|新建一条|查看|查一下|怎么|如何|为什么|提醒我(?:取消|删除|去删|改动)"#) else{return nil}
        func apply(_ op:AgendaTicket.Verb,_ subject:String,_ argument:String="",amount:Int=0,series:Bool=false)throws->AgentOutcome {
            let ticket=AgendaTicket(action:op,at:now,argument:argument,amount:amount,series:series)
            return try choose(ticket,subject:subject)
        }
        if let g=text.agendaMatch(#"^(.*?)(?:的)?(?:把)?(?:名字|名称|标题|改名|重命名|更名|改名为|重命名为)(?:改成|换成|改为|叫做|改叫|为|成|叫|一下)?[，,：:]?(.+)$"#),
           text.agendaHas("改名|重命名|更名|(?:名字|名称|标题)(?:改成|换成|改为|叫)") {
            return try apply(.rename,g[1],g[2].agendaDrop(#"^(?:为|成)"#).agendaTrim)
        }
        if let g=text.agendaMatch(#"^(.*?)(?:加个备注|加个说明|备注一下|备注改成|备注写上|补充备注|备注为|备注说|加个地点)[,，：:]?(.+)$"#) {
            return try apply(.note,g[1],g[2])
        }
        if let g=text.agendaMatch("^(.*?)(?:时长|持续时间|时间|长度|总共|一共|持续|预留)(?:改成|改为|调到|设为|设成|延长到|缩短到|留|开|用)?("+AgendaSpeech.duration+")$") {
            guard let amount=DeskLanguage().duration(g[2]) else{return nil}
            return try apply(.length,g[1],amount:amount)
        }
        if let g=text.agendaMatch("^(.*?)提前(?:个)?("+AgendaSpeech.duration+")(?:再)?(?:提醒我|提醒|叫我|通知我)(.*)$"),
           !g[1].agendaHas(#"明天|后天|今天|[点:]|每[日周天]"#),!g[3].agendaHas(#"明天|今天|点|:"#),
           let n=DeskLanguage().duration(g[2]) {
            return try apply(.offset,g[1]+g[3],amount:n)
        }
        if let g=text.agendaMatch(#"^(.*?)(?:先别|别|不用|不要|不再)提醒(?:我)?(?:了)?(?:[,，]?日程留着)?$"#),!g[1].isEmpty {
            return try apply(.mute,g[1])
        }
        if let g=text.agendaMatch(#"^(.*?)(取消|关掉|关闭|停掉|去掉|打开|恢复|开启)(?:一下)?(.*?)(?:的)?提醒$"#) {
            let name=g[1]+g[3]
            if !name.isEmpty || !shown.isEmpty {return try apply(["打开","恢复","开启"].contains(g[2]) ? .enable:.mute,name)}
        }
        if let g=text.agendaMatch(#"^(.*?)(?:的)?提醒(?:给我|帮我|先)?(关掉|关闭|取消|停掉|打开|恢复|开启)$"#) {
            return try apply(["打开","恢复","开启"].contains(g[2]) ? .enable:.mute,g[1])
        }
        if let g=text.agendaMatch(#"^(.*?)(?:放回未排期|移回未排期|先不排期|暂不排期|取消排期|先不定时间|时间先去掉)$"#) {
            return try apply(.unplan,g[1])
        }
        if let g=text.agendaMatch(#"^(?:恢复|重新打开)(.+?)(?:为未完成|到待办|成未完成)$"#) {return try apply(.reopen,g[1])}
        if let g=text.agendaMatch(#"^(.*?)(?:标记为未完成|标为未完成|撤销完成|恢复待办|重新打开)$"#) {return try apply(.reopen,g[1])}
        if let g=text.agendaMatch(#"^(.*?)(?:取消星标|取消置顶|去掉星标|标为普通)$"#) {return try apply(.unstar,g[1])}
        if let g=text.agendaMatch(#"^(.*?)(?:标星|加星|加个星|置顶|标为重点|设成重要)(.*)$"#) {
            return try apply(.star,g[1]+g[2])
        }
        if let g=text.agendaMatch(#"^(.*?)(?:标记成|标记为|标为|勾选为|标成|设为|设成|划为|标个|勾成)(?:已)?完成$"#) {
            return try apply(.complete,g[1])
        }
        if let g=text.agendaMatch(#"^(?:完成|勾掉|划掉)(?:一下)?(第.+|刚才.+|这条|这个|它)$"#) {return try apply(.complete,g[1])}
        if let g=text.agendaMatch(#"^(.*?)(?:已(?:经)?)?(?:做完|完成|搞定|办完|弄完|写完|结束了|做完了|已完成)(?:了|啦)?$"#),
           !g[1].isEmpty,!g[1].agendaHas(#"并没|还没|没有|未|不|要|打算|计划|准备|今天内|之前|提醒我"#),
           !text.agendaHas(#"开会完成|定时任务|课题进展|我的研究"#) {
            let hit=try choose(AgendaTicket(action:.complete,at:now),subject:g[1])
            if hit.state != state || !hit.cards.isEmpty || g[1].agendaHas("第|这个|刚才|那个|这项|那条") {return hit}
        }
        if !text.agendaHas(#"提醒我|喝水提醒|早晚|订阅|语音|模型|密钥|个性化|文件|文件夹|资料库|录音|文档|所有数据|记忆|清空记录|毕业|倒数|课题|笔记|记录|收藏|定时播报|主题|通知权限|提前.{0,6}提醒"#),
           let g=text.agendaMatch(#"^(.*?)(删除|删掉|移除|删一下|删了|去掉|取消掉|取消|撤掉|撤下|删)(.*)$"#) {
            let raw=(g[1]+g[3]).agendaDrop(#"[,，]?(?:别的|其余|其他)(?:的)?(?:不变|照旧|照常|保留|别动|不动)$"#)
                .agendaDrop(#"^(?:掉|了|一下|一条|一个|一次|日程里|日程中的)"#)
            let series=raw.agendaHas(#"整个系列|所有重复|以后每|每周|每天|每个月|全部场次"#)
            let name=raw.agendaDrop(#"整个系列|所有重复的?|全部场次|以后每|每周[一二三四五六日天]?|每天|每个月"#)
            if (!speech.question || speech.requested) && !name.agendaHas("是不是|了没|可不可以不|不需要|不要") {
                return try apply(.remove,name,series:series)
            }
        }
        if let g=text.agendaMatch("^(.*?)(再)?(往后推|往后挪|往后延|往前挪|往前提|往前移|往后移|向后推|向后挪|晚|推后|延后|延迟|推迟|提前)(?:了|个|上)?("+AgendaSpeech.duration+")(?:开始|再开始|就好)?$"),
           !g[1].agendaHas("提醒我|晚上|时长|时刻|不要|不要把|先别|写完|帮我记|我想问"),
           let n=DeskLanguage().duration(g[4]) {
            return try apply(.shift,g[1],amount:g[3].contains("前") ? -n:n)
        }
        if let g=text.agendaMatch(#"^(.*?)(?:往后|推迟|往前|提前|改时间|改一下时间|改个时间|调一下时间|换个时间|改到|推到|挪到|改成|调整到|挪一下)$"#),!g[1].isEmpty {
            return try choose(AgendaTicket(action:.move,at:now),subject:g[1])
        }
        // Parse the source separately from the destination. Never create an
        // event because a move contains two clock readings.
        if let move=ScheduleMove(speech.original) ?? ScheduleMove(text) {
            if move.subject.agendaHas(#"还有|以及|和|一起|全都|另一个|所有|两个|两项|全部"#) {return nil}
            var ticket=AgendaTicket(action:.move,at:now)
            if let n=move.delta {ticket.amount=n}
            else {
                let target=move.target.agendaDrop(#"的?(?:同一时间|同一时刻|原时间|原来的时间|时间不变|这个时间|照旧)$"#)
                let (slot,tail)=try AgendaTime.parse(target,now:now,cal:calendar)
                guard tail.agendaDrop(#"^(?:左右|开始|的|就行了?|就好|可以|行|一下|我说的是)*$"#).isEmpty else{return nil}
                ticket.target=slot
            }
            let subject=move.subject.agendaDrop(#"^(?:那个|那|嗯|呃|我|现在|你|请|麻烦|帮我|给我|替我|直接|能不能|可不可以|能否|可否|可以|把|将|原来|原来的|之前的|刚才的|在|这个|那个|一下)+"#)
                .agendaDrop(#"(?:(?:这个|那个|的)?(?:运动|活动|安排|日程|计划|任务|待办|提醒|时间)|是不是|可不可以|能不能|能否|可以|给我|帮我|直接|请|一下|也|就|还是|不对|不是|的)+$"#)
            if subject.isEmpty,move.subject.contains("运动") {return try choose(ticket,subject:"运动")}
            if subject.isEmpty,shown.isEmpty,history.isEmpty,move.target.contains("天"),!move.subject.isEmpty && !move.subject.agendaHas("刚才|这个|那个|它") {return nil}
            return try choose(ticket,subject:subject)
        }
        if (speech.correction || text.agendaHas(#"^(?:就|还是|放在|换到|换成|定在|改为|定到|就定在|那就)"#)) && !shown.isEmpty {
            let v=text.agendaDrop(#"^(?:不是|还是|就|说错了|不对|我说错了|我是说|应该是|放在|放到|改为|定在|换到|换成|改成|定到|是|[,，])+"#)
            let (slot,tail)=try AgendaTime.parse(v,now:now,cal:calendar)
            if slot.specified && tail.isEmpty {return try choose(AgendaTicket(action:.move,at:now,target:slot),subject:"")}
        }
        return nil
    }

    func commit(_ action:AgendaTicket,rows:[PlannedItem])throws->AgentOutcome {
        if action.action == .create {return try add(action)}
        guard rows.count==1,let card=rows.first else {
            let sorted=rows.sorted{($0.startAt ?? .distantFuture,$0.title)<($1.startAt ?? .distantFuture,$1.title)}
            return read("找到 \(rows.count) 项。可以说「第二个」或补充原时间。",sorted,ticket:action)
        }
        guard let i=state.items.firstIndex(where:{$0.id==card.id}) else{return read("那条日程已经移除，没有改动其他事项。")}
        let original=state.items[i]
        let occurrence=action.occurrence ?? card.startAt
        guard original.purpose==nil,original.calendarEventID==nil else{return read("这项关联了系统日历或专用提醒，请到对应入口修改。",[original])}
        let timing=[AgendaTicket.Verb.move,.shift,.length,.remove,.unplan].contains(action.action)
        if timing,original.scheduling?.locked==true {return read("「"+original.title+"」已固定。请先在编辑窗口解锁。",[original])}
        if original.isCompleted && action.action != .reopen {return read("这项已经完成，未改动。",[original])}
        var live=original
        if live.repeatRule != nil,let occurrence {
            guard live.starts(between:occurrence,and:occurrence.addingTimeInterval(1),calendar:calendar).contains(occurrence) else{
                return read("这次日程已经变化，请重新查询。")
            }
            let duration=live.duration;live.startAt=occurrence
            if live.endAt != nil {live.endAt=occurrence.addingTimeInterval(duration)}
        }
        guard live==card else{return read("该日程已有新修改，未套用旧指令。请重新查看。",[original])}
        var ticket=action
        var item=original,next=state
        let name="「"+original.title+"」"
        func result(_ text:String,_ rows:[PlannedItem])->AgentOutcome {
            AgentOutcome(state:next,text:text,cards:rows,replan:![AgendaTicket.Verb.complete,.reopen].contains(action.action))
        }
        if action.action == .remove {
            if original.repeatRule != nil && !action.series {
                guard let when=action.occurrence else{
                    return read("这是重复日程。请说取消哪一天，或明确说删除整个系列。",[item])
                }
                let day=LocalClock.day(when,calendar)
                item.skippedDays=(item.skippedDays ?? []).union([day])
                if let delayed=item.snoozedOccurrence,calendar.isDate(delayed,inSameDayAs:when) {item.snoozedUntil=nil}
                next.items[i]=item
                return result("已取消 "+day+" 的"+name+"，其他日期照常。",[])
            }
            guard !state.items.contains(where:{!$0.isCompleted && $0.scheduling?.dependsOn==item.id}) else{
                return read("还有后续任务依赖"+name+"，已保留原计划。",[item])
            }
            next.items.remove(at:i)
            return result("已删除"+name+"。",[original])
        }
        if [.complete,.reopen].contains(action.action) {
            let done=action.action == .complete
            let stamp=original.repeatRule==nil ? now:action.occurrence ?? TaskBuckets.occurrence(original,on:now,calendar:calendar) ?? now
            try next.setCompletion(index:i,completed:done,at:now,occurrence:stamp,calendar:calendar)
            return result(name+(done ? "已完成。":"已恢复待办。"),[next.items[i]])
        }
        let separate=original.repeatRule != nil && !action.series && timing
        if separate {
            guard action.occurrence != nil,action.action != .unplan else {
                return read("这是重复日程。请说清要调整哪一天，其他日期会保留。",[item])
            }
            item=live
            item.id=UUID();item.repeatRule=nil;item.skippedDays=nil
            item.completionHistory=nil;item.lastCompletion=nil;item.suppressOccurrence=nil
            item.snoozedUntil=nil;item.legacyKey=nil;item.kind = original.reminder.isEnabled ? .reminder:.event
        }
        var message=""
        switch action.action {
        case .move,.shift:
            var interval:(Date,Date?)?
            if action.amount != 0,let start=item.startAt {
                let unit:Calendar.Component=action.action == .shift ? .minute:.day
                guard let moved=calendar.date(byAdding:unit,value:action.amount,to:start) else{return read("请换一个时间。")}
                interval=(moved,item.duration>0 ? moved.addingTimeInterval(item.duration):nil)
            } else {interval=try action.target.interval(now:now,calendar:calendar,previous:item)}
            guard let interval else{
                ticket.slot = .time
                return read("把"+name+"改到几点？",[item],ticket:ticket)
            }
            guard interval.0>=now || (item.isAllDay && calendar.isDate(interval.0,inSameDayAs:now)) else{return read("这个时间已经过去了，原日程保留。",[item])}
            if item.isAllDay && action.target.time != nil {return read("这是全天日程，请在编辑窗口调整。",[item])}
            item.startAt=interval.0;item.endAt=interval.1
            if original.startAt==nil {
                if item.endAt==nil {item.endAt=interval.0.addingTimeInterval(Double(item.domain.defaultMinutes(for:item.title)*60))}
                item.reminder.isEnabled=true
                if let advance=Int(action.argument) {item.reminder.triggerOffsetMinutes = -advance}
            }
            if item.startAt==live.startAt && item.endAt==live.endAt {return read(name+"已经在这个时间，没有重复安排。",[live])}
            message=name+"已改到"+ReminderTiming.relativeTime(interval.0,now:now,calendar:calendar)+"。"
        case .length:
            guard let start=item.startAt,!item.isAllDay,(1...1440).contains(action.amount) else{return read("请给出有效的定时时长。",[item])}
            item.endAt=start.addingTimeInterval(Double(action.amount*60))
            message=name+"时长已改为 \(action.amount) 分钟。"
        case .unplan:
            item.startAt=nil;item.endAt=nil;item.isAllDay=false;item.reminder.isEnabled=false;item.reminder.spokenPrompt=nil
            var policy=item.scheduling ?? TaskScheduling()
            policy.managed=false;policy.locked=true;item.scheduling=policy
            message=name+"已移回未排期。"
        case .mute,.enable,.offset:
            guard item.startAt != nil,!item.isAllDay,(0...1440).contains(action.amount) else{return read("请先确定开始时间或有效的提前分钟数。",[item])}
            item.reminder.isEnabled=action.action != .mute
            if action.action == .offset {item.reminder.triggerOffsetMinutes = -action.amount}
            message=action.action == .mute ? "已关闭"+name+"的提醒，日程保留。":action.action == .offset ? name+"会提前 \(action.amount) 分钟提醒。":"已打开"+name+"的提醒。"
        case .rename:
            item.title=try PlanClock.text(action.argument,limit:160)
            message=name+"已改名为「"+item.title+"」。"
        case .star,.unstar:
            item.starred=action.action == .star
            message=name+(item.starred ? "已标星。":"已取消标星。")
        case .note:
            let note=try PlanClock.text(action.argument,limit:1000)
            item.notes=String((item.notes.isEmpty ? note:item.notes+"\n"+note).prefix(4000))
            message="已给"+name+"补充备注。"
        default:return read("请补充要做的事。")
        }
        if timing,let start=item.startAt {
            if let min=item.scheduling?.notBefore,start<min {return read("新时段早于允许的开始时间，原安排保留。",[original])}
            if let due=item.scheduling?.deadline,(item.endAt ?? start)>due {return read("超过截止时间，原安排保留。",[original])}
            if let id=item.scheduling?.dependsOn,let prior=state.items.first(where:{$0.id==id}),!prior.isCompleted,(prior.endAt ?? .distantFuture)>start {return read("前置任务还没结束，原安排保留。",[original])}
            if let end=item.endAt,state.items.contains(where:{$0.scheduling?.dependsOn==item.id && !$0.isCompleted && ($0.startAt ?? .distantFuture)<end}) {return read("会与后续任务的先后顺序冲突，原安排保留。",[original])}
        }
        item.refreshReminder(after:original,calendar:calendar)
        if let start=item.startAt,item.reminder.isEnabled,item.reminder.spokenPrompt==nil {item.reminder.spokenPrompt=item.spoken(at:start,calendar:calendar)}
        if separate,let originalTime=action.occurrence {
            if let start=item.startAt,originalTime != start,
               original.starts(between:start,and:start.addingTimeInterval(1),calendar:calendar).contains(start) {
                return read("新时间与同一系列的另一次安排重合，已保留原计划。",[live])
            }
            next.items[i].skippedDays=(original.skippedDays ?? []).union([LocalClock.day(originalTime,calendar)])
            if let delayed=original.snoozedOccurrence,calendar.isDate(delayed,inSameDayAs:originalTime) {next.items[i].snoozedUntil=nil}
            next.items.append(item)
            message+="只改了这次，其他日期照常。"
        } else {next.items[i]=item}
        return result(item==original ? name+"已经是这个状态。":message,[item])
    }
}
