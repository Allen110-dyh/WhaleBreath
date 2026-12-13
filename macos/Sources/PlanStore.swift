import Foundation
import Combine

enum LifeDomain: String, Codable, CaseIterable, Identifiable {
    case research, body, horizon, joy, selfCare
    var id: Self { self }
    var title: String {
        switch self {
        case .research: return "科研"
        case .body: return "体能"
        case .horizon: return "视野"
        case .joy: return "松弛"
        case .selfCare: return "自护"
        }
    }
    var colorHex: String {
        switch self {
        case .research: return "#23639F"
        case .body: return "#307854"
        case .horizon: return "#AA690F"
        case .joy: return "#7752AB"
        case .selfCare: return "#827568"
        }
    }
    var icon: String {
        switch self {
        case .research: return "book"
        case .body: return "figure.run"
        case .horizon: return "lightbulb"
        case .joy: return "moon.stars"
        case .selfCare: return "heart"
        }
    }
    static func classify(_ title: String) -> Self {
        let groups: [(Self, [String])] = [
            (.selfCare, ["护肤","洗漱","拉伸","喝水","补水","杂事","防晒","家务","还款","交费","呼吸","睡前","维生素"]),
            (.body, ["健身","跑步","打球","羽毛球","游泳","运动","训练","散步","瑜伽","体态"]),
            (.joy, ["观展","聚餐","娱乐","刷视频","看视频","游戏","电影","散心","哔哩哔哩"]),
            (.horizon, ["跨界","阅读","知识","学习","练英语","英语","历史","读书"]),
            (.research, ["科研","论文","仿真","写作","组会","会议","开会","报告","实验","投稿","返修","工作","研究"])
        ]
        return groups.first(where: { _, words in words.contains { title.localizedCaseInsensitiveContains($0) } })?.0 ?? .selfCare
    }
    func defaultMinutes(for title: String) -> Int {
        switch self {
        case .research: return ["组会","会议","开会"].contains(where: title.contains) ? 60 :
            (["仿真","论文","写作"].contains(where: title.contains) ? 120 : 90)
        case .body: return 60
        case .joy: return ["观展","电影","聚餐"].contains(where: title.contains) ? 90 : 60
        case .selfCare: return ["杂事","家务"].contains(where: title.contains) ? 30 : 15
        case .horizon: return 30
        }
    }
}

struct ReminderPolicy: Codable, Equatable {
    var isEnabled = true
    var triggerOffsetMinutes = 0
    var endWarningMinutes: Int?
    var chimeStyle = "gentle_chime"
    var voiceEnabled = true
    var spokenPrompt: String?
    var popupLevel = 1
}

struct LifeProject: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var domain: LifeDomain
    var colorHex: String
    var startDate: Date?
    var endDate: Date?
    var stage: String?
    var revisionRound: Int?
    var isArchived = false
    var revisionChecklist: [SubtaskItem] = []
    var priority:Int?
    var goal:String?
    var notes:String?
}

struct SubtaskItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var isCompleted = false
    var completedAt: Date?

    static func edited(_ text:String,keeping previous:[Self])->[Self] {
        // Reuse an old row at most once, even when two lines have the same label.
        var rows=Dictionary(grouping:previous.reversed(),by:\.title)
        var used=Set<UUID>()
        return text.split(whereSeparator:\.isNewline).compactMap{line in
            let title=line.trimmingCharacters(in:.whitespaces)
            guard !title.isEmpty else{return nil}
            var next=rows[title]?.popLast() ?? Self(title:title)
            if !used.insert(next.id).inserted {next.id=UUID()}
            return next
        }
    }
}

enum PlannedPurpose: String, Codable {
    case morningBrief, eveningBrief, middayBrief, wake, wellbeing, skinMorning, skinEvening, weeklyReflection, miniDiary
    case microStretch, posture, mindfulSmile, breathing, focusEnd, focusRestEnd
}

