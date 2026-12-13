import Foundation
import Combine

@MainActor final class SmartPlanner:ObservableObject {
    @Published private(set) var note=""
    @Published private(set) var running=false
    @Published private(set) var pending:[String]=[]
    private var job:Task<Void,Never>?
    private var lastAttempt=Date.distantPast
    private var lastSignature=""
    private var proposedSignature=""
    private var stableSince=Date.distantPast
    private var ticket=UUID()

    func invalidate(){lastSignature="";proposedSignature="";cancel()}
    func cancel(){ticket=UUID();job?.cancel();job=nil;running=false;pending=[];note=""}

    func consider(host:LifeHost,now:Date) {
        guard !running,host.canPlanAutomatically,!host.silent(at:now.timeIntervalSince1970) else{return}
        let signature="\(host.planStore.revision):\(host.agenda.revision):\(Int(now.timeIntervalSince1970/900))"
        guard signature != lastSignature else{return}
        if proposedSignature != signature || now<stableSince {
            if now<lastAttempt {lastAttempt = .distantPast}
            proposedSignature=signature;stableSince=now;return
        }
        guard now.timeIntervalSince(stableSince)>=20,
              now.timeIntervalSince(lastAttempt)>=90 || now<lastAttempt else{return}
        lastSignature=signature
        guard host.plans.contains(where:SmartBatch.flexible) else{pending=[];note="";return}
        start(host:host,now:now,manual:false)
    }
    func start(host:LifeHost,now:Date=Date(),manual:Bool=true) {
        guard !running else{return}
        guard host.canPlanAutomatically else {
            if manual {host.report("当前只提供预排。可在智能管家里选择自动执行与主动补全。")}
            return
        }
        let id=UUID()
        ticket=id;lastAttempt=now;running=true;note=""
        job=Task { [weak self,weak host] in
            guard let self,let host else{return}
            defer {if id==ticket {running=false;job=nil}}
            await evaluate(host:host,now:now,manual:manual,id:id)
        }
    }
    private func evaluate(host:LifeHost,now:Date,manual:Bool,id:UUID) async {
        let cal=host.engine.cal, store=host.planStore
        let revision=store.revision,agenda=host.agenda.revision
        let prefs=host.smartPrefs,learn=host.settings.learningMode == .adaptive
        let state=store.state,runs=store.automaticRuns
        let protected=host.contextState.protectedTaskIDs
        let firstWork:Date?
        if learn && host.foregroundPrefs.enabled && host.settings.automaticAttention != false {
            let morning=cal.startOfDay(for:now).addingTimeInterval(6*3600)
            let seen=host.foreground.recent.filter{$0.end>morning && $0.start<=now && !$0.app.kind.absent}
            firstWork=seen.map(\.start).min().flatMap{now.timeIntervalSince($0)<900 ? $0:nil}
        } else {firstWork=nil}
        var context=host.plannerContext
        let calendarEnabled=host.schedulingCalendarEnabled
        if calendarEnabled {
            let day=cal.startOfDay(for:now)
            guard let end=cal.date(byAdding:.day,value:2,to:day) else{return}
            context.calendarItems=await host.calendarStore.events(from:day,to:end)
            context.calendarRange=DateInterval(start:day,end:end)
        }
        guard !Task.isCancelled,id==ticket else{return}
        let inputs=context
        let batch=await Task.detached(priority:.utility) {
            SmartBatch.make(state:state,context:inputs,runs:runs,prefs:prefs,now:now,calendar:cal,
                            protected:protected,learning:learn,needsCalendar:calendarEnabled,availability:firstWork)
        }.value
        guard !Task.isCancelled,id==ticket,revision==store.revision else{return}
        pending=batch.pending
        guard !batch.changes.isEmpty else {
            note=pending.isEmpty ? (manual ? "目前没有需要调整的弹性任务。":""):"没有合适的连续空档，已保留原安排。"
            if manual {host.report(note)}
            return
        }
        do {
            let run=try await store.applySchedule(batch,revision:revision) { [weak self,weak host] in
                guard let host,self?.ticket==id,host.canPlanAutomatically,
                      host.smartPrefs==prefs,host.agenda.revision==agenda,
                      host.schedulingCalendarEnabled==calendarEnabled,
                      manual || (host.mayUpdateSchedule && !host.silent(at:host.schedulingTime(now).timeIntervalSince1970)),
                      !Task.isCancelled else{return false}
                let protected=host.contextState.protectedTaskIDs
                return batch.changes.allSatisfy{!protected.contains($0.id) && ($0.after.start ?? .distantPast)>host.schedulingTime(now)}
            }
            note="已安排 \(run.changes.count) 项，固定日程保持不变。"
            if manual {host.reportPlanChange(note,undo:run.id)}
            lastSignature="\(store.revision):\(agenda):\(Int(now.timeIntervalSince1970/900))"
        } catch {
            if !Task.isCancelled,id==ticket {note=error.localizedDescription;if manual {host.report(note)}}
        }
    }
}

