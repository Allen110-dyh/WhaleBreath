import Foundation

/// A calendar date travels with the person. Some milestones only have a known month.
struct MilestoneDate: Codable, Equatable {
    var year: Int
    var month: Int
    var day: Int?

    static func gregorian(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    init(year: Int, month: Int, day: Int?) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(_ date: Date, calendar: Calendar) {
        let parts = Self.gregorian(in: calendar.timeZone).dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    func date(in calendar: Calendar) -> Date? {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day ?? 1) else { return nil }
        let civil = Self.gregorian(in: calendar.timeZone)
        let parts = DateComponents(year: year, month: month, day: day ?? 1, hour: 12)
        guard let date = civil.date(from: parts),
              civil.component(.month, from: date) == month, civil.component(.day, from: date) == (day ?? 1) else { return nil }
        return date
    }

    static let arithmetic = gregorian(in: TimeZone(secondsFromGMT: 0)!)

    var label: String {
        "\(year)年\(month)月" + (day.map { "\($0)日" } ?? "")
    }
}

struct Milestone: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var target: MilestoneDate
    var yearly = false
    var pinned = false

    struct Count {
        let amount: Int
        let unit: String
        let occurrence: Date

        var text: String {
            if amount == 0 { return unit == "天" ? "就是今天" : "就在本月" }
            return (amount > 0 ? "还有" : "已过") + (unit == "天" ? " " : "约 ") + "\(abs(amount)) " + unit
        }
    }

    var label: String { target.label + (yearly ? " · 每年" : "") }
    var icon: String {
        if title.contains("毕业") { return "graduationcap.fill" }
        if yearly { return "heart.fill" }
        return "calendar"
    }

    func count(on today: MilestoneDate) -> Count? {
        let calendar = MilestoneDate.arithmetic
        guard let now = today.date(in: calendar), let first = target.date(in: calendar) else { return nil }
        var next = first
        if yearly, today.year >= target.year {
            func anniversary(_ year: Int) -> Date? {
                var date = MilestoneDate(year: year, month: target.month, day: target.day)
                if date.month == 2, date.day == 29, date.date(in: calendar) == nil { date.day = 28 }
                return date.date(in: calendar)
            }
            guard let thisYear = anniversary(today.year) else { return nil }
            let passed = target.day == nil ? today.month > target.month : now > thisYear
            if passed {
                guard let following = anniversary(today.year + 1) else { return nil }
                next = following
            } else { next = thisYear }
        }
        if target.day == nil {
            let months = (calendar.component(.year, from: next) - today.year) * 12 + target.month - today.month
            return Count(amount: months, unit: "个月", occurrence: months == 0 ? now : next)
        }
        let days = calendar.dateComponents([.day], from: now, to: next).day ?? 0
        return Count(amount: days, unit: "天", occurrence: next)
    }

    static func ordered(_ entries: [Milestone], on day: MilestoneDate) -> [(item: Milestone, count: Count)] {
        entries.compactMap { entry in entry.count(on: day).map { (item: entry, count: $0) } }
            .sorted { left, right in
                if left.item.pinned != right.item.pinned { return left.item.pinned }
                let leftPast = left.count.amount < 0, rightPast = right.count.amount < 0
                if leftPast != rightPast { return !leftPast }
                if left.count.occurrence != right.count.occurrence {
                    return leftPast ? left.count.occurrence > right.count.occurrence : left.count.occurrence < right.count.occurrence
                }
                return left.item.title.localizedStandardCompare(right.item.title) == .orderedAscending
            }
    }

    static func titleKey(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
    }
}

extension PlanState {
    mutating func saveMilestone(_ draft: Milestone, replacing previous: Milestone? = nil) throws {
        var item = draft
        item.title = try PlanClock.text(item.title, limit: 80)
        guard item.target.date(in: MilestoneDate.arithmetic) != nil else { throw DeskError("请检查纪念日的年月和日期。") }
        var rows = milestones ?? []
        let sameName = rows.first { Milestone.titleKey($0.title) == Milestone.titleKey(item.title) && $0.id != previous?.id }
        if let sameName {
            if previous == nil, sameName.target == item.target, sameName.yearly == item.yearly { return }
            throw DeskError("已有同名倒数日，可直接打开它修改日期。")
        }
        if let previous {
            guard previous.id == item.id, let index = rows.firstIndex(where: { $0.id == item.id }),
                  rows[index] == previous else { throw DeskError("这项倒数日已有变化，请重新打开。") }
            rows[index] = item
        } else {
            guard !rows.contains(where: { $0.id == item.id }) else { throw DeskError("这项倒数日已有变化，请重新打开。") }
            rows.append(item)
        }
        if item.pinned {
            for index in rows.indices where rows[index].id != item.id { rows[index].pinned = false }
        }
        milestones = rows
    }

    mutating func removeMilestone(_ previous: Milestone) throws {
        var rows = milestones ?? []
        guard let index = rows.firstIndex(of: previous) else { throw DeskError("这项倒数日已有变化，请重新打开。") }
        rows.remove(at: index)
        milestones = rows.isEmpty ? nil : rows
    }
}
