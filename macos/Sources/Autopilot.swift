import Foundation

struct BreakReceipt: Codable {
    var id = UUID().uuidString
    let ended: Double
    let originalCredit: Int
    let movementCredit: Int
    var prompt: HabitMoment?, earlyPrompt: HabitMoment?, voluntaryLead: Int?
    var formal: Bool?
    var keptPicture: Bool?
}

private struct WorkSample {
    let time: Double, app: String, idle: Double, desk: Double
    let audio: Bool, eligible: Bool
}

struct ScreenGap {
    let start: Double, desk: Double, scene: String
    let engaged: Bool, natural: Bool
    var end: Double?
}

/// Volatile sensors only. A restart never bridges an unobserved lock or app visit.
final class PassiveObserver {
    private var previous: WorkSample?
    private var locked: ScreenGap?
    private var returning: ScreenGap?
    var awaitingFreshInput: Bool {returning != nil}
    private var pendingPause: (HabitMoment, Int)?
    private var visit: (HabitMoment, String)?
    private var morning: (start: Double, day: String)?
    private var morningRecorded: String?
    private(set) var browserOrigin: String?
    private let workApps: Set<String> = ["ai","document","development"]

    func reset() {
        previous=nil;locked=nil;returning=nil;pendingPause=nil;visit=nil;browserOrigin=nil;morning=nil;morningRecorded=nil
    }

    func sample(_ e: HabitEngine, input: ActivitySample, time t: Double, study: Bool) -> ScreenGap? {
        guard e.s.armed else {reset();return nil}
        let prior=previous
        if input.unavailable {
            returning=nil
            if locked==nil {
                let recent=prior.map{t >= $0.time && t-$0.time<=15 && t-$0.time+$0.idle<=120} ?? false
                let desk=e.s.desk
                let engaged=recent && !["off","away"].contains(e.s.mode) &&
                    (desk >= min(600,Double(e.p.workMinutes)*30) || e.s.restStart != nil)
                locked=ScreenGap(start:t,desk:desk,scene:prior?.app ?? "other",engaged:engaged,
                                 natural:study && prior?.eligible==true && e.s.due==nil && e.s.restStart==nil && e.s.offeredEarly != true)
            }
            previous=nil;pendingPause=nil;visit=nil;browserOrigin=nil;morning=nil
            return nil
        }
        var gap=locked
        locked=nil
        if var ended=gap {
            ended.end=t;gap=ended
            if ended.engaged,input.idle>30,t-ended.start>=Double(e.p.restMinutes)*60,t-ended.start<=1800 {
                returning=ended;gap=nil
            }
        }
        if let pending=returning, input.idle<=30 || t-(pending.end ?? t)>=45 {
            gap=pending;returning=nil
        }
        let eligible=study && ["auto","work"].contains(e.s.mode) && e.s.due==nil && e.s.restStart==nil
        previous=WorkSample(time:t,app:input.app,idle:input.idle,desk:e.s.desk,audio:input.audio,eligible:eligible)
        let continuous=prior.map{t >= $0.time && t-$0.time<=6} ?? false
        guard eligible,e.p.learningMode != .off else {
            pendingPause=nil;visit=nil;browserOrigin=nil;morning=nil;return gap
        }
        if !continuous {pendingPause=nil;visit=nil;browserOrigin=nil;morning=nil}
        if let prior,continuous,prior.eligible {
            observeBrowser(e,prior:prior,input:input,time:t)
            observePause(e,prior:prior,input:input,time:t)
        }
        let today=e.day(t), minute=LocalClock.minute(Date(timeIntervalSince1970:t),e.cal)
        let anchor=LocalClock.minutes(e.p.workStart) ?? 570
        if workApps.contains(input.app),!e.isLate(t),input.idle<=90,abs(minute-anchor)<=120,morningRecorded != today {
            if morning?.day != today {morning=(t,today)}
            if let m=morning,t-m.start>=300 {
                let startMinute=LocalClock.minute(Date(timeIntervalSince1970:m.start),e.cal)
                e.observe("dayStart",.observed,at:m.start,scene:input.app,seconds:startMinute*60,resolved:t)
                morningRecorded=today;morning=nil
            }
        } else {morning=nil}
        return gap
    }