struct PlannedItem: Identifiable, Codable, Equatable {
    enum Kind: String, Codable, CaseIterable { case task, event, reminder, routine }
    var id = UUID()
    var kind: Kind = .task
    var title: String
    var notes = ""
    var domain: LifeDomain
    var projectID: UUID?
    var isAllDay = false
    var startAt: Date?
    var endAt: Date?
    var priority = 2
    var repeatRule: RepeatRule?
    var subtasks: [SubtaskItem] = []
    var reminder = ReminderPolicy()
    var isCompleted = false
    var completedAt: Date?
    var calendarEventID: String?
    var purpose: PlannedPurpose?
    var tags: [String] = []
    var starred = false
    // The delivery time can fall on a different day from the occurrence.
    var snoozedUntil: Date? {
        didSet {if snoozedUntil==nil {snoozedOccurrence=nil}}
    }
    var snoozedOccurrence: Date?
    var suppressOccurrence: Date?
    var lastCompletion: Date?
    // Occurrence day -> time explicitly marked done. Keep prior repetitions
    // visible in reviews when lastCompletion advances to another day.
    var completionHistory: [String:Date]?
    var legacyKey: String?
    var timerBeganAt: Date?
    var references:[AgentReference]?
    var scheduling:TaskScheduling?
    /// Only explicit exceptions to a repeating item. Skipping one is not completion.
    var skippedDays:Set<String>?

    var duration: TimeInterval {
        guard let startAt, let endAt else { return 0 }
        return max(0, endAt.timeIntervalSince(startAt))
    }
    func starts(between lower: Date, and upper: Date, calendar: Calendar) -> [Date] {
        guard let anchor = startAt, anchor < upper else { return [] }
        guard let repeatRule else { return anchor >= lower ? [anchor] : [] }
        var starts = anchor >= lower && repeatRule.first(onOrAfter:anchor,calendar:calendar)==anchor ? [anchor] : []
        var next = max(anchor, lower.addingTimeInterval(-1))
        for _ in 0..<400 {
            guard let occurrence = repeatRule.next(after: next, anchoredTo: anchor, calendar: calendar),
                  occurrence > next, occurrence < upper else { break }
            starts.append(occurrence)
            next = occurrence
        }
        guard let skippedDays,!skippedDays.isEmpty else{return starts}
        return starts.filter{!skippedDays.contains(LocalClock.day($0,calendar))}
    }
    func spoken(at date: Date, calendar: Calendar) -> String {
        let clock = PlanClock.speech(date, calendar: calendar)
        if let prompt = reminder.spokenPrompt, !prompt.isEmpty, prompt != clock + "了，该" + title + "啦。" {
            return prompt
        }
        return clock + "，" + title + "。"
    }
    mutating func refreshReminder(after previous:PlannedItem,calendar:Calendar) {
        let moved=startAt != previous.startAt || repeatRule != previous.repeatRule || isAllDay != previous.isAllDay
        if moved || !reminder.isEnabled || reminder.triggerOffsetMinutes != previous.reminder.triggerOffsetMinutes {
            snoozedUntil=nil
        }
        if moved,repeatRule==nil {suppressOccurrence=nil}
        guard moved || title != previous.title,let start=previous.startAt,
              let prompt=reminder.spokenPrompt,prompt==previous.reminder.spokenPrompt else{return}
        let clock=PlanClock.speech(start,calendar:calendar)
        if prompt==clock+"，"+previous.title+"。" || prompt==clock+"了，该"+previous.title+"啦。" {
            reminder.spokenPrompt=nil
        }
    }
}

struct AgentAutonomySettings: Codable, Equatable {
    enum ExecutionMode: String, Codable, CaseIterable { case autoExecute, confirmReplan, adviseOnly }
    enum CoachingTone: String, Codable, CaseIterable { case gentle, scientific, strictCoach }
    enum CompletionStyle: String, Codable, CaseIterable { case proactiveFill, askWhenMissing }

    var executionMode: ExecutionMode = .autoExecute
    var enableHabitCoaching = true
    var coachingDimensions: Set<LifeDomain> = Set(LifeDomain.allCases)
    var coachingTone: CoachingTone = .scientific
    var completionStyle: CompletionStyle = .proactiveFill
    var maxDailyProactiveNudges = 2
    var sprintMuteUntil: Date?
}

struct UserMemoryEntry: Identifiable, Codable, Equatable {
    enum Category: String, Codable, CaseIterable {
        case profile, energyCurve, activeProject, habitPattern, preference, boundary
        var title: String {
            switch self {
            case .profile: return "个人资料"
            case .energyCurve: return "精力节律"
            case .activeProject: return "进行中的课题"
            case .habitPattern: return "习惯"
            case .preference: return "偏好"
            case .boundary: return "边界"
            }
        }
    }
    var id = UUID()
    var category: Category
    var content: String
    var source: String
    var updatedAt = Date()
    var pinnedByUser = false
}

