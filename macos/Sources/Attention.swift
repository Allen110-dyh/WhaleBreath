import Foundation

enum AttentionMode: String, Equatable, Sendable {
    case waiting, working, focused, switching, reading, browsing, communication
    case leisure, meeting, course, away, rest, disabled

    var title: String {
        switch self {
        case .waiting: return "观察中"
        case .working: return "工作中"
        case .focused: return "专注中"
        case .switching: return "频繁切换"
        case .reading: return "阅读与思考"
        case .browsing: return "浏览中"
        case .communication: return "沟通中"
        case .leisure: return "娱乐中"
        case .meeting: return "会议中"
        case .course: return "课程学习"
        case .away: return "已离屏"
        case .rest: return "休息中"
        case .disabled: return "自动识别已关闭"
        }
    }
    var symbol: String {
        switch self {
        case .working: return "laptopcomputer"
        case .focused: return "scope"
        case .switching: return "rectangle.2.swap"
        case .reading: return "book"
        case .browsing: return "safari"
        case .communication: return "bubble.left.and.bubble.right"
        case .leisure: return "play.tv"
        case .meeting: return "video"
        case .course: return "graduationcap"
        case .away: return "moon.zzz"
        case .rest: return "figure.walk"
        case .waiting, .disabled: return "waveform.path.ecg"
        }
    }
}

/// Only totals are archived. Window handles and the rolling switch history are volatile.
struct AttentionTotals: Codable, Equatable, Sendable {
    var focused: Double = 0
    var switching: Double = 0
    var leisure: Double = 0
    var longest: Double = 0
    var switches = 0
    var bursts = 0
    var baselineSeconds: Double = 0
    var baselineSwitches = 0
    var nudges = 0
    var lastNudge: Double?
    var researchSeconds:Double?
}

struct AttentionSnapshot: Equatable, Sendable {
    var mode: AttentionMode = .waiting
    var reason = "开始使用电脑后自动判断。"
    var recentChanges = 0
    var threshold = 8
    var continuousMinutes = 0
    var focusMinutes = 0
    var switchingMinutes = 0
    var leisureMinutes = 0
    var longestMinutes = 0
    var switches = 0
    var bursts = 0
    var inferredLabel:String?
    var title:String {inferredLabel ?? mode.title}

    var summary: String {
        "自动专注\(focusMinutes)分钟，最长一段\(longestMinutes)分钟。频繁切换\(bursts)段，共\(switchingMinutes)分钟。娱乐\(leisureMinutes)分钟。"
    }
}

enum AttentionSensitivity: String, CaseIterable, Identifiable, Codable {
    case adaptive, sensitive, relaxed
    var id: Self {self}
    var title: String {
        switch self {
        case .adaptive: return "自动"
        case .sensitive: return "较敏感"
        case .relaxed: return "较宽松"
        }
    }
    func limit(history: [AttentionTotals]) -> Int {
        switch self {
        case .sensitive: return 6
        case .relaxed: return 10
        case .adaptive:
            // Require several active days before personalizing the two-minute limit.
            let rates = history.filter { $0.baselineSeconds >= 900 }
                .map { Double($0.baselineSwitches) * 120 / $0.baselineSeconds }.sorted()
            guard rates.count >= 3 else {return 8}
            return min(10, max(6, 5 + Int(rates[rates.count / 2].rounded())))
        }
    }
}

struct AttentionMonitor {
    private(set) var mode: AttentionMode = .waiting
    private(set) var reason = "开始使用电脑后自动判断。"
    private(set) var threshold = 8
    private var changes: [Double] = []
    private var lastApp: String?
    private var lastWindow: UInt32?
    private var lastTime: Double?
    private var day = ""
    private var lastExternal: Double?
    private var lastWork: Double?
    private var lastKey: Double?
    private var keyActivity: [Double] = []
    private var steady: Double = 0
    private var pending: Double = 0
    private var pendingResearch:Double=0
    private var wasResearch=false
    private var burstStart: Double?
    private var noticeUsed = false
    private var workSeen = false
    private var workflow=ContextFlow()
    var coordinated:Bool {workflow.related}