extension LifeHost {
    var smartPrefs:SmartPreferences {life.smartPreferences ?? SmartPreferences()}
    var canPlanAutomatically:Bool {
        let policy=planStore.state.autonomy
        return life.suggestDayPlan != false && policy.executionMode == .autoExecute &&
            policy.completionStyle == .proactiveFill && planStore.readOnlyReason==nil
    }
    func setSmart(_ change:(inout SmartPreferences)->Void) {
        var p=smartPrefs;change(&p)
        editLife{$0.smartPreferences=p}
    }
    func clearSmartLearning(at date:Date=Date()) {
        engine.forgetLearning(at:date.timeIntervalSince1970)
        engine.forgetSwitchPatterns()
        foreground.resetLearning()
        contextState.resetLearning()
        setSmart{$0.learnSince=date}
        forgetNewsLearning()
        report("已重置行为学习，保留手动偏好、日程和历史记录。")
    }
    func undoAutomatic(_ run:SmartRun) {
        Task {
            do {
                try await planStore.undoSchedule(run.id)
                smartPlanner.invalidate()
                report("已撤销自动调整，这批任务 24 小时内不再自动安排。")
            } catch {report(error.localizedDescription)}
        }
    }
    func smartReply(_ raw:String)->String? {
        let text=raw.trimmingCharacters(in:.punctuationCharacters.union(.whitespacesAndNewlines))
        switch text {
        case "小鲸能帮我改哪些设置","可以改哪些设置","你能调哪些参数","你能修改哪些设置":
            return "可以调音量、换音色和主题、设置作息、专注时长、喝水或运动目标。也能把课题目标拆成待办。试着说「把播报调到 30%，换个清爽的主题，再加个待办整理图片」。\n只改小鲸自己的设置，夜间静音保持不变。"
        case "立即智能排程","重新安排空档","自动安排剩下的待办","现在自动排程":
            guard canPlanAutomatically else{return "当前只做预排。可以说「采用预排」应用本次建议，或在智能管家更改默认方式。"}
            smartPlanner.start(host:self)
            return "正在核对空档和固定日程。调整详情和撤销在「今日」里。"
        case "关闭自动排程","暂停自动排程","开启自动排程","恢复自动排程":
            let enable=text.hasPrefix("开启") || text.hasPrefix("恢复")
            editLife{$0.suggestDayPlan=enable}
            return enable ? (canPlanAutomatically ? "已开启自动排程。":"已恢复预排，仍按现有执行方式处理。"):"已暂停自动排程，现有日程保留。"
        case "撤销自动排程","撤销上次自动排程":
            guard let run=planStore.automaticRuns.last(where:{$0.undoneAt==nil}) else{return "目前没有可撤销的自动排程。"}
            undoAutomatic(run)
            return "正在核对并撤销上一次自动排程。已手动修改的时间会保留。"
        case "看看自动排程","为什么这样安排","为什么这么排","自动安排了什么":
            guard let run=planStore.automaticRuns.last else{return "还没有自动调整过日程。"}
            return (run.undoneAt==nil ? "最近一次安排":"最近一次安排已撤销")+"\n"+run.changes.map{
                $0.title+" · "+($0.after.start.map{PlanClock.stamp($0,calendar:engine.cal)} ?? "未排期")+" · "+$0.reason
            }.joined(separator:"\n")
        case "你对我的了解","小鲸对我的了解","我的习惯画像","查看我的习惯":
            settingsGroup="智能管家与自由度";section = .settings
            return learningDescription+" "+learnedNewsSummary
        case "打开科研档案","查看科研档案","打开科研助理":
            requestedPlanMode = .projects;section = .plan
            return "已切到「计划 → 课题」。"
        default:return nil
        }
    }
    var learningDescription:String {
        guard settings.learningMode == .adaptive else{return settings.learningMode == .observe ? "只观察，不根据习惯调整安排。":"已关闭习惯学习。"}
        if let hour=smartPrefs.preferredHour {return "科研时段优先采用你指定的 \(hour) 点。"}
        guard foregroundPrefs.enabled else{return "未使用前台活动来推断科研时段。"}
        if smartPrefs.ignoreTimePattern {return "已忽略常用科研时段，按可用时间安排。"}
        return learnedUsage.prompt ?? "已观察 \(foreground.pattern.daysObserved) 天。相同时段至少 3 天有科研记录后，才会优先安排。"
    }
}
