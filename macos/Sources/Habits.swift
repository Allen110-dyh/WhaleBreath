import Foundation

struct Settings: Codable, Equatable {
    var quietStart:String?, quietEnd:String?, language:String?
    var quietEnabled:Bool?
    var wake = "08:30", workStart = "09:30", sleep = "23:45"
    var workMinutes = 50, restMinutes = 2, graceMinutes = 10, awayMinutes = 6, passiveMinutes = 60, modeMinutes = 120
    var eyeMinutes = 20, waterMinutes = 90, stretchMinutes = 65, smileMinutes = 150
    var windDownMinutes = 30, nightMinutes = 45
    var eye = true, water = true, stretch = true, smile = true, skinAM = true, skinPM = true
    var night = true, bedtime = true, workCue = false
    var motion = true, sound = true, alarmSound = true, allScreens = true, wakeAlarm = false
    var intensity = 2
    var learningMode: LearningMode = .adaptive
    var moveGoal = 3
    var autoStart = true, startDashboard = true, menuCountdown = false
    var gentleSound = false, restEndSound = false, restMusic = false
    var cueTone = "tide", alarmTone = "stars", volume = 45
    var autoReturn = true, softSeconds = 15
    var spokenReminders = true, continuousVoice = false
    var didChooseContinuousVoice: Bool?
    var keepVideo = true
    var automaticAttention:Bool?
    var inferIdleBreaks:Bool?
    var switchingHints:Bool?
    var switchingSensitivity:AttentionSensitivity?
    var cloudEnabled = false, shareAssistantSummary = false, useActivityWatch = false
    var assistantModel = "gpt-5.4-mini"
    var assistantKeySaved = false
    var assistantProvider = "openai", assistantBaseURL = ""
    var assistantProtocol:String?
    var assistantOptions:[String:String]?
    var assistantConnections:[String:[String:String]]?
    var assistantProfiles:[String:String] = [:]
    var assistantKeyScopes:Set<String> = []
    var assistantSharingScopes:Set<String> = []
    var fixedDefaults: Set<String> = []
    static let learnableKeys: Set<String> = ["workMinutes","workStart","eyeMinutes","waterMinutes","stretchMinutes","smileMinutes"]
}

struct Session: Codable {
    var armed = false, mode = "auto"
    var desk = 0.0, soft: [String: Double] = [:]
    var due: Double?, deadline: Double?, restStart: Double?, restEnd: Double?
    var early = false
    var lastActive: Double?, lastNight: Double?, awaySince: Double?, resumeAfter: Double?, overrideUntil: Double?
    var boundApp: String?, unavailableSince: Double?
    var once: [String: String] = [:]
    var opportunity: HabitMoment?, acceptedEarly: HabitMoment?, actionHint: String?
    var offeredEarly: Bool?, neutralApp: String?, neutralUntil: Double?
    var voluntaryLead: Int?
    var cycleMinutes: Int?
    var watchedDuringRest: Bool?
    var breakInstruction: String?
    var pendingCare:[String:Double]?
    var lastCareAt:Double?
    var lastCareItems:[String]?
    var lastObservedAt:Double?
}