struct AgentMemoryStore: Codable, Equatable {
    var entries: [UserMemoryEntry] = []
    var profileLayer: [UserMemoryEntry] { entries.filter { $0.pinnedByUser || $0.category == .profile || $0.category == .boundary } }
    var learningLayer: [UserMemoryEntry] { entries.filter { $0.source == "行为学习" && !profileLayer.contains($0) } }
    var conversationLayer: [UserMemoryEntry] { entries.filter { !profileLayer.contains($0) && $0.source != "行为学习" } }

    mutating func upsert(_ entry: UserMemoryEntry, automatic: Bool) throws {
        var entry = entry
        entry.content = try PlanClock.text(entry.content, limit: 600)
        if let index = entries.firstIndex(where: { $0.id == entry.id || ($0.category == entry.category && $0.content == entry.content) }) {
            guard !automatic || !entries[index].pinnedByUser else { return }
            let original = entries[index]
            entry.id = original.id
            if automatic && original.source == "用户口述" && entry.source == "行为学习" { return }
            entries[index] = entry
        } else {
            entries.append(entry)
        }
    }
    func context(limit: Int = 16) -> [UserMemoryEntry] {
        let rest = entries.filter { !profileLayer.contains($0) }.sorted { $0.updatedAt > $1.updatedAt }
        return Array((profileLayer + rest).prefix(limit))
    }
}

struct WellbeingEvent: Codable, Equatable, Identifiable {
    var id = UUID()
    let domain: LifeDomain
    let title: String
    let at: Date
    var minutes: Int?
    var habitKey:String?
    var plannedItemID:UUID?
}

struct KnowledgeCapsule: Codable, Equatable, Identifiable {
    var id = UUID()
    let day: String
    let topic: String
    let title: String
    let text: String
    var source: URL?
    var saved = false
    var collectedFrom:String?
}

struct HabitNudge: Codable, Equatable, Identifiable {
    var id = UUID()
    let domain: LifeDomain
    let text: String
    let at: Date
}

struct PlanState: Codable, Equatable {
    var items: [PlannedItem] = []
    var projects: [LifeProject] = []
    var memory = AgentMemoryStore()
    var autonomy = AgentAutonomySettings()
    var briefingTopics: [String] = []
    var briefingTopicIDs: [String:String]?
    var wellbeing: [WellbeingEvent] = []
    var capsules: [KnowledgeCapsule] = []
    var nudges: [HabitNudge] = []
    var growth: GrowthState?
    var milestones: [Milestone]?
    var migratedLegacy = false

    mutating func setCompletion(index:Int,completed:Bool,at date:Date,occurrence:Date?,calendar:Calendar)throws {
        let old=items[index], stamp=occurrence ?? date
        if old.repeatRule != nil {
            let occurrenceDay=LocalClock.day(stamp,calendar)
            var history=old.completionHistory ?? [:]
            if let last=old.lastCompletion {
                history[LocalClock.day(old.suppressOccurrence ?? last,calendar)]=last
            }
            let already=history[occurrenceDay] != nil || (old.suppressOccurrence.map{calendar.isDate($0,inSameDayAs:stamp)} ?? false)
            guard already != completed else{return}
            history[occurrenceDay]=completed ? date:nil
            let cutoff=calendar.date(byAdding:.day,value:-35,to:date) ?? .distantPast
            history=history.filter{$0.value>=cutoff}
            items[index].completionHistory=history.isEmpty ? nil:history
            if completed || old.suppressOccurrence.map({calendar.isDate($0,inSameDayAs:stamp)}) == true {
                items[index].suppressOccurrence=completed ? stamp:nil
                items[index].lastCompletion=completed ? date:nil
            }
            if old.snoozedOccurrence.map({calendar.isDate($0,inSameDayAs:stamp)}) ?? true {
                items[index].snoozedUntil=nil
            }
        } else {
            guard old.isCompleted != completed else{return}
            items[index].isCompleted=completed;items[index].completedAt=completed ? date:nil
            items[index].snoozedUntil=nil
        }
        let key:String?
        switch old.purpose {
        case .wellbeing:key=old.id.uuidString
        case .skinMorning:key="skinAM"
        case .skinEvening:key="skinPM"
        case .microStretch:key="stretch"
        case .mindfulSmile:key="smile"
        case .posture:key="posture"
        case .breathing:key="breathing"
        default:key=nil
        }
        if let key {
            if completed {
                if try HabitLedger.record(title:old.title,key:key,domain:old.domain,minutes:nil,at:date,in:&self) {
                    wellbeing[wellbeing.count-1].plannedItemID=old.id
                }
            } else if let index=wellbeing.lastIndex(where:{$0.plannedItemID==old.id &&
                (old.repeatRule==nil || calendar.isDate($0.at,inSameDayAs:old.completionHistory?[LocalClock.day(stamp,calendar)] ?? stamp))}) {
                wellbeing.remove(at:index)
            }
        }
    }
}

