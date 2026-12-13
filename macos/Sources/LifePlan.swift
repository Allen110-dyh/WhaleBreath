import Foundation

enum RoutineKind: String, Codable, CaseIterable { case evening, morning }

struct RepeatRule: Codable, Equatable {
    enum Pattern: String, Codable, CaseIterable {
        case daily, weekdays, weekly, monthly, custom
        var title: String {
            switch self {
            case .daily: return "每天"
            case .weekdays: return "工作日"
            case .weekly: return "每周"
            case .monthly: return "每月"
            case .custom: return "自选星期"
            }
        }
    }
    var pattern: Pattern
    var weekdays: Set<Int> = []
    var anchorDay: Int?

    /// The date picked in the editor is the earliest possible occurrence.
    func first(onOrAfter anchor:Date,calendar:Calendar)->Date? {
        let weekday=calendar.component(.weekday,from:anchor)
        switch pattern {
        case .weekdays where !(2...6).contains(weekday),
             .custom where !weekdays.contains(weekday):
            return next(after:anchor,anchoredTo:anchor,calendar:calendar)
        case .monthly:
            if let anchorDay,calendar.component(.day,from:anchor) != anchorDay {
                return next(after:anchor,anchoredTo:anchor,calendar:calendar)
            }
        default:break
        }
        return anchor
    }

    func next(after current: Date, anchoredTo anchor: Date, calendar: Calendar) -> Date? {
        let time = calendar.dateComponents([.hour, .minute], from: anchor)
        if pattern == .monthly {
            let components = DateComponents(day: anchorDay ?? calendar.component(.day, from: anchor),
                                            hour: time.hour, minute: time.minute)
            return calendar.nextDate(after: current, matching: components, matchingPolicy: .strict)
        }
        let allowed: Set<Int>
        switch pattern {
        case .daily: allowed = Set(1...7)
        case .weekdays: allowed = Set(2...6)
        case .weekly: allowed = [calendar.component(.weekday, from: anchor)]
        case .custom: allowed = weekdays
        case .monthly: return nil
        }
        guard !allowed.isEmpty, let hour = time.hour, let minute = time.minute else { return nil }
        var cursor = current
        for _ in 0..<8 {
            guard let candidate = calendar.nextDate(after: cursor, matching: DateComponents(hour: hour, minute: minute),
                                                    matchingPolicy: .nextTime) else { return nil }
            if allowed.contains(calendar.component(.weekday, from: candidate)) { return candidate }
            cursor = candidate
        }
        return nil
    }
}

