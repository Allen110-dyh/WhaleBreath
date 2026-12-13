import SwiftUI

/// Scene and progress are session-only estimates. They are never used as proof
/// of completion, never added to the score and never written to the transcript.
enum ContextScene:Equatable {
    case off, uncertain, related, work, deep, reading, ai, calculation
    case talking, meeting, course, leisure, scattering, paused, away
    var label:String {
        switch self {
        case .off:return "情境识别已暂停"
        case .uncertain:return "观察中"
        case .related:return "科研工具协作"
        case .work:return "工作中"
        case .deep:return "专注工作"
        case .reading:return "阅读与思考"
        case .ai:return "可能在等 AI"
        case .calculation:return "可能在等计算"
        case .talking:return "沟通中"
        case .meeting:return "会议中"
        case .course:return "学习中"
        case .leisure:return "娱乐中"
        case .scattering:return "频繁切换"
        case .paused:return "正在休息"
        case .away:return "可能离席"
        }
    }
    var waiting:Bool {self == .ai || self == .calculation}
    var protectsAttention:Bool {
        switch self {
        case .off,.paused,.away,.scattering,.work:return false
        default:return true
        }
    }
}

enum ContextProgress:String {
    case queued="尚未到点",unknown="未观察到开始",active="可能正在进行",waiting="可能在等结果"
    case interrupted="可能被打断",finish="可能已完成",late="有延期风险"
    var protects:Bool {self == .active || self == .waiting || self == .finish}
}

/// Cache today's scheduled work by revision. All raw app and window information
/// is discarded after the current sample. Even the per-task estimates expire.
@MainActor final class ContextState:ObservableObject {
    struct Display:Equatable {
        var scene:ContextScene = .off
        var guidance=""
        var task:UUID?
        var symbol="scope"
        var late=false
    }
    private struct Evidence {
        var seconds:Double=0
        var lastMatch:Double?
        var lastWait:Double?
        var phase:ContextProgress = .queued
        var occurrence:Date
    }
    @Published private(set) var display=Display()
    private var guesses:[UUID:Evidence]=[:]
    private var day:Date?
    private var revision:Int?
    private var blocks:[CalendarPlacement]=[]
    private var smallItem:String?
    private var lastExternal:Double?
    private var lastTick:Double?
    private var previousRole:AppKind?
    private var previousTask:UUID?
    private var inputAt:Double?
    private var hasCompleted=Set<UUID>()
    private var celebrateUntil:Double?
    private var heldFocus=false
    private var inCall=false

    var status:String {display.scene.label}
    var deferOptional:Bool {heldFocus || inCall || display.scene.protectsAttention}
    var allowsRefocus:Bool {display.scene == .scattering && !display.late && !inCall && !heldFocus}
    var protectedTaskIDs:Set<UUID> {Set(guesses.compactMap{$0.value.phase.protects ? $0.key:nil})}
    func progress(for id:UUID)->String? {guesses[id]?.phase.rawValue}
    func resetLearning() {
        day=nil;revision=nil;blocks=[];smallItem=nil;guesses=[:]
        lastExternal=nil;lastTick=nil;previousRole=nil;previousTask=nil;inputAt=nil
        hasCompleted=[];celebrateUntil=nil;heldFocus=false;inCall=false
        publish(Display())
    }
    private func publish(_ next:Display) {
        if display != next {display=next}
    }
    func decorate(_ snapshot:inout AttentionSnapshot) {
        guard snapshot.mode != .disabled else{return}
        switch display.scene {
        case .ai,.calculation:
            snapshot.inferredLabel=status
            snapshot.reason="刚在对应工具中操作过，随后一阵没有输入。这里只能推测，未读取对话或求解结果。"
        case .related:
            snapshot.inferredLabel=status
            snapshot.reason="文稿、资料或计算工具之间有连续的工作往返，切换次数仍保留。"
        default:break
        }
    }
    func reply(_ query:String)->String? {
        let normalized=query.trimmingCharacters(in:.whitespacesAndNewlines.union(.punctuationCharacters))
        guard ["我现在在忙什么","当前工作状态","我在等什么","我的任务进展","当前任务进度","我接下来该干什么","为什么没提醒我"].contains(normalized) else{return nil}
        if display.scene == .off {return "当前没有可用的工作情境。可在设置里查看自动识别和活动记录开关。"}
        if normalized=="为什么没提醒我" {
            return status+"。"+(deferOptional ? "一般提示已暂缓，定时安排和强制休息仍按原有规则处理。":"当前没有因工作情境推迟一般提示。")
        }
        return status+"。"+display.guidance
    }
    private func cache(_ plans:[PlannedItem],day:Date,now:Date,revision:Int,calendar:Calendar){
        guard self.day != day || self.revision != revision else{return}
        let done=Set(plans.filter{$0.kind == .task && $0.purpose==nil &&
            $0.done(on:now,calendar:calendar)}.map(\.id))
        if self.day==day,self.revision != nil,
           plans.contains(where:{ task in
               guard done.contains(task.id),!hasCompleted.contains(task.id),
                     let stamp=task.completedAt else{return false}
               return (0...12).contains(now.timeIntervalSince(stamp))
           }) {celebrateUntil=now.timeIntervalSince1970+3}
        hasCompleted=done
        self.day=day;self.revision=revision
        let eligible=plans.filter{$0.kind == .task && $0.purpose==nil && !$0.isAllDay && !$0.isCompleted}
        let small=eligible.first{item in
            item.startAt==nil && item.repeatRule==nil &&
            ["取件","核对","回复","备份","发票","邮件","确认","登记"].contains(where:item.title.contains)
        }
        smallItem=small.map{BriefCopy.title($0.title,limit:20)}
        blocks=PlanningCalendar(calendar:calendar).items(on:day,in:eligible)
            .filter{$0.item.domain == .research || $0.item.domain == .horizon}
        var kept=[UUID:Evidence]()
        for block in blocks {
            let id=block.item.id
            if let prior=guesses[id],prior.occurrence==block.start {kept[id]=prior}
            else {kept[id]=Evidence(occurrence:block.start)}
        }
        guesses=kept
    }