    private static let tools: Set<String> = ["document","ai","development","research"]

    var shouldNudge: Bool {
        guard mode == .switching, let start=burstStart, let now=lastTime,
              let latest=changes.last, !noticeUsed, workSeen else{return false}
        // One burst during a brief lookup is recorded, but only continued switching merits a cue.
        return now-start>=20 && latest-start>=12 && now-latest<15
    }
    mutating func acknowledgeNudge() {noticeUsed=true}

    func snapshot(_ totals:AttentionTotals) -> AttentionSnapshot {
        AttentionSnapshot(mode:mode,reason:reason,recentChanges:changes.count,threshold:threshold,
                          continuousMinutes:mode == .focused ? Int(steady/60):0,
                          focusMinutes:Int(totals.focused/60),switchingMinutes:Int(totals.switching/60),
                          leisureMinutes:Int(totals.leisure/60),longestMinutes:Int(totals.longest/60),
                          switches:totals.switches,bursts:totals.bursts)
    }

    private mutating func reset(_ mode:AttentionMode, _ reason:String) {
        self=AttentionMonitor()
        self.mode=mode
        self.reason=reason
    }

    private mutating func endWork() {
        steady=0
        pending=0
        pendingResearch=0;wasResearch=false
        burstStart=nil
        noticeUsed=false
    }

    private mutating func countChanges(_ input:ActivitySample, at time:Double) -> Int {
        changes.removeAll {time-$0>120}
        let app=input.bundle.isEmpty ? input.app : input.bundle
        let appChanged=lastApp != nil && lastApp != app
        let windowChanged = !appChanged && lastWindow != nil && input.windowID != nil && lastWindow != input.windowID
        let transitions = max(appChanged || windowChanged ? 1:0, min(input.activationChanges,16))
        let count = lastApp != nil && input.idle<6 ? transitions : 0
        if appChanged {lastWindow=nil}
        lastApp=app
        if let window = input.windowID {lastWindow=window}
        if count>0 {
            changes.append(contentsOf:repeatElement(time,count:count))
            if changes.count>240 {changes.removeFirst(changes.count-240)}
        }
        return count
    }

    private mutating func browserWork(_ sample:ActivitySample, at t:Double) -> Bool {
        guard sample.app=="browser",!sample.videoActivity,!sample.audio else {
            keyActivity.removeAll(keepingCapacity:true)
            return false
        }
        keyActivity.removeAll{t-$0>120}
        if let age=sample.keyIdle,age<3,age>=0,t-age-(lastKey ?? -.infinity)>8 {
            lastKey=t-age
            keyActivity.append(t-age)
        }
        return keyActivity.count>=3 || lastWork.map {t-$0<180} == true
    }

