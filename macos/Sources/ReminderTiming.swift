import Foundation

/// A one-off reminder can supply a time for a task the user has already captured.
enum ReminderTiming {
    static let clock = try! NSRegularExpression(pattern:
        #"(?<![0-9])([0-9]{1,2}|[一二两三四五六七八九十零〇]{1,3})(?:[:：]([0-9]{2})(?![0-9])|(?:点|时)(半|一刻|三刻|[0-9一二三四五六七八九十零〇]{1,3}分?)?(?:钟)?)(?!间)"#)
    static let period = #"凌晨|清晨|早上|早晨|上午|中午|午后|下午|傍晚|晚上|今晚|明晚|明早|深夜"#
    private static let extra = CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines)
    private static let wrappers = #"^(?:(?:的?时候|到时|到点|请|麻烦|帮我|给我|记得|记一下|提醒一下我|提醒我|提醒|叫我|通知我|让我|去做|一下)\s*[,，、:]?\s*)+"#

    static func cleanTitle(_ raw: String) -> String {
        raw.trimmingCharacters(in: extra)
            .replacingOccurrences(of: wrappers, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?:吧|好吗|就行了|就行|一下吧|呀|啊)$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: extra)
    }

    static func key(_ raw: String) -> String {
        let title = cleanTitle(raw).folding(options: [.widthInsensitive, .caseInsensitive], locale: nil)
        return title.replacingOccurrences(of: #"^去(?=.{2,})|\s+"#, with: "", options: .regularExpression)
    }

    static func isEditable(_ item: PlannedItem) -> Bool {
        !item.isCompleted && item.purpose == nil && item.repeatRule == nil && item.kind != .routine
    }

    static func retimed(_ item: PlannedItem, to start: Date, end: Date? = nil,
                        calendar: Calendar, punctual: Bool = true) -> PlannedItem {
        var result = item
        let original = item.startAt.map { PlanClock.speech($0, calendar: calendar) }
        let generated = original.map { [$0 + "，" + item.title + "。", $0 + "了，该" + item.title + "啦。"] } ?? []
        let duration = item.duration > 0 && !item.isAllDay ? item.duration : Double(item.domain.defaultMinutes(for: item.title) * 60)
        result.startAt = start
        result.endAt = end ?? start.addingTimeInterval(duration)
        result.isAllDay = false
        result.snoozedUntil = nil
        result.suppressOccurrence = nil
        result.reminder.isEnabled = true
        if punctual { result.reminder.triggerOffsetMinutes = 0 }
        if generated.contains(result.reminder.spokenPrompt ?? "") { result.reminder.spokenPrompt = nil }
        result.reminder.spokenPrompt = result.spoken(at: start, calendar: calendar)
        return result
    }

    private struct Clock {
        let hour: Int
        let minute: Int
        let padded: Bool
        let range: NSRange

        init?(_ match: NSTextCheckingResult, in text: NSString) {
            func group(_ i: Int) -> String {
                let part = match.range(at: i)
                return part.location == NSNotFound ? "" : text.substring(with: part)
            }
            guard let h = DeskLanguage.number(group(1)), h < 24 else { return nil }
            let raw = group(2).isEmpty ? group(3) : group(2)
            let minutes = ["":0, "半":30, "一刻":15, "三刻":45]
            guard let m = minutes[raw] ?? DeskLanguage.number(raw.replacingOccurrences(of: "分", with: "")),
                  m < 60 else { return nil }
            hour = h
            minute = m
            padded = group(1).hasPrefix("0") && group(1).count == 2
            range = match.range
        }

        func resolvedHour(_ period: String?, afterPM: Bool, now: Date, calendar: Calendar, futureDay: Bool) -> Int {
            if endsEvening(period) {return 0}
            if period=="深夜",hour<6 {return hour}
            if afterPM || ["下午","傍晚","午后","晚上","今晚","明晚","深夜"].contains(period ?? "") {
                return (1...11).contains(hour) ? hour + 12 : hour
            }
            if period == "中午", (1...5).contains(hour) {return hour + 12}
            if period=="凌晨",hour == 12 {return 0}
            guard period == nil, !padded, (1...11).contains(hour) else {return hour}
            // Prefer the next waking occurrence. A bare three o'clock means
            // 15:00. Explicit 03:00, 凌晨 and 上午 always keep their meaning.
            if hour < 9 || (!futureDay && hour * 60 + minute < LocalClock.minute(now, calendar)) {return hour + 12}
            return hour
        }
        func endsEvening(_ period:String?) -> Bool {
            (hour==0 || hour==12) && ["今晚","明晚","晚上","深夜"].contains(period ?? "")
        }
    }

    static func changeClock(_ raw:String,base:Date,now:Date,calendar:Calendar,atEnd:Bool)->(date:Date,text:String)? {
        let value=raw as NSString
        let hits=clock.matches(in:raw,range:NSRange(location:0,length:value.length))
        guard hits.count==1,let hit=hits.first,let chosen=Clock(hit,in:value) else{return nil}
        let before=value.substring(to:hit.range.location)
        let range=before.range(of:"(?:"+period+")$",options:.regularExpression)
        let label=range.map{String(before[$0])}
        if atEnd && (before != (label ?? "") || NSMaxRange(hit.range) != value.length) {return nil}
        let hour=chosen.resolvedHour(label,afterPM:false,now:now,calendar:calendar,futureDay:!calendar.isDate(base,inSameDayAs:now))
        let day=chosen.endsEvening(label) ? calendar.date(byAdding:.day,value:1,to:base) ?? base:base
        guard let date=calendar.date(bySettingHour:hour,minute:chosen.minute,second:0,of:day) else{return nil}
        return (date,(label ?? "")+value.substring(with:hit.range))
    }

    static func evaluate(_ request: String, state: PlanState, history: [DeskMessage], now: Date,
                         calendar: Calendar) throws -> LocalAgentPlan? {
        let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: .widthInsensitive, locale: nil)
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        guard !text.isEmpty, !WorkspaceIntents.forbidsWrites(text) else {return nil}
        let otherSchedule = #"每天|每周|每月|每隔|工作日|早报|晚报|闹钟|倒数日|纪念日|倒计时|本周|下周|星期|周[一二三四五六日天]|[0-9]月|[0-9]-[0-9]|[0-9]号|分钟后|小时后|提前|每个|重复提醒"#
        let complex = #"取消|删除|如果|假设|比如|举例|如何|怎么设置|为什么|只想问|联网|搜索|空档|空闲|冲突|会议后|之后|之前提醒|点前|点后|之前去"#
        guard !has(otherSchedule), !has(complex) else {return nil}
        let string = text as NSString
        let hits = clock.matches(in: text, range: NSRange(location: 0, length: string.length)).filter { hit in
            // A comparative such as “正常一点” does not supply a clock time.
            guard string.substring(with:hit.range) == "一点" else {return true}
            let left = string.substring(to:hit.range.location)
            return left.range(of:#"(?:正常|聪明|快|慢|早|晚|好|多|少|清楚|安静)$"#,options:.regularExpression) == nil
        }
        let correction = has(#"不是凌晨|不可能是凌晨|不是早上|不是上午|不是下午|说的是|不要再建|重复了|改一下时间|修改一下时间|^是(?:下午|上午|晚上)"#)
        let edit = has(#"挪到|调到|改到|改成|改为|改在|放到|安排到|重新安排|往后推到|推迟到|提前到|修改.{0,6}时间"#)
        let reminder = has(#"提醒我|叫我|通知我|帮我提醒|设个提醒|提醒一下我|再提醒"#)
        guard !hits.isEmpty || (correction && has(#"下午|晚上|上午"#)) else {return nil}
        if has(#"是不是|有没有|哪一条|几条|要不要|是否|为什么"#) && !has("不可能是凌晨|改一下时间") {return nil}
        if !correction, DeskLanguage().asksForInformation(request) {return nil}
        if hits.count > 1 && !correction {return nil}
        guard hits.count <= 2 else {return nil}
        let recent=AgendaDialogue.current(history,now:now)
        var previous = recent?.cards ?? []
        if edit || correction, let order = text.range(of:#"第[一二三四五六七八九十0-9]+[项个条件]"#,options:.regularExpression),
           let index = TaskDialogue.ordinal(String(text[order])) {
            guard previous.indices.contains(index) else {return LocalAgentPlan(state:state,text:"刚才的列表里没有这一项。")}
            previous = [previous[index]]
        }
        let existing = state.items.filter(isEditable)
        var chosen: Clock?
        if let match = hits.last {
            chosen = Clock(match, in: string)
            if chosen == nil && (reminder || edit) {throw DeskError("这个时刻无效。请检查小时和分钟。")}
        } else if let row = previous.only, let start = row.startAt {
            let stamp = String(PlanClock.stamp(start, calendar:calendar).suffix(5))
            let ns = stamp as NSString
            if let hit = clock.firstMatch(in: stamp, range: NSRange(location: 0, length: ns.length)) {
                chosen = Clock(hit, in: ns)
            }
        }
        guard let chosen else {return nil}
        let before = hits.isEmpty ? "" : string.substring(to: chosen.range.location)
        let after = hits.isEmpty ? "" : string.substring(from: NSMaxRange(chosen.range))
        let cue = before.range(of: "(?:" + period + #")\s*$"#, options:.regularExpression)
        var periodName = cue.map { String(before[$0]).trimmingCharacters(in: .whitespaces) }
        if hits.isEmpty {periodName = text.range(of: period,options:.regularExpression).map {String(text[$0])}}
        var prefix = before.replacingOccurrences(of: "(?:" + period + #")\s*$"#, with:"", options:.regularExpression)
        prefix = prefix.replacingOccurrences(of: #"^(?:(?:帮我|请|麻烦|把|将|给我|在|记一下|提醒我|叫我|今天|明天|后天|刚才的|之前的|那条|原来的|原来那条|待办|任务)[，,\s]*)+"#, with:"",options:.regularExpression)
            .replacingOccurrences(of: #"(的时间|的提醒|这件事|那个任务|的任务|改到|改成|改为|改在|调到|挪到|安排到|放到|推迟到|重新安排在|设为|时间|定在|在|今天|明天|后天|安排|改|往后推到|一下|提醒|到|[，,\s])+$"#,with:"",options:.regularExpression)
        let suffix = cleanTitle(after)
        let names = existing.filter { item in
            let name = key(item.title)
            return name.count >= 2 && text.localizedCaseInsensitiveContains(name)
        }
        let mostSpecific = names.filter { row in
            !names.contains { other in
                let k = key(other.title)
                return k.count > key(row.title).count && k.contains(key(row.title))
            }
        }
        let contextMatch = correction || edit || (prefix.isEmpty && suffix.isEmpty && !previous.isEmpty)
        let explicitTask = prefix.isEmpty && suffix.range(of:#"^(?:去|洗|写|开会|组会|看书|读书|检查|取|吃饭|提交|整理|出发|上课|出门|喝水|跑步|健身)"#,options:.regularExpression) != nil
        var title = suffix.isEmpty ? cleanTitle(prefix) : suffix
        let byPosition = TaskDialogue.ordinal(title) != nil
        if correction || edit {
            if let name = Set(mostSpecific.map { key($0.title) }).onlyElement { title = name }
            else if mostSpecific.count > 1 {return LocalAgentPlan(state:state,text:"想调整哪一项？请说具体任务名。")}
        }
        if contextMatch && (title.isEmpty || correction || byPosition || ["它","这个","那个","这项","这个任务","上一条"].contains(title)) && mostSpecific.isEmpty {
            if let card = previous.only {title = key(card.title)}
            else if history.isEmpty,let only = existing.only {title = key(only.title)}
            else {return LocalAgentPlan(state:state,text:"想改哪一项？说任务名和时间就可以。")}
        }
        let canonical = key(title)
        var matching = existing.filter {key($0.title) == canonical}
        if byPosition, let reference = previous.only {matching=matching.filter{$0.id==reference.id}}
        let known = !matching.isEmpty
        guard !canonical.isEmpty, known || reminder || contextMatch || explicitTask else {return nil}
        if !contextMatch && !prefix.isEmpty && !suffix.isEmpty {return nil}
        if !correction && has(#"并且|然后|顺便|另一项|另外|另加|再建|再加|新增|另设|同时|一共|两个|不用|不想|什么时候|几点|说说|帮我分析|不提醒|可不可以不"#) {return nil}
        if contextMatch && !known {return LocalAgentPlan(state:state,text:"找不到要调整的「"+canonical+"」。可以在计划里查看现有事项。")}
        if !known && (title.count > 64 || !(reminder || explicitTask) || title.contains("改到") || title.contains("的时候")) {return nil}

        let denyMorning = has(#"(?:不是|不可能是|不要|别设成)(?:明天)?(?:凌晨|早上|上午)"#)
        let pm = denyMorning && !has(#"(?:而是|是|改到|改成)上午"#)
        let tomorrow = has("明天|明早|明晚") && !has("不是明天|不可能是明天")
        let dayOffset = text.contains("后天") ? 2 : tomorrow ? 1 : 0
        let explicitDay = has("今天|今晚|明天|明早|明晚|后天")
        var base = calendar.date(byAdding:.day,value:dayOffset,to:now) ?? now
        if !explicitDay, edit, !correction, let prior = matching.only?.startAt, prior > now {base = prior}
        let hour = chosen.resolvedHour(periodName, afterPM:pm, now:now, calendar:calendar, futureDay:!calendar.isDate(base,inSameDayAs:now))
        if chosen.endsEvening(periodName) {base=calendar.date(byAdding:.day,value:1,to:base) ?? base}
        guard var start = calendar.date(bySettingHour:hour,minute:chosen.minute,second:0,of:base) else {return nil}
        if start < now {
            if explicitDay || correction || (edit && periodName == nil) {
                return LocalAgentPlan(state:state,text:"今天"+PlanClock.speech(start,calendar:calendar)+"已经过了。想改到几点？")
            }
            start = calendar.date(byAdding:.day,value:1,to:start) ?? start
        }
        var draft = state
        if matching.count > 1, correction, has("重复|两个|两条|多了|只要一个|就一个"),
           let malformed = previous.only, let copy = matching.first(where:{$0 == malformed}),
           copy.title.range(of:#"^的?时候(?:提醒我|叫我|通知我)"#,options:.regularExpression) != nil,
           copy.calendarEventID==nil,copy.projectID==nil,!copy.starred,copy.tags.isEmpty,
           copy.notes.isEmpty,copy.subtasks.isEmpty,copy.references?.isEmpty != false,
           let original = matching.first(where:{$0.startAt==nil && $0.id != copy.id}), matching.count == 2 {
            draft.items.removeAll{$0.id == copy.id}
            matching = [original]
        }
        if matching.count > 1, let undated = matching.filter({$0.startAt==nil}).only, reminder, !edit && !correction {
            matching = [undated]
        }
        if matching.count > 1 {
            return LocalAgentPlan(state:state,text:"有多条「"+canonical+"」。请点要改的那条旁边的「修改」。",items:matching)
        }
        let row: PlannedItem
        if let item = matching.first, let index = draft.items.firstIndex(where:{$0.id==item.id}) {
            let adjusted = AgentPlanning.honorBoundary(start,domain:item.domain,state:state,calendar:calendar)
            row = retimed(item, to:adjusted,calendar:calendar)
            draft.items[index] = row
        } else {
            let newTitle = reminder ? title.replacingOccurrences(of:#"^去(?=洗|写|改|做|交|收|取|买|喝|吃|查|读|看|打扫|整理|运动|跑步)"#,with:"",options:.regularExpression) : title
            let items = try AgentPlanning.make([AgentTimeBlock(title:newTitle,startAt:start,kind:reminder ? .reminder:.event)],state:state,calendar:calendar)
            row = items[0]
            draft.items.append(row)
        }
        let date = row.startAt ?? start
        let label = relativeTime(date,now:now,calendar:calendar)
        let reply = label + "，提醒你" + row.title + "。" + (QuietHours.contains(date.timeIntervalSince1970,calendar:calendar) ? "这个时段只显示文字。" : "")
        return LocalAgentPlan(state:draft,text:reply,items:[row],replan:known && draft != state)
    }

    static func relativeTime(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day],from:calendar.startOfDay(for:now),to:calendar.startOfDay(for:date)).day
        let prefix = [0:"今天",1:"明天",2:"后天"][days ?? -1] ?? String(LocalClock.day(date,calendar).suffix(5))
        return prefix + PlanClock.speech(date,calendar:calendar)
    }
}

private extension Array {
    var only: Element? {count == 1 ? first : nil}
}

private extension Set {
    var onlyElement: Element? {count == 1 ? first : nil}
}