    func observe(_ input:ActivitySample,at now:Date,engine:HabitEngine,prefs:ForegroundPreferences,
                 plans:[PlannedItem],revision:Int,focus:Bool,resting:Bool,busy:Bool) {
        let t=now.timeIntervalSince1970,calendar=engine.cal
        guard engine.s.armed,engine.p.automaticAttention != false,engine.p.learningMode != .off,prefs.enabled else{
            if day != nil || display.scene != .off {resetLearning()}
            return
        }
        let today=calendar.startOfDay(for:now)
        if let day,day != today || t<(lastTick ?? t) {resetLearning()}
        let gap=t-(lastTick ?? t)
        if gap>6 || input.unavailable {previousTask=nil;previousRole=nil;inputAt=nil}
        lastTick=t;heldFocus=focus;inCall=busy
        cache(plans,day:today,now:now,revision:revision,calendar:calendar)
        if !input.externalForeground && !input.unavailable && !resting {
            previousTask=nil;previousRole=nil;inputAt=nil
            if let lastExternal,t-lastExternal<=60,display.task.map({guesses[$0] != nil}) ?? true {return}
        }
        let permit=ContextFlow.allows(input,prefs:prefs)
        let role:AppKind? = permit ? prefs.categoryOverrides[input.bundle.lowercased()] ??
            AppKind.classify(input,presence:engine.presence.key):nil
        if permit {lastExternal=t}
        let idle=input.idleSinceInteraction
        if role==nil || role != previousRole || input.videoActivity || input.audio {inputAt=nil}
        previousRole=role
        if role != nil,idle<3 {inputAt=t-idle}
        let waiting=idle>=30 && inputAt.map{abs(t-idle-$0)<4}==true && !input.videoActivity && !input.audio
        let scene:ContextScene
        let monitor=engine.attention
        if input.unavailable || engine.s.mode=="away" || engine.s.mode=="off" {scene = .away}
        else if resting {scene = .paused}
        else if let role {
            switch monitor.mode {
            case .meeting:scene = .meeting
            case .course:scene = .course
            case .leisure:scene = .leisure
            case .disabled:scene = .off
            case .rest:scene = .paused
            case .away:scene = .away
            default:
                if role == .communication || monitor.mode == .communication {scene = .talking}
                else if waiting && role == .ai {scene = .ai}
                else if waiting && role == .simulation {scene = .calculation}
                else if monitor.mode == .switching {scene = .scattering}
                else if monitor.mode == .reading || role == .literature {scene = .reading}
                else if monitor.coordinated {scene = .related}
                else if monitor.mode == .focused {scene = .deep}
                else if monitor.mode == .working {scene = .work}
                else {scene = .uncertain}
            }
        } else {scene = .uncertain}
        let current=blocks.filter{$0.start<=now && now<$0.end}
        let active=current.count==1 ? current.first:nil
        let late=engine.isLate(t)
        var result=Display(scene:scene,late:late)
        var matched:UUID?
        for block in blocks where block.start <= now {
            let id=block.item.id
            guard var record=guesses[id] else{continue}
            let canMatch=active?.item.id==id && (scene == .related || scene == .work ||
                scene == .reading || scene == .deep) && role.map{[.research,.document,.simulation,.literature,.coding,.study].contains($0) || monitor.coordinated}==true
            if canMatch {
                if id==previousTask && gap<=6 {record.seconds+=max(0,gap)}
                matched=id
                record.lastMatch=t
            }
            if scene.waiting && active?.item.id==id && (record.seconds>=10 || role == .simulation) {record.lastWait=t}
            let delay=t-block.start.timeIntervalSince1970
            let length=block.end.timeIntervalSince(block.start)
            let edits=block.item.subtasks
            let finishedSteps = !edits.isEmpty && edits.allSatisfy(\.isCompleted) &&
                edits.contains{$0.completedAt.map{$0>=block.start && $0<=now}==true}
            if finishedSteps && record.seconds>=min(300,length*0.6) {record.phase = .finish}
            else if let last=record.lastWait,t-last<90,last>=(record.lastMatch ?? -.infinity) {record.phase = .waiting}
            else if record.seconds>=20,let last=record.lastMatch,t-last<90 {record.phase = .active}
            else if delay>length*0.8 && delay>120 {record.phase = .late}
            else if record.seconds>=20 {record.phase = .interrupted}
            else {record.phase = .unknown}
            guesses[id]=record
        }
        previousTask=matched
        if !busy && engine.p.learningMode == .adaptive {
            let evidence=active.flatMap{guesses[$0.item.id]}
            if scene.waiting {
                result.symbol="hourglass"
                result.guidance=smallItem.map{"等结果时可以先做「"+$0+"」。"} ?? "等结果时可以先写下下一步。"
            } else if let active,let evidence,[.work,.deep,.reading,.related,.scattering].contains(scene) {
                let title=BriefCopy.title(active.item.title,limit:26)
                let step=active.item.subtasks.first{!$0.isCompleted}.map{BriefCopy.title($0.title,limit:22)}
                if evidence.phase == .finish {
                    result.guidance="「"+title+"」子任务已做完，主任务留给你确认。"
                    result.symbol="checkmark.circle"
                } else if scene == .scattering || evidence.phase == .interrupted {
                    result.guidance="接着做「"+(step ?? title)+"」。"
                    result.symbol="arrow.uturn.backward.circle"
                } else if evidence.phase == .late {
                    result.guidance="「"+title+"」快到点了，还没观察到足够的对应活动。"
                    result.symbol="clock"
                } else if evidence.phase == .active,let step,scene != .deep {
                    result.guidance="「"+title+"」下一步，"+step+"。"
                }
                if !result.guidance.isEmpty {result.task=active.item.id}
            }
            if late && [.deep,.work,.related,.scattering].contains(scene) && evidence?.phase != .finish {
                result.guidance="已过午夜，先记下明天接着做的第一步。"
                result.symbol="moon.stars";result.task=nil
            }
        }
        publish(result)
    }

