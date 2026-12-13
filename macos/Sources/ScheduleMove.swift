import Foundation

/// A bounded single-item edit. Only the user's own instruction supplies a
/// destination. A model's suggested time is never an instruction.
struct ScheduleMove {
    private static let verb = #"重新安排(?:到|在)|改期到|改在|改到|改成|改为|移到|移动到|调到|调整到|调整至|调整为|挪到|挪至|放到|安排到|安排在|顺延到|顺延至|延到|推迟到|推到|提前到|换到|换成|挪去|排到|排在|移至|改至|推迟至|延后到|改成在|调整成"#
    static let day = #"大后天|后天|明天|明日|明早|明晚|今天|今日|今晚|(?:这|本|下)?(?:周|星期)[一二三四五六日天]|(?:\d{1,2})月(?:\d{1,2})[日号]"#
    private static let relative = #"(?:顺延|推迟|往后推|往后挪|延后|提前|往前挪)([一二两三四五六七八九十0-9]{1,2})天"#
    private static let periods = #"凌晨|清晨|早上|早晨|上午|中午|午后|下午|傍晚|晚上|深夜"#
    private static let tail = #"(?:[吗啊呀吧呢么嘛啦哦]|好吗|可以吗|行吗|好不好|行不行|可以不可以|就行|就好|就行了|好么|一下|左右|了)+$"#

