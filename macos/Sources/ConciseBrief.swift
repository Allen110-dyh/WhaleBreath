import Foundation

enum BriefCopy {
    static func plain(_ raw:String)->String {
        let linked=raw.replacingOccurrences(of:#"\[([^\]]+)\]\(https?://[^)\s]+\)"#,with:"$1",options:.regularExpression)
        return AgentBriefings.cleanSpeech(linked).replacingOccurrences(of:#"【[^】]{0,16}(?:快讯|报道)】|(?:点击|戳此)(?:查看|阅读)(?:全文|原文)"#,with:"",options:.regularExpression)
            .trimmingCharacters(in:.whitespacesAndNewlines)
    }
    static func title(_ raw:String,limit:Int=32)->String {
        let text=plain(raw)
        return text.count>limit ? String(text.prefix(limit-1))+"…":text
    }
    static func sentence(_ raw:String)->String {
        let text=plain(raw).trimmingCharacters(in:CharacterSet(charactersIn:" ，,。；;"))
        return text.isEmpty ? "" : text+(text.hasSuffix("！") || text.hasSuffix("？") || text.hasSuffix(".") ? "":"。")
    }
    static func fact(_ row:StoredStory,limit:Int)->String? {
        guard row.link.flatMap({AgentReference.safeURL($0.absoluteString)}) != nil,
              row.verifiedPublication == true else{return nil}
        let raw=plain(row.summary)
        let discarded=["欢迎收听","感谢收听","敬请期待","更多精彩","请持续关注","让我们拭目以待","让我们一起来看看","详情请见原文"]
        let sentences=raw.components(separatedBy:"。").filter{line in
            !discarded.contains(where:line.trimmingCharacters(in:.whitespaces).hasPrefix)
        }
        var body=sentences.joined(separator:"。").trimmingCharacters(in:.whitespacesAndNewlines)
        let filler=["值得关注的是，","值得注意的是，","据悉，","下面来看，","今天为您带来"]
        for prefix in filler where body.hasPrefix(prefix) {body=String(body.dropFirst(prefix.count))}
        if !body.isEmpty && !body.hasSuffix("…") && sentence(body).count<=limit {return sentence(body)}
        let clauses=body.components(separatedBy:CharacterSet(charactersIn:"。！？\n"))
        if let first=clauses.first,!first.isEmpty,clauses.count>1,sentence(first).count<=limit,
           !["但","尚未","仍未","仅限","不过","更正","澄清"].contains(where:clauses.dropFirst().joined().contains) {
            return sentence(first)
        }
        let headline=plain(row.title)
        guard !headline.isEmpty,headline.count>=5,sentence(headline).count<=limit,!headline.hasSuffix("…"),
              !["一文看懂","重磅消息","不容错过","点击查看","热点盘点"].contains(where:headline.contains) else{return nil}
        return sentence(headline)
    }
}

struct ConciseBrief {
    let now:Date
    let calendar:Calendar
    let state:PlanState
    let context:PlannerContext
    let life:LifeSettings
    let prefs:BriefPreferences
    let sections:[BriefSection]

    func parts(_ kind:RoutineKind,researchSummary:String?=nil,personalize:Bool=true)->[SpokenPart] {
        let evening=kind == .evening
        let early=evening && QuietHours.contains(now.timeIntervalSince1970,calendar:calendar)
        let today=calendar.startOfDay(for:now)
        let reviewDay=early ? calendar.date(byAdding:.day,value:-1,to:today) ?? today : today
        let target=evening ? calendar.date(byAdding:.day,value:1,to:reviewDay) ?? today : today
        let targetName=evening && !early ? "明天":"今天"
        let reviewName=early ? "昨天":"今天"
        let agenda=DayAgenda(on:target,state:state,context:context,calendar:calendar)
        let limit=prefs.length == .short ? (evening ? 145:190) : (evening ? 270:365)
        var blocks=Set<BriefBlock>()
        let layout=prefs.layout(kind).filter{blocks.insert($0).inserted}
        struct Line {let block:BriefBlock;let priority:Int;let part:SpokenPart}
        var candidates:[Line]=[]
        func add(_ block:BriefBlock,_ priority:Int,_ heading:String,_ raw:String,story:String?=nil) {
            let text=BriefCopy.sentence(raw)
            guard layout.contains(block),!text.isEmpty,!AssistantPrivacy.containsSecret(text) else{return}
            let id=kind.rawValue+"|"+LocalClock.day(target,calendar)+"|"+block.rawValue+"|"+(story ?? String(candidates.count))
            candidates.append(Line(block:block,priority:priority,part:SpokenPart(id:id,title:heading,text:text,storyID:story)))
        }
        let reference=evening ? target:now
        let upcoming=agenda.entries.filter{!$0.allDay && ($0.end>reference || $0.start>=reference)}
        var announced=Set<UUID>()
        let scheduled=upcoming.prefix(prefs.length == .short ? 1:2)
        if layout.contains(.calendar) {
            for row in scheduled {
                if let id=row.task?.id {announced.insert(id)}
                let active=row.start<reference && row.end>reference
                let line=active ? "进行中，"+BriefCopy.title(row.title)+"，至"+agenda.time(row.end) :
                    targetName+agenda.time(row.start)+"，"+BriefCopy.title(row.title)
                add(.calendar,1,active ? "进行中":"接下来",line)
            }
            if let clash=agenda.conflict(after:reference) {
                let pair=BriefCopy.title(clash.0.title,limit:20)+"和"+BriefCopy.title(clash.1.title,limit:20)
                add(.calendar,0,"时间冲突",agenda.time(max(clash.0.start,clash.1.start))+"有冲突，"+pair+"重叠")
            }
        }
        let selected=agenda.priority(excluding:announced) ?? scheduled.first?.task ?? (agenda.entries.isEmpty ? agenda.pool.first : nil)
        if let task=selected, !announced.contains(task.id) || task.subtasks.contains(where:{!$0.isCompleted}) {
            let title=BriefCopy.title(task.title)
            let prefix=task.startAt==nil ? "未排期，":targetName+"重点，"
            let step=task.subtasks.first(where:{!$0.isCompleted}).map{"，先"+BriefCopy.title($0.title,limit:24)} ?? ""
            add(.tasks,1,"第一步",(announced.contains(task.id) ? "" : prefix+title)+(announced.contains(task.id) ? String(step.dropFirst()):step))
        } else if scheduled.isEmpty,let row=agenda.entries.first(where:{$0.allDay}) {
            add(row.task==nil ? .calendar:.tasks,1,"全天",targetName+"全天，"+BriefCopy.title(row.title))
        }
        if !evening {
            let due=nextDeadline(on:target)
            if let due {add(.tasks,due.days<=2 ? 1:2,"课题节点",due.text)}
            if let line=countdown(on:target),line != due?.text {
                add(.tasks,3,"倒数日",line)
            }
        }
        if evening {
            let dayKey=LocalClock.day(reviewDay,calendar)
            let review=BriefDayReview(state:state,day:reviewDay,now:now,calendar:calendar)
            if let line=review.summary(dayName:reviewName) {add(.review,1,"计划执行",line)}
            if let digest=researchSummary,!digest.isEmpty,!AssistantPrivacy.containsSecret(digest) {
                let first=digest.components(separatedBy:CharacterSet(charactersIn:"。\n")).first ?? ""
                if !first.isEmpty && first.count<=52 {add(.review,2,"科研进展",first)}
            }
            let pending=review.pending
            if let row=pending.first {
                let next=row.subtasks.first(where:{!$0.isCompleted}).map{"，下一步"+BriefCopy.title($0.title,limit:16)} ?? ""
                add(.review,1,"待收尾","待收尾，"+BriefCopy.title(row.title,limit:21)+next)
            }
            if let line=context.localUsageReview {add(.review,4,"前台概览",reviewName+line)}
            let counts=HabitLedger.counts(on:reviewDay,calendar:calendar,state:state,legacy:life.habitMarks[dayKey] ?? [:])
            var actual:[String]=[]
            let inferred = early ? context.priorAutoMinutes : context.attention?.focusMinutes ?? 0
            if inferred>0 {actual.append("自动专注\(inferred)分钟")}
            else if let seconds=life.focusTimeByDay?[dayKey],seconds>=60 {actual.append("专注"+String(seconds/60)+"分钟")}
            if let water=counts["water"],water>0 {actual.append("记录喝水"+String(water)+"杯")}
            if review.exerciseMinutes>0 {actual.append("记录活动\(review.exerciseMinutes)分钟")}
            else if let moves=counts["move"],moves>0 {actual.append("活动"+String(moves)+"次")}
            if !actual.isEmpty {add(.review,2,"习惯记录",actual.joined(separator:"，"))}
            if selected==nil && scheduled.isEmpty,let carry=pending.first {
                let step=carry.subtasks.first(where:{!$0.isCompleted})?.title ?? carry.title
                add(.windDown,2,"睡前计划","在纸上写下"+targetName+"第一步，"+BriefCopy.title(step,limit:26))
            } else if selected==nil && scheduled.isEmpty {
                add(.windDown,5,"睡前计划","在纸上记下"+targetName+"开始工作的第一件事")
            }
        }
        if let weather=life.cachedWeather,(0...6*3600).contains(now.timeIntervalSince1970-weather.at) {
            let nextDay=evening && !early
            let code=nextDay ? weather.tomorrowCode:weather.code
            let rain=nextDay ? weather.tomorrowRain:weather.rain
            if let code,(45...99).contains(code) || (rain ?? 0)>=50 {
                var line=targetName+weather.city+WeatherReading.description(code)
                if let rain,(0...100).contains(rain) {line+="，降水概率"+String(rain)+"%"}
                add(.weather,3,"出行天气",line)
            } else if prefs.length == .deep,!nextDay {
                add(.weather,7,"天气",weather.city+weather.conditions+"，"+String(Int(weather.temperature.rounded()))+"度")
            }
        }
        var used=Set<String>(),events=Set<String>(),news=0
        // Filter before interleaving topics. An expired or already-read lead
        // must not consume the first slot of an otherwise eligible channel.
        var facts=[String:String]()
        let eligible:[BriefSection]=prefs.collectsNews && layout.contains(.headlines) ? sections.compactMap{section in
            let rows=section.stories.filter{row in
                guard row.current(at:now),prefs.read[row.id]==nil,
                      let fact=BriefCopy.fact(row,limit:prefs.length == .short ? 52:78) else{return false}
                facts[row.id]=fact
                return true
            }
            return rows.isEmpty ? nil:BriefSection(channel:section.channel,stories:rows)
        }:[]
        let ordered=BriefRelevance(prefs:prefs,state:state,adaptive:personalize,at:now).ranked(eligible)
        let depth=ordered.map{$0.stories.count}.max() ?? 0
        for index in 0..<depth {
            for section in ordered where index<section.stories.count && news<(prefs.length == .short ? 3:5) {
                let row=section.stories[index]
                guard let fact=facts[row.id],
                      !used.contains(row.id),!events.contains(AgentBriefings.fingerprint(row)) else{continue}
                used.insert(row.id);events.insert(AgentBriefings.fingerprint(row))
                add(.headlines,4+news,row.title,fact,story:row.id);news+=1
            }
        }
        var remaining=limit,chosen=Set<String>(),said=Set<String>()
        let ranked=candidates.enumerated().sorted{($0.element.priority,$0.offset)<($1.element.priority,$1.offset)}
        for (_,line) in ranked where line.part.text.count<=remaining && !said.contains(line.part.text) {
            remaining-=line.part.text.count;chosen.insert(line.part.id);said.insert(line.part.text)
        }
        let output=layout.flatMap{block in candidates.filter{$0.block==block && chosen.contains($0.part.id)}.map(\.part)}
        if !output.isEmpty {return output}
        let empty=layout.isEmpty ? "简报栏目已关闭。" : (evening ? "本次晚报暂无更新。":"本次早报暂无更新。")
        return [SpokenPart(id:kind.rawValue+"-empty",title:evening ? "晚报":"早报",text:empty)]
    }
}
