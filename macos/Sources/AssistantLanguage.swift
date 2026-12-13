import Foundation
import JavaScriptCore

struct RecognizedTime: Decodable {
    let index:Int, length:Int, epoch:Double, hour:Bool, range:Bool, matched:String
}
final class ChineseClock {
    private let resource:URL?
    private lazy var context:JSContext? = {
        guard let u=resource,let source=try? String(contentsOf:u,encoding:.utf8),let js=JSContext() else{return nil}
        js.evaluateScript(source)
        js.evaluateScript("""
        function whaleTimes(text, seconds, zone) {
          return JSON.stringify(whaleChrono.parse(text,{instant:new Date(seconds*1000),timezone:zone},{forwardDate:true}).map(r=>({
            index:r.index,length:r.text.length,epoch:r.start.date().getTime()/1000,
            hour:r.start.isCertain('hour'),range:!!r.end,matched:r.text
          })));
        }
        """)
        return js.exception == nil ? js:nil
    }()
    init(resource:URL?=WhaleResources.url(forResource:"chrono-zh",withExtension:"js",subdirectory:"ThirdParty")) {self.resource=resource}
    func parse(_ text:String,at t:Double,cal:Calendar)->[RecognizedTime] {
        guard let js=context else{return []}
        js.exception=nil
        let zone=cal.timeZone.secondsFromGMT(for:Date(timeIntervalSince1970:t))/60
        guard let raw=js.objectForKeyedSubscript("whaleTimes")?.call(withArguments:[text,t,zone])?.toString(),
              js.exception==nil,let data=raw.data(using:.utf8) else{return []}
        return (try? JSONDecoder().decode([RecognizedTime].self,from:data)) ?? []
    }
}