struct PlanUndo: Codable, Equatable, Identifiable {
    var id = UUID()
    let caption: String
    let before: PlanState
    let after: PlanState
}

enum PlanClock {
    static func text(_ raw: String, limit: Int) throws -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= limit, !AssistantPrivacy.containsSecret(value) else {
            throw DeskError("请输入有效内容，密钥请留在安全输入框。")
        }
        return value
    }
    static func stamp(_ date: Date, calendar: Calendar) -> String {
        AssistantDates.stamp(date.timeIntervalSince1970, cal: calendar)
    }
    static func date(_ text: String, calendar: Calendar) -> Date? {
        let adjusted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let date = AssistantDates.date(adjusted, cal: calendar) { return Date(timeIntervalSince1970: date) }
        if adjusted.count == 10, let date = AssistantDates.date(adjusted + " 00:00", cal: calendar) {
            return Date(timeIntervalSince1970: date)
        }
        let iso = ISO8601DateFormatter()
        return iso.date(from: adjusted)
    }
    static func speech(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour,.minute], from: date)
        let h = c.hour ?? 0, m = c.minute ?? 0
        let period = h < 6 ? "凌晨" : h < 12 ? "上午" : h < 18 ? "下午" : "晚上"
        return period + String(h % 12 == 0 ? 12 : h % 12) + "点" + (m == 0 ? "" : m == 30 ? "半" : "\(m)分")
    }
}

@MainActor final class PlanStore: ObservableObject {
    private struct Saved: Codable, Equatable {
        var state = PlanState()
        var revision = 0
        var undo: [PlanUndo] = []
        var delivered: [String: Date] = [:]
        var indexedSpokenProjects:Bool?
        var automaticRuns:[SmartRun]?
    }
    let directory: URL?
    private var saved: Saved
    private var pending: Task<Void, Never>?
    private nonisolated static let io = DispatchQueue(label: "local.whalebreath.plan-storage", qos: .utility)
    @Published private(set) var revision: Int
    private(set) var projectionError: String?
    private(set) var readOnlyReason: String?
    var state: PlanState { saved.state }
    var latestUndo: PlanUndo? { saved.undo.last }
    var automaticRuns:[SmartRun] {saved.automaticRuns ?? []}
    var delivered: [String: Date] { saved.delivered }

    convenience init() { self.init(directory: nil, saved: Saved(), failure: nil, projectionFailure: nil) }

    private init(directory: URL?, saved: Saved, failure: String?, projectionFailure: String?) {
        self.directory = directory
        self.saved = saved
        revision = saved.revision
        readOnlyReason = failure
        projectionError = projectionFailure
    }

    static func open(directory: URL?, migration: (@Sendable () throws -> PlanState)? = nil) async -> PlanStore {
        let (saved, failure, projectionFailure) = await withCheckedContinuation { continuation in
            io.async { continuation.resume(returning: read(directory: directory, migration: migration)) }
        }
        return PlanStore(directory: directory, saved: saved, failure: failure, projectionFailure: projectionFailure)
    }