    mutating func observe(_ input:ActivitySample, presence:Presence, at t:Double, today:String,
                          active:Bool, resting:Bool, limit:Int, learning:Bool, totals:inout AttentionTotals,research:Bool=false,
                          contextAllowed:Bool=true) {
        let gap=t-(lastTime ?? t)
        if today != day || !(0...6).contains(gap) {self=AttentionMonitor()}
        // While our own windows are frontmost, preserve the last status but
        // don't credit the interval leading back to an external app.
        let delta=lastTime != nil && lastExternal == lastTime ? gap:0
        day=today;lastTime=t;threshold=limit
        if !active {reset(.disabled,"自动识别已暂停。");return}
        if presence.key=="waitingResult" {reset(.waiting,presence.reason);return}
        if presence.key=="naturalPause" {reset(.rest,presence.reason);return}
        if presence.key=="quietReading" {reset(.reading,presence.reason);return}
        if input.unavailable || (!presence.screen && presence.key != "paper") {
            reset(.away,presence.reason)
            return
        }
        if resting {reset(.rest,"休息期间暂停专注计时。");return}
        if presence.key=="paper" {reset(.reading,"正在离屏思考。");return}
        // Looking at the dashboard should show the preceding state without adding focus time.
        guard input.externalForeground else {
            if lastExternal.map({t-$0>6})==true {workflow=ContextFlow()}
            if let lastExternal,t-lastExternal>60 {reset(.waiting,"返回其他窗口后继续判断。")}
            return
        }
        let prior=lastExternal
        lastExternal=t
        let elapsed = prior.map{t-$0<=6 ? delta:0} ?? 0
        let previous=mode
        let meeting=["meeting","meetingApp"].contains(presence.key)
        let course=presence.key=="course"
        let entertainment = !meeting && !course && presence.key != "work" &&
            (["leisure","player","webVideo","game"].contains(presence.key) || input.videoActivity)
        if meeting || course || entertainment {
            workflow=ContextFlow()
            let next:AttentionMode=meeting ? .meeting : course ? .course:.leisure
            if previous == .leisure && next == .leisure {totals.leisure+=elapsed}
            if previous != next {
                endWork()
                changes.removeAll(keepingCapacity:true)
                lastWork=nil;workSeen=false;lastApp=nil;lastWindow=nil;keyActivity=[]
            }
            mode=next
            reason=input.videoActivity && entertainment ? "前台应用报告了视频播放，已暂停工作催促。":presence.reason
            return
        }

        if input.idle>=90 {
            let reading=presence.work || input.app=="browser"
            reset(reading ? .reading:.waiting,reading ? "可能在阅读或思考，等待下一次操作。":"等待下一次操作。")
            return
        }
        let count=countChanges(input,at:t)
        workflow.update(input,presence:presence,timestamp:t,planned:research,transitions:count,
                        enabled:contextAllowed && learning)
        let reference = browserWork(input,at:t)
        let working=presence.work || reference || coordinated
        if Self.tools.contains(input.app) {lastWork=t}
        totals.switches+=count
        if learning && working {totals.baselineSeconds+=elapsed;totals.baselineSwitches+=count}
        let rapid=changes.reversed().prefix(while:{t-$0<=45}).count
        let burst=count>0 && (changes.count>=limit || rapid>=max(4,limit-3))
        let stillSwitching=previous == .switching && changes.last.map{t-$0<45}==true
        if (burst || stillSwitching) && !coordinated {
            if previous != .switching {
                burstStart=t
                totals.bursts+=1
                noticeUsed=false
            } else {totals.switching+=elapsed}
            steady=0;pending=0;pendingResearch=0;wasResearch=false
            mode = .switching
            workSeen=workSeen || working || input.app=="browser"
            reason="近两分钟切换了 \(changes.count) 次。连续停留一会儿后会自动恢复。"
            return
        }
        if previous == .switching {
            changes.removeAll(keepingCapacity:true)
            burstStart=nil
        }
        workSeen=working || lastWork.map{t-$0<120}==true
        guard working else {
            endWork()
            if input.app=="browser" {
                mode = .browsing
                reason=input.audio ? "浏览器正在输出声音，暂不推断视频用途。":"尚未观察到稳定的研究或输入节奏。"
            } else if input.app=="communication" {
                mode = .communication
                reason="通讯工具在前台。"
            } else {
                mode = .waiting
                reason="正在使用电脑，等待更多连续活动。"
            }
            return
        }

        // Short, occasional round-trips between research tools keep the same stretch.
        if count>0 && ((!coordinated && changes.count>2) || ![.working,.focused].contains(previous)) {
            steady=0;pending=0;pendingResearch=0
        } else if previous == .working || previous == .focused {
            steady+=elapsed
            pending+=elapsed
            if research && wasResearch {pendingResearch+=elapsed}
        }
        wasResearch=research
        if steady>=120 {
            mode = .focused
            totals.focused+=pending
            if pendingResearch>0 {totals.researchSeconds=(totals.researchSeconds ?? 0)+pendingResearch}
            pendingResearch=0
            pending=0
            totals.longest=max(totals.longest,steady)
            reason=changes.isEmpty ? "持续使用工作窗口，近两分钟没有切换。":"工作工具之间只有少量切换，当前节奏稳定。"
        } else {
            mode = .working
            reason=reference ? "在工作工具和浏览器间查阅资料，或持续输入。":"正在使用工作工具，稳定两分钟后自动计入专注。"
        }
        if coordinated {reason="在文稿、资料或计算工具间有规律地往返，按同一段工作保留专注进度。"}
    }
}

