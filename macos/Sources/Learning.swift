import Foundation

enum LearningMode: String, Codable { case adaptive, observe, off }
enum Feedback: String, Codable { case completed, declined, rested, labeled, observed, differentExit }

/// Capture the place in the workday when a prompt was offered, even if the reply comes later.
struct HabitMoment: Codable {
    let at: Double
    let day: String
    let block: Int
    let scene: String

    init(_ time: Double, category: String, calendar: Calendar) {
        let date = Date(timeIntervalSince1970: time)
        at = time
        day = LocalClock.day(date, calendar)
        block = LocalClock.minute(date, calendar) / 240
        scene = category
    }

    var timeRange: String { String(format: "%02d:00–%02d:00", block * 4, (block + 1) * 4) }
    var sceneName: String {
        ["ai":"AI 工具", "document":"写作或文献工具", "development":"开发工具", "browser":"浏览器",
         "player":"播放器", "meeting":"会议工具", "paper":"纸笔思考"][scene] ?? "桌前"
    }
}

struct HabitFeedback: Codable {
    let moment: HabitMoment
    let topic: String
    let answer: Feedback
    var app: String?
    var label: String?
    var lead: Int?
    var seconds: Int?
}

struct PatternEvidence: Codable {
    var total = 0, positives = 0, days = 0
    var sameScene = false
    var rate = 0.5
    var usable: Bool { total >= 4 && days >= 3 }

    init() {}
    init(_ samples: [HabitFeedback], target: Feedback, sameScene: Bool, now: Double) {
        self.sameScene = sameScene
        total = samples.count
        days = Set(samples.map { $0.moment.day }).count
        let counts = samples.reduce(into: (hits: 0.0, all: 0.0)) { sum, item in
            let weight = HabitMemory.weight(of: item, at: now)
            sum.all += weight
            if item.answer == target { sum.hits += weight; positives += 1 }
        }
        // One success and one miss as a prior keep a single response from driving the policy.
        rate = (1 + counts.hits) / (2 + counts.all)
    }
}

struct HabitPlan: Codable {
    var records = 0, days = 0
    var timeRange = "", scene = ""
    var movement = PatternEvidence()
    var prepareEarly = false, coolingDown = false
    var leadSeconds = 300, voluntaryDays = 0, hasAppLabels = false
    var earlyFinished = 0, earlyDeclined = 0
    var action: String?, actionEvidence = PatternEvidence()
    var inferredMode: String?, labelVotes = 0, labelDays = 0
    var passiveRecords = 0, screenDays = 0, pauseDays = 0, startDays = 0
    var screenMinute: Int?, pauseMinute: Int?, startMinute: Int?
    var browserRoutes: [String:Int] = [:]
}

struct HabitMemory: Codable {
    static let horizon: Double = 28 * 86_400
    static let actionKinds = ["water", "eye", "stretch"]
    static let labels = ["work", "course", "leisure", "meeting"]
    static let passiveTopics: Set<String> = ["screenGap","inputPause","dayStart","browserVisit","idleReview"]
    var events: [HabitFeedback] = []
    var since: Double?

    static func weight(of event: HabitFeedback, at t: Double) -> Double {
        pow(0.5, max(0, t - event.moment.at) / (14 * 86_400))
    }

    @discardableResult mutating func prune(at t: Double) -> Bool {
        let count = events.count
        events.removeAll { $0.moment.at <= t - Self.horizon }
        if events.count > 720 { events.removeFirst(events.count - 720) }
        return events.count != count
    }

