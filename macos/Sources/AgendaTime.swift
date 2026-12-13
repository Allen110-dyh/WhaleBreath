import Foundation

/// A partially specified date survives a clarification. Never resolve a day or
/// a period to a made-up clock time just to get a writable reminder.
struct AgendaTime:Codable,Equatable {
    var day:Date?
    var period:String?
    var time:String?
    var end:String?
    var minutes:Int?
    var allDay=false
    var rule:RepeatRule?
    var relativeMinutes:Int?
    var hasTime:Bool {time != nil || relativeMinutes != nil || allDay}
    var specified:Bool {hasTime || day != nil || period != nil}
    static let dayPattern = #"(?:[0-9]{4}[-年][0-9]{1,2}[-月][0-9]{1,2}[日号]?|"# + ScheduleMove.day + #"|[0-9一二三四五六七八九十]{1,3}月[0-9一二三四五六七八九十]{1,3}[日号]|(?<![0-9])[0-9]{1,2}[日号])"#
    static let periodPattern="(?:"+ReminderTiming.period+")"
    static let repeatPattern = #"每天|每日|每晚|每早|工作日|每(?:周|星期)[一二三四五六日天](?:[、和及]?(?:周|星期)?[一二三四五六日天])*|每月[0-9一二三四五六七八九十]+[号日]"#

