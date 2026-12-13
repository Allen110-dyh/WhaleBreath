import Foundation

struct PlanCacheKey: Equatable {
    let minute: Int
    let day: String
    let block: Int
    let scene: String
    let app: String
}

extension HabitEngine {
    func moment(_ t: Double) -> HabitMoment {
        HabitMoment(t, category: s.mode == "paper" ? "paper" : currentCategory, calendar: cal)
    }

    private func enabledAction(_ kind: String) -> Bool {
        switch kind {
        case "water": return p.water
        case "eye": return p.eye
        case "stretch": return p.stretch
        default: return false
        }
    }

    func learningPlan(_ t: Double) -> HabitPlan {
        let m = moment(t)
        let key = PlanCacheKey(minute: Int(t / 60), day: m.day, block: m.block, scene: m.scene, app: currentApp)
        if key == cachedPlanKey { return cachedPlan }
        let allowed = Set(HabitMemory.actionKinds.filter(enabledAction))
        cachedPlan = data.learning.plan(for: m, app: currentApp, allowedActions: allowed)
        cachedPlanKey = key
        return cachedPlan
    }

    func learn(_ topic: String, _ answer: Feedback, moment m: HabitMoment?, at t: Double,
               app: String? = nil, label: String? = nil, lead: Int? = nil) {
        guard s.armed, p.learningMode != .off, let m else { return }
        let feedback = HabitFeedback(moment:m, topic:topic, answer:answer, app:app, label:label, lead:lead)
        if data.learning.record(feedback, resolvedAt:t) { cachedPlanKey=nil; dirty=true }
    }

    func captureOpportunity(at t: Double) {
        guard p.learningMode != .off else { return }
        data.session.opportunity = moment(t)
        guard p.learningMode == .adaptive else {data.session.actionHint=nil;return}
        if let known=learningPlan(t).action {data.session.actionHint=known;return}
        let intervals=["eye":p.eyeMinutes,"water":p.waterMinutes,"stretch":p.stretchMinutes]
        let approaching=HabitMemory.actionKinds.filter(enabledAction).map { key -> (String,Double) in
            let fraction=(s.soft[key] ?? 0)/Double((intervals[key] ?? 60)*60)
            return (key,data.notices.contains{$0.kind==key} ? 1:fraction)
        }.max{$0.1<$1.1}
        data.session.actionHint=(approaching?.1 ?? 0)>=0.75 ? approaching?.0:nil
    }

    var recommendedAction: String? {
        guard p.learningMode == .adaptive, let kind=s.actionHint, enabledAction(kind) else { return nil }
        return kind
    }
    func restIdea(at t:Double)->BreakIdea? {
        if let preferred=recommendedAction {return activityCards.idea(preferred,at:t)}
        let active=["stretch","eye","water"].filter(enabledAction)+(p.smile ? ["smile"]:[])
        guard !active.isEmpty else{return nil}
        let index=Int(max(0,t)/60)%active.count
        return activityCards.idea(active[index],at:t)
    }

    func withdrawEarly() {
        if data.notices.contains(where: { $0.kind == "earlyWindow" }) {
            data.notices.removeAll { $0.kind == "earlyWindow" }; dirty = true
        }
    }

    func offerAtPause(_ input: ActivitySample, at t: Double) {
        guard p.learningMode == .adaptive, s.offeredEarly != true, s.due == nil, s.restStart == nil,
              presence.screen, !["meeting","meetingApp"].contains(presence.key),
              (4...45).contains(input.idle), data.notices.isEmpty else { return }
        let normal = Double((s.cycleMinutes ?? p.workMinutes) * 60)
        let remaining = normal - s.desk
        guard remaining >= 15, remaining <= min(300, normal * 0.1) else { return }
        let plan = learningPlan(t)
        guard plan.prepareEarly,remaining<=Double(plan.leadSeconds) else { return }
        let mins = max(1, Int(ceil(remaining / 60)))
        let reason = plan.voluntaryDays>=3 ? "这个时段已有 \(plan.voluntaryDays) 天主动提前起身。" : "这个时段的 \(plan.movement.total) 次活动提醒里，你跳过了 \(plan.movement.positives) 次。"
        let why = reason+"距原定提醒约 \(mins) 分钟，趁停笔先走一圈？"
        data.notices.append(Notice(kind:"earlyWindow", title:"趁这个空档起身？", body:why, at:t, moment:moment(t)))
        data.session.offeredEarly = true
        dirty = true
    }

    func answerEarly(_ id: String, accept: Bool, at t: Double) {
        guard p.learningMode == .adaptive, s.armed, s.due == nil, s.restStart == nil,
              let i=data.notices.firstIndex(where: { $0.id == id && $0.kind == "earlyWindow" }) else { return }
        let n=data.notices.remove(at:i)
        if accept {
            data.session.acceptedEarly=n.moment
            beginRest(at:t)
        } else {
            learn("early", .declined, moment:n.moment, at:t)
        }
        dirty=true
    }

    /// Only a visible, real cue can become evidence when the person subsequently answers it.
    func markPresented(ids: Set<String>, at t: Double) {
        guard s.armed, p.learningMode != .off, !ids.isEmpty else { return }
        for i in data.notices.indices {
            let n=data.notices[i]
            if ids.contains(n.id), n.moment == nil, n.at >= (data.learning.since ?? 0), HabitMemory.actionKinds.contains(n.kind) {
                data.notices[i].moment=moment(t); dirty=true
            }
        }
    }

    @discardableResult func quickHabit(_ kind: String, at t: Double, prompt: HabitMoment? = nil) -> Bool {
        guard let cue=Self.cues[kind] else { return false }
        // Prevent an accidental double-click from counting as a second action.
        if data.entries.reversed().contains(where: { $0.kind == kind && t >= $0.at && t-$0.at < 60 }) { return false }
        let stamp = prompt ?? moment(t)
        if HabitMemory.actionKinds.contains(kind) { learn(kind,.completed,moment:stamp,at:t) }
        data.session.soft[kind]=0
        data.session.pendingCare?[kind]=nil
        data.notices.removeAll { $0.kind == kind }
        addEntry(kind,"主动完成 · "+cue.0,0,t)
        return true
    }

    private func discardPendingEvidence() {
        forgetSwitchPatterns()
        withdrawEarly()
        data.session.opportunity=nil; data.session.actionHint=nil; data.session.acceptedEarly=nil
        for i in data.notices.indices { data.notices[i].moment=nil }
        passive.reset()
        data.lastBreak?.prompt=nil;data.lastBreak?.earlyPrompt=nil;data.lastBreak?.voluntaryLead=nil
        if s.due==nil,s.restStart==nil {data.session.cycleMinutes=nil}
        cachedPlanKey=nil
    }

    func setLearning(_ mode: LearningMode, at t: Double) {
        let old=p.learningMode
        guard old != mode else { return }
        data.settings.learningMode=mode
        if s.due==nil,s.restStart==nil {data.session.cycleMinutes=nil}
        if old == .off || mode == .off {
            data.learning.since=t
            discardPendingEvidence()
        } else if mode == .observe {
            withdrawEarly(); data.session.actionHint=nil; data.session.acceptedEarly=nil
        }
        cachedPlanKey=nil; dirty=true
    }

    func forgetLearning(at t: Double) {
        data.learning=HabitMemory(since:t)
        discardPendingEvidence()
        dirty=true
    }

    func forgetApp() {
        guard !currentApp.isEmpty else { return }
        data.appRules.removeValue(forKey:currentApp)
        data.learning.events.removeAll { $0.topic == "label" && $0.app == currentApp }
        cachedPlanKey=nil; dirty=true
    }
}
