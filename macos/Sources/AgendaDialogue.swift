import Foundation

/// Pending questions are data, not executable snippets of assistant prose.
/// A reply fills one slot on the same turn, against the same card snapshots.
struct AgendaTicket:Codable,Equatable {
    enum Verb:String,Codable {
        case create,move,shift,remove,unplan,rename,length,offset,mute,enable,complete,reopen,star,unstar,note,browse
    }
    enum Slot:String,Codable {case choose,time,title,browse}
    var action:Verb
    var slot:Slot = .choose
    var at:Date
    var target=AgendaTime()
    var argument=""
    var amount=0
    var series=false
    var occurrence:Date?
    var reminder=false
    var includeCompleted:Bool?
}

struct AgendaDialogue {
    let state:PlanState
    let context:PlannerContext
    let history:[DeskMessage]
    let now:Date
    let calendar:Calendar

    static func current(_ history:[DeskMessage],now:Date)->DeskMessage? {
        guard let last=history.last,last.role=="assistant",!last.reversed,last.proposalID==nil,
              last.previewOnly != true,last.outlineDay==nil else{return nil}
        if let time=last.sentAt ?? history.dropLast().last?.sentAt,
           !(0...1800).contains(now.timeIntervalSince(time)) {return nil}
        return last
    }
    static func referenceContext(_ history:[DeskMessage],request:String,now:Date)->DeskMessage? {
        if let last=current(history,now:now),last.cards?.isEmpty==false{return last}
        guard request.agendaHas("刚才|上面|前面|上一|上次|第.+(?:项|条|个)") else{return nil}
        for row in history.suffix(16).reversed() {
            if row.reversed || row.proposalID != nil || row.previewOnly==true{return nil}
            if row.role=="assistant",(row.outlineDay != nil || row.projectGoalQuestion != nil ||
                row.matches?.contains(where:{$0.kind == .project || $0.kind == .knowledge})==true ||
                (row.operationID != nil && row.cards?.isEmpty != false)){return nil}
            if row.role=="user" {
                let speech=AgendaSpeech(row.text)
                if speech.withdrawn || AgendaSpeech.undo(row.text){return nil}
                if !speech.readOnly && row.text.agendaHas("安排|提醒|记下|添加|新建|改到|删除|取消|修改") &&
                    !row.text.agendaHas("刚才|上面|前面|上一|第.+(?:项|条|个)"){return nil}
                continue
            }
            if row.role=="assistant",!row.reversed,row.proposalID==nil,row.previewOnly != true,
               row.source != "localRecord" || row.agendaTicket != nil,
               let time=row.sentAt,(0...1800).contains(now.timeIntervalSince(time)),row.cards?.isEmpty==false{return row}
        }
        return nil
    }
    var previous:DeskMessage? {Self.current(history,now:now)}
    var shown:[PlannedItem] {previous?.cards ?? []}
    var today:Date {calendar.startOfDay(for:now)}
    func read(_ text:String,_ rows:[PlannedItem]=[],ticket:AgendaTicket?=nil)->AgentOutcome {
        AgentOutcome(state:state,text:text,cards:rows,agendaTicket:ticket)
    }

