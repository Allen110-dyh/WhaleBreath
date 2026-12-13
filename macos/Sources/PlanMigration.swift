import Foundation

struct LegacyPlanData {
    var core: Data?
    var daily: Data?
    var life: Data?
}

enum PlanMigration {
    static func perform(_ source: LegacyPlanData, directory: URL?, at now: Date, calendar: Calendar) throws -> PlanState {
        let core = try source.core.map(dictionary) ?? [:]
        let daily = try source.daily.map(dictionary) ?? core["dailyRoutine"] as? [String: Any] ?? [:]
        let alarms = core["alarms"] as? [[String: Any]] ?? []
        let lists = daily["plans"] as? [String: [[String: Any]]] ?? [:]
        let settings = daily["settings"] as? [String: Any] ?? [:]
        let general = core["settings"] as? [String: Any] ?? [:]
        let life = try source.life.map(dictionary) ?? core["life"] as? [String: Any] ?? [:]
        var state = PlanState(briefingTopics:["AI 与大模型","财经与市场","数码与互联网"],migratedLegacy: true)
        if let old = settings["topics"] as? [String] {
            state.briefingTopics = old.map { ["ai":"AI 与大模型","finance":"财经与市场","technology":"数码与互联网"][$0] ?? $0 }
        }
        if let prefs=life["briefs"] as? [String:Any],let selected=prefs["selection"] as? [String] {
            let oldChannels=prefs["channels"] as? [[String:Any]] ?? []
            var aliases:[String:String]=[:], titles:[String]=[]
            for id in selected {
                let row=oldChannels.first{$0["id"] as? String==id}
                let base=row?["title"] as? String ?? BriefChannel.presets.first{$0.id==id}?.title ?? id
                var label=base,index=2
                while aliases[label] != nil {label=base+"（\(index)）";index+=1}
                aliases[label]=id;titles.append(label)
            }
            state.briefingTopics=titles;state.briefingTopicIDs=aliases
        }
        for value in alarms {
            guard let title = value["title"] as? String, !title.isEmpty else { continue }
            let key = value["id"] as? String ?? UUID().uuidString
            let start = timestamp(value["next"])
            var item = PlannedItem(id: UUID(uuidString: key) ?? UUID(), kind: .reminder, title: title,
                                   domain: LifeDomain.classify(title), startAt: start)
            item.legacyKey = "timed:" + key
            item.reminder.isEnabled = start != nil && ((value["enabled"] as? Bool) ?? true)
            item.repeatRule = repetition(value["recurrence"]) ?? legacyRule(value["rule"])
            if let start { item.reminder.spokenPrompt = item.spoken(at: start, calendar: calendar) }
            state.items.append(item)
        }
        for day in lists.keys.sorted() {
            for value in lists[day] ?? [] {
                guard let title = value["text"] as? String, !title.isEmpty else { continue }
                let key = value["id"] as? String ?? UUID().uuidString
                let clock = value["dueTime"] as? String
                let start = day == "inbox" ? nil : PlanClock.date(day + " " + (clock ?? "00:00"), calendar: calendar)
                let completed = value["done"] as? Bool ?? false
                var item = PlannedItem(id: UUID(uuidString: key) ?? UUID(), title: title, notes: value["notes"] as? String ?? "",
                                       domain: domain(tags: value["tags"] as? [String], title: title),
                                       isAllDay: clock == nil && start != nil, startAt: start,
                                       priority: ["high":1,"normal":2,"low":3][value["priority"] as? String ?? ""] ?? 2,
                                       repeatRule: repetition(value["repeatRule"]), isCompleted: completed,
                                       completedAt: timestamp(value["completedAt"]), calendarEventID: value["calendarEventID"] as? String)
                item.legacyKey = "task:" + key
                item.tags = value["tags"] as? [String] ?? []
                item.starred = value["starred"] as? Bool ?? false
                item.suppressOccurrence = timestamp(value["notifiedAt"])
                item.subtasks = (value["subtasks"] as? [[String: Any]] ?? []).compactMap { sub in
                    guard let title = sub["title"] as? String else { return nil }
                    return SubtaskItem(id: UUID(uuidString: sub["id"] as? String ?? "") ?? UUID(),
                                       title: title, isCompleted: sub["done"] as? Bool ?? false)
                }
                item.reminder.isEnabled = clock != nil && start != nil
                if item.reminder.isEnabled, let start {
                    item.reminder.spokenPrompt = item.spoken(at: start, calendar: calendar)
                }
                state.items.append(item)
            }
        }
        let routines: [(String, String, PlannedPurpose, Bool)] = [
            ("今日早报", settings["morningTime"] as? String ?? "09:30", .morningBrief, settings["morningEnabled"] as? Bool ?? true),
            ("晚间复盘", settings["eveningTime"] as? String ?? "00:00", .eveningBrief, settings["eveningEnabled"] as? Bool ?? true),
            ("午间简报", (life["briefs"] as? [String: Any])?["middayTime"] as? String ?? "12:30", .middayBrief,
             (life["briefs"] as? [String: Any])?["middayTime"] is String),
            ("起床", general["wake"] as? String ?? "08:30", .wake, general["wakeAlarm"] as? Bool ?? false),
            ("晨间护理", general["wake"] as? String ?? "08:30", .skinMorning, general["skinAM"] as? Bool ?? true),
            ("晚间护理", before(general["sleep"] as? String ?? "23:45",minutes:30), .skinEvening, general["skinPM"] as? Bool ?? true),
            ("睡前微日记", before(general["sleep"] as? String ?? "23:45",minutes:10), .miniDiary, false)
        ]
        for (title, clock, purpose, enabled) in routines {
            if let item = routine(title: title, clock: clock, purpose: purpose, enabled: enabled, after: now, calendar: calendar) {
                state.items.append(item)
            }
        }
        for row in life["customHabits"] as? [[String: Any]] ?? [] {
            if let title = row["title"] as? String, let clock = row["time"] as? String,
               var item = routine(title: title, clock: clock, purpose: .wellbeing,
                                  enabled: row["enabled"] as? Bool ?? true, after: now, calendar: calendar) {
                item.legacyKey = row["id"] as? String
                state.items.append(item)
            }
        }
        if let sunday=calendar.nextDate(after:now,matching:DateComponents(hour:20,minute:30,weekday:1),matchingPolicy:.nextTime) {
            var item=PlannedItem(kind:.routine,title:"温和周复盘",domain:.selfCare,startAt:sunday,
                                 repeatRule:RepeatRule(pattern:.weekly),purpose:.weeklyReflection)
            item.reminder.spokenPrompt="这周辛苦了。给下周留一点余地，回看看最近的安排吧。"
            state.items.append(item)
        }
        state.growth=GrowthState(skin:SkinCycle(anchor:calendar.startOfDay(for:now)))
        var IDs = Set<UUID>()
        for index in state.items.indices where !IDs.insert(state.items[index].id).inserted {
            state.items[index].id = UUID()
        }
        if let directory, source.core != nil || source.daily != nil {
            let backup = directory.appendingPathComponent("plan_legacy_archive.json")
            if !FileManager.default.fileExists(atPath: backup.path) {
                let payload: [String: Any] = [
                    "version": 1, "timedRecords": alarms, "dailyPlan": daily,
                    "customHabits":life["customHabits"] ?? [],"briefingRules":life["briefs"] ?? [:],
                    "migratedAt": ISO8601DateFormatter().string(from: now)
                ]
                try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]).write(to: backup, options: .atomic)
            }
        }
        return state
    }

    private static func before(_ clock:String,minutes:Int)->String {
        let minute=((LocalClock.minutes(clock) ?? 1425)-minutes+1440)%1440
        return String(format:"%02d:%02d",minute/60,minute%60)
    }

    static func routine(title: String, clock: String, purpose: PlannedPurpose, enabled: Bool, after date: Date,
                        calendar: Calendar, pattern: RepeatRule.Pattern = .daily) -> PlannedItem? {
        guard let times = LocalClock.minutes(clock),
              let start = calendar.nextDate(after: date, matching: DateComponents(hour: times / 60, minute: times % 60,
                                                                                 weekday:purpose == .weeklyReflection ? 1:nil),
                                            matchingPolicy: .nextTime) else { return nil }
        var item = PlannedItem(kind: .routine, title: title, domain: .selfCare, startAt: start,
                               repeatRule: RepeatRule(pattern:purpose == .weeklyReflection ? .weekly:pattern), purpose: purpose)
        item.reminder.isEnabled = enabled
        item.reminder.spokenPrompt = item.spoken(at: start, calendar: calendar)
        return item
    }
    private static func dictionary(_ data: Data) throws -> [String: Any] {
        guard let value = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return value
    }
    private static func timestamp(_ value: Any?) -> Date? {
        (value as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
    }
    private static func repetition(_ value: Any?) -> RepeatRule? {
        guard let value, JSONSerialization.isValidJSONObject(value),
              let bytes = try? JSONSerialization.data(withJSONObject: value) else { return nil }
        return try? JSONDecoder().decode(RepeatRule.self, from: bytes)
    }
    private static func legacyRule(_ value: Any?) -> RepeatRule? {
        guard let text = value as? String, let pattern = RepeatRule.Pattern(rawValue: text) else { return nil }
        return RepeatRule(pattern: pattern)
    }
    private static func domain(tags: [String]?, title: String) -> LifeDomain {
        switch tags?.first {
        case "work", "study": return .research
        case "health": return LifeDomain.classify(title) == .body ? .body : .selfCare
        case "social": return .joy
        case "finance", "shopping", "life": return .selfCare
        default: return LifeDomain.classify(title)
        }
    }
}
