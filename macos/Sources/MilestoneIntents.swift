import Foundation

struct MilestonePrompt: Codable, Equatable {
    var title: String
    var yearly: Bool
    var save: Bool
    var original: Milestone?
}

enum MilestoneIntents {
    private static let markers = ["倒数日", "倒计日", "纪念日", "毕业日期", "毕业日", "生日"]
    private static let durationWords = ["还有多久", "还有多少天", "还剩多久", "还剩多少天", "还有几天", "还有几个月", "还有多少个月", "还差几天"]
    private static let chineseDate = try! NSRegularExpression(pattern: #"(?<![0-9])(?:([0-9零〇一二三四五六七八九]{4})\s*年\s*|(今年|明年|后年)\s*)?([0-9一二两三四五六七八九十]{1,3})\s*月(?:\s*([0-9一二三四五六七八九十]{1,3})(?:\s*[日号])?)?(?![0-9])"#)
    private static let numericDate = try! NSRegularExpression(pattern: #"(?<![0-9])(\d{4})[-/.](\d{1,2})(?:[-/.](\d{1,2}))?(?![0-9./-])"#)
    private static let edges = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
    private static let namedEvents = ["毕业", "博士毕业", "研究生毕业", "本科毕业", "毕业典礼", "论文答辩", "答辩", "开题", "投稿"]

    static func recognizes(_ input: String) -> Bool {
        if ["提醒我", "闹钟", "定时任务", "准备生日礼物"].contains(where: input.contains),
           !["倒数日", "倒计日", "倒计时"].contains(where: input.contains) {
            return false
        }
        if markers.contains(where: input.contains) { return true }
        if input.contains("倒计时"), input.range(of: #"\d+\s*(?:分钟|秒|小时)"#, options: .regularExpression) == nil { return true }
        if durationWords.contains(where: input.contains) {
            return input.contains("距离") || input.hasPrefix("离") || namedEvents.contains(where: input.contains)
        }
        return input.range(of: #"^(?:我|预计|本人|将于|在|\d|今[年]|明[年]|后[年]).*(?:月|\d日|\d号|\d-\d).*(?:博士)?毕业[。！]?$"#, options: .regularExpression) != nil
    }

    private static func dateParts(_ text: String, today: MilestoneDate) throws -> (target: MilestoneDate, rest: String)? {
        let string = text as NSString
        for (pattern, chinese) in [(numericDate, false), (chineseDate, true)] {
            guard let hit = pattern.firstMatch(in: text, range: NSRange(location: 0, length: string.length)) else { continue }
            func part(_ i: Int) -> String? {
                let range = hit.range(at: i)
                return range.location == NSNotFound ? nil : string.substring(with: range)
            }
            let relative = chinese ? part(2) : nil
            let offset = relative == "明年" ? 1 : relative == "后年" ? 2 : 0
            let explicit = part(1) != nil || relative != nil
            let year = part(1).flatMap(DeskLanguage.number) ?? today.year + offset
            guard let month = part(chinese ? 3 : 2).flatMap(DeskLanguage.number) else { throw DeskError("请检查倒数日的月份。") }
            let dayText = part(chinese ? 4 : 3)
            let day = dayText.flatMap(DeskLanguage.number)
            if dayText != nil && day == nil { throw DeskError("请检查倒数日的日期。") }
            for y in year...(explicit ? year : year + 8) {
                let candidate = MilestoneDate(year: y, month: month, day: day)
                guard let date = candidate.date(in: MilestoneDate.arithmetic) else { continue }
                if !explicit, let now = today.date(in: MilestoneDate.arithmetic),
                   date < now && !(day == nil && today.month == month && today.year == y) { continue }
                return (candidate, string.replacingCharacters(in: hit.range, with: "").trimmingCharacters(in: edges))
            }
            throw DeskError("这个日期不存在。请检查年份、月份和日期。")
        }
        return nil
    }

    private static func title(from raw: String) -> String {
        var name = raw.replacingOccurrences(of: #"(?:每年(?:重复|一次|循环)?|每周年)"#, with: "", options: .regularExpression)
        name = name.replacingOccurrences(of: #"(?:倒数日|倒计日|倒计时)"#, with: "", options: .regularExpression)
        let prefix = #"^(?:(?:请问|麻烦|请|帮我|给我|我想知道|我想|替我|查一下|看看|算一下|添加|增加|新增|新建|设置|设定|设个|加上|加个|加|记录|记下|记一下|修改|更新|更改|删除|移除|把|将于|将|为|一个|一下|个|我们[的]?|我的|我|预计|距离|距|离|在|是|于|(?:还剩|还有)(?:多久|多少天|几天)?(?:才|就|能|到)?)\s*)+"#
        let suffix = #"(?:[，,、：:\s]*(?:的?日期(?:是|为)?|改到|改为|改成|改在|设为|设在|设置为|定在|安排在|这天|那天|日期|还有多久时间|还有多久|还有多少天|还有几天|还剩多少天|还剩多久|还有多少个月|还有几个月|还差几天|多少天|几个月|几天|多久时间|多久|是|为|在|的|呢|了))+$"#
        name = name.trimmingCharacters(in: edges).replacingOccurrences(of: prefix, with: "", options: .regularExpression)
        name = name.trimmingCharacters(in: edges).replacingOccurrences(of: suffix, with: "", options: .regularExpression)
        if name.hasPrefix("纪念日"), name.count > 3 { name = String(name.dropFirst(3)) }
        name = name.trimmingCharacters(in: edges)
        return name == "毕业日" || name == "毕业日期" ? "毕业" : name
    }

    private static func matches(_ name: String, in state: PlanState) -> [Milestone] {
        let entries = state.milestones ?? [], key = Milestone.titleKey(name)
        if let exact = entries.first(where: { Milestone.titleKey($0.title) == key }) { return [exact] }
        guard !key.isEmpty else { return [] }
        return entries.filter { Milestone.titleKey($0.title).contains(key) }
    }

    private static func describe(_ item: Milestone, on today: MilestoneDate) -> String {
        guard let count = item.count(on: today) else { return item.title + " · " + item.label }
        return item.title + " · " + count.text + "（" + item.label + "）"
    }

    private static func resolve(_ prompt: MilestonePrompt, target: MilestoneDate, state: PlanState, today: MilestoneDate) throws -> AgentOutcome {
        var item = prompt.original ?? Milestone(title: prompt.title, target: target)
        item.target = target
        item.yearly = prompt.yearly
        var next = state
        if prompt.save { try next.saveMilestone(item, replacing: prompt.original) }
        return AgentOutcome(state: next, text: describe(item, on: today), cards: [])
    }

    static func evaluate(_ input: String, state: PlanState, history: [DeskMessage], now: Date, calendar: Calendar) throws -> AgentOutcome? {
        let text = input.folding(options: .widthInsensitive, locale: nil).trimmingCharacters(in: edges)
        let today = MilestoneDate(now, calendar: calendar)
        if let last = history.last, last.role == "assistant", let pending = last.milestonePrompt,
           let date = try dateParts(text, today: today), ["", "是", "预计", "大概", "大约"].contains(date.rest) {
            return try resolve(pending, target: date.target, state: state, today: today)
        }
        guard recognizes(text) else { return nil }
        func reply(_ text: String, prompt: MilestonePrompt? = nil) -> AgentOutcome {
            AgentOutcome(state: state, text: text, cards: [], milestonePrompt: prompt)
        }
        if ["我的倒数日", "倒数日", "我的纪念日", "有哪些倒数日", "我的倒数日有哪些", "查看倒数日", "查看纪念日"].contains(text) {
            let rows = Milestone.ordered(state.milestones ?? [], on: today)
            return reply(rows.isEmpty ? "还没有倒数日。可以告诉我想记住的日子和日期。" :
                rows.prefix(8).map { describe($0.item, on: today) }.joined(separator: "\n"))
        }
        let query = durationWords.contains(where: text.contains) ||
            text.range(of: #"^(?:请问)?(?:距|离).+(?:多久|几天|多少天|几个月)(?:时间|了|呢)?$"#, options: .regularExpression) != nil
        let negated = WorkspaceIntents.forbidsWrites(text) || text.range(of: #"(?:别|不用|不要|不必|无需|不想)(?:再|帮我|给我)?(?:加|记|改|设|删|存|移除)"#, options: .regularExpression) != nil
        if negated && !query { return reply("倒数日保留现有设置。") }
        let date = try dateParts(text, today: today)
        let name = title(from: date?.rest ?? text)
        if query, let date {
            let temporary = Milestone(title: name.isEmpty ? date.target.label : name, target: date.target)
            return reply(describe(temporary, on: today))
        }
        let found = matches(name, in: state)
        if query, found.count == 1 { return reply(describe(found[0], on: today)) }
        if query, found.isEmpty, !markers.contains(where: text.contains), !text.contains("倒计时"), !namedEvents.contains(name) { return nil }
        let change = ["改到","改成","改为","改在","修改","更改","更新","设为","设在","设定为","设置为"].contains(where: text.contains)
        let removal = ["删除", "移除"].contains(where: text.contains)
        let add = ["添加","增加","加个","加一个","新增","新建","设置","设个","记录","记下","记一下","设定","定在"].contains(where: text.contains)
        let declaration = date != nil && (namedEvents.contains(name) || text.contains("日期是") || text.contains("纪念日是") || text.contains("生日是"))
        guard query || change || removal || add || declaration else { return nil }
        let question = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query && (question.hasSuffix("？") || question.hasSuffix("?") || text.hasSuffix("吗") ||
                      ["能不能", "是否", "假如", "如果", "如何", "怎么"].contains(where: text.contains)) {
            return reply("在「今日 → 倒数日」点「添加」，或者告诉我名称和日期。")
        }
        if name.isEmpty { return reply("想记录哪个日子？例如「添加毕业倒数日，2028年6月」。") }
        if found.count > 1 && (query || change || removal || declaration) {
            return reply("有几项名称相近，请说完整名称：" + found.map(\.title).joined(separator: "、") + "。")
        }
        if removal {
            guard let original = found.first else { return reply("还没有名为「" + name + "」的倒数日。") }
            var next = state
            try next.removeMilestone(original)
            return AgentOutcome(state: next, text: "已移除「" + original.title + "」。", cards: [])
        }
        let prior = change || declaration ? found.first : nil
        let yearly = text.contains("每年") || (prior?.yearly ?? (name.contains("生日") || name.contains("纪念日")))
        let prompt = MilestonePrompt(title: prior?.title ?? name, yearly: yearly, save: !query && !negated, original: prior)
        if let date { return try resolve(prompt, target: date.target, state: state, today: today) }
        return reply("「" + prompt.title + "」是哪一天？只知道年月也可以。", prompt: prompt)
    }
}