    private nonisolated static func read(directory: URL?, migration: (() throws -> PlanState)?) -> (Saved, String?, String?) {
        var content = Saved()
        do {
            if let directory {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let url = directory.appendingPathComponent("plan_store.json")
                if FileManager.default.fileExists(atPath: url.path) {
                    content = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: url))
                } else {
                    if let migration { content.state = try migration() }
                    try Self.checkIDs(content.state)
                    try JSONEncoder().encode(content).write(to: url, options: .atomic)
                }
            } else if let migration { content.state = try migration() }
            try Self.checkIDs(content.state)
            return (content, nil, projectMemory(content, into: directory))
        } catch {
            // Never project corrupt data into agent_memory.json or present duplicate SwiftUI identities.
            var items=Set<UUID>(),projects=Set<UUID>()
            let before=content.state.items.count+content.state.projects.count
            content.state.items=content.state.items.filter{items.insert($0.id).inserted}
            content.state.projects=content.state.projects.filter{projects.insert($0.id).inserted}
            let duplicate=before != content.state.items.count+content.state.projects.count
            return (content,duplicate ? "计划编号重复，暂时只读显示每个编号的第一条。原文件已保留。":"计划存档暂时无法读取。原文件已保留。",nil)
        }
    }

    @discardableResult
    func apply(_ caption: String, expectedRevision: Int? = nil,
               _ mutate: @escaping (inout PlanState) throws -> Void) async throws -> UUID? {
        try await transact { next in
            if let expectedRevision, expectedRevision != next.revision {
                throw DeskError("计划刚刚有变化，请重新查看这次安排。")
            }
            let before = next.state
            try mutate(&next.state)
            guard next.state != before else { return nil }
            // A user or explicit assistant edit takes ownership of that slot.
            let flexible=Dictionary(uniqueKeysWithValues:before.items.filter{$0.scheduling?.managed==true}.map{($0.id,$0)})
            if !flexible.isEmpty {
                for i in next.state.items.indices {
                    let row=next.state.items[i]
                    if let old=flexible[row.id],row.scheduling==old.scheduling,
                       old.startAt != row.startAt || old.endAt != row.endAt || old.isAllDay != row.isAllDay {
                        next.state.items[i].scheduling?.managed=false
                        next.state.items[i].scheduling?.locked=true
                    }
                }
            }
            try Self.validate(next.state)
            let undo = PlanUndo(caption: caption, before: before, after: next.state)
            next.undo = Array((next.undo + [undo]).suffix(24))
            next.revision += 1
            return undo.id
        }
    }

    func undo(_ id: UUID) async throws {
        try await transact { next in
            guard let item = next.undo.last, item.id == id, item.after == next.state else {
                throw DeskError("这次安排之后还有其他修改。")
            }
            try Self.checkIDs(item.before)
            if let index=next.automaticRuns?.lastIndex(where:{$0.id==id}) {
                next.automaticRuns?[index].undoneAt=Date()
            }
            next.state = item.before
            next.undo.removeLast()
            next.revision += 1
        }
    }

    func reserveDue(at date: Date, scheduler: ScheduleReminderScheduler) async throws -> [ScheduledPlanReminder] {
        try await transact(project: false) { next in
            let events = scheduler.due(next.state.items, at: date, delivered: next.delivered)
            guard !events.isEmpty else { return [] }
            next.delivered = next.delivered.filter { date.timeIntervalSince($0.value) <= 14 * 86400 }
            for event in events { next.delivered[event.id] = date }
            return events
        }
    }

    func applySchedule(_ batch:SmartBatch,revision:Int,allowed:@escaping @MainActor ()->Bool) async throws ->SmartRun {
        try await transact { next in
            guard revision==next.revision,allowed(),next.state.autonomy.executionMode == .autoExecute,
                  !batch.changes.isEmpty else {throw DeskError("日程已变化，将按最新安排重新计算。")}
            let before=next.state
            try batch.apply(to:&next.state)
            try Self.validate(next.state)
            let undo=PlanUndo(caption:"自动排程",before:before,after:next.state)
            let run=SmartRun(id:undo.id,at:batch.at,changes:batch.changes)
            next.automaticRuns=Array(((next.automaticRuns ?? [])+[run]).suffix(32))
            next.undo=Array((next.undo+[undo]).suffix(24))
            next.revision+=1
            return run
        }
    }

    func undoSchedule(_ id:UUID,at now:Date=Date())async throws {
        try await transact { next in
            guard let index=next.automaticRuns?.firstIndex(where:{$0.id==id && $0.undoneAt==nil}),
                  let run=next.automaticRuns?[index] else {throw DeskError("这次调整已撤销或已过期。")}
            if let last=next.undo.last,last.id==id,last.after==next.state {
                next.state=last.before
                next.undo.removeLast()
            } else {
                // Rebase the later undo snapshots so a manual edit can still be undone
                // without accidentally bringing a cancelled timetable back.
                try run.reverse(in:&next.state)
                let first=next.undo.firstIndex(where:{$0.id==id}).map{$0+1} ?? 0
                for i in first..<next.undo.count {
                    let prior=next.undo[i]
                    var before=prior.before,after=prior.after
                    try run.reverse(in:&before)
                    try run.reverse(in:&after)
                    next.undo[i]=PlanUndo(id:prior.id,caption:prior.caption,before:before,after:after)
                }
                next.undo.removeAll{$0.id==id}
                try Self.validate(next.state)
            }
            next.automaticRuns?[index].undoneAt=now
            next.revision+=1
        }
    }

    func complete(_ id: UUID, at date: Date, occurrence: Date? = nil) async throws {
        try await apply("完成事项") { state in
            guard let index = state.items.firstIndex(where: { $0.id == id }) else { return }
            let item=state.items[index]
            try state.setCompletion(index:index,completed:occurrence != nil || item.repeatRule != nil || !item.isCompleted,
                                    at:date,occurrence:occurrence,calendar:.autoupdatingCurrent)
        }
    }

    func snooze(_ id: UUID, until date: Date, occurrence: Date? = nil) async throws {
        try await apply("顺延提醒") { state in
            if let index = state.items.firstIndex(where: { $0.id == id }) {
                state.items[index].snoozedUntil=date
                state.items[index].snoozedOccurrence=occurrence
            }
        }
    }

    func flush() async { await pending?.value }

    /// Old versions sometimes saved a numbered, dictated project list only in
    /// activeProject memory. Restore those explicit entries as one reversible edit.
    /// Keep the migration flag outside the undo snapshot so undo survives a relaunch.
    func restoreDictatedProjects() async throws {
        guard saved.indexedSpokenProjects != true,saved.state.autonomy.executionMode == .autoExecute,
              saved.state.memory.entries.contains(where:ProjectIntents.isSpokenProject) else{return}
        try await transact { next in
            guard next.indexedSpokenProjects != true else{return}
            let before=next.state
            try ProjectIntents.restore(in:&next.state)
            next.indexedSpokenProjects=true
            guard before != next.state else{return}
            try Self.validate(next.state)
            next.undo.append(PlanUndo(caption:"补记口述课题",before:before,after:next.state))
            next.revision+=1
        }
    }

    private nonisolated static func checkIDs(_ state: PlanState) throws {
        guard Set(state.items.map(\.id)).count == state.items.count,
              Set(state.projects.map(\.id)).count == state.projects.count else { throw DeskError("计划里有重复的事项编号。") }
    }
    private static func validate(_ state: PlanState) throws {
        try checkIDs(state)
        for item in state.items {
            _ = try PlanClock.text(item.title, limit: 160)
            if let start = item.startAt, let end = item.endAt, end <= start {
                throw DeskError("结束时间应晚于开始时间。")
            }
            if item.startAt == nil && item.endAt != nil { throw DeskError("先给这件事选一个开始时间。") }
        }
        for project in state.projects {
            _=try PlanClock.text(project.title,limit:160)
            if (project.startDate == nil) != (project.endDate == nil) {throw DeskError("请同时填写起止日期，或关闭课题排期。")}
            if let a=project.startDate,let b=project.endDate,b<a {throw DeskError("课题结束日期应晚于或等于开始日期。")}
        }
    }

    private func transact<Value:Sendable>(project: Bool = true, _ update: @escaping @MainActor (inout Saved) throws -> Value) async throws -> Value {
        try Task.checkCancellation()
        let previous = pending
        let transaction = Task { @MainActor in
            await previous?.value
            if let readOnlyReason { throw DeskError(readOnlyReason) }
            var candidate = saved
            let result = try update(&candidate)
            if candidate != saved {
                if let directory {
                    let failure = try await Self.write(candidate, into: directory, project: project)
                    if project { projectionError = failure }
                }
                saved = candidate
                if revision != candidate.revision { revision = candidate.revision }
            }
            return result
        }
        pending = Task { _ = await transaction.result }
        return try await transaction.value
    }

    private nonisolated static func write(_ next: Saved, into directory: URL, project: Bool) async throws -> String? {
        try await withCheckedThrowingContinuation { continuation in
            io.async {
                continuation.resume(with: Result {
                    try JSONEncoder().encode(next).write(to: directory.appendingPathComponent("plan_store.json"), options: .atomic)
                    return project ? projectMemory(next, into: directory) : nil
                })
            }
        }
    }

    private nonisolated static func projectMemory(_ saved: Saved, into directory: URL?) -> String? {
        guard let directory else { return nil }
        struct MemoryProjection: Codable {
            let revision: Int
            let profile: [UserMemoryEntry]
            let learning: [UserMemoryEntry]
            let conversation: [UserMemoryEntry]
        }
        let memory = saved.state.memory
        let view = MemoryProjection(revision: saved.revision, profile: memory.profileLayer, learning: memory.learningLayer,
                                    conversation: memory.conversationLayer)
        do {
            try JSONEncoder().encode(view).write(to: directory.appendingPathComponent("agent_memory.json"), options: .atomic)
            return nil
        } catch {
            return "记忆的本地副本暂未刷新，已保存的计划仍可读取。"
        }
    }
}