struct TimeFollowup {
    let prefix:String, task:String?, clock:String?
    var preceding:[String]=[], following:[String]=[]
    func resume(_ text:String,fullTime:Bool)->String? {
        let time:String
        if let clock,["凌晨","早上","上午","中午","下午","晚上","傍晚"].contains(text) {time=prefix+text+clock}
        else {
            guard fullTime else{return nil}
            let hasOwnDate=text.range(of:"(?:后|今天|明天|后天|周|星期|月|年)",options:.regularExpression) != nil
            time=(hasOwnDate ? "":prefix)+text
        }
        let clause=task.map{time+"提醒我"+$0} ?? ("改到"+time)
        return (preceding+[clause]+following).joined(separator:"，")
    }
}
enum DeskRequest {
    case actions([WhaleAction]), brief, week, nextStep, explain, hourPlan, list, note, undo, unclear(String,TimeFollowup?), other
}
final class DeskLanguage {
    let clock:ChineseClock
    init(clock:ChineseClock=ChineseClock()){self.clock=clock}
    private let digits="0-9零〇一二两三四五六七八九十百千"
    static func number(_ s:String)->Int? {
        if let n=Int(s){return (0...9999).contains(n) ? n:nil}
        let digit:[Character:Int]=["零":0,"〇":0,"一":1,"二":2,"两":2,"三":3,"四":4,"五":5,"六":6,"七":7,"八":8,"九":9]
        let units:[Character:Int]=["十":10,"百":100,"千":1000]
        guard !s.isEmpty,s.count<12 else{return nil}
        if s.allSatisfy({digit[$0] != nil}) {return Int(s.map{String(digit[$0]!)}.joined())}
        var total=0,current=0,previous=10000
        for ch in s {
            if let n=digit[ch] {current=n}
            else if let unit=units[ch],unit<previous {total += max(current,1)*unit;previous=unit;current=0}
            else{return nil}
        }
        return total+current
    }
    private func match(_ pattern:String,_ text:String)->[String]? {
        let ns=text as NSString
        guard let re=try? NSRegularExpression(pattern:pattern),let hit=re.firstMatch(in:text,range:NSRange(location:0,length:ns.length)) else{return nil}
        return (0..<hit.numberOfRanges).map{hit.range(at:$0).location==NSNotFound ? "":ns.substring(with:hit.range(at:$0))}
    }
    private func trim(_ s:String)->String{s.trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:"，,。！!；;：: ")))}
    private func remove(_ pattern:String,from s:String)->String{s.replacingOccurrences(of:pattern,with:"",options:.regularExpression)}
    func duration(_ s:String)->Int? {
        let v=s.replacingOccurrences(of:" ",with:"")
        if ["半小时","半个小时"].contains(v){return 30}
        if v=="一刻钟"{return 15}
        if v=="三刻钟"{return 45}
        if let m=match("^([\(digits)]+)(?:分钟|分)$",v){return Self.number(m[1])}
        if let m=match("^([\(digits)]+)(个半|半|个)?(?:小时|钟头)(半|(?:[\(digits)]+(?:分钟|分)))?$",v),let hours=Self.number(m[1]) {
            if m[2].contains("半") && !m[3].isEmpty{return nil}
            let extra=m[2].contains("半") || m[3]=="半" ? 30:(m[3].isEmpty ? 0:duration(m[3]) ?? -1)
            guard extra>=0 else{return nil};return hours*60+extra
        }
        return nil
    }
    func isClockOnly(_ s:String,at t:Double,cal:Calendar)->Bool {
        let text=trim(s), times=clock.parse(text,at:t,cal:cal)
        return times.count==1 && times[0].hour && !times[0].range && times[0].matched==text
    }
    private func ambiguousHour(_ matched:String)->String? {
        guard matched.range(of:"早|午|晚|凌晨|夜|清晨|傍晚|am|pm",options:[.regularExpression,.caseInsensitive])==nil,
              let m=match("([\(digits)]+)(?:点|时)(?:半|[\(digits)]+分?)?$",matched),
              let hour=Self.number(m[1]),(1...11).contains(hour),!m[1].hasPrefix("0") else{return nil}
        return m[0]
    }
    private func withoutQuotations(_ s:String)->String {
        remove(#"「[^」]*」|“[^”]*”|‘[^’]*’|"[^"]*"|\x60[^\x60]*\x60"#,from:s).lowercased()
    }
    private func hasActionCue(_ s:String)->Bool {
        let command=#"提醒我|叫我|帮我记|给我记|记下|记住|留.{0,4}便[笺签]|安排|排一下|排个|排出|设.{0,8}(?:闹钟|提醒|倒计时|定时任务)|定.{0,5}(?:闹钟|提醒|定时任务)|添加.{0,6}提醒|改(?:到|成)|取消.{0,8}(?:闹钟|提醒)|回来先|下次停笔|播报|朗读"#
        let planning=#"规划.{0,12}(?:时间|工作|写作)|(?:制定|制订|拟定|做个|列个|生成|给我).{0,12}(?:计划|日程|时间表)|把.{0,16}(?:分钟|小时|上午|下午|晚上).{0,12}(?:拆|分)(?:成|为)"#
        let carryOut = #"(?:直接|马上|现在|帮我|请)(?:落实|执行)|(?:照|按)(?:你(?:刚才)?说的|刚才的(?:计划|建议)|这个|这份计划|上面的建议)(?:来|做|办|执行|落实)|就(?:这么|这样)(?:办|做)"#
        let english=#"(?:set|add|create|move|reschedule|cancel|schedule)\b.{0,48}\b(?:alarm|timer|reminder|break|work|plan)|\bremind me\b|\b(?:schedule|plan) (?:my|a|the)\b|^(?:go ahead|do it)[.!]?$"#
        let editing = #"(?:修改|改下|调整|更改|推迟|延后|延迟|提前|挪|删除|移除|撤掉).{0,14}(?:闹钟|提醒)|(?:闹钟|提醒).{0,10}(?:改|挪|推迟|延后|提前|往后推|往前挪|取消|删)"#
        return [command,planning,editing,carryOut,english].contains{match($0,s) != nil}
    }
    private func directWording(_ raw:String)->String {
        var s=trim(raw)
        s=trim(remove(#"^(?:不用|无需|不必|不需要|不要)(?:再|我|让我|向我|跟我)*确认(?:了)?[，,、\s]+"#,from:s))
        s=remove(#"^(?:请)?直接(?=帮我|提醒|给我|安排|[\d一二三四五六七八九十半明今])"#,from:s)
        let plain=withoutQuotations(s)
        guard hasActionCue(plain) else{return s}
        let prefix=#"^(?:请问[，, ]*)?(?:你)?(?:能不能|可不可以|能否|可否|能|可以)(?!力)"#
        if match(prefix,s) != nil {
            let body=remove(prefix,from:s)
            // “可以解释一下怎么设闹钟吗” asks about the feature.
            if match(#"^(?:帮我)?(?:讲|说说|解释|分析|看看|举例|告诉我怎么|介绍)"#,body)==nil {
                return trim(remove(#"(?:好不好|可以吗|好吗|行吗|吗|么|嘛)?[？?]*$"#,from:body))
            }
        }
        if match(#"(?:可以吗|好吗|行吗)[？?]*$"#,s) != nil {return trim(remove(#"(?:可以吗|好吗|行吗)[？?]*$"#,from:s))}
        return s
    }
    func asksForInformation(_ raw:String)->Bool {
        if ScheduleMove.isDiscussion(raw) {return true}
        let s=withoutQuotations(directWording(raw))
        let advice = #"(?:只|仅)(?:想|需要|要|给|我|说|提供|一点|一些|一个|问|听|看|个|讨论){0,6}(?:建议|方案|思路|做法|例子)|只(?:想)?问"#
        let negative = #"(?:不要|不用|无需|不必|先别|别|勿|不需要|先不|暂时不)(?:真的|实际|直接|自动|帮我|替我|给我|再)?(?:执行|提醒|设置|设定|设闹钟|设提醒|安排|创建|写入|添加|保存|动手|动我的)|(?:do not|don't|never) (?:set|schedule|create|change|execute)|just (?:explain|suggest|show an example)"#
        if match(advice,s) != nil || match(negative,s) != nil{return true}
        if match(#"^(?:请问|请|帮我)?(?:如果|假设|假如|举例|比如|例如|解释|介绍|为什么|怎么设置|如何设置|怎样设置|是否支持)|有什么|有哪些|是什么意思|会怎么样|\b(?:how (?:do|does|would|can i)|why|what is|for example)\b"#,s) != nil{return true}
        if match(#"^(?:could|can|would) you (?:please )?(?:remind|set|schedule|reschedule|cancel|add)\b"#,s) != nil{return false}
        return s.contains("？") || s.contains("?") || s.hasSuffix("吗") || s.hasSuffix("呢") || s.contains("会不会")
    }
    func requestsActions(_ text:String)->Bool {
        let s=withoutQuotations(directWording(text))
        guard !asksForInformation(text),match(#"(?:如何|怎么|怎样)(?:才能|能|去)?(?:安排|设|定|提醒)|是否(?:需要|有必要)|应不应该|要不要(?:设置|安排)"#,s)==nil else{return false}
        return hasActionCue(s)
    }
    func refersToRoutine(_ kind: RoutineKind, in text: String) -> Bool {
        let pattern = kind == .morning ? #"早报|晨报|早间播报|早上.{0,10}播报"# : #"睡前计划|睡前提醒|晚间计划|晚间提醒"#
        return match(pattern, text) != nil
    }
    func permitsChanges(_ actions:[WhaleAction],for request:String)->Bool {
        let s=withoutQuotations(request)
        return actions.allSatisfy{action in
            switch action.kind {
            case .cancelLast:return match(#"取消|删除|撤掉|撤销|移除|删掉|cancel|delete|remove"#,s) != nil
            case .retime:return match(#"改|调|挪|推迟|延后|延迟|提前|往后推|重设|换个时间|换到|换成|reschedule|move|change|delay"#,s) != nil
            case .daily:return match(#"每天|每日|天天|每早|每晚|daily|every day|each day|every morning|every evening"#,s) != nil
            case .weekdays:return match(#"工作日|周一(?:到|至)周五|星期一(?:到|至)星期五|weekday|monday (?:to|through) friday"#,s) != nil
            case .morningTime:return refersToRoutine(.morning,in:request)
            case .eveningTime:return refersToRoutine(.evening,in:request)
            default:return true
            }
        }
    }
    func interpret(_ input:String,at t:Double,cal:Calendar)->DeskRequest {
        let s=directWording(input).replacingOccurrences(of:"：",with:":")
        if ["撤销","撤销刚才的安排","撤销上一次安排"].contains(s){return .undo}
        let question=s.trimmingCharacters(in:CharacterSet(charactersIn:"？?"))
        if ["今日简报","今天的简报","复盘今天","今天工作了多久","今天休息了几次"].contains(question){return .brief}
        if ["我现在该做什么","接下来做什么","现在做什么","下一步做什么","接下来做啥","现在该干啥","现在该做什么","现在该做啥了"].contains(question){return .nextStep}
        if ["我现在是什么状态","你怎么判断我在工作","你怎么判断我在休息","为什么现在提醒我","现在为什么提醒我"].contains(question){return .explain}
        if ["七日复盘","本周复盘","最近七天的工作节奏","这周的简报"].contains(s){return .week}
        if match(#"^(?:帮我|请)?(?:安排|规划|拆分)接下来(?:的)?(?:一个?小时|60\s*分钟)(?:.*)$"#,s) != nil{return .hourPlan}
        if ["我的提醒","下一个提醒","接下来有什么提醒","列出闹钟"].contains(s.trimmingCharacters(in:CharacterSet(charactersIn:"？?"))){return .list}
        if ["我的下一步","回来先做什么","我写到哪了"].contains(s.trimmingCharacters(in:CharacterSet(charactersIn:"？?"))){return .note}
        if asksForInformation(input){return .other}
        if let m=match(#"^(?:请)?(?:把|将)?(早报|晨报|晚报|睡前计划提醒)(?:的时间)?(?:改到|改成|调到|调成|设在)(?:每天)?\s*(.+)$"#,s) {
            let readings=clock.parse(m[2],at:t,cal:cal)
            if let time=readings.first,readings.count==1,time.hour,!time.range,ambiguousHour(time.matched)==nil {
                let kind: WhaleIntent = ["早报","晨报"].contains(m[1]) ? .morningTime : .eveningTime
                return .actions([WhaleAction(kind,when:String(AssistantDates.stamp(time.epoch,cal:cal).suffix(5)))])
            }
            return .unclear("想改到几点？可以说上午八点半或 08:30。",nil)
        }
        if ["取消刚才的闹钟","取消上一个提醒","取消上一个闹钟","取消刚才的提醒"].contains(s){return .actions([WhaleAction(.cancelLast)])}
        if let m=match("^(?:把刚才的(?:提醒|闹钟))?(?:改成|改为|改到)(.+)$",s) {
            let value=trim(m[1])
            if let n=duration(value.hasSuffix("后") ? String(value.dropLast()):value){return .actions([WhaleAction(.retime,minutes:n)])}
            if isClockOnly(value,at:t,cal:cal),let hit=clock.parse(value,at:t,cal:cal).first {
                if let hour=ambiguousHour(hit.matched) {
                    return .unclear("想改到上午还是下午？",TimeFollowup(prefix:String(hit.matched.dropLast(hour.count)),task:nil,clock:hour))
                }
                return .actions([WhaleAction(.retime,when:AssistantDates.stamp(hit.epoch,cal:cal))])
            }
            return .unclear("想把上一个闹钟改到什么时候？例如「改成半小时」或「改到明天下午三点」。",nil)
        }
        if match("^(?:请)?(?:不要|不用|别|取消|删除|如果|假如|假设)",s) != nil{return .other}
        let split=s.replacingOccurrences(of:"(?:，|,|；|;|。|\n)\\s*(?:然后|并且|顺便|再帮我)?",with:"\n",options:.regularExpression)
        let parts=split.split(separator:"\n").map{trim(String($0))}.filter{!$0.isEmpty}
        guard (1...4).contains(parts.count) else{return .other}
        var actions:[WhaleAction]=[]
        for (i,part) in parts.enumerated() {
            switch clause(part,at:t,cal:cal) {
            case .actions(let a):actions+=a
            case .unclear(let why,var template):
                template?.preceding=Array(parts.prefix(i));template?.following=Array(parts.dropFirst(i+1))
                return .unclear(why,template)
            default:return .other
            }
        }
        return .actions(actions)
    }
    private func clause(_ original:String,at t:Double,cal:Calendar)->DeskRequest {
        var s=trim(remove("^(?:请帮我|帮我|请)",from:original))
        if match("^(?:不要|别|如果|假如|取消|删除|能否分析|分析|比较|建议|解释)",s) != nil || s.contains("不要提醒") {return .other}
        if let m=match("^(?:这段写完|写完这段|等我写完这段|下次停笔|停笔后|下次停下来)(?:后|再|时)*(?:提醒我|叫我|提醒)?(.+)$",s) {
            return .actions([WhaleAction(.pause,trim(m[1]))])
        }
        if let m=match("^(?:(?:记一下|记下|记住|记个便笺)[: ]*)?(?:休息回来|回来后|回来)(?:先做|先|要做|要)(.+)$",s) {
            return .actions([WhaleAction(.note,trim(m[1]))])
        }
        if let m=match("^(?:记个便笺|返工便笺|下一步)[: ]+(.+)$",s){return .actions([WhaleAction(.note,trim(m[1]))])}
        guard !s.contains("？"),!s.contains("?"),!s.contains("如果"),!s.hasSuffix("吗"),!s.hasSuffix("呢"),!s.contains("会不会") else{return .other}
        s=s.replacingOccurrences(of:"早晨",with:"早上").replacingOccurrences(of:"早间",with:"早上")
        let repeating=s.hasPrefix("每个工作日") || s.hasPrefix("工作日") ? "weekdays":s.hasPrefix("每天") ? "daily":""
        if !repeating.isEmpty{s=remove("^(?:每个工作日|工作日|每天)",from:s)}
        if let m=match("^(.{1,18}?)后",s),let n=duration(m[1]) {s=String(n)+"分钟后"+String(s.dropFirst(m[0].count))}
        let times=clock.parse(s,at:t,cal:cal)
        guard times.count==1,!times[0].range else{return .other}
        let hit=times[0],ns=s as NSString
        let before=trim(ns.substring(to:hit.index)), after=trim(ns.substring(from:hit.index+hit.length))
        guard before.isEmpty || ["提醒我","请在","在","叫我"].contains(before) else{return .other}
        let title=trim(remove("^(?:的时候|时)?(?:提醒我|提醒|叫我|看看是否要)?(?:给我|为我)?",from:after)).replacingOccurrences(of:"^(播报|朗读)一下",with:"$1",options:.regularExpression)
        guard !title.isEmpty else{return .unclear("这个时间要提醒你做什么？",nil)}
        guard !title.contains("然后"),!title.contains("并且"),!title.contains("再提醒"),!title.contains("并提醒"),!title.contains("不提醒") else{return .other}
        let explicit=s.contains("提醒") || s.contains("叫我") || title.hasPrefix("播报") || title.hasPrefix("朗读")
        guard explicit || match("^(?:查|看|去|喝|休息|走|活动|拉伸|起身|开会|组会|写|核对|提交|保存|收工|吃|取|复查|睡|午休|洗漱|护肤|读|检查)",title) != nil else{return .other}
        guard hit.hour else{
            if !repeating.isEmpty || title.contains("之前") || title.contains("前"){return .unclear("具体几点提醒？可以直接说「明天 14:25 提醒我开组会」。",nil)}
            return .unclear("具体几点提醒你「"+title+"」？",TimeFollowup(prefix:hit.matched,task:title,clock:nil))
        }
        if let hour=ambiguousHour(hit.matched) {
            let prefix=(repeating=="weekdays" ? "工作日":repeating=="daily" ? "每天":"")+String(hit.matched.dropLast(hour.count))
            return .unclear("「"+hour+"」是上午还是下午？",TimeFollowup(prefix:prefix,task:title,clock:hour))
        }
        if !repeating.isEmpty {
            guard hit.matched.range(of:"[天周月年后前]",options:.regularExpression)==nil else{return .other}
            return .actions([WhaleAction(repeating=="daily" ? .daily:.weekdays,title,when:String(AssistantDates.stamp(hit.epoch,cal:cal).suffix(5)))])
        }
        if hit.matched.hasSuffix("后"),let n=duration(String(hit.matched.dropLast())) {return .actions([WhaleAction(.timer,title,minutes:n)])}
        return .actions([WhaleAction(.at,title,when:AssistantDates.stamp(hit.epoch,cal:cal))])
    }
}