    func cue(engine:HabitEngine,at t:Double)->ContextCatCue {
        if display.scene == .off || inCall {return .none}
        if display.scene == .away {return .nap}
        if display.scene == .paused || engine.s.due != nil {return .reach}
        if let end=celebrateUntil,t<end {return .celebrate}
        if engine.s.armed,engine.s.desk>0,
           Double(engine.s.cycleMinutes ?? engine.p.workMinutes)*60-engine.s.desk<=75 {return .stretch}
        if display.late {return .night}
        if display.scene.waiting {return .curious}
        if [.deep,.related,.reading].contains(display.scene) || heldFocus {return .settle}
        return .none
    }
}

extension LifeHost {
    func updateWorkContext(_ input:ActivitySample,at date:Date) {
        let t=date.timeIntervalSince1970
        let focused=(focusEnd ?? 0)>t && !focusRest
        let resting=(engine.s.restEnd ?? 0)>t || focusRest
        contextState.observe(input,at:date,engine:engine,prefs:foregroundPrefs,plans:plans,
            revision:planStore.revision,focus:focused,resting:resting,busy:voice.active || speech.current != nil)
    }
    func contextualCat(at date:Date) {
        let cue=contextState.cue(engine:engine,at:date.timeIntervalSince1970)
        companion.suggest(cue)
    }
}

struct ContextStrip:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var context:ContextState
    @ObservedObject private var store:PlanStore
    @ObservedObject private var preferences:LifePreferencesState
    init(host:LifeHost) {
        self.host=host;context=host.contextState;store=host.planStore;preferences=host.preferencesState
    }
    var body:some View {
        let current=context.display
        if !current.guidance.isEmpty && preferences.settings.automaticAttention != false &&
            preferences.settings.learningMode == .adaptive && host.foregroundPrefs.enabled &&
            store.state.autonomy.enableHabitCoaching {
            HStack(spacing:10){
                Image(systemName:current.symbol).foregroundStyle(.tint).accessibilityHidden(true)
                Text(current.guidance).font(.system(size:14,weight:.medium))
                    .fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
                if let id=current.task,let row=store.state.items.first(where:{$0.id==id && !$0.isCompleted}) {
                    if context.progress(for:id)==ContextProgress.finish.rawValue {
                        Button(L("标为完成")){host.toggleTask(row,occurrence:TaskBuckets.occurrence(row,on:Date(),calendar:host.engine.cal))}
                    } else {
                        Button(L("查看任务")){host.modal = .task(row)}
                    }
                }
            }.lifeCard(compact:true).accessibilityElement(children:.contain)
        }
    }
}
