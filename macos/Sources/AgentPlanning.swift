import Foundation

struct AgentTimeBlock: Codable {
    var title: String
    var startAt: Date?
    var endAt: Date?
    var domain: LifeDomain?
    var notes: String = ""
    var kind: PlannedItem.Kind = .task
    var projectID: UUID?
    var isAllDay = false
    var priority = 2
    var reminder: ReminderPolicy?
    var steps:[String]?
    var repeatRule: RepeatRule?
}

enum AgentPlanning {
    static func earliestResearchMinute(_ memory: AgentMemoryStore) -> Int? {
        let pattern = #"(?:上午|早上)?\s*(\d{1,2})(?:[:：](\d{2})|点|时)\s*(?:之前|以前|前)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        return memory.entries.compactMap { entry -> Int? in
            guard ["科研", "论文", "研究", "深度工作"].contains(where: entry.content.contains),
                  ["不排", "不安排", "不做", "别排", "不要"].contains(where: entry.content.contains) else { return nil }
            let text = entry.content as NSString
            guard let match = regex.firstMatch(in: entry.content, range: NSRange(location: 0, length: text.length)),
                  let hour = Int(text.substring(with: match.range(at: 1))), (0...23).contains(hour) else { return nil }
            let minutes = match.range(at: 2).location == NSNotFound ? 0 : Int(text.substring(with: match.range(at: 2))) ?? 0
            return hour * 60 + minutes
        }.max()
    }

    static func honorBoundary(_ start: Date, domain: LifeDomain, state: PlanState, calendar: Calendar) -> Date {
        guard domain == .research, let boundary = earliestResearchMinute(state.memory),
              LocalClock.minute(start, calendar) < boundary else { return start }
        return calendar.date(bySettingHour: boundary / 60, minute: boundary % 60, second: 0, of: start) ?? start
    }

    static func make(_ blocks: [AgentTimeBlock], state: PlanState, calendar: Calendar) throws -> [PlannedItem] {
        guard (1...64).contains(blocks.count) else { throw DeskError("请提供至少一项具体安排。") }
        let sorted = blocks.enumerated().sorted {
            let lhs = $0.element.startAt ?? .distantFuture, rhs = $1.element.startAt ?? .distantFuture
            return lhs == rhs ? $0.offset < $1.offset : lhs < rhs
        }.map(\.element)
        let starts = sorted.map { block in
            block.startAt.map { honorBoundary($0, domain: block.domain ?? LifeDomain.classify(block.title), state: state, calendar: calendar) }
        }
        let fixed = starts.compactMap { $0 }
        guard Set(fixed).count == fixed.count else { throw DeskError("有两项安排在同一时刻开始，请选不同的时间。") }
        return try sorted.enumerated().map { index, block in
            let title = try PlanClock.text(block.title, limit: 160)
            let domain = block.domain ?? LifeDomain.classify(title)
            var item = PlannedItem(kind: block.kind, title: title, notes: String(block.notes.prefix(4000)), domain: domain,
                                   projectID: block.projectID, isAllDay: block.isAllDay, startAt: starts[index],
                                   priority: min(3, max(1, block.priority)), repeatRule: block.repeatRule)
            if let steps=block.steps {item.subtasks=try Self.checklist(steps,existing:[])}
            if let start = item.startAt {
                var reminder = block.reminder ?? ReminderPolicy()
                if block.isAllDay && block.reminder == nil { reminder.isEnabled = false }
                if domain == .joy && reminder.endWarningMinutes == nil { reminder.endWarningMinutes = 5 }
                let shift = start.timeIntervalSince(block.startAt ?? start)
                let explicit = block.endAt?.addingTimeInterval(shift)
                let defaultEnd = start.addingTimeInterval(Double(domain.defaultMinutes(for: title)) * 60)
                let nextStarts = starts.compactMap { $0 }.filter { $0 > start }
                let following = nextStarts.min()
                if let explicit, let following, explicit > following {
                    throw DeskError("这两项明确指定的时间重叠了，可以改一下其中一项。")
                }
                item.endAt = explicit ?? (following.map { min(defaultEnd, $0) } ?? defaultEnd)
                if item.endAt! <= start { throw DeskError("结束时间应晚于开始时间。") }
                if reminder.spokenPrompt?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
                    reminder.spokenPrompt = item.spoken(at: start, calendar: calendar)
                }
                item.reminder = reminder
            } else {
                item.kind = block.kind == .routine ? .routine : .task
                item.reminder = ReminderPolicy(isEnabled: false)
            }
            return item
        }
    }

    /// Reuse a unique, undated task when a later instruction supplies its time.
    /// Explicitly separate items and recurring routines keep their own identities.
    static func place(_ rows: [PlannedItem], in state: inout PlanState, request: String,
                      calendar: Calendar) throws -> [PlannedItem] {
        var result: [PlannedItem] = []
        let separate = request.range(of: #"另(?:一|外|建|加)|再加|再建|再来|新的一条|再提醒一次"#, options: .regularExpression) != nil
        for row in rows {
            if !separate,let rule=row.repeatRule,let start=row.startAt {
                let matches=state.items.indices.filter{i in
                    let old=state.items[i]
                    return old.purpose==nil && !old.isCompleted && old.calendarEventID==nil && old.scheduling?.locked != true &&
                        ReminderTiming.key(old.title)==ReminderTiming.key(row.title) &&
                        (old.startAt==nil || old.startAt==start) && (old.repeatRule==nil || old.repeatRule==rule) &&
                        (row.projectID==nil || old.projectID==row.projectID)
                }
                guard matches.count<=1 else{throw DeskError("存在多条同名安排，请先查询具体编号。")}
                if let index=matches.first {
                    var old=state.items[index]
                    if old.startAt==nil {
                        old=ReminderTiming.retimed(old,to:start,end:row.endAt,calendar:calendar,punctual:false)
                        if old.notes.isEmpty {old.notes=row.notes}
                        if old.subtasks.isEmpty {old.subtasks=row.subtasks}
                        if old.projectID==nil {old.projectID=row.projectID}
                    }
                    old.repeatRule=rule;state.items[index]=old;result.append(old)
                }else{state.items.append(row);result.append(row)}
                continue
            }
            guard !separate, let start = row.startAt, ReminderTiming.isEditable(row), !row.isAllDay else {
                state.items.append(row)
                result.append(row)
                continue
            }
            let title = ReminderTiming.key(row.title)
            let matches = state.items.indices.filter { index in
                let old = state.items[index]
                return ReminderTiming.isEditable(old) && ReminderTiming.key(old.title) == title &&
                    (row.projectID == nil || old.projectID == row.projectID) &&
                    (old.startAt == nil || old.startAt == start)
            }
            guard matches.count <= 1 else { throw DeskError("有多条同名事项，请在要改的那条旁边点「修改」。") }
            if let index = matches.first {
                let old = state.items[index]
                var updated = ReminderTiming.retimed(old, to:start, end:old.startAt == nil ? row.endAt : nil,
                                                       calendar:calendar, punctual:false)
                if old.startAt == nil {
                    updated.reminder.triggerOffsetMinutes = row.reminder.triggerOffsetMinutes
                    if updated.projectID == nil {updated.projectID = row.projectID}
                    if updated.notes.isEmpty {updated.notes = row.notes}
                    if updated.subtasks.isEmpty {updated.subtasks = row.subtasks}
                }
                state.items[index] = updated
                result.append(updated)
            } else {
                state.items.append(row)
                result.append(row)
            }
        }
        return result
    }

    static func checklist(_ titles:[String],existing:[SubtaskItem]) throws->[SubtaskItem] {
        guard titles.count<=8 else{throw DeskError("一项待办最多拆成八个步骤。")}
        var seen=Set<String>(),result:[SubtaskItem]=[]
        for raw in titles {
            let title=try PlanClock.text(raw,limit:120)
            guard seen.insert(title).inserted else{continue}
            result.append(existing.first(where:{$0.title==title}) ?? SubtaskItem(title:title))
        }
        return existing.filter{$0.isCompleted && !seen.contains($0.title)}+result
    }

    static func overlaps(_ items: [PlannedItem]) -> [(UUID, UUID)] {
        let sorted = items.filter { !$0.isCompleted && !$0.isAllDay && $0.startAt != nil && $0.endAt != nil }
            .sorted { $0.startAt! < $1.startAt! }
        var pairs: [(UUID, UUID)] = []
        for (index, first) in sorted.enumerated() {
            for next in sorted.dropFirst(index + 1) {
                guard next.startAt! < first.endAt! else { break }
                pairs.append((first.id, next.id))
            }
        }
        return pairs
    }
}