    private func observeBrowser(_ e: HabitEngine, prior: WorkSample, input: ActivitySample, time t: Double) {
        if prior.app != input.app {
            if prior.app=="browser",let v=visit,(15...600).contains(t-v.0.at) {
                e.observe("browserVisit",input.app==v.1 ? .observed : .differentExit,at:v.0.at,scene:v.1,seconds:nil,resolved:t)
            }
            visit=nil;browserOrigin=nil
            if input.app=="browser",workApps.contains(prior.app),!input.audio,!input.videoActivity,input.idle<=30 {
                visit=(HabitMoment(t,category:prior.app,calendar:e.cal),prior.app)
                browserOrigin=prior.app
            }
        }
        if input.audio || input.videoActivity || input.idle>90 || (visit.map{t-$0.0.at>600} ?? false) {visit=nil;browserOrigin=nil}
    }

    private func observePause(_ e: HabitEngine, prior: WorkSample, input: ActivitySample, time t: Double) {
        guard !input.audio,!input.videoActivity,prior.app==input.app,workApps.contains(input.app) || input.app=="browser" else {
            pendingPause=nil;return
        }
        if prior.idle<60,input.idle>=60,input.idle<66,e.s.desk-input.idle>=300 {
            pendingPause=(HabitMoment(t-input.idle,category:input.app,calendar:e.cal),Int(e.s.desk-input.idle))
        }
        guard let pause=pendingPause else{return}
        if t-pause.0.at>600 {pendingPause=nil}
        else if input.idle<=3 {
            e.observe("inputPause",.observed,at:pause.0.at,scene:pause.0.scene,seconds:pause.1,resolved:t)
            pendingPause=nil
        }
    }
}

extension HabitEngine {
    func observe(_ topic:String,_ answer:Feedback,at start:Double,scene:String,seconds:Int?,resolved t:Double) {
        guard s.armed,p.learningMode != .off else{return}
        let item=HabitFeedback(moment:HabitMoment(start,category:scene,calendar:cal),topic:topic,answer:answer,seconds:seconds)
        if data.learning.record(item,resolvedAt:t) {cachedPlanKey=nil;dirty=true}
    }

    func suggestedCycle(_ t: Double) -> Int {
        guard p.learningMode == .adaptive,!p.fixedDefaults.contains("workMinutes"),let pattern=learningPlan(t).screenMinute else{return p.workMinutes}
        let floor=max(5,p.workMinutes-min(10,p.workMinutes/5))
        return min(p.workMinutes,max(floor,pattern))
    }

    func workStartMinute(_ t: Double) -> Int {
        let base=LocalClock.minutes(p.workStart) ?? 570
        guard p.learningMode == .adaptive,!p.fixedDefaults.contains("workStart"),let learned=learningPlan(t).startMinute else{return base}
        return min(1439,max(0,min(base+90,max(base-90,((learned+2)/5)*5))))
    }

    func softLead(kind:String, at t:Double, input:ActivitySample, intervalSeconds:Double) -> Double {
        guard p.learningMode == .adaptive,!p.fixedDefaults.contains(kind+"Minutes"),
              (4...45).contains(input.idle),!input.audio,!input.videoActivity,presence.screen,!["meeting","meetingApp","leisure","course","player","media"].contains(presence.key),
              let typical=learningPlan(t).pauseMinute,abs(s.desk-Double(typical)*60)<=180 else {return 0}
        return min(90,intervalSeconds*0.1)
    }

    func scheduleSoftCues(_ elapsed:Double,input:ActivitySample,at t:Double) {
        let clocks=careIntervals
        var due=Set<String>(), nearby=Set<String>()
        for (kind,enabled,minutes) in clocks where enabled {
            data.session.soft[kind,default:0]+=elapsed
            let period=Double(minutes)*60, left=period-(s.soft[kind] ?? 0)
            if left<=softLead(kind:kind,at:t,input:input,intervalSeconds:period) {due.insert(kind)}
            if p.learningMode == .adaptive && !p.fixedDefaults.contains(kind+"Minutes") && left<=min(60,period*0.1) {nearby.insert(kind)}
        }
        guard !due.isEmpty else{return}
        due.formUnion(nearby)
        for (kind,_,_) in clocks where due.contains(kind) {
            if let words=Self.cues[kind] {notify(kind,words.0,activityCards.idea(kind,at:t)?.text ?? words.1,t)}
            data.session.soft[kind]=0
        }
    }

    func countBreak(at t:Double) {
        let key=day(t)
        var log=data.days[key] ?? DayLog()
        log.breaks=(log.breaks ?? log.moves)+1
        log.goal=log.goal ?? p.moveGoal
        data.days[key]=log
    }