    @discardableResult mutating func record(_ event: HabitFeedback, resolvedAt t: Double) -> Bool {
        let m = event.moment
        guard m.at >= (since ?? 0), m.at <= t, t - m.at <= 4 * 3600 else { return false }
        if event.topic=="move" || event.topic=="early",let idx=events.firstIndex(where:{$0.topic==event.topic && $0.moment.at==m.at}) {
            guard events[idx].answer == .observed && event.answer == .completed else{return false}
            events[idx]=event;return true
        }
        if Self.passiveTopics.contains(event.topic) {
            if event.topic=="dayStart",events.contains(where:{$0.topic=="dayStart" && $0.moment.day==m.day}) {return false}
            let comparable=events.filter{$0.topic==event.topic && $0.moment.day==m.day && $0.moment.block==m.block && $0.moment.scene==m.scene}
            if comparable.count>=3 || comparable.contains(where:{abs($0.moment.at-m.at)<2}) {return false}
        }
        if event.topic == "label" {
            guard let app = event.app, !app.isEmpty, let label = event.label, Self.labels.contains(label) else { return false }
            // A correction replaces today's vote for this app and time band.
            events.removeAll { $0.topic == "label" && $0.app == app && $0.moment.day == m.day && $0.moment.block == m.block }
        } else if Self.actionKinds.contains(event.topic),
                  events.contains(where: { $0.topic == event.topic && $0.answer == event.answer && abs($0.moment.at - m.at) < 15 * 60 }) {
            return false
        }
        events.append(event)
        prune(at: t)
        return true
    }