enum ScheduledActivity {
    case course, meeting

    static func current(_ agenda:DayAgenda,at date:Date) -> ScheduledActivity? {
        var result:ScheduledActivity?
        for row in agenda.entries where !row.allDay && row.start<=date && date<row.end {
            let title=row.title.lowercased()
            if ["准备","整理","回顾","复盘","记录","纪要","回放"].contains(where:title.contains) {continue}
            if ["组会","会议","开会","答辩","视频面试","meeting","zoom"].contains(where:title.contains) {return .meeting}
            if ["网课","听课","讲座","课程","上课","公开课","教学视频","lecture","seminar"].contains(where:title.contains) {result = .course}
        }
        return result
    }
}

enum AttentionHint {
    static func permitted(totals:AttentionTotals,other:Int,limit:Int,at time:Double) -> Bool {
        guard totals.nudges+other < limit else{return false}
        return totals.lastNudge.map { time-$0 >= 45*60 } ?? true
    }

    static func nextStep(in agenda:DayAgenda,now:Date) -> String {
        let active=agenda.entries.first{$0.start<=now && $0.end>now && $0.task?.domain == .research}?.task
        let task=active ?? agenda.priority() ?? agenda.pool.first(where:{$0.domain == .research})
        guard let task,task.domain == .research else {
            return "先停在一个工作窗口，把手头这一步做完。"
        }
        let step=task.subtasks.first(where:{!$0.isCompleted})?.title ?? task.title
        return "先回到「"+BriefCopy.title(step,limit:30)+"」，把这一步做完。"
    }

    static func answer(_ request:String, snapshot:AttentionSnapshot?) -> String? {
        let query=request.trimmingCharacters(in:.punctuationCharacters.union(.whitespacesAndNewlines))
            .replacingOccurrences(of:" ",with:"")
        let state=["我现在专注吗","我现在是专注还是分心","我现在在干嘛","我现在是什么状态","我现在在做什么",
                   "现在是什么状态","我现在在工作吗","我现在在娱乐吗","我现在分心了吗","现在专注吗","我的工作模式",
                   "我现在的工作状态","为什么判断我分心","为什么说我频繁切换","为什么说我不专注","我分心了吗"]
        let review=["今天专注了多久","我今天专注了多久","我今天专注多久了","我今天专注吗","今天专注了多长时间",
                    "今天娱乐了多久","我今天娱乐了多久","今天的专注情况","今天切换了多少次","今天切换了多少次窗口",
                    "我今天切了几次窗口","我今天切换了多少次窗口","我今天分心了几次","我今天的专注情况"]
        guard state.contains(query) || review.contains(query) else{return nil}
        guard let snapshot,snapshot.mode != .disabled else{return "自动识别已关闭，可在「设置 → 健康与作息」开启。"}
        if review.contains(query) {
            if query.contains("娱乐") {return "今天识别到娱乐约 \(snapshot.leisureMinutes) 分钟。"}
            if query.contains("切") || query.contains("分心") {
                return "今天记录到 \(snapshot.switches) 次切换，其中有 \(snapshot.bursts) 段频繁切换。"
            }
            return snapshot.summary
        }
        let duration=snapshot.mode == .focused ? "，这一段已持续 \(snapshot.continuousMinutes) 分钟":""
        return "当前判断为「"+snapshot.title+"」"+duration+"。"+snapshot.reason
    }
}