struct LocalAgentPlan {
    var state: PlanState
    var text: String
    var items: [PlannedItem] = []
    var replan = false
}

final class LocalLifeInterpreter: @unchecked Sendable {
    // Keep the language parser and its JavaScript context on one serial queue.
    private static let queue=DispatchQueue(label:"local.whalebreath.local-planning",qos:.userInitiated)
    private let language: DeskLanguage
    init(language: DeskLanguage = DeskLanguage()) { self.language = language }

    func parseAsync(_ input:String,state:PlanState,now:Date,calendar:Calendar) async throws ->LocalAgentPlan? {
        try await withCheckedThrowingContinuation { continuation in
            Self.queue.async {
                continuation.resume(with:Result {try self.parseOnQueue(input,state:state,now:now,calendar:calendar)})
            }
        }
    }

    func parse(_ input: String, state: PlanState, now: Date, calendar: Calendar) throws -> LocalAgentPlan? {
        try Self.queue.sync {try parseOnQueue(input,state:state,now:now,calendar:calendar)}
    }

    private func parseOnQueue(_ input:String,state:PlanState,now:Date,calendar:Calendar) throws -> LocalAgentPlan? {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !WorkspaceIntents.forbidsWrites(raw) else{return nil}
        if let reminder = try ReminderTiming.evaluate(raw,state:state,history:[],now:now,calendar:calendar) {return reminder}
        let time = now.timeIntervalSince1970
        var draft = state
        if raw.contains("今晚"),(raw.contains("皮肤") || raw.contains("护肤")),
           let override=first(#"(?:改成|改为|换成|先做)[：:\s]*(.+)$"#,raw)?[1] {
            try GrowthPlan.overrideSkin(override,state:&draft,on:now,calendar:calendar)
            return LocalAgentPlan(state:draft,text:"今晚的护肤已改成「\(override)」。下次仍按原循环。")
        }
        if raw.contains("早报"),
           let topics = first(#"把(.+?)(?:加进|加入|放进|加到)(?:我(?:的)?)?早报"#, raw)?[1] {
            let names = topics.components(separatedBy: CharacterSet(charactersIn: "和、，,与及")).map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty }
            for title in names where !draft.briefingTopics.contains(title) { draft.briefingTopics.append(String(title.prefix(90))) }
            return LocalAgentPlan(state: draft, text: "已把" + names.joined(separator: "、") + "加入早报。")
        }
        if raw.range(of: #"不排|不要安排|只想安排|我喜欢|我通常|我偏好|请记住|我习惯"#, options: .regularExpression) != nil,
           raw.range(of: #"今天|明天|后天|排一下|提醒我"#, options: .regularExpression) == nil {
            let category: UserMemoryEntry.Category = raw.contains("不排") || raw.contains("不要") ? .boundary : .preference
            try draft.memory.upsert(UserMemoryEntry(category: category, content: raw, source: "用户口述", updatedAt: now), automatic: true)
            return LocalAgentPlan(state: draft, text: "这条偏好已收进记忆本。")
        }
        if raw.range(of: #"有什么安排|有什么计划|查看.{0,5}日程|今天待办|明天安排|我的计划"#, options: .regularExpression) != nil {
            let next = calendar.date(byAdding: .day, value: raw.contains("明天") ? 1 : 0, to: now) ?? now
            let start = calendar.startOfDay(for: next)
            let lower = raw.contains("下午") ? calendar.date(byAdding: .hour, value: 12, to: start) ?? start : start
            let upper = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
            let rows = draft.items.filter { !$0.isCompleted }.compactMap { item -> PlannedItem? in
                guard let occurrence=item.starts(between:lower,and:upper,calendar:calendar).first else{return nil}
                var result=item
                result.startAt=occurrence
                if item.endAt != nil {result.endAt=occurrence.addingTimeInterval(item.duration)}
                return result
            }.sorted { ($0.startAt ?? upper) < ($1.startAt ?? upper) }
            let text = rows.isEmpty ? "这段时间还空着。" : rows.map {
                ($0.startAt.map { String(PlanClock.stamp($0, calendar: calendar).suffix(5)) } ?? "") + " " + $0.title
            }.joined(separator: "\n")
            return LocalAgentPlan(state: draft, text: text)
        }
        if language.asksForInformation(raw) { return nil }
        if !["每天","工作日","每周","每月"].contains(where:raw.contains),
           let itinerary = itinerary(raw, at: now, calendar: calendar), !itinerary.isEmpty {
            let items = try AgentPlanning.make(itinerary, state: draft, calendar: calendar)
            let placed = try AgentPlanning.place(items,in:&draft,request:raw,calendar:calendar)
            return LocalAgentPlan(state:draft,text:"已安排。",items:placed,replan:placed.contains { row in state.items.contains{$0.id==row.id} })
        }
        if case .actions(let actions) = language.interpret(raw, at: time, cal: calendar) {
            var blocks: [AgentTimeBlock] = []
            for action in actions {
                switch action.kind {
                case .timer:
                    blocks.append(AgentTimeBlock(title: action.text, startAt: now.addingTimeInterval(Double(action.minutes * 60)), kind: .reminder))
                case .at:
                    blocks.append(AgentTimeBlock(title: action.text, startAt: PlanClock.date(action.when, calendar: calendar), kind: .event))
                case .daily, .weekdays:
                    guard let start = LocalClock.next(action.when, rule: action.kind.rawValue, after: now, cal: calendar) else { return nil }
                    blocks.append(AgentTimeBlock(title: action.text, startAt: start, kind: .routine,
                                                 repeatRule: RepeatRule(pattern: action.kind == .daily ? .daily : .weekdays)))
                case .morningTime, .eveningTime:
                    let purpose: PlannedPurpose = action.kind == .morningTime ? .morningBrief : .eveningBrief
                    let current=draft.items.first{$0.purpose==purpose}
                    if var item=PlanMigration.routine(title: purpose == .morningBrief ? "今日早报" : "晚间复盘",
                                                      clock: action.when, purpose: purpose, enabled: current?.reminder.isEnabled ?? true,
                                                      after: now, calendar: calendar) {
                        if let current {item.id=current.id}
                        if let index=draft.items.firstIndex(where:{$0.id==item.id}) {draft.items[index]=item}
                        else {draft.items.append(item)}
                        return LocalAgentPlan(state:draft,text:"时间已更新。",items:[item],replan:true)
                    }
                    return nil
                case .retime:
                    let eligible=draft.items.indices.filter{ReminderTiming.isEditable(draft.items[$0]) && draft.items[$0].startAt != nil}
                    guard eligible.count==1, let index=eligible.first else {
                        return LocalAgentPlan(state:state,text:"想改哪一项？请说任务名和新的时间。",items:eligible.prefix(6).map{draft.items[$0]})
                    }
                    guard let start = action.minutes > 0 ? now.addingTimeInterval(Double(action.minutes*60)) :
                            PlanClock.date(action.when, calendar: calendar) else { return nil }
                    let current=draft.items[index]
                    let shifted=AgentPlanning.honorBoundary(start, domain: current.domain, state: draft, calendar: calendar)
                    draft.items[index]=ReminderTiming.retimed(current,to:shifted,calendar:calendar)
                    return LocalAgentPlan(state:draft,text:"时间已更新。",items:[draft.items[index]],replan:true)
                case .cancelLast:
                    let matches=draft.items.indices.filter{ReminderTiming.isEditable(draft.items[$0]) && draft.items[$0].reminder.isEnabled}
                    guard matches.count==1,let index=matches.first else {return LocalAgentPlan(state:state,text:"要关闭哪一项提醒？")}
                    draft.items[index].reminder.isEnabled=false
                    draft.items[index].snoozedUntil=nil
                    return LocalAgentPlan(state:draft,text:"已关闭这项提醒。",items:[draft.items[index]],replan:true)
                case .note, .pause:
                    blocks.append(AgentTimeBlock(title:action.text,startAt:nil,notes:action.kind == .pause ? "下次停笔后处理":"回来先做"))
                }
            }
            let items = try AgentPlanning.make(blocks, state: draft, calendar: calendar)
            let placed = try AgentPlanning.place(items,in:&draft,request:raw,calendar:calendar)
            return LocalAgentPlan(state:draft,text:"已记下。",items:placed,replan:placed.contains { row in state.items.contains{$0.id==row.id} })
        }
        if let match = first(#"(?:安排|排|帮我排)(?:一下)?\s*(今天|明天|后天)(凌晨|早上|上午|中午|下午|傍晚|晚上)(.+)"#, raw),
           let date = calendar.date(byAdding: .day, value: dayOffset(match[1]), to: now) {
            if state.autonomy.completionStyle == .askWhenMissing {
                return LocalAgentPlan(state:state,text:"这项安排希望几点开始？")
            }
            let title = match[3]
            let hour = ["凌晨":6,"早上":9,"上午":9,"中午":12,"下午":14,"傍晚":18,"晚上":19][match[2]] ?? 9
            let start = calendar.date(bySettingHour:hour,minute:0,second:0,of:date)
            let items=try AgentPlanning.make([AgentTimeBlock(title:title,startAt:start)],state:draft,calendar:calendar)
            draft.items += items
            return LocalAgentPlan(state:draft,text:"已安排。",items:items)
        }
        if let match=first(#"^(?:请)?(?:帮我)?(?:记一下|先记下|记下|加个待办|记个待办|提醒我|记一下待办)[：:\s]*(.+)$"#,raw) {
            let original=match[1]
            let title=original.replacingOccurrences(of:#"^(?:这周|本周|这星期|这几天|最近|回头|找时间)(?:要|得|记得)?"#,with:"",options:.regularExpression)
            let items=try AgentPlanning.make([AgentTimeBlock(title:title,startAt:nil,notes:title==original ? "":original)],
                                             state:draft,calendar:calendar)
            draft.items += items
            return LocalAgentPlan(state:draft,text:"已记进未排期清单。",items:items)
        }
        return nil
    }

    private func itinerary(_ raw: String, at now: Date, calendar: Calendar) -> [AgentTimeBlock]? {
        let pattern = #"(今天|明天|后天)?(凌晨|早上|上午|中午|下午|傍晚|晚上)?\s*([0-9零〇一二两三四五六七八九十]{1,3})(?:[:：]([0-5][0-9])|(?:点|时)(半|[0-9零〇一二两三四五六七八九十]{1,3}分)?)"#
        guard let regex=try? NSRegularExpression(pattern:pattern) else{return nil}
        let text=raw as NSString,matches=regex.matches(in:raw,range:NSRange(location:0,length:text.length))
        guard !matches.isEmpty else{return nil}
        var day=0,period="",last:Date?
        var output:[AgentTimeBlock]=[]
        for (index,match) in matches.enumerated() {
            func group(_ i:Int)->String {match.range(at:i).location==NSNotFound ? "" : text.substring(with:match.range(at:i))}
            if !group(1).isEmpty {day=dayOffset(group(1))}
            if !group(2).isEmpty {period=group(2)}
            guard let hourValue=parseNumber(group(3)), let base=calendar.date(byAdding:.day,value:day,to:now) else{return nil}
            if index==0,period.isEmpty,group(4).isEmpty,(1...11).contains(hourValue) {return nil}
            var hour=hourValue
            if ["下午","晚上","傍晚"].contains(period) && hour<12 {hour += 12}
            if period=="中午" && hour<6 {hour += 12}
            if period=="凌晨" && hour==12 {hour=0}
            let minute=group(5)=="半" ? 30 : Int(group(4)) ?? parseNumber(String(group(5).dropLast())) ?? 0
            guard (0...23).contains(hour),(0...59).contains(minute),
                  var start=calendar.date(bySettingHour:hour,minute:minute,second:0,of:base) else{return nil}
            if let last,start<=last,group(2).isEmpty,group(4).isEmpty,group(1).isEmpty,hour<12,
               let afternoon=calendar.date(byAdding:.hour,value:12,to:start),afternoon>last {
                start=afternoon;period="下午"
            }
            if let last,start<=last {return nil}
            if index==0,start<now,!raw.contains("今天"),group(1).isEmpty {
                start=calendar.date(byAdding:.day,value:1,to:start) ?? start
                day=1
            }
            guard start>=now else{return nil}
            let from=NSMaxRange(match.range),to=index+1<matches.count ? matches[index+1].range.location : text.length
            let clause=text.substring(with:NSRange(location:from,length:to-from))
                .trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            let title=ReminderTiming.cleanTitle(clause.replacingOccurrences(of:#"\s*(?:然后|接着|之后|再)$"#,with:"",options:.regularExpression))
            guard !title.isEmpty,title != "到",title != "至",!title.hasPrefix("之后"),!title.hasPrefix("前") else{return nil}
            output.append(AgentTimeBlock(title:title,startAt:start,kind:.event))
            last=start
        }
        return output
    }
    private func dayOffset(_ text:String)->Int {text=="明天" ? 1 : text=="后天" ? 2 : 0}
    private func parseNumber(_ text:String)->Int? {
        let digits:[Character:Int]=["零":0,"〇":0,"一":1,"二":2,"两":2,"三":3,"四":4,"五":5,"六":6,"七":7,"八":8,"九":9]
        if let number=Int(text) {return number}
        if text=="十" {return 10}
        let parts=text.split(separator:"十",omittingEmptySubsequences:false)
        if parts.count==2 {return (parts[0].first.flatMap{digits[$0]} ?? 1)*10+(parts[1].first.flatMap{digits[$0]} ?? 0)}
        if text.count==1 {return text.first.flatMap{digits[$0]}}
        return nil
    }
    private func first(_ pattern:String,_ text:String)->[String]? {
        let value=text as NSString
        guard let regular=try? NSRegularExpression(pattern:pattern),
              let match=regular.firstMatch(in:text,range:NSRange(location:0,length:value.length)) else{return nil}
        return (0..<match.numberOfRanges).map { match.range(at:$0).location==NSNotFound ? "" : value.substring(with:match.range(at:$0)) }
    }
}

enum QuickPlanPreview {
    private static let interpreter=LocalLifeInterpreter()

    static func read(_ text:String,state:PlanState,calendar:Calendar) async ->String? {
        let result=try? await interpreter.parseAsync(text,state:state,now:Date(),calendar:calendar)
        return result?.items.first.map { item in
            (item.startAt.map {PlanClock.stamp($0,calendar:calendar)+"  "} ?? "未排期  ")+item.title
        }
    }
}