    static func date(_ word:String,now:Date,cal:Calendar)->Date? {
        if let existing=ScheduleMove.datePrefix(word,now:now,calendar:cal,anchored:true) {return existing.0}
        if let g=word.agendaMatch(#"^(?:([0-9]{4})[-年])?(?:([0-9一二三四五六七八九十]+)[月-])?([0-9一二三四五六七八九十]+)[日号]?$"#),
           let d=DeskLanguage.number(g[3]),(1...31).contains(d) {
            let base=cal.startOfDay(for:now)
            let month=DeskLanguage.number(g[2]) ?? cal.component(.month,from:now)
            let year=Int(g[1]) ?? cal.component(.year,from:now)
            guard (1...12).contains(month),let value=cal.date(from:DateComponents(year:year,month:month,day:d)),
                  cal.component(.month,from:value)==month,cal.component(.day,from:value)==d else{return nil}
            if value>=base || !g[1].isEmpty {return value}
            guard let later=cal.date(byAdding:g[2].isEmpty ? .month:.year,value:1,to:value),
                  cal.component(.day,from:later)==d else{return nil}
            return later
        }
        return nil
    }
    static func parse(_ raw:String,now:Date,cal:Calendar,allowRepeat:Bool=false)throws->(Self,String) {
        var value=Self(),s=raw
        if allowRepeat,let r=s.range(of:repeatPattern,options:.regularExpression) {
            let repeatText=String(s[r]);s.removeSubrange(r)
            if repeatText=="工作日" {value.rule=RepeatRule(pattern:.weekdays)}
            else if repeatText.hasPrefix("每月") {
                guard let d=DeskLanguage.number(String(repeatText.dropFirst(2).dropLast())),(1...31).contains(d) else{throw DeskError("请补充有效的每月日期。")}
                value.rule=RepeatRule(pattern:.monthly,anchorDay:d)
            } else if repeatText.contains("周") || repeatText.contains("星期") {
                let days=Set(repeatText.compactMap{Array("日一二三四五六").firstIndex(of:$0=="天" ? "日":$0).map{$0+1}})
                guard !days.isEmpty else{throw DeskError("请补充星期几。")}
                value.rule=RepeatRule(pattern:.custom,weekdays:days)
            } else {
                value.rule=RepeatRule(pattern:.daily)
                if repeatText=="每晚" {value.period="晚上"}
                if repeatText=="每早" {value.period="早上"}
            }
        }
        if let r=s.range(of:dayPattern,options:.regularExpression) {
            let word=String(s[r])
            guard let date=date(word,now:now,cal:cal) else{throw DeskError("没有这个日期，请检查月和日。")}
            value.day=date
            if ["明晚","今晚"].contains(word) {value.period="晚上"}
            if word=="明早" {value.period="早上"}
            s.removeSubrange(r)
        }
        if s.contains("全天") {value.allDay=true;s=s.replacingOccurrences(of:"全天",with:"")}
        if let part=s.agendaMatch("("+AgendaSpeech.duration+")(?:以|之)?后(?!面)") {
            value.relativeMinutes=DeskLanguage().duration(part[1])
            s=s.replacingOccurrences(of:part[0],with:"")
        }
        // “三点，不对，四点” is one corrected time, not two appointments.
        let source=s as NSString
        let clock=ReminderTiming.clock
        var hits=clock.matches(in:s,range:NSRange(location:0,length:source.length))
        if hits.count==2 {
            let gap=source.substring(with:NSRange(location:NSMaxRange(hits[0].range),length:hits[1].range.location-NSMaxRange(hits[0].range)))
            if let correction=gap.range(of:#"不对|说错了|改口|应该是|我是说|改成|不是|还是|换成"#,options:.regularExpression) {
                var left=source.substring(to:hits[0].range.location)
                var rest=source.substring(from:hits[1].range.location)
                let description=String(gap[..<correction.lowerBound]).agendaTrim.agendaDrop(#"(?:[,，]?哦|[,，]?啊|[,，]?呃)$"#).agendaTrim
                // “三点开会，不对，四点” retains the original subject.
                if !description.isEmpty && NSMaxRange(hits[1].range)==source.length {rest+=description}
                if let corrected=ScheduleMove.datePrefix(String(gap[correction.upperBound...]),now:now,calendar:cal,anchored:false) {
                    value.day=corrected.0
                }
                let explicit=gap.agendaMatch(periodPattern+"$")?.first
                if let explicit {left=left.agendaDrop(periodPattern+"$")+explicit}
                s=left+rest
                hits=clock.matches(in:s,range:NSRange(s.startIndex...,in:s))
            }
        }
        if let hit=hits.first {
            let ns=s as NSString
            var left=ns.substring(to:hit.range.location)
            var tail=ns.substring(from:NSMaxRange(hit.range))
            if let p=left.range(of:periodPattern+#"[,，的]?$"#,options:.regularExpression) {
                value.period=String(left[p]).agendaDrop(#"[,，的]$"#);left.removeSubrange(p)
            }
            value.time=ns.substring(with:hit.range)
            if hits.count>1 {
                let second=hits[1]
                let gap=ns.substring(with:NSRange(location:NSMaxRange(hit.range),length:second.range.location-NSMaxRange(hit.range)))
                guard hits.count==2,gap.agendaHas("^(?:到|至|[-~—–])"+periodPattern+"?$") else{
                    throw DeskError("听到了多个时间。请把每件事和它的时间放在一起说，整批还没有写入。")
                }
                value.end=gap.agendaDrop(#"^(?:到|至|[-~—–])"#)+ns.substring(with:second.range)
                tail=ns.substring(from:NSMaxRange(second.range))
            }
            s=left+tail.agendaDrop(#"^(?:钟|左右|的时候|的时候再)"#)
        } else if let period=s.range(of:periodPattern,options:.regularExpression) {
            value.period=String(s[period]);s.removeSubrange(period)
        }
        if let d=s.agendaMatch("(?:[,，]|^|预计|持续|大概|大约|约|开|留|用|用时|时长|长达|一共|共|花|要|安排|预留|留出|给我留|再留|留个)+("+AgendaSpeech.duration+")(?:左右|时间)?$") {
            value.minutes=DeskLanguage().duration(d[1])
            s=String(s.dropLast(d[0].count))
        } else if let d=s.agendaMatch("("+AgendaSpeech.duration+")$"),value.time != nil {
            value.minutes=DeskLanguage().duration(d[1]);s=String(s.dropLast(d[0].count))
        }
        return (value,s.agendaTrim)
    }

    func merged(with reply:Self)->Self {
        var result=self
        result.day=reply.day ?? day
        result.period=reply.period ?? period
        result.time=reply.time ?? time
        result.end=reply.end ?? end
        result.minutes=reply.minutes ?? minutes
        result.relativeMinutes=reply.relativeMinutes ?? relativeMinutes
        return result
    }
    func interval(now:Date,calendar cal:Calendar,previous:PlannedItem?=nil)throws->(Date,Date?)? {
        var base=day ?? (previous?.startAt.flatMap{$0>now ? $0:nil} ?? now)
        var start:Date
        if let minutes=relativeMinutes {
            guard (1...10080).contains(minutes),day==nil,time==nil,rule==nil else{throw DeskError("请只说一种时间，例如「半小时后提醒我」。")}
            start=now.addingTimeInterval(Double(minutes)*60)
        } else if allDay {
            start=cal.startOfDay(for:base)
        } else if let time {
            guard let exact=ReminderTiming.changeClock((period ?? "")+time,base:base,now:now,calendar:cal,atEnd:true) else{
                throw DeskError("没有这个时刻，请检查小时和分钟。")
            }
            start=exact.date
        } else if let day,period==nil,let original=previous?.startAt {
            if previous?.isAllDay==true {start=day}
            else {
                guard let moved=cal.date(bySettingHour:cal.component(.hour,from:original),minute:cal.component(.minute,from:original),second:0,of:day) else{return nil}
                start=moved
            }
        } else {return nil}
        if let rule {
            guard var first=rule.first(onOrAfter:start,calendar:cal) else{throw DeskError("没有找到符合重复规则的日期。")}
            if first<now,let next=rule.next(after:now,anchoredTo:start,calendar:cal) {first=next}
            start=first
        } else if start<now && !allDay && previous?.isAllDay != true {
            guard day==nil,previous==nil,let next=cal.date(byAdding:.day,value:1,to:start) else{
                throw DeskError("这个时间已经过去了，原计划没有改动。请补充新日期或时刻。")
            }
            start=next
        }
        if allDay || previous?.isAllDay==true && time==nil {
            return (start,cal.date(byAdding:.day,value:1,to:start))
        }
        if let end {
            let word=end.agendaHas("^"+Self.periodPattern) ? end:(period ?? "")+end
            base=cal.startOfDay(for:start)
            guard let last=ReminderTiming.changeClock(word,base:base,now:now,calendar:cal,atEnd:true)?.date,last>start else{
                throw DeskError("结束时间应晚于开始时间，请说清起止时刻。")
            }
            return (start,last)
        }
        if let minutes {
            guard (1...1440).contains(minutes) else{throw DeskError("时长需在 1 到 1440 分钟内。")}
            return (start,start.addingTimeInterval(Double(minutes)*60))
        }
        return (start,previous.flatMap{$0.duration>0 ? start.addingTimeInterval($0.duration):nil})
    }
}