    private static func compact(_ raw:String)->String {
        raw.folding(options:.widthInsensitive,locale:nil)
            .replacingOccurrences(of:#"[\s,，。、!！?？「」“”]+"#,with:"",options:.regularExpression)
    }

    /// Refuse an implicit write for a feasibility check, an example or a denial.
    static func isDiscussion(_ raw:String)->Bool {
        let text=compact(raw)
        guard text.range(of:"(?:\(verb)|改期|修改日程|调整|挪动|顺延|提前|推迟|延后)",options:.regularExpression) != nil else{return false}
        // Normalize polite request particles before checking for negation.
        let words=text.replacingOccurrences(of:"能不能",with:"可以")
            .replacingOccurrences(of:"可不可以",with:"可以")
        let stop = [
            #"不要|不想|不希望|不能|不可以|先不|暂时不|先别|别把|别帮|不打算|不用|不必|不需要|别改|别动|别调整|别安排|可以不|能否不|不(?:帮我|给我|帮忙)?(?:把|将|顺延|推迟|改|安排|动|挪|提前|调整|修改)"#,
            #"只[问看想要给]|讨论|考虑|查一下|查查|如果|要是|假如|假设|比如|例如|举例|假定|怎么|如何|怎样|为什么|为啥|会不会|是不是已|已经改|是否已|改好|过了吗|了吗$|了没$|调好|要不要|该不该|的话|有必要|你觉得"#,
            #"适合|合适|可行|是不是应该|是否应该|会更好|可好|是不是太|有空吗|有时间吗|有没有|会.{0,3}冲突|冲突[吗啊呢]?$|后果|有.{0,4}影响|方便吗|会怎样|支持|功能|问一下|想问|问问|建议|听听|帮我看看|帮我分析|(?:说|问|写|翻译|解释|润色)(?:过|的|一句|一下|这段|这句)"#,
            #"(?:提前|推迟|延后)(?:半|[0-9一二三四五六七八九十]+)(?:个)?(?:小时|分钟)好吗$"#
        ]
        return stop.contains{words.range(of:$0,options:.regularExpression) != nil}
    }

    /// Broader requests use the model, but only a specific instruction may
    /// override the default read-only treatment of question punctuation.
    static func directed(_ raw:String)->Bool {
        guard raw.count<=500,!WorkspaceIntents.forbidsWrites(raw),!isDiscussion(raw) else{return false}
        let s=compact(raw)
        // “安排到…” can also mean creation. Keep the full planner for those
        // when no unambiguous local item matched.
        if ["安排到","安排在","排到","排在","放到"].contains(where:s.contains),
           !s.contains("重新安排") {return false}
        guard s.range(of:#"取消|删除|只给|不确定|举个|试算|看看|是否可以|还是|或者|每天|每周|新建|新增|另加|早报|晚报|倒数日|纪念日|闹钟|提醒我|修改头像"#,options:.regularExpression)==nil else{return false}
        guard s.range(of:#"^(?:把|将|改|挪|推迟|顺延|调整|重新安排)|(?:麻烦你|帮我|替我|给我|请你|请把|请将|可以把|可以将|能不能把|能否把|可不可以把)"#,options:.regularExpression) != nil else{return false}
        return s.range(of:"(?:\(verb)|往后推|顺延|提前|推迟|延后|往前移|往后移|修改为|更改为).{0,10}(?:\(day)|\(periods)|点|小时|分钟|天|空档|空闲|[0-9]:[0-9])",options:.regularExpression) != nil
    }

    static func isFollowUp(_ raw:String)->Bool {
        let text=compact(raw)
        let prefix=#"^(?:那|我|现在|呢|你|请|麻烦|直接|可以|能|能不能|可不可以|就|给我|帮我|替我|按照|按|上面|刚才|前面|说的|这个|这次|那个|那条|这样|这么|了|吧|方案|建议|的|把|去|先)*"#
        let body=#"(?:改期|调整|修改|改一下|挪一下|改吧|改了|照办|执行改期|改|挪)(?:安排|那个|这个|那条|时间|日程|计划|吗|呢|调整|修改|一下|了|吧|呀|啊|就好|可以吗|就行)*$"#
        return text.count<=38 && text.range(of:prefix+body,options:.regularExpression) != nil
    }

    let subject:String
    let target:String
    let delta:Int?

    init?(_ raw:String) {
        guard raw.count<=160,!WorkspaceIntents.forbidsWrites(raw),!Self.isDiscussion(raw) else{return nil}
        let text=Self.compact(raw)
        guard text.range(of:#"然后|另外|顺便|并且|每周|每天|批量|所有|全部|早报|晚报|设置|音量|语速|倒数日|纪念日|提醒我.*(?:改到|改成)|(?:变更|改成).*提醒我"#,options:.regularExpression)==nil else{return nil}
        guard !text.contains("或者"),!text.contains("还是"),!text.contains("的话"),!text.contains("要是") else{return nil}
        let trimmed=text.replacingOccurrences(of:Self.tail,with:"",options:.regularExpression)
        if let range=trimmed.range(of:Self.relative+"$",options:.regularExpression) {
            let value=String(trimmed[range])
            let digits=value.filter{"一二两三四五六七八九十0123456789".contains($0)}
            guard let n=DeskLanguage.number(digits),(1...60).contains(n) else{return nil}
            delta=(value.contains("前") ? -1:1)*n
            subject=String(trimmed[..<range.lowerBound]);target=""
        } else {
            guard let range=trimmed.range(of:Self.verb,options:.regularExpression) else{return nil}
            subject=String(trimmed[..<range.lowerBound])
            target=String(trimmed[range.upperBound...])
            delta=nil
            guard target.range(of:"^(?:\(Self.day)|\(Self.periods)|[零〇一二两三四五六七八九十0-9]{1,3}(?:点|时|:))",options:.regularExpression) != nil else{return nil}
        }
    }

    static func evaluate(_ raw:String,state:PlanState,history:[DeskMessage],now:Date,calendar:Calendar) throws ->AgentOutcome? {
        guard isFollowUp(raw),!WorkspaceIntents.forbidsWrites(raw),!isDiscussion(raw) else{return nil}
        // Consecutive "can you do it now?" turns can follow a read-only answer.
        // Never reach back past an unrelated message, an undo or a committed turn.
        var previous=history[...]
        for _ in 0..<3 {
            guard let response=previous.popLast(),response.role=="assistant",
                  !response.reversed,response.proposalID==nil,response.outlineDay==nil,
                  let user=previous.popLast(),user.role=="user",user.source != "localRecord" else{break}
            if let sent=user.sentAt,!(0...1800).contains(now.timeIntervalSince(sent)){break}
            if response.operationID != nil {
                guard Self(user.text) != nil || isFollowUp(user.text),
                      let cards=response.cards,cards.count==1,let shown=cards.first,
                      let found=state.items.first(where:{$0.id==shown.id}),found.startAt==shown.startAt,
                      let start=found.startAt else{break}
                return AgentOutcome(state:state,text:"「"+found.title+"」已在"+PlanClock.stamp(start,calendar:calendar)+"，没有再次移动。",cards:[found])
            }
            if isFollowUp(user.text) {continue}
            guard Self(user.text) != nil else{break}
            let session=AgendaDialogue(state:state,context:PlannerContext(),history:Array(previous),now:now,calendar:calendar)
            return try session.edit(AgendaSpeech(user.text))
        }
        return AgentOutcome(state:state,text:"请说出要改的日程和新时间，例如「把今天的健身改到明天」。原日程还没变。",cards:[])
    }

    static func datePrefix(_ text:String,now:Date,calendar:Calendar,anchored:Bool)->(Date,String)? {
        guard let range=text.range(of:(anchored ? "^":"")+"(?:"+day+")",options:.regularExpression) else{return nil}
        let word=String(text[range])
        let base=calendar.startOfDay(for:now)
        let offset:Int
        switch word {
        case "今天","今日","今晚":offset=0
        case "明天","明日","明早","明晚":offset=1
        case "后天":offset=2
        case "大后天":offset=3
        default:
            if word.contains("月") {
                let numbers=word.split(whereSeparator:{!$0.isNumber}).compactMap{Int($0)}
                guard numbers.count==2,let date=calendar.date(from:DateComponents(year:calendar.component(.year,from:now),month:numbers[0],day:numbers[1])),
                      calendar.component(.month,from:date)==numbers[0],calendar.component(.day,from:date)==numbers[1] else{return nil}
                if date<base,let next=calendar.date(byAdding:.year,value:1,to:date) {return (next,word)}
                return (date,word)
            }
            guard let last=word.last,let target=Array("一二三四五六日").firstIndex(of:last=="天" ? "日":last) else{return nil}
            let current=(calendar.component(.weekday,from:base)+5)%7
            let prefix=word.hasPrefix("下") ? 7:word.hasPrefix("本") || word.hasPrefix("这") ? 0:target<current ? 7:0
            offset=prefix+target-current
        }
        return calendar.date(byAdding:.day,value:offset,to:base).map{($0,word)}
    }
}