    func plan(for moment: HabitMoment, app: String, allowedActions: Set<String>) -> HabitPlan {
        let t = moment.at
        let recent = events.filter { $0.moment.at > t - Self.horizon && $0.moment.at <= t }
        let band = recent.filter { $0.moment.block == moment.block }
        func evidence(_ topic: String, target: Feedback) -> PatternEvidence {
            let all = band.filter { $0.topic == topic && $0.answer != .rested }
            let local = PatternEvidence(all.filter { $0.moment.scene == moment.scene }, target: target, sameScene: true, now: t)
            return local.usable ? local : PatternEvidence(all, target: target, sameScene: false, now: t)
        }
        var plan = HabitPlan()
        plan.records = recent.count
        plan.days = Set(recent.map { $0.moment.day }).count
        plan.timeRange = moment.timeRange
        plan.scene = moment.sceneName
        plan.passiveRecords=recent.filter{Self.passiveTopics.contains($0.topic)}.count
        func dailyPattern(_ data:[HabitFeedback],topic:String,minimumDays:Int,tolerance:Int)->(Int,Int?) {
            let items=data.filter{$0.topic==topic && $0.seconds != nil}
            let daily=Dictionary(grouping:items,by:{$0.moment.day}).sorted{$0.key>$1.key}.prefix(7)
            let values=daily.compactMap{ pair -> Int? in
                let v=pair.value.compactMap(\.seconds).sorted();return v.isEmpty ? nil:v[v.count/2]
            }.sorted()
            guard values.count>=minimumDays else{return (values.count,nil)}
            let middle=values[values.count/2]
            let matching=values.filter{abs($0-middle)<=tolerance}.count
            return (values.count,matching*4>=values.count*3 ? Int((Double(middle)/60).rounded()):nil)
        }
        (plan.screenDays,plan.screenMinute)=dailyPattern(band,topic:"screenGap",minimumDays:3,tolerance:6*60)
        (plan.pauseDays,plan.pauseMinute)=dailyPattern(band,topic:"inputPause",minimumDays:4,tolerance:5*60)
        let inScene=band.filter{$0.moment.scene==moment.scene}
        let localScreen=dailyPattern(inScene,topic:"screenGap",minimumDays:3,tolerance:6*60)
        if localScreen.0>=3 {(plan.screenDays,plan.screenMinute)=localScreen}
        let localPause=dailyPattern(inScene,topic:"inputPause",minimumDays:4,tolerance:5*60)
        if localPause.0>=4 {(plan.pauseDays,plan.pauseMinute)=localPause}
        (plan.startDays,plan.startMinute)=dailyPattern(recent,topic:"dayStart",minimumDays:3,tolerance:35*60)
        let visits=Dictionary(grouping:band.filter{$0.topic=="browserVisit"},by:{$0.moment.scene})
        for (origin,visits) in visits {
            let yes=visits.filter{$0.answer == .observed}
            let days=Set(yes.map{$0.moment.day}).count
            let allWeight=visits.reduce(0.0){$0+Self.weight(of:$1,at:t)}
            let yesWeight=yes.reduce(0.0){$0+Self.weight(of:$1,at:t)}
            if days>=3 && yesWeight>=allWeight*0.75 && visits.max(by:{$0.moment.at<$1.moment.at})?.answer == .observed {
                plan.browserRoutes[origin]=days
            }
        }
        plan.movement = evidence("move", target: .declined)
        let early = band.filter { $0.topic == "early" }.sorted { $0.moment.at < $1.moment.at }
        plan.earlyFinished = early.filter { $0.answer == .completed }.count
        plan.earlyDeclined = early.filter { $0.answer == .declined }.count
        let lastChoices = early.filter { $0.answer != .rested }.suffix(2)
        plan.coolingDown = lastChoices.count == 2 && lastChoices.allSatisfy { $0.answer == .declined } &&
            (lastChoices.last?.moment.at ?? 0) > t - 7 * 86_400
        let voluntary=band.filter{$0.topic=="voluntary" && $0.answer == .completed && $0.lead != nil}
        let byDay=Dictionary(grouping:voluntary,by:{$0.moment.day})
        let dailyLead=byDay.values.compactMap { group -> Int? in
            let leads=group.compactMap(\.lead).sorted()
            return leads.isEmpty ? nil : leads[leads.count/2]
        }.sorted()
        plan.voluntaryDays=dailyLead.count
        if dailyLead.count>=3 {plan.leadSeconds=min(300,max(60,dailyLead[dailyLead.count/2]))}
        let oftenSkipped=plan.movement.usable && plan.movement.positives>=3 && plan.movement.rate>=0.58
        plan.prepareEarly = (oftenSkipped || dailyLead.count>=3) && !plan.coolingDown

        for kind in Self.actionKinds where allowedActions.contains(kind) {
            let candidate = evidence(kind, target: .completed)
            guard candidate.usable, candidate.positives >= 3, candidate.rate >= 0.60 else { continue }
            if plan.action == nil || candidate.rate > plan.actionEvidence.rate {
                plan.action = kind; plan.actionEvidence = candidate
            }
        }
        let labels = band.filter { $0.topic == "label" && $0.app == app }.sorted { $0.moment.at < $1.moment.at }
        plan.hasAppLabels=recent.contains{$0.topic=="label" && $0.app==app}
        plan.labelDays = Set(labels.map { $0.moment.day }).count
        if plan.labelDays >= 3, let latest = labels.last?.label {
            let matching = labels.filter { $0.label == latest }
            let weight = labels.reduce(0.0) { $0 + Self.weight(of: $1, at: t) }
            let support = matching.reduce(0.0) { $0 + Self.weight(of: $1, at: t) }
            if matching.count >= 3 && support >= weight * 0.75 {
                plan.inferredMode = latest; plan.labelVotes = matching.count
            }
        }
        return plan
    }

    static func example(at t: Double, calendar: Calendar, varied: Bool) -> HabitPlan {
        let date=Date(timeIntervalSince1970:t)
        let base=calendar.date(bySettingHour:14,minute:30,second:0,of:date) ?? date
        var memory=HabitMemory()
        for offset in -4 ... -1 {
            guard let past=calendar.date(byAdding:.day,value:offset,to:base) else{continue}
            let m=HabitMoment(past.timeIntervalSince1970,category:"ai",calendar:calendar)
            let minutes=(varied ? [15,30,55,80] : [41,42,43,42])[offset+4]
            memory.record(HabitFeedback(moment:m,topic:"screenGap",answer:.observed,seconds:minutes*60),resolvedAt:m.at+150)
        }
        let m=HabitMoment(base.timeIntervalSince1970,category:"ai",calendar:calendar)
        return memory.plan(for:m,app:"",allowedActions:Set(actionKinds))
    }
}
