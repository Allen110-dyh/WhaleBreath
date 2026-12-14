import Foundation

/// Reads one calendar day and plans only the explicitly selected, unscheduled tasks.
struct ButlerDay {
    struct Placement {
        let task: PlannedItem
        let interval: DateInterval
    }

    let state: PlanState
    let context: PlannerContext
    let now: Date
    let agenda: DayAgenda
    private var calendar: Calendar { agenda.calendar }

    init(on day: Date, state: PlanState, context: PlannerContext, now: Date, calendar: Calendar) {
        self.state = state
        self.context = context
        self.now = now
        agenda = DayAgenda(on: day, state: state, context: context, calendar: calendar)
    }

    static func date(_ key: String, calendar: Calendar) -> Date? {
        guard key.agendaHas(#"^\d{4}-\d{2}-\d{2}$"#),
              let day = PlanClock.date(key + " 00:00", calendar: calendar),
              LocalClock.day(day, calendar) == key else { return nil }
        return day
    }

    static func reviewOffset(_ raw: String) -> Int? {
        let text = AgendaSpeech(raw).text.lowercased()
        if text.agendaHas(#"^(?:帮我)?(?:看看|梳理|检查|盘点)?(?:今天|明天|后天)(?:的)?(?:安排冲突|日程复盘|日程体检|日程梳理|计划梳理|工作负荷|任务优先级|管家简报|有什么风险|有没有排太满)$"#) {
            return text.contains("后天") ? 2 : text.contains("明天") ? 1 : 0
        }
        if text.agendaHas(#"^(?:review|check) (?:my )?(?:schedule|workload) (?:today|tomorrow)$"#) {
            return text.hasSuffix("tomorrow") ? 1 : 0
        }
        return nil
    }

    static func permitsBooking(_ request: String) -> Bool {
        let speech = AgendaSpeech(request)
        guard !speech.withdrawn, !speech.readOnly, !WorkspaceIntents.forbidsWrites(request),
              !request.agendaHas(#"预览|看看|建议|先.*不排|先.*别|不要|不修改|是否|会不会|仅讨论|只讨论|先只查|(?:preview|suggest|what if|don't|do not|only discuss)\b"#) else { return false }
        return speech.text.agendaHas(#"排进|安排进|排到|安排到|排一下|帮我安排|帮我排|把.*(?:排在|安排在|放进)|^(?:please )?(?:schedule|fit|book)\b"#)
    }

    var window: DateInterval { DateInterval(start: agenda.day, end: agenda.end) }
    private var horizon: Date { max(now, agenda.day) }
    private var entries: [AgendaEntry] {
        agenda.entries.filter { $0.blocksTime && $0.end > $0.start }
            .sorted { ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id) }
    }

    func freeIntervals(buffer: Int = 0, additional: [DateInterval] = []) -> [DateInterval] {
        let startMinute = LocalClock.minutes(context.workStart) ?? 570
        let stopMinute = LocalClock.minutes(context.sleep) ?? 1425
        func clock(_ minute: Int) -> Date {
            calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: agenda.day) ?? agenda.day
        }
        let stop = stopMinute <= startMinute ? agenda.end : min(agenda.end, clock(stopMinute))
        var cursor = max(horizon, clock(startMinute))
        var free: [DateInterval] = []
        let padding = Double(buffer * 60)
        let occupied = (entries.map { DateInterval(start: $0.start, end: $0.end) } + additional)
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        for interval in occupied {
            let upper = min(interval.start.addingTimeInterval(-padding), stop)
            if upper > cursor { free.append(DateInterval(start: cursor, end: upper)) }
            cursor = max(cursor, interval.end.addingTimeInterval(padding))
            if cursor >= stop { return free }
        }
        if cursor < stop { free.append(DateInterval(start: cursor, end: stop)) }
        return free
    }

    private func order(_ a: PlannedItem, _ b: PlannedItem) -> Bool {
        let finish = agenda.end
        func key(_ task: PlannedItem) -> (Int, Int, Int, Date, String, String) {
            let deadline = task.scheduling?.deadline ?? .distantFuture
            return (deadline < finish ? 0 : 1, task.starred ? 0 : 1, task.priority, deadline, task.title, task.id.uuidString)
        }
        return key(a) < key(b)
    }

    var priorities: [PlannedItem] {
        let items = agenda.entries.filter { $0.end > horizon }.compactMap(\.task) + agenda.pool
        let completed = Set(state.items.filter(\.isCompleted).map(\.id))
        var seen = Set<UUID>()
        return Array(items.sorted(by: order).filter { item in
            guard item.scheduling?.dependsOn.map({ completed.contains($0) }) ?? true else { return false }
            return seen.insert(item.id).inserted
        }.prefix(3))
    }

    var overdue: [PlannedItem] {
        state.items.filter {
            !$0.isCompleted && $0.purpose == nil && $0.scheduling?.deadline.map { $0 < now } == true
        }.sorted(by: order)
    }

    var clashes: [(AgendaEntry, AgendaEntry)] {
        var active: [AgendaEntry] = []
        var pairs: [(AgendaEntry, AgendaEntry)] = []
        for entry in entries where entry.end > horizon && entry.start < agenda.end {
            active.removeAll { $0.end <= entry.start }
            for earlier in active {
                pairs.append((earlier, entry))
                if pairs.count == 6 { return pairs }
            }
            active.append(entry)
        }
        return pairs
    }

    var longestFreeMinutes: Int { freeIntervals().map { Int($0.duration / 60) }.max() ?? 0 }

    func reviewText() -> String {
        let english = context.uiLanguage == "en"
        let day = LocalClock.day(agenda.day, calendar)
        var lines = [english ? "\(day) · Longest open block \(longestFreeMinutes) min" : "\(day) · 最长连续空档 \(longestFreeMinutes) 分钟"]
        if let (first, second) = clashes.first {
            lines.append(english ? "Conflict: \(first.title) and \(second.title)." : "冲突：\(first.title)与\(second.title)重叠。")
        }
        if !overdue.isEmpty {
            let names = overdue.prefix(3).map(\.title).joined(separator: english ? ", " : "、")
            lines.append(english ? "\(overdue.count) overdue: \(names)." : "\(overdue.count) 项已逾期：\(names)。")
        }
        if let first = priorities.first {
            let step = first.subtasks.first(where: { !$0.isCompleted })?.title
            lines.append(english ? "Start with \(first.title)\(step.map { " → " + $0 } ?? "")." :
                "建议先做「\(first.title)」\(step.map { "，第一步是" + $0 } ?? "")。")
        }
        return lines.joined(separator: "\n")
    }

    func bookingText(_ proposal: (placed:[Placement],remaining:[(PlannedItem,String)]), staged: Bool) -> String {
        let english = context.uiLanguage == "en"
        var lines: [String] = []
        if staged { lines.append(english ? "Scheduled:" : "已安排：") }
        else if !proposal.placed.isEmpty { lines.append(english ? "Available slots (preview):" : "空档预览，尚未安排：") }
        for placement in proposal.placed {
            lines.append(placement.task.title + " · " + PlanClock.stamp(placement.interval.start,calendar:calendar) +
                         "–" + agenda.time(placement.interval.end))
        }
        for (task, reason) in proposal.remaining {
            let detail: String
            switch reason {
            case "dependency": detail = english ? "prerequisite not ready" : "前置事项还没有可用的完成时间"
            case "deadline_or_capacity": detail = english ? "no fitting slot before its deadline" : "截止前没有合适的连续空档"
            default: detail = english ? "no fitting slot" : "当天没有合适的连续空档"
            }
            lines.append(english ? "\(task.title) stays unscheduled (\(detail))." : "「\(task.title)」仍未排期，\(detail)。")
        }
        return lines.joined(separator: "\n")
    }

    func arrange(_ tasks: [PlannedItem], buffer: Int) -> (placed: [Placement], remaining: [(PlannedItem, String)]) {
        var pending = tasks.sorted(by: order)
        var placed: [Placement] = []
        var remaining: [(PlannedItem, String)] = []
        while let index = pending.firstIndex(where: { task in
            !pending.contains { $0.id == task.scheduling?.dependsOn }
        }) {
            let task = pending.remove(at: index)
            var earliest = max(horizon, task.scheduling?.notBefore ?? horizon)
            if let priorID = task.scheduling?.dependsOn {
                if let prior = placed.first(where: { $0.task.id == priorID }) {
                    earliest = max(earliest, prior.interval.end)
                } else if let prior = state.items.first(where: { $0.id == priorID }) {
                    if !prior.isCompleted {
                        guard prior.repeatRule == nil, let end = prior.endAt, end >= now else {
                            remaining.append((task, "dependency")); continue
                        }
                        earliest = max(earliest, end)
                    }
                } else {
                    remaining.append((task, "dependency")); continue
                }
            }
            let minutes = task.scheduling?.minutes ?? OpeningPlanner.estimate(task, context: context)
            let deadline = task.scheduling?.deadline ?? agenda.end
            let gaps = freeIntervals(buffer: buffer, additional: placed.map(\.interval))
            let gap = gaps.lazy.compactMap { interval -> DateInterval? in
                let boundary = AgentPlanning.honorBoundary(
                    max(earliest, interval.start), domain: task.domain, state: state, calendar: calendar)
                let start = Date(timeIntervalSince1970: ceil(boundary.timeIntervalSince1970 / 300) * 300)
                let end = start.addingTimeInterval(Double(minutes * 60))
                guard minutes > 0, end <= min(deadline, interval.end) else { return nil }
                return DateInterval(start: start, end: end)
            }.first
            if let gap { placed.append(Placement(task: task, interval: gap)) }
            else { remaining.append((task, task.scheduling?.deadline != nil ? "deadline_or_capacity" : "capacity")) }
        }
        return (placed, remaining + pending.map { ($0, "dependency") })
    }
}