    func completeAutomatically(at t:Double,screenGap:Bool,eligible:Bool,lockAt:Double?=nil) {
        let started=lockAt ?? t
        let earlyLock=screenGap && (s.due.map{started-$0<=120 && started<(s.deadline ?? t)} ?? (s.desk>=Double(s.cycleMinutes ?? p.workMinutes)*48))
        let reward=s.early || earlyLock ? 12 : 10
        if eligible {
            countBreak(at:t)
            let video=s.watchedDuringRest==true && !screenGap
            addEntry(screenGap ? "offscreen":(video ? "videoRest":"timedRest"),
                     screenGap ? "自动记下锁屏或熄屏休息" : (video ? "视频休息结束，自动返回":"休息时段结束，自动返回"),screenGap ? 5:0,t)
            if screenGap,s.due != nil {learn("move",.observed,moment:s.opportunity,at:t)}
            data.lastBreak=BreakReceipt(ended:t,originalCredit:screenGap ? 5:0,movementCredit:reward,
                                        prompt:s.opportunity,earlyPrompt:s.acceptedEarly,voluntaryLead:s.voluntaryLead,formal:s.due != nil,keptPicture:video)
            offerReturnNote(at:t)
        }
        let restedEyes=screenGap || s.watchedDuringRest != true
        if restedEyes {data.session.soft["eye"]=0}
        let shown=s.actionHint
        data.notices.removeAll{($0.kind=="eye" && restedEyes) || $0.kind=="earlyWindow" || ($0.kind==shown && $0.kind != "eye")}
        resetCycle(t)
        dirty=true
    }

    func settleScreenGap(_ gap:ScreenGap,input:ActivitySample,at t:Double) {
        let end=gap.end ?? t, length=end-gap.start
        let required=s.restStart.flatMap { start in s.restEnd.map{max(1,$0-start)} } ?? Double(p.restMinutes)*60
        guard length>=required else{return}
        let qualified=gap.engaged && input.idle<=30 && t-end<=45 && length<=30*60
        if qualified,gap.natural {
            observe("screenGap",.observed,at:gap.start,scene:gap.scene,seconds:Int(gap.desk),resolved:t)
        }
        if p.autoReturn || (s.due==nil && s.restStart==nil) {
            completeAutomatically(at:t,screenGap:true,eligible:qualified,lockAt:gap.start)
        } else if s.restStart==nil {
            beginRest(at:gap.start)
        }
    }

    func currentReceipt(_ t:Double)->BreakReceipt? {
        guard let r=data.lastBreak,t>=r.ended,t-r.ended<=1800,day(r.ended)==day(t) else{return nil}
        return r
    }
    func confirmRecentMovement(_ id:String,at t:Double) {
        guard let r=currentReceipt(t),r.id==id else{return}
        data.lastBreak=nil
        if r.formal==true {learn("move",.completed,moment:r.prompt,at:t)}
        learn("early",.completed,moment:r.earlyPrompt,at:t)
        if r.formal==false,r.earlyPrompt==nil,let lead=r.voluntaryLead {
            learn("voluntary",.completed,moment:r.prompt,at:t,lead:lead)
        }
        data.days[day(t),default:DayLog()].moves+=1
        data.session.soft["stretch"]=0
        data.notices.removeAll{$0.kind=="stretch"}
        addEntry("move","补记上次休息时确实活动了",r.movementCredit-r.originalCredit,t)
    }

    func useDefault(_ key:String,at t:Double) {
        guard Settings.learnableKeys.contains(key),let dict=(try? JSONSerialization.jsonObject(with:JSONEncoder().encode(Settings()))) as? [String:Any],
              let value=dict[key],change(key,value:value,at:t) else{return}
        data.settings.fixedDefaults.remove(key);cachedPlanKey=nil;dirty=true
    }
}

/// Only time actually displayed is charged. Alarms and formal breaks are handled independently.
struct VisibleCueClock {
    private var previousTime:Double?
    private var previousIDs=Set<String>()
    private var spent:[String:Double]=[:]
    mutating func update(_ visible:Set<String>, live:Set<String>, at t:Double, limit:Int) -> Set<String> {
        let delta=t-(previousTime ?? t)
        previousTime=t
        spent=spent.filter{live.contains($0.key)}
        defer {previousIDs=visible}
        guard limit>0 else{spent.removeAll();return []}
        if (0...6).contains(delta) {
            for id in previousIDs.intersection(visible){spent[id,default:0]+=delta}
        }
        return Set(visible.filter{spent[$0,default:0]>=Double(limit)})
    }
}