struct DayLog: Codable {
    var attention: AttentionTotals?
    var desk = 0.0, work = 0.0, night = 0.0
    var moves = 0, skips = 0, score = 0
    var goal: Int?
    var breaks: Int?
    var inferredPauses:Int?
}
struct Entry: Codable {
    var at: Double, kind: String, label: String, score: Int
}
struct Notice: Codable {
    var id = UUID().uuidString
    var kind: String, title: String, body: String, at: Double
    var moment: HabitMoment?
    var broadcast:String?, scheduledAt:Double?, voiced:Bool?
    var routineKind: RoutineKind?, agendaDay: String?, newsVoiced: Bool?
}
struct Archive: Codable {
    var settings = Settings(), session = Session()
    var days: [String: DayLog] = [:], entries: [Entry] = [], notices: [Notice] = []
    var points = 0, bestPoints = 0
    var appRules: [String:String] = [:]
    var learning = HabitMemory()
    var panelPlacement: PanelPlacement?
    var videoPlacement: PanelPlacement?
    var tuckedReminder: String?
    var lastBreak: BreakReceipt?
    var assistant = AssistantMemory()
    var life: LifeSettings?
    var conversations: [DeskConversation]?
    var activeConversationID: String?
    static func read(_ bytes:Data) throws -> Archive {
        if let value=try? JSONDecoder().decode(Archive.self,from:bytes){return value}
        guard let defaults=try JSONSerialization.jsonObject(with:JSONEncoder().encode(Archive())) as? [String:Any],
              let saved=try JSONSerialization.jsonObject(with:bytes) as? [String:Any],saved["session"] != nil,saved["settings"] != nil else {throw CocoaError(.fileReadCorruptFile)}
        func merge(_ original:[String:Any],_ input:[String:Any])->[String:Any] {
            original.merging(input){base,stored in
                if let b=base as? [String:Any],let s=stored as? [String:Any]{return merge(b,s)}
                return stored
            }
        }
        let combined=try JSONSerialization.data(withJSONObject:merge(defaults,saved))
        var a=try JSONDecoder().decode(Archive.self,from:combined)
        a.bestPoints=max(a.bestPoints,a.points)
        if let settings=saved["settings"] as? [String:Any],settings["fixedDefaults"]==nil,
           let standard=defaults["settings"] as? [String:Any] {
            for key in Settings.learnableKeys {
                if let old=settings[key] as? NSObject,let value=standard[key],!old.isEqual(value) {
                    a.settings.fixedDefaults.insert(key)
                }
            }
        }
        return a
    }
}

struct ActivitySample: Sendable {
    var app = "other", idle = 0.0, audio = false, unavailable = false
    var bundle = ""
    var videoActivity = false
    var externalForeground = true
    var keyIdle: Double?
    var windowID: UInt32?
    var activationChanges = 0
    var foregroundName: String?
    var idleSinceInteraction:Double {
        let age=idle.isFinite && idle>=0 ? idle:3600
        guard !unavailable,let keys=keyIdle,keys.isFinite,keys>=0 else{return age}
        return min(age,keys)
    }
}
struct Presence {
    var key: String, label: String, reason: String, screen: Bool, work: Bool
}