    func evaluate(_ raw:String)throws->AgentOutcome? {
        guard !raw.isEmpty,raw.count<=600 else{return nil}
        let speech=AgendaSpeech(raw)
        if AgentRequestScope.hasScopedChange(raw){return nil}
        if speech.withdrawn || (previous?.agendaTicket != nil && speech.text.agendaHas(#"^(?:不用|不弄|取消|算|放弃|先这样|不改|不要|都不要|都不选)$"#)) {
            return read("好的，这次没有改动日程。")
        }
        if let answer=try resume(speech) {return answer}
        if !speech.readOnly && ["刚才的提醒取消","取消刚才的提醒","关闭刚才的提醒","取消上一个提醒"].contains(speech.text) {
            return try choose(AgendaTicket(action:.mute,at:now),subject:"刚才")
        }
        if let answer=try query(speech) {return answer}
        if raw.agendaHas(#"倒数日|纪念日|闹钟|早报|晚报|睡前计划|每日资讯|定时播报|备忘录|新闻采集|录音快捷键|科研档案|记录习惯|语音停顿|优先级为"#) {return nil}
        let mute=speech.text.agendaHas(#"(?:先别|别|不用|不要|不再)提醒(?:我)?(?:了)?(?:[,，]?日程留着)?$"#)
        if speech.readOnly && !mute {
            if raw.agendaHas(#"删|取消|挪|改到|移动|延后|推迟|提醒我|标为|新增|加个|加一个|帮我安排"#),
               (speech.text.agendaHas(AgendaSpeech.denial) || raw.agendaHas(#"别把|不要|不想|先不|先别|不需要|不必|别动|不用|别删|勿删|算了"#)) {
                return read("保留原计划，没有执行这次操作。")
            }
            return nil
        }
        // Complex sets need semantic extraction and the same bounded model tool,
        // rather than an ambiguous single-item matcher consuming the request.
        if PlanCancellation.plural(raw){return nil}
        if PlanCancellation.instruction(raw) != nil,raw.agendaHas("已完成|完成记录"){return nil}
        if let batch=try batch(speech) {return batch}
        if let edit=try edit(speech) {return edit}
        return try create(speech)
    }

    /// Only unambiguous clause boundaries split an instruction. The next
    /// clause may inherit a day or refer to the last result in this batch.
    private func batch(_ speech:AgendaSpeech)throws->AgentOutcome? {
        let s=speech.text
        guard !s.agendaHas(#"不对|说错|改口|改一下时间|重复了|再说一遍|并且|倒数|课题|新闻"#) else{return nil}
        let boundary=#"[,，;；。]\s*(?:然后|还有|接着|另外|再|以及|顺便)?\s*(?=(?:再)?(?:把|删掉|删除|取消|添加|今天|明天|后天|明早|明晚|周[一二三四五六日天]|下周|上午|下午|晚上|中午|早上|[0-9一二三四五六七八九十]{1,2}[:点]))|(?:然后|接着|再就是)(?=把|明天|后天|上午|下午|晚上|早上|[0-9一二三四五六七八九十]{1,2}[:点])"#
        var parts=s.replacingOccurrences(of:boundary,with:"\n",options:.regularExpression)
            .split(separator:"\n").map{String($0).agendaTrim}.filter{!$0.isEmpty}
        // A pause after the introductory verb is not an extra appointment.
        if parts.count>1,parts[0].agendaHas(#"^(?:记一下|记下|安排|帮我安排|排一下|提醒我|加个日程|加个提醒|添加日程|加个待办|帮我记一下|帮我记下|请帮我记下|帮我|加一下|添加)$"#) {
            let verb=parts.removeFirst()
            parts[0]=verb+parts[0]
        }
        guard parts.count>=2,parts.count<=10 else{return nil}
        var next=state,previous=history,cards:[PlannedItem]=[],lines=[String]()
        var cursor:Date?,replan=false
        for (index,line) in parts.enumerated() {
            let turn=AgendaDialogue(state:next,context:context,history:previous,now:now,calendar:calendar)
            let piece=AgendaSpeech(line)
            let edited=try turn.edit(piece)
            let result:AgentOutcome?
            if let edited {result=edited}
            else {result=try turn.create(piece,inherit:cursor)}
            guard let outcome=result,outcome.agendaTicket==nil,!outcome.cards.isEmpty,outcome.state != next else{
                if index==0 && result==nil {return nil}
                return read("第 \(index+1) 项还不明确，整批未写入。"+(result?.text ?? "请补充事项和时间。"))
            }
            if let start=outcome.cards.first?.startAt,let last=cards.last,let left=last.startAt,
               let right=last.endAt,edited==nil,start>left,start<right {
                return read("「"+last.title+"」和「"+outcome.cards[0].title+"」时间重叠，整批未写入。")
            }
            next=outcome.state;cards+=outcome.cards;replan = replan || outcome.replan
            cursor=outcome.cards.last?.startAt ?? cursor
            previous=[DeskMessage(role:"assistant",source:"",text:"",cards:outcome.cards,sentAt:now)]
            lines.append(outcome.text)
        }
        return AgentOutcome(state:next,text:lines.joined(separator:"\n"),cards:cards,replan:replan)
    }

    func resume(_ speech:AgendaSpeech)throws->AgentOutcome? {
        guard let pending=previous?.agendaTicket,!speech.withdrawn,
              (0...1800).contains(now.timeIntervalSince(pending.at)) else{return nil}
        if pending.slot == .browse {
            let word=speech.text.agendaDrop(#"^(?:再看|还有|那|换成|看看|再查查|再查|你看|就|是|选|说说)+"#).agendaTrim
            if let n=ordinalIndex(word),shown.indices.contains(n) {
                let row=shown[n]
                guard state.items.contains(where:{$0.id==row.id}) else{return read("这项已经移除，请重新查一下。")}
                let time=row.startAt.map{ReminderTiming.relativeTime($0,now:now,calendar:calendar)} ?? "未排期"
                return read(time+"，"+row.title+"。",[row])
            }
            if word.agendaHas("^(?:\(AgendaTime.dayPattern)|昨天|下周|本周|这周)?"+AgendaTime.periodPattern+"?的?$"),word.count>=2 {
                let (part,_)=try AgendaTime.parse(word,now:now,cal:calendar)
                let prefix=(part.day==nil && !word.agendaHas("昨天|下周|本周|这周")) ? pending.argument:""
                let rest=pending.amount>0 ? "有空吗，想找\(pending.amount)分钟":"有什么安排"
                return try query(AgendaSpeech(prefix+word+rest))
            }
            return nil
        }
        guard !speech.readOnly else{return nil}
        if pending.slot == .choose,shown.count==1,
           ["就是这个","是这一项","对就这条","就是这条","就这项","是这个","选这个"].contains(speech.original.filter{$0.isLetter}) {
            return try commit(pending,rows:shown)
        }
        let reply=speech.text.agendaDrop(#"^(?:就|选|是|要|那就|嗯|对|改成|换成|还是|大概|定在|放在|放到|我是说|不对|不是[,，])+"#).agendaTrim
        guard !reply.isEmpty,reply.count<64 else{return nil}
        var ticket=pending
        if ticket.slot == .choose,ticket.action == .remove,PlanCancellation.allSelection(speech.original),!shown.isEmpty {
            let targets=shown.map{PlanCancellation.Target(id:$0.id,scope:$0.repeatRule==nil ? "item":ticket.series ? "series":"occurrence",day:$0.repeatRule != nil && !ticket.series ? ticket.occurrence.map{LocalClock.day($0,calendar)}:nil)}
            // Do not apply an old model-generated list to a newly edited schedule.
            guard shown.allSatisfy({card in state.items.contains(card)}) else{return read("日程已有新修改，请重新查询后删除。")}
            let (updated,affected)=try PlanCancellation.apply(targets,includeCompleted:ticket.includeCompleted==true,to:state,now:now,calendar:calendar)
            return AgentOutcome(state:updated,text:PlanCancellation.receipt(targets,items:affected),cards:affected,replan:true)
        }
        switch ticket.slot {
        case .browse:return nil
        case .choose:
            guard !reply.agendaHas(#"安排|提醒|取消|删除|改到|挪到|推迟|加个|新增|做完|帮我"#) else{return nil}
            let rows=try select(reply,from:shown,selection:true)
            guard !rows.isEmpty else{return nil}
            if rows.count==1,let only=rows.first,only.repeatRule != nil {ticket.occurrence=only.startAt}
            return try commit(ticket,rows:rows)
        case .time:
            let (slot,tail)=try AgendaTime.parse(reply,now:now,cal:calendar)
            guard slot.specified,tail.agendaDrop(#"这个时间|这个点|那会儿|差不多|左右|开始|就行|的"#).isEmpty else{return nil}
            ticket.target=ticket.target.merged(with:slot)
            return try commit(ticket,rows:shown)
        case .title:
            guard !reply.agendaHas(#"提醒我|删除|为什么|什么时候|几点|改到|计划|安排|[0-9一二三四五六七八九十]点"#) else{return nil}
            ticket.argument=reply.agendaDrop(#"^(?:叫做|叫|写成|要做的是)"#)
            return try commit(ticket,rows:shown)
        }
    }

    func choose(_ request:AgendaTicket,subject:String)throws->AgentOutcome {
        let s=subject.agendaTrim
        let words=bare(s)
        if words.agendaHas(#"^(?:所有|整个|全部|这些|这一批|全都|一切|全部的|所有的)(?:计划|任务|待办|日程|安排)?$"#) {
            return read("没有改动整张日程。请指定要操作的事项。")
        }
        if request.action == .remove && s.isEmpty {
            return read("没有删除任何内容。请说明要取消哪项日程。")
        }
        let ordinal=ordinalIndex(words)
        let byReference=ordinal != nil || words.isEmpty || reference(words)
        let pool=byReference ? shown:state.items.filter{$0.purpose==nil && (!$0.isCompleted || request.action == .reopen)}
        var rows=try select(s,from:pool,selection:byReference)
        if rows.isEmpty,byReference && shown.isEmpty && history.isEmpty && s.isEmpty && request.action == .move {
            let editable=state.items.filter(ReminderTiming.isEditable)
            if editable.count==1 {rows=editable}
        }
        guard !rows.isEmpty else {
            guard !byReference,!pool.isEmpty,(2...60).contains(words.count),!words.agendaHas("全部|所有|其他|都|不改|别|不想|算了|不要|取消|密钥") else{
                return read("还没确定你指的是哪条。说一下原事项名称或时间即可。",ticket:request)
            }
            var result=read("没找到对应的事项，原日程没有改动。",ticket:request)
            result.unresolvedSubject=s
            return result
        }
        var ticket=request
        if let only=rows.first,rows.count==1,only.repeatRule != nil {
            if s.agendaHas(AgendaTime.dayPattern) {ticket.occurrence=only.startAt}
            else if byReference {ticket.occurrence=only.startAt}
        }
        return try commit(ticket,rows:rows)
    }

    private func bare(_ raw:String)->String {
        raw.agendaTrim.agendaDrop(#"^(?:(?:给我|帮我|你帮忙|把|将|请|一下|我的|我|今天的那个|日程里的|计划中的|刚才说的|之前那个|之前的|原来的|那个|这个|这条|这项|那条|那项|那次|这次|那场|这场|就|先|再|还是|的|嗯|呃)[,，]?)*"#)
            .agendaDrop(#"(?:这个任务|那个任务|这条提醒|的提醒|的时间|这个安排|这条日程|那条日程|那个安排|那场|这场|那次|那个|这个|的|给我|帮我|先|再|也|就|已经|已|都|一下|往|了|给|给我|还|吧|呗|啦|啊|呀|呢|嘛|[，,。])+$"#).agendaTrim
    }
    private func reference(_ name:String)->Bool {
        ["它","上一个","刚才","上条","上一条","第一条那个","刚才那条","刚才那个","刚才那项","刚刚","前面那个","这个","那条","这条","这项","该项","那个","这件事","上一项","刚才的","刚才的安排","刚才的事","上面那条","同一个"].contains(name)
    }
    private func ordinalIndex(_ name:String)->Int? {
        if ["最后一项","最后一个","最后一条","最后那条","最后一场"].contains(name){return max(0,shown.count-1)}
        guard let g=name.agendaMatch(#"^(?:就|要|选)?第([一二三四五六七八九十两0-9]+)(?:个|项|条|件|场|次|个任务)?$"#),
              let i=DeskLanguage.number(g[1]) else{return nil}
        return i-1
    }

    func select(_ raw:String,from rows:[PlannedItem],selection:Bool)throws->[PlannedItem] {
        let simple=bare(raw)
        if let index=ordinalIndex(simple) {return rows.indices.contains(index) ? [rows[index]]:[]}
        if simple.isEmpty || reference(simple) {return selection ? rows:[]}
        let (filter,remainder)=try AgendaTime.parse(simple,now:now,cal:calendar)
        var key=bare(remainder).agendaDrop(#"^(?:的|那场|那个|那次|当时的|原定|名叫|叫做|关于|一条|一次|一个|这场|这次|开个|要去|要|那条|再给|再)+"#)
            .agendaDrop(#"(?:这件事|这个待办|这条日程|这个任务|这项任务|那一项|那一条|那个活动|这个运动|那次|这个|那条|的日程|的安排|的计划|的任务|这次|那个|提醒|给我|帮我|原来|一下|的)+$"#).agendaTrim
        if reference(key){key=""}
        let title=ReminderTiming.key(key)
        var candidates:[PlannedItem]=[]
        for var item in rows {
            if let day=filter.day {
                let end=calendar.date(byAdding:.day,value:1,to:day) ?? day
                guard let hit=item.starts(between:day,and:end,calendar:calendar).first else{continue}
                if item.repeatRule != nil {
                    let length=item.duration;item.startAt=hit
                    if item.endAt != nil {item.endAt=hit.addingTimeInterval(length)}
                }
            }
            if filter.time != nil,let start=try filter.interval(now:today,calendar:calendar)?.0 {
                guard let existing=item.startAt,LocalClock.minute(existing,calendar)==LocalClock.minute(start,calendar) else{continue}
            } else if let part=filter.period {
                guard let existing=item.startAt,Self.matches(part,at:existing,calendar:calendar) else{continue}
            }
            candidates.append(item)
        }
        if title.isEmpty {return selection || filter.time != nil ? candidates:[]}
        let exact=candidates.filter{ReminderTiming.key($0.title)==title}
        if !exact.isEmpty {return exact}
        guard title.count>=2 else{return []}
        return candidates.filter{item in
            let name=ReminderTiming.key(item.title)
            return name.count>=2 && (name.hasPrefix(title) || name.hasSuffix(title))
        }
    }

    static func matches(_ part:String,at date:Date,calendar:Calendar)->Bool {
        let h=calendar.component(.hour,from:date)
        if ["早上","早晨","上午","清晨","明早"].contains(part){return (5..<12).contains(h)}
        if ["中午"].contains(part) {return (11..<14).contains(h)}
        if ["晚上","今晚","明晚","傍晚","深夜"].contains(part) {return h>=18}
        if part=="凌晨" {return h<6}
        return (12..<18).contains(h)
    }
}
