import Foundation

/// Only observed, consecutive, screen-on samples can qualify for a desk break.
/// A launch, a lock, a clock jump and a missing sensor sample cannot supply it.
struct IdleMonitor {
    enum Phase:Equatable {case active, waiting, reading, away, rested}
    struct Return:Equatable {
        let ended:Double
        let seconds:Int
        let scene:String
        let previousDesk:Double
        let reset:Bool
        var resetAt:Double?
    }
    private(set) var phase:Phase = .active
    private(set) var recent:Return?
    private var lastTime:Double?
    private var began:Double?
    private var scene=""
    private var priorDesk=0.0
    private var resetLimit:Double?
    private var resetAt:Double?
    private var didReset:Bool {resetAt != nil}
    var suspendPrompts:Bool {phase == .waiting || phase == .away || phase == .rested}
    var clockPaused:Bool {suspendPrompts}
    var observedInactivityStart:Double? {began}

    static func limit(scene:String,at t:Double,settings:Settings,memory:HabitMemory,calendar:Calendar)->Double {
        let away=Double(settings.awayMinutes)*60,rest=Double(settings.restMinutes)*60
        let minimum=max(away,rest)
        let reading=scene=="document" || scene=="browser"
        let standard=reading ? away+rest:minimum
        guard settings.learningMode == .adaptive else{return standard}
        let block=HabitMoment(t,category:scene,calendar:calendar).block
        let votes=memory.events.filter{$0.topic=="idleReview" && $0.moment.scene==scene &&
            $0.moment.block==block && (0...HabitMemory.horizon).contains(t-$0.moment.at)}
        let latest=Dictionary(grouping:votes,by:{$0.moment.day}).compactMap{$0.value.last}
        let read=latest.filter{$0.answer == .declined}.compactMap(\.seconds).sorted()
        let rested=latest.filter{$0.answer == .rested}
        if read.count>=2 && read.count>rested.count {
            return max(standard,min(3600,Double(read[read.count/2])+120))
        }
        if rested.count>=2 && rested.count>read.count {return minimum}
        return standard
    }

    mutating func clear() {self=IdleMonitor()}
    mutating func dismiss(){recent=nil}
    private mutating func clearStreak() {
        began=nil;scene="";resetLimit=nil;priorDesk=0;resetAt=nil;phase = .active
    }

    /// Returns true exactly once, when a long, continuously observed absence
    /// should reset the work cycle. No activity or wellness points are awarded.
    mutating func update(_ input:ActivitySample,presence:Presence,engine e:HabitEngine,
                         at t:Double,protected:Bool)->Bool {
        if let recent,!(0...600).contains(t-recent.ended) {self.recent=nil}
        let gap=t-(lastTime ?? t)
        let consecutive=lastTime != nil && (0...6).contains(gap)
        if !consecutive {clearStreak()}
        guard e.s.armed,!input.unavailable,e.s.mode=="auto",e.s.restStart==nil,!protected,
              input.idle.isFinite,input.idle>=0 else {
            clearStreak();lastTime=nil
            if input.unavailable || !e.s.armed || e.s.restStart != nil {recent=nil}
            return false
        }
        lastTime=t
        let threshold=Double(e.p.awayMinutes)*60
        let age=input.idle
        let incoming=t-age
        if let began,incoming>began+1.1 || incoming<began-3 {
            if e.p.inferIdleBreaks != false,(phase == .away || phase == .rested),age<=6,
               (threshold...max(threshold,3600)).contains(t-began),priorDesk>0 {
                recent=Return(ended:t,seconds:Int(t-began),scene:scene,previousDesk:priorDesk,reset:didReset,resetAt:resetAt)
            }
            clearStreak()
        }
        // A key press just after a five-second poll can be four seconds old by
        // the next observation. Don't lose that whole idle period, or import
        // stale input from before a lock, sampling gap or startup.
        if began==nil && (age<=3 || (consecutive && age<gap)) {began=incoming;scene=input.app}
        guard age>=min(90,threshold) else{phase = .active;return false}
        if age<threshold {
            phase = ["document","browser"].contains(input.app) ? .reading:.waiting
            return false
        }
        if phase != .away && phase != .rested {priorDesk=e.s.desk}
        phase = didReset ? .rested:.away
        guard e.p.inferIdleBreaks != false,!didReset,let began,priorDesk>0 || e.s.due != nil else{return false}
        if resetLimit==nil {
            resetLimit=Self.limit(scene:scene,at:began,settings:e.p,memory:e.data.learning,calendar:e.cal)
        }
        guard min(age,t-began)>=(resetLimit ?? .infinity) else{return false}
        resetAt=t;phase = .rested
        return true
    }
}

extension HabitEngine {
    /// Keep the user's timed rest and the inferred idle interval separate.
    /// Switching a mode or losing a sample invalidates the latter.
    func assessInactivity(_ input:ActivitySample,at t:Double,focusBreak:Bool)->Presence {
        var presence=self.presence
        let explicit=data.appRules[input.bundle]
        let protected=focusBreak || input.videoActivity ||
            (input.audio && ["meeting","browser","player"].contains(input.app)) ||
            ["meeting","meetingApp","course","webVideo"].contains(presence.key) ||
            (explicit != nil && explicit != "auto") || passive.awaitingFreshInput
        let reset=inactivity.update(input,presence:presence,engine:self,at:t,protected:protected)
        if reset {
            // An inferred pause never claims movement or grants a break reward.
            resetCycle(t)
            data.days[day(t),default:DayLog()].inferredPauses=(data.days[day(t)]?.inferredPauses ?? 0)+1
            data.notices.removeAll {["eye","water","stretch","smile","earlyWindow"].contains($0.kind)}
            data.session.soft["eye"]=0
            dirty=true
        }
        switch inactivity.phase {
        case .active:break
        case .waiting:
            let waiting=["ai","development"].contains(input.app)
            presence=Presence(key:"waitingResult",label:waiting ? "等待操作":"暂时无操作",
                reason:waiting ? "已有一段时间没有输入，可能在等回复或计算，暂停工作和久坐计时。":"没有新的键鼠操作，暂缓工作计时和健康提醒。",
                screen:false,work:false)
        case .reading:
            presence=Presence(key:"quietReading",label:"阅读与思考",
                reason:"文稿或网页短暂停留，保留桌前计时，暂停累计专注。",screen:true,work:false)
        case .away,.rested:
            let renewed=inactivity.phase == .rested
            presence=Presence(key:renewed ? "naturalPause":"uncertain",
                label:renewed ? "可能在休息":"可能离席",
                reason:renewed ? "持续无操作且没有播放迹象，久坐计时已重置。没有自动记录运动。":"键盘、鼠标和滚动均已静止，暂停桌前计时和起身提醒。",
                screen:false,work:false)
        }
        return presence
    }

    func correctIdle(_ observation:IdleMonitor.Return,reading:Bool,at t:Double) {
        guard let recent=inactivity.recent,recent==observation,(0...600).contains(t-recent.ended) else{return}
        let stamp=recent.ended-Double(recent.seconds)
        observe("idleReview",reading ? .declined:.rested,at:stamp,scene:recent.scene,seconds:recent.seconds,resolved:t)
        if reading && recent.reset && s.restStart==nil && s.due==nil {
            data.session.desk+=recent.previousDesk
            let key=day(recent.resetAt ?? recent.ended)
            if let count=data.days[key]?.inferredPauses {data.days[key]?.inferredPauses=max(0,count-1)}
        }
        inactivity.dismiss()
        dirty=true
    }
}