enum LocalClock {
    static func minutes(_ text: String) -> Int? {
        let pieces = text.split(separator: ":", omittingEmptySubsequences: false)
        guard pieces.count == 2, pieces.allSatisfy({ $0.count == 2 }),
              let h = Int(pieces[0]), let m = Int(pieces[1]), (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return h * 60 + m
    }
    static func minute(_ date: Date, _ cal: Calendar) -> Int {
        let c = cal.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
    static func day(_ date: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.year,.month,.day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    static func next(_ time: String, rule: String, after date: Date, cal: Calendar) -> Date? {
        guard let m = minutes(time) else { return nil }
        var cursor = date
        for _ in 0..<8 {
            guard let d = cal.nextDate(after: cursor, matching: DateComponents(hour:m/60, minute:m%60, second:0), matchingPolicy:.nextTime) else { return nil }
            if rule != "weekdays" || (2...6).contains(cal.component(.weekday, from:d)) { return d }
            cursor = d
        }
        return nil
    }
}

enum QuietHours {
    private static let lock=NSLock()
    private static var value=QuietSchedule()
    static var schedule:QuietSchedule {
        lock.lock();defer{lock.unlock()};return value
    }
    static func configure(_ schedule:QuietSchedule) {
        lock.lock();value=schedule;lock.unlock()
    }
    static var start:String {schedule.start}
    static var end:String {schedule.end}
    static var range:String {start+"–"+end}
    static var endMinute:Int {schedule.endMinute}
    static var status:String {schedule.enabled && start==end ? "全天静音，提醒以文字显示。":"当前静音，提醒以文字显示。"}
    static func contains(_ t:Double,calendar:Calendar)->Bool {schedule.contains(Date(timeIntervalSince1970:t),calendar:calendar)}
}

final class HabitEngine {
    var typingWindow: PauseObservation?
    let activityCards:ActivityCards
    var data: Archive
    var cal: Calendar
    private(set) var presence = Presence(key:"idle", label:"等待活动", reason:"首次操作后开始判断", screen:false, work:false)
    private var previous: Double?, wasAtDesk = false
    private(set) var currentApp = ""
    private(set) var currentCategory = "other"
    private(set) var foregroundVideo = false
    var cachedPlanKey: PlanCacheKey?, cachedPlan = HabitPlan()
    var lastPrunedDay: String?
    var dirty = false
    var unsavedActivity = false
    let passive=PassiveObserver()
    var inactivity=IdleMonitor()
    var videoRest=VideoRestPolicy()
    var cueClock=VisibleCueClock()
    var attention=AttentionMonitor()
    private var attentionDay=""
    private var previousDays:[AttentionTotals]=[]
    func forgetSwitchPatterns() {
        attentionDay=""
        previousDays=[]
        for key in Array(data.days.keys) where data.days[key]?.attention != nil {
            data.days[key]?.attention?.baselineSeconds=0
            data.days[key]?.attention?.baselineSwitches=0
        }
    }
    var observedRestEnd: Double?
    init(_ data: Archive = Archive(), calendar: Calendar = .autoupdatingCurrent, cards:ActivityCards=ActivityCards()) {
        self.data=data;cal=calendar;activityCards=cards
    }
    var s: Session { data.session }
    var p: Settings { data.settings }
    func day(_ t: Double) -> String { LocalClock.day(Date(timeIntervalSince1970:t), cal) }
    func isLate(_ t: Double) -> Bool {
        let minute = LocalClock.minute(Date(timeIntervalSince1970:t),cal)
        // Midnight is a fixed boundary, independent of the target bedtime.
        let wake = LocalClock.minutes(p.wake) ?? 510
        return minute < (wake == 0 ? 360 : wake)
    }
    func classify(_ input: ActivitySample, inference: String? = nil) -> Presence {
        func state(_ k: String,_ label: String,_ why: String,_ screen: Bool = true,_ work: Bool = true) -> Presence {
            Presence(key:k,label:label,reason:why,screen:screen,work:work)
        }
        if input.unavailable { return state("away","已离屏","屏幕已锁定、关闭或 Mac 正在休眠",false,false) }
        switch s.mode {
        case "off": return state("off","已收工","电脑可以继续运行，健康提醒休息",false,false)
        case "away": return state("away","离桌活动","你主动标记了离桌",false,false)
        case "paper": return state("paper","纸笔思考","你正在离屏思考，桌前活动钟继续",false,true)
        default: break
        }
        let threshold = Double(p.awayMinutes)*60
        let matches=s.boundApp == nil || s.boundApp==input.bundle || input.bundle.isEmpty
        let manual=matches ? s.mode : "auto"
        let fixed=manual=="auto" ? data.appRules[input.bundle] : nil
        let learned=manual=="auto" ? (fixed ?? inference) : nil
        let mode=learned ?? manual
        // A user-selected mode can classify audible playback while app identification is pending.
        // Starting a video rest still requires a known bundle in VideoRestPolicy.
        let chosenVideo=(VideoRestPolicy.eligible(input.app,input.bundle) &&
            (["course","leisure"].contains(manual) || ["course","leisure"].contains(fixed ?? ""))) ||
            (input.bundle.isEmpty && s.boundApp == nil && input.app=="browser" && input.audio &&
             ["course","leisure"].contains(manual))
        let sustained=(input.videoActivity && ["browser","player","meeting"].contains(input.app)) ||
            (input.audio && ["player","meeting"].contains(input.app)) || (mode=="meeting" && input.audio) || chosenVideo
        if input.idle >= Double(p.passiveMinutes)*60 || (input.idle >= threshold && !sustained) {
            return state("uncertain","可能离席","一阵子没有键鼠活动，等待你回来确认",false,false)
        }
        let remembered=learned == nil ? nil : (fixed != nil ? "沿用你为这个应用保存的分类，可随时更正" : "根据你在这个时段的多日更正推测，可点此改回")
        switch mode {
        case "reference": return state("reference","研究资料浏览","按这个时段多日往返工作工具与浏览器的习惯推测")
        case "work": return state("work","专注工作",remembered ?? "你选择了工作或阅读模式")
        case "course": return state("course","课程视频",remembered ?? "你将本次视频标记为学习")
        case "leisure": return state("leisure","影音放松",remembered ?? "你选择了娱乐，护眼和起身照常计时",true,false)
        case "meeting": return state("meeting","组会演示",remembered ?? "你开启了安静演示模式")
        default: break
        }
        switch input.app {
        case "ai": return state("ai","AI 辅助工作","前台是 AI 工作工具")
        case "document": return state("reading","写作与阅读","文稿或文献工具在前台，短暂停笔仍保留阅读状态")
        case "meeting": return state("meetingApp","会议应用","会议应用在前台，可手动切换组会演示")
        case "player": return state("player","影音应用","播放器或影音应用在前台。",true,false)
        case "game": return state("game","游戏娱乐","前台是游戏应用。",true,false)
        case "communication": return state("communication","沟通中","通讯应用在前台。",true,false)
        case "browser" where input.videoActivity: return state("webVideo","网页视频","浏览器报告了视频活动，护眼与活动计时继续",true,false)
        case "browser" where input.audio: return state("media","网页与音频","当前浏览器正在输出声音。",true,false)
        case "browser": return state("browser","网页使用","浏览器在前台，具体用途由你标记",true,false)
        case "development": return state("work","开发与计算","编辑器或终端在前台")
        default: return state("desk","桌前使用","根据前台应用类别和最近键鼠活动估计",true,false)
        }
    }
    func arm(_ yes: Bool, at t: Double) {
        guard yes != s.armed else { return }
        if !yes && (s.due != nil || s.restStart != nil) { return }
        data.session.armed = yes; previous = t; wasAtDesk = false
        attention=AttentionMonitor()
        passive.reset()
        inactivity.clear()
        if !yes { data.notices.removeAll { $0.kind != "alarm" };data.session.pendingCare=nil }
        dirty = true
    }
    /// A short app restart isn't a break. Don't infer work, movement or
    /// reward from the unobserved interval either.
    func resumeCompanion(at t:Double) {
        let prior=s.lastObservedAt ?? s.lastActive
        let sameDay=prior.map{day($0)==day(t)} ?? false
        let elapsed=t-(prior ?? t)
        let recent=sameDay && (0..<Double(max(1,p.restMinutes)*60)).contains(elapsed)
        let ongoing=s.restEnd.map{$0>t && s.restStart.map{$0<=t}==true} ?? false
        if !recent && !ongoing {
            resetCycle(t)
            data.session.soft["eye"]=0
            if !sameDay {
                data.session.pendingCare=nil
                data.session.soft=[:]
                data.session.lastCareAt=nil;data.session.lastCareItems=nil
            }
        }
        if !p.autoStart {resetCycle(t)}
        arm(p.autoStart,at:t)
        previous=t;wasAtDesk=false
        data.session.lastObservedAt=t
        dirty=true
    }
    func mode(_ value: String, at t: Double) {
        guard ["auto","work","course","leisure","meeting","away","paper","off"].contains(value) else { return }
        inactivity.clear()
        if ["off","away"].contains(value) {
            if s.awaySince == nil { data.session.awaySince=t }
        } else if let away=s.awaySince {
            if t-away>=Double(p.restMinutes)*60 && s.due == nil && s.restStart == nil {resetCycle(t);data.session.soft["eye"]=0}
            data.session.awaySince=nil
        }
        data.session.mode = value
        data.session.boundApp=["work","course","leisure"].contains(value) && !currentApp.isEmpty ? currentApp : nil
        data.session.overrideUntil=["work","course","leisure","meeting","paper"].contains(value) ? t+Double(p.modeMinutes)*60 : nil
        data.session.resumeAfter=value=="off" ? LocalClock.next(p.wake,rule:"daily",after:Date(timeIntervalSince1970:t),cal:cal)?.timeIntervalSince1970 : nil
        if ["off","away"].contains(value) { data.notices.removeAll { $0.kind != "alarm" };data.session.pendingCare=nil }
        if value == "off" { addEntry("off","今天已收工，电脑继续运行",0,t) }
        dirty = true
    }
    func chooseMode(_ value:String, remember:Bool, at t:Double) {
        if !remember && s.armed && !currentApp.isEmpty && HabitMemory.labels.contains(value) {
            learn("label", .labeled, moment: moment(t), at:t, app:currentApp, label:value)
        }
        if value=="auto" { data.session.neutralApp=currentApp; data.session.neutralUntil=t+Double(p.modeMinutes)*60 }
        else {data.session.neutralApp=nil;data.session.neutralUntil=nil}
        if remember && !currentApp.isEmpty && ["work","course","leisure","meeting"].contains(value) {
            data.appRules[currentApp]=value;mode("auto",at:t)
        } else { mode(value,at:t) }
    }
    func notify(_ kind: String,_ title: String,_ body: String,_ t: Double) {
        if kind != "alarm" && data.notices.contains(where:{$0.kind == kind}) { return }
        data.notices.append(Notice(kind:kind,title:title,body:body,at:t)); dirty = true
    }
    func once(_ key: String, day: String, do action:()->Void) {
        guard s.once[key] != day else { return }; data.session.once[key] = day; action(); dirty = true
    }
    private func recordAttention(at t:Double, today:String, input:ActivitySample, focusBreak:Bool,research:Bool) {
        if attentionDay != today {
            attentionDay=today
            previousDays=(1...7).compactMap {offset in
                guard let date=cal.date(byAdding:.day,value:-offset,to:Date(timeIntervalSince1970:t)) else{return nil}
                return data.days[LocalClock.day(date,cal)]?.attention
            }
        }
        let limit=(p.switchingSensitivity ?? .adaptive).limit(history:p.learningMode == .adaptive ? previousDays:[])
        let before=data.days[today]?.attention ?? AttentionTotals()
        var totals=before
        attention.observe(input,presence:presence,at:t,today:today,active:s.armed && p.automaticAttention != false,
                          resting:s.restStart != nil || focusBreak || passive.awaitingFreshInput,limit:limit,
                          learning:p.learningMode != .off,totals:&totals,research:research,
                          contextAllowed:ContextFlow.allows(input,prefs:data.life?.foregroundPreferences ?? ForegroundPreferences()))
        if before != totals {
            data.days[today,default:DayLog()].attention=totals
            unsavedActivity=true
        }
    }
    func tick(_ t: Double, input: ActivitySample, allowEarly: Bool = true, suppressWorkPrompts:Bool = false,
              focusBreak:Bool=false, scheduledActivity:ScheduledActivity?=nil,research:Bool=false) {
        var input=input
        input.idle=input.idleSinceInteraction
        let gap = t-(previous ?? t)
        let delta = (0...6).contains(gap) ? gap : 0
        let firstTick = previous == nil
        previous=t
        let screenGap=passive.sample(self,input:input,time:t,study:allowEarly)
        currentApp=input.bundle
        currentCategory=input.app
        foregroundVideo=input.externalForeground && input.videoActivity && !input.unavailable
        let today=day(t)
        if lastPrunedDay != today {
            lastPrunedDay=today
            if data.learning.prune(at:t) {cachedPlanKey=nil;dirty=true}
        }
        if let until=s.overrideUntil,t>=until {mode("auto",at:t)}
        if let next=s.resumeAfter,t>=next,input.idle<15,!input.unavailable {mode("auto",at:t)}
        let neutral=s.neutralApp==currentApp && t < (s.neutralUntil ?? 0)
        let canInfer=s.armed && p.learningMode == .adaptive && !neutral && !currentApp.isEmpty && !input.unavailable
        var inference:String?
        if canInfer {
            let policy=learningPlan(t)
            inference=policy.inferredMode
            if inference==nil,input.app=="browser",!input.audio,!input.videoActivity,let origin=passive.browserOrigin,
               policy.browserRoutes[origin] != nil {inference="reference"}
        }
        presence = classify(input,inference:inference)
        if p.automaticAttention != false, s.mode=="auto", data.appRules[input.bundle]==nil, input.externalForeground,
           presence.screen, ["browser","player"].contains(input.app),input.videoActivity || input.audio,
           let scheduledActivity {
            switch scheduledActivity {
            case .course: presence=Presence(key:"course",label:"课程学习",reason:"当前有课程安排，并检测到前台播放。",screen:true,work:true)
            case .meeting: presence=Presence(key:"meeting",label:"会议中",reason:"当前有会议安排，前台应用也在使用音视频。",screen:true,work:true)
            }
        }
        presence=assessInactivity(input,at:t,focusBreak:focusBreak)
        recordAttention(at:t,today:today,input:input,focusBreak:focusBreak,research:research)
        advancePauseCue(t,input:input,allow:allowEarly && !suppressWorkPrompts)
        let expiry=t-15*60
        if data.notices.contains(where:{$0.kind != "alarm" && $0.at<expiry}) {
            data.notices.removeAll{$0.kind != "alarm" && $0.at<expiry};dirty=true
        }
        if !allowEarly || suppressWorkPrompts || !presence.screen || presence.key=="meeting" || presence.key=="meetingApp" {
            withdrawEarly()
        }
        guard s.armed else { wasAtDesk=false; return }
        if !input.unavailable {data.session.lastObservedAt=t}
        if input.unavailable {
            videoRest.update(start:s.restStart,at:t,input:input,enabled:p.keepVideo,declaredVideo:false,quietContext:true)
            if s.unavailableSince==nil {data.session.unavailableSince=t;dirty=true}
            wasAtDesk=false
            return
        }
        if passive.awaitingFreshInput {wasAtDesk=false;return}
        if let screenGap {settleScreenGap(screenGap,input:input,at:t)}
        data.session.unavailableSince=nil
        if !suppressWorkPrompts,!inactivity.suspendPrompts,presence.key != "uncertain",let deadline=s.deadline,t>=deadline,s.restStart==nil {
            let inactivity=s.lastActive.map{t-$0} ?? .infinity
            if (firstTick || inactivity>Double(p.awayMinutes)*60),t-deadline>Double(p.restMinutes)*60 {
                resetCycle(t)
            } else if data.life?.forceBreaks == true {beginRest(at:deadline)}
        }
        let manualMatches=s.boundApp==nil || s.boundApp==input.bundle
        let savedMode=s.mode=="auto" ? data.appRules[input.bundle]:nil
        let declaredVideo=(manualMatches && ["course","leisure"].contains(s.mode)) || ["course","leisure"].contains(savedMode ?? "")
        let previouslyWatching=videoRest.visible
        let explicitWork=(manualMatches && s.mode=="work") || savedMode=="work"
        videoRest.update(start:s.restStart,at:t,input:input,enabled:p.keepVideo,declaredVideo:declaredVideo,
                         quietContext:["meeting","paper","off","away"].contains(s.mode) || presence.key=="meeting",
                         allowAutomatic:!explicitWork)
        var restPortion=0.0
        if let end=s.restEnd {
            restPortion=max(0,min(t,end)-max(t-delta,s.restStart ?? t))
            if videoRest.visible && t<end && s.watchedDuringRest != true {data.session.watchedDuringRest=true;dirty=true}
            if previouslyWatching && restPortion>0 {
                let seen=restPortion
                if p.eye {data.session.soft["eye",default:0]+=seen}
                data.days[today,default:DayLog()].desk+=seen
                if isLate(t) {data.days[today,default:DayLog()].night+=seen}
                if seen>0 {unsavedActivity=true}
            }
            if t<end {
                if (presence.screen && input.idle<=Double(p.awayMinutes)*60) || (videoRest.visible && input.idle<Double(p.passiveMinutes)*60) || presence.key=="paper" {observedRestEnd=end}
            }
            else if p.autoReturn {completeAutomatically(at:t,screenGap:false,eligible:observedRestEnd==end && t-end<=1800)}
        }
        let screen = presence.screen
        let atDesk = screen || presence.key == "paper"
        if atDesk {
            let newDay = firstTick && s.lastActive.map {day($0) != day(t)} == true
            if s.due == nil && s.restStart == nil && newDay {
                resetCycle(t); data.session.soft["eye"]=0; dirty=true
            }
            data.session.lastActive=t
        }
        defer { wasAtDesk=atDesk }
        guard atDesk, s.restStart == nil else { return }
        let dt = wasAtDesk ? max(0,delta-restPortion) : 0
        if dt > 0 {unsavedActivity=true}
        if data.days[today]?.goal == nil {data.days[today,default:DayLog()].goal=p.moveGoal;dirty=true}
        if s.due == nil {
            if s.cycleMinutes==nil && dt>0 {data.session.cycleMinutes=suggestedCycle(t)}
            data.session.desk += dt
            if !suppressWorkPrompts && s.desk >= Double(s.cycleMinutes ?? suggestedCycle(t))*60 {
                withdrawEarly()
                captureOpportunity(at:t)
                carryPauseIntoBreak(at:t)
                data.session.due=t; data.session.deadline=t+Double(max(1,min(10,p.graceMinutes)))*60; dirty=true
            }
        }
        data.days[today,default:DayLog()].desk += dt
        if presence.work { data.days[today,default:DayLog()].work += dt }
        if screen && isLate(t) { data.days[today,default:DayLog()].night += dt }
        guard screen else { return }
        if allowEarly && !suppressWorkPrompts && attention.mode != .focused && attention.mode != .switching {
            offerAtPause(input, at:t)
        }
        scheduleSoftCues(dt,input:input,at:t)
        let minute=LocalClock.minute(Date(timeIntervalSince1970:t),cal)
        let start=workStartMinute(t), sleep=LocalClock.minutes(p.sleep) ?? 1425
        let startElapsed=(minute-start+1440)%1440
        let untilSleep=(sleep-minute+1440)%1440
        let since: (Int)->String = { elapsed in self.day(t-Double(elapsed)*60) }
        if !suppressWorkPrompts && p.workCue && startElapsed<15 { once("start",day:since(startElapsed)){ notify("start","到你计划的开工时间了","写下今天要先完成的一小步。",t) } }
        let targetDay=day(t+Double(untilSleep)*60)
        if untilSleep<=p.windDownMinutes {
            if p.bedtime { once("bed",day:targetDay){ notify("bed","准备收工","保存当前进度，在纸上写一句「明天回来先做什么」。",t) } }
        }
        if p.night && isLate(t) && (s.lastNight == nil || t-(s.lastNight ?? t)>=Double(p.nightMinutes)*60) {
            notify("night","已经过了零点","把下一步写在纸上。计算可以继续跑，你可以先收工。",t)
            data.session.lastNight=t
        }
    }
    static let cues = [
        "eye":("让眼睛看看远处","找一个约六米外的物体，看二十秒。小鲸在这里等你。"),
        "water":("给自己倒点水","拿上杯子去接水，顺便走一小圈。"),
        "stretch":("换个姿势，舒展一下","放松肩膀，轻轻伸展，或在座位旁走几步。"),
        "smile":("给自己一个轻松的瞬间","松松肩膀，愿意的话笑一下，或者安静呼吸。")
    ]
    func beginRest(at t: Double) {
        guard s.armed, s.restStart == nil else { return }
        if s.due==nil {captureOpportunity(at:t)}
        carryPauseIntoBreak(at:t)
        withdrawEarly()
        let limit=Double(s.cycleMinutes ?? p.workMinutes)*60
        let remaining=limit-s.desk
        if s.due==nil,s.acceptedEarly==nil,(30...min(900,limit*0.3)).contains(remaining) {
            data.session.voluntaryLead=Int(remaining.rounded())
        }
        data.session.early = s.due.map{t-$0 <= 120 && t < (s.deadline ?? t+1)} ?? (s.desk >= limit*0.8)
        data.session.restStart=t; data.session.restEnd=t+Double(p.restMinutes)*60
        dirty=true
    }
    func resetCycle(_ t: Double) {
        data.session.desk=0; data.session.due=nil; data.session.deadline=nil; data.session.restStart=nil; data.session.restEnd=nil
        data.session.early=false; data.session.lastActive=t
        data.session.cycleMinutes=nil;observedRestEnd=nil
        data.session.watchedDuringRest=nil;data.session.breakInstruction=nil;videoRest.reset()
        data.session.opportunity=nil;data.session.acceptedEarly=nil;data.session.actionHint=nil;data.session.offeredEarly=nil;data.session.voluntaryLead=nil
        withdrawEarly()
    }
    func finish(moved: Bool, at t: Double, also habit: String? = nil) {
        guard let end=s.restEnd, t>=end else { return }
        if s.due != nil {learn("move",moved ? .completed : .rested,moment:s.opportunity,at:t)}
        learn("early",moved ? .completed : .rested,moment:s.acceptedEarly,at:t)
        if moved,let lead=s.voluntaryLead,s.due==nil,s.acceptedEarly==nil {
            learn("voluntary",.completed,moment:s.opportunity,at:t,lead:lead)
        }
        if let habit,habit==recommendedAction { _=quickHabit(habit,at:t,prompt:s.opportunity) }
        let points=moved ? (s.early ? 12 : 10) : 0
        countBreak(at:t);data.lastBreak=nil
        addEntry(moved ? "move" : "rest",moved ? "完成起身活动" : (s.watchedDuringRest==true ? "完成视频休息时段":"完成离屏休息"),points,t)
        if moved {
            let key=day(t);data.days[key,default:DayLog()].moves += 1
            if data.days[key]?.goal==nil {data.days[key,default:DayLog()].goal=p.moveGoal}
        }
        let restedEyes=s.watchedDuringRest != true || habit=="eye" && habit==recommendedAction
        if restedEyes {data.session.soft["eye"]=0}
        if moved { data.session.soft["stretch"]=0 }
        data.notices.removeAll { (restedEyes && $0.kind=="eye") || (moved && $0.kind=="stretch") }
        resetCycle(t); dirty=true
        offerReturnNote(at:t)
    }
    func skip(_ reason: String = "本次跳过", at t: Double) {
        guard s.due != nil || s.restStart != nil else { return }
        if s.due != nil {learn("move",.declined,moment:s.opportunity,at:t)}
        addEntry("skip","跳过一次提醒",0,t)
        data.days[day(t),default:DayLog()].skips += 1
        resetCycle(t); dirty=true
    }
    func addEntry(_ kind: String,_ label: String,_ points: Int,_ t: Double) {
        data.points += points; data.days[day(t),default:DayLog()].score += points
        data.bestPoints=max(data.bestPoints,data.points)
        data.entries.append(Entry(at:t,kind:kind,label:label,score:points))
        if data.entries.count>2000 { data.entries.removeFirst(data.entries.count-2000) }
        dirty=true
    }
    func ack(_ id: String, done: Bool, at t: Double) {
        guard let k=data.notices.firstIndex(where:{$0.id==id && $0.kind != "earlyWindow"}) else { return }
        let n=data.notices.remove(at:k)
        if HabitMemory.actionKinds.contains(n.kind) {learn(n.kind,done ? .completed : .declined,moment:n.moment,at:t)}
        if done {
            if n.kind=="returnNote",data.assistant.note?.text==n.body {data.assistant.note=nil}
            if Self.cues[n.kind] != nil { data.session.soft[n.kind]=0 }
            addEntry(n.kind,n.kind=="alarm" ? "闹钟已确认 · "+n.title : "已确认 · "+n.title,0,t)
        }
        dirty=true
    }
    func change(_ key: String, value: Any, at time: Double = Date().timeIntervalSince1970) -> Bool {
        if ["cloudEnabled","assistantModel","assistantKeySaved","assistantProvider","assistantBaseURL","assistantProfiles","assistantKeyScopes","assistantSharingScopes","shareAssistantSummary","useActivityWatch"].contains(key){return false}
        if key=="learningMode" {
            guard let text=value as? String,let mode=LearningMode(rawValue:text) else{return false}
            setLearning(mode,at:time);return true
        }
        guard var obj=(try? JSONSerialization.jsonObject(with:JSONEncoder().encode(p))) as? [String:Any], obj[key] != nil else { return false }
        let ranges=["workMinutes":5...180,"restMinutes":1...20,"graceMinutes":1...10,"awayMinutes":2...30,"passiveMinutes":15...180,"modeMinutes":15...240,"eyeMinutes":5...120,"waterMinutes":15...240,"stretchMinutes":15...180,"smileMinutes":30...360,"windDownMinutes":5...120,"nightMinutes":15...120,"intensity":1...3]
        if key=="softSeconds" {
            guard let n=value as? Int,[0,8,15,30].contains(n) else{return false};obj[key]=n
        } else if ["cueTone","alarmTone"].contains(key) {
            guard let tone=value as? String,["wood","water","ceramic","harp","bowl","tide","whale","stars"].contains(tone) else{return false};obj[key]=tone
        } else if key=="volume" {
            guard let n=value as? Int,(0...100).contains(n) else{return false};obj[key]=n
        } else if key=="moveGoal" {
            guard let n=value as? Int,(1...12).contains(n) else{return false}
            obj[key]=n
            if data.days[day(time)] != nil {data.days[day(time)]?.goal=n}
        } else if let range=ranges[key] {
            guard let n=value as? Int,range.contains(n) else{return false};obj[key]=n
        } else if ["wake","workStart","sleep"].contains(key) {
            guard let str=value as? String,LocalClock.minutes(str) != nil else{return false};obj[key]=str
        } else {
            guard let b=value as? Bool else{return false};obj[key]=b
        }
        guard let bytes=try? JSONSerialization.data(withJSONObject:obj), let new=try? JSONDecoder().decode(Settings.self,from:bytes) else{return false}
        data.settings=new
        if Settings.learnableKeys.contains(key) {data.settings.fixedDefaults.insert(key)}
        if key=="workMinutes",s.due==nil,s.restStart==nil {data.session.cycleMinutes=nil}
        cachedPlanKey=nil
        if value as? Bool == false {
            let kinds=["skinAM":"skinAM","skinPM":"skinPM","workCue":"start","bedtime":"bed","night":"night","eye":"eye","water":"water","smile":"smile","stretch":"stretch"]
            if let kind=kinds[key] { data.notices.removeAll{$0.kind==kind} }
        }
        dirty=true;return true
    }
}
