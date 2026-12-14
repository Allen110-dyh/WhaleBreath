import AppKit
import SwiftUI
import Combine

private final class LifeNoticePanel:NSPanel {
    var guided=false
    var onEscape:(()->Void)?
    override var canBecomeKey:Bool{guided}
    override func keyDown(with event:NSEvent) {
        if guided && event.keyCode==53 {onEscape?()} else {super.keyDown(with:event)}
    }
}

private final class LifeNoticeContent: NSHostingView<LifeNoticeSurface> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

enum LifeSection: String, CaseIterable, Identifiable {
    case today="今日", plan="计划", brief="早晚报", health="健康与成长", settings="设置"
    var id:Self {self}
    var icon:String {
        switch self {
        case .today:return "sun.max"
        case .plan:return "checklist"
        case .brief:return "newspaper"
        case .health:return "heart"
        case .settings:return "gearshape"
        }
    }
}

enum HealthPanel:String,CaseIterable {
    case today="今日习惯",week="本周进展",journal="日记与练习"
}

enum LifeModal: Identifiable {
    case task(PlannedItem?), models, habit, channel(BriefChannel?), milestone(Milestone?)
    var id: String {
        switch self {
        case .task(let row):return "task"+(row?.id.uuidString ?? "")
        case .models:return "models"
        case .habit:return "habit"
        case .channel(let row):return "channel"+(row?.id ?? "")
        case .milestone(let row):return "milestone"+(row?.id.uuidString ?? "")
        }
    }
}

struct RestPresentation: Equatable {
    enum Kind {case notice, reminder, rest, attention}
    var id:String
    var kind:Kind
    var title:String
    var text:String
    var at:Double
    var plan:ScheduledPlanReminder? = nil
    var care:[String]=[]
    var windowSize:NSSize {
        switch kind {
        case .attention: return NSSize(width:362,height:104)
        case .notice: return NSSize(width:care.isEmpty ? 384:444,height:care.isEmpty ? 122:146)
        case .reminder: return NSSize(width:care.isEmpty ? 406:462,height:care.isEmpty ? 154:204)
        case .rest: return NSSize(width:490,height:care.isEmpty ? 324:364)
        }
    }
}

@MainActor final class LifePreferencesState: ObservableObject {
    @Published private(set) var life = LifeSettings()
    @Published private(set) var settings = Settings()

    func update(_ life: LifeSettings, _ settings: Settings) {
        if self.life != life { self.life = life }
        if self.settings != settings { self.settings = settings }
    }
}

@MainActor final class LifeAgendaState: ObservableObject {
    @Published var localDay = MilestoneDate(Date(), calendar: .autoupdatingCurrent)
    @Published var events:[CalendarItem] = []
    var coverage:DateInterval?
    @Published var tomorrow:[CalendarItem] = []
    @Published var reminders:[CalendarItem] = []
    @Published var revision = 0
}

@MainActor final class LifeRhythmState: ObservableObject {
    @Published var focusEnd:Double?
    @Published var quiet = false
    @Published var diaryStarted:Date?
    @Published var nightMinutes:[String:Int] = [:]
}

@MainActor final class LifeBriefState: ObservableObject {
    @Published var selected=RoutineKind.morning
    @Published var loading = false
}

@MainActor final class LifeHost: NSObject, ObservableObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    let engine:HabitEngine
    let store:DiskStore
    let planStore:PlanStore
    private var planObserver:AnyCancellable?
    private var scheduledQueue:[ScheduledPlanReminder]=[]
    private(set) var reminderTrace:[ScheduledPlanReminder]=[]
    let sensors=Sensors(), music=MusicController(), cues=CuePlayer()
    let calendarStore=LifeCalendar(), location=WeatherLocation()
    var schedulingCalendarEnabled:Bool {simulatedActivity==nil && calendarStore.calendarEnabled}
    func schedulingTime(_ simulated:Date)->Date {simulatedActivity==nil ? Date():simulated}
    let preferencesState = LifePreferencesState()
    let themeState = LifeThemeState()
    let agenda = LifeAgendaState()
    let rhythm = LifeRhythmState()
    let attentionState = LiveAttentionState()
    let foreground:ForegroundHistory
    let contextState=ContextState()
    let researchTracker=ResearchTracker()
    let workoutImport=WorkoutImportState()
    let smartPlanner=SmartPlanner()
    let briefing = LifeBriefState()
    private let simulatedActivity: ((Double)->ActivitySample)?
    private var sensorSession = SensorSession()
    private var tickTask:Task<Void,Never>?
    private var tickAgain = false
    private var archiveTask:Task<Void,Never>?
    private var pendingArchive:Archive?
    private var archiveChanged = ContinuousClock.now
    let voice=VoiceInput()
    lazy var assistant = makeAssistant()
    private func makeAssistant() -> DeskAssistant {
        let desk=DeskAssistant(engine:engine,store:planStore,context:{[weak self] in self?.plannerContext ?? PlannerContext()})
        desk.preferenceWriter={ [weak self] patch in
            guard let self,!self.stopped else{throw DeskError("小鲸正在退出。")}
            try self.applyButlerPatch(patch)
        }
        desk.calendarRead={ [weak self] range in
            guard let self,self.schedulingCalendarEnabled else{return nil}
            return await self.calendarStore.events(from:range.start,to:range.end)
        }
        desk.research={ [weak self] query,context,state in
            guard let self else{throw CancellationError()}
            let provider=self.briefPrefs.searchProvider ?? .openAI
            let access:ModelAccess?
            if provider == .openAI {access=try await self.assistant.access(allowInteraction:false,for:.openAI)}
            else {access=await self.secondaryAccess(provider)}
            let local=await Task.detached(priority:.userInitiated) {
                WorkspaceLookup.search(query,state:state,context:context,includePrivate:false,limit:3,category:.knowledge) +
                WorkspaceLookup.search(query,state:state,context:context,includePrivate:false,limit:3,category:.news)
            }.value
            let service=AssistantResearch(client:self.assistant.agent.client)
            do {return try await service.lookup(query,provider:provider,access:access,local:local)}
            catch is CancellationError {throw CancellationError()}
            catch {
                guard !local.isEmpty else{throw error}
                let fallback=try await service.lookup(query,provider:.rss,access:nil,local:local)
                return ResearchAnswer(text:"联网检索暂时不可用。"+fallback.text,references:fallback.references)
            }
        }
        return desk
    }
    lazy var speechCredentials = SpeechCredentials(chatConfigured:{[weak self] in self?.assistant.hasKey(.openAI)==true},
                                                  chatGeneration:{[weak self] in self?.assistant.openAIKeyGeneration ?? 0},
                                                  chatVault:assistant.vaultFor(.openAI))
    lazy var speech=SpeechPlayer(allowed:{[weak self] in self?.silent()==false},preferences:{[weak self] in
        self?.life.speech ?? SpeechPreferences()
    },openAIConfigured:{[weak self] in await self?.speechCredentials.available() ?? false},
      azureConfigured:{[weak self] in await self?.speechCredentials.azureAvailable() ?? false},cloudKey:{[weak self] provider in
        try await self?.speechCredentials.key(for:provider) ?? ""
    })
    @Published var section=LifeSection.today
    @Published var healthPanel=HealthPanel.today
    @Published var showCareOptions=false
    @Published var projectJump:UUID?
    @Published var planJump:Date?
    @Published var requestedPlanMode:PlanCalendarMode?
    @Published var drawer=false {
        didSet {if oldValue && !drawer {endConversation(keepDraft:true)}}
    }
    @Published var modal:LifeModal?
    @Published var toast=""
    @Published private(set) var toastUndo:UUID?
    private var undoSetting:(id:UUID,restore:()->Void)?
    @Published var settingsGroup = "通用与外观"
    @Published private(set) var appearance = "system"
    private(set) var overlay:RestPresentation?
    var updatingBrief:Bool {
        get { briefing.loading }
        set { if briefing.loading != newValue { briefing.loading = newValue } }
    }
    var events:[CalendarItem] { agenda.events }
    var tomorrowEvents:[CalendarItem] { agenda.tomorrow }
    var focusEnd:Double? {
        get { rhythm.focusEnd }
        set { if rhythm.focusEnd != newValue { rhythm.focusEnd = newValue } }
    }
    private(set) var diaryStarted:Date? {
        get { rhythm.diaryStarted }
        set { if rhythm.diaryStarted != newValue { rhythm.diaryStarted = newValue } }
    }
    private var window:NSWindow?,noticeWindow:LifeNoticePanel?,commandWindow:NSPanel?
    private var statusItem:NSStatusItem?,quickMenu:NSPopover?
    private var timer:Timer?,quietTimer:Timer?,toastTimer:Task<Void,Never>?
    private var noticeFade:Task<Void,Never>?
    private let noticeMotion=LifeNoticeMotion()
    private var appLaunchedAt=Date()
    let shortcuts=GlobalShortcuts()
    let quickRecording=QuickRecordingOverlay()
    let companion=CatCompanion()
    let yarn=YarnBreak()
    let catPicker=CatPickerWindow()
    let catSounds=CatSounds()
    var careWindow:CareWindow?
    private var lastCheckpoint=0.0,lastDay="",lastQuiet:Bool?
    private var attentionSchedule:(minute:Int,plan:Int,calendar:Int,activity:ScheduledActivity?)?
    private var researchWindows:(day:Date,revision:Int,slots:[DateInterval])?
    private var lastWeather=0.0,snoozeUntil=0.0
    private var lastShown="",shownAt=0.0,hoverStarted:Double?,presentedContent=Set<String>()
    private var dismissed=Set<String>()
    private var briefingTask:Task<Void,Never>?
    private var newsRequestID:UUID?
    private var spokenRequest:(conversation:String,previous:String)?
    private var creditedFocus:[UUID:Double]=[:]
    private var voiceContinuous=false
    private var calendarRefreshTask:Task<Void,Never>?
    private var calendarSyncs=Set<UUID>()
    private var pendingCalendarIDs:[UUID:String]=[:]
    private var briefEditTask:Task<Void,Never>?
    private var playBriefTask:Task<Void,Never>?
    private var warmedBriefKey=""
    private var lastBriefWarmCheck=0.0
    private let agentBriefings:AgentBriefings?
    private var stopped=false
    private(set) var focusRest=false
    private var changingFocus=false
    private var focusStarted:Double?
    private var focusReminderID:UUID?
    private var requestedRestFocus=false
    private var noticeActionID:String?
    private var sectionCache:(Double,[BriefSection])?
    private var whiteNoise:AVAudioPlayerBox?
    private var observerTokens:[NSObjectProtocol]=[]
    var life:LifeSettings {engine.data.life ?? LifeSettings()}
    var settings:Settings {engine.p}
    var briefPrefs:BriefPreferences {
        var value=life.briefs ?? BriefPreferences()
        let titles=planStore.state.briefingTopics
        let ids=planStore.state.briefingTopicIDs ?? [:]
        value.selection=titles.map { name in
            if let id=ids[name],value.channels.contains(where:{$0.id==id}) {return id}
            if let matched=value.channels.first(where:{$0.title==name || $0.id==name}) {return matched.id}
            let term=name.replacingOccurrences(of:"本地新闻",with:"").trimmingCharacters(in:.whitespaces)
            let channel=BriefChannel(id:"custom|"+name,title:name,keywords:[term.isEmpty ? name:term])
            value.channels.append(channel)
            return channel.id
        }
        return value
    }
    var plannerContext:PlannerContext {
        let time=Date().timeIntervalSince1970
        let minute=engine.workStartMinute(time)
        let log=engine.data.days[engine.day(time)]
        return PlannerContext(controls:ButlerProfile(life,settings),calendarItems:agenda.events+agenda.tomorrow,reminders:agenda.reminders,notes:life.notes,
                       stories:sections().flatMap(\.stories),calendarRange:agenda.coverage,
                       workStart:String(format:"%02d:%02d",minute/60,minute%60),sleep:settings.sleep,shareSummary:settings.shareAssistantSummary,
                       focusMinutes:(life.focusTimeByDay?[engine.day(time)] ?? 0)/60,deskMinutes:Int((log?.desk ?? 0)/60),
                       activeInputMinutes:settings.useActivityWatch ? assistant.aw.flatMap{$0.day==engine.day(time) ? Int($0.activeSeconds/60):nil}:nil,
                       breaks:log?.breaks ?? 0,
                       habitCounts:habitCounts(on:engine.day(time)),
                       attention:settings.automaticAttention == false ? nil:attentionState.snapshot,
                       priorAutoMinutes:settings.automaticAttention == false ? 0:previousAutoMinutes(at:time),
                       localNudges:log?.attention?.nudges ?? 0,appStatus:assistantStatus,localPattern:learnedUsage,uiLanguage:settings.language ?? "zh")
    }
    private func previousAutoMinutes(at t:Double) -> Int {
        guard let previous=engine.cal.date(byAdding:.day,value:-1,to:Date(timeIntervalSince1970:t)) else{return 0}
        return Int((engine.data.days[LocalClock.day(previous,engine.cal)]?.attention?.focused ?? 0)/60)
    }
    func habitCounts(on day:String)->[String:Int] {
        guard let date=PlanClock.date(day,calendar:engine.cal) else{return [:]}
        return HabitLedger.counts(on:date,calendar:engine.cal,state:planStore.state,legacy:life.habitMarks[day] ?? [:])
    }
    var plans:[PlannedItem] {planStore.state.items}
    var habits:[PlannedItem] {plans.filter{$0.purpose == .wellbeing}}
    func items(on day:String, includeCompleted:Bool=false)->[PlannedItem] {
        guard let start=PlanClock.date(day,calendar:engine.cal),
              let end=engine.cal.date(byAdding:.day,value:1,to:start) else{return []}
        return plans.filter { item in
            (includeCompleted || !item.isCompleted) && item.purpose == nil &&
            (!item.starts(between:start,and:end,calendar:engine.cal).isEmpty ||
             (item.startAt ?? end)<start && (item.endAt ?? start)>start)
        }
    }
    var today:String {engine.day(Date().timeIntervalSince1970)}
    var tomorrow:String {
        LocalClock.day(engine.cal.date(byAdding:.day,value:1,to:Date()) ?? Date(),engine.cal)
    }

    static func loaded(store:DiskStore = DiskStore(test:false),
                       newsService: AgentBriefings? = nil,
                       simulatedActivity: ((Double)->ActivitySample)? = nil) async -> LifeHost {
        let archive = await store.load()
        let cards = await Task.detached(priority:.utility) {ActivityCards()}.value
        let engine=HabitEngine(archive,cards:cards)
        let directory = store.planDirectory
        let calendar = engine.cal
        let plan = await PlanStore.open(directory: directory) {
            try PlanMigration.perform(store.legacyPlanData(), directory: directory, at: Date(), calendar: calendar)
        }
        let host = LifeHost(store: store, engine: engine, planStore: plan, simulatedActivity: simulatedActivity,
                            newsService: newsService ?? (simulatedActivity == nil ? AgentBriefings():nil))
        do {try await plan.restoreDictatedProjects()}
        catch {host.report("已保留课题原话，计划写入失败，请查看课题列表。")}
        if engine.p.didChooseContinuousVoice == nil {
            host.editPrefs { $0.continuousVoice = false; $0.didChooseContinuousVoice = false }
        }
        if host.life.speech != nil,host.life.speech?.timingConfigured != true {
            host.editLife{$0.speech?.migrateTurnTiming()}
        }
        if var existing = host.life.speech, existing.separateBriefing == nil {
            let installed = await LocalNeuralTTSDriver().isInstalled()
            existing.stabilize(verifiedLocal: installed)
            host.editLife { $0.speech = existing }
        }
        return host
    }

    private init(store:DiskStore, engine:HabitEngine, planStore:PlanStore, simulatedActivity: ((Double)->ActivitySample)?,
                 newsService:AgentBriefings?) {
        self.store=store
        self.agentBriefings=newsService
        self.simulatedActivity=simulatedActivity
        self.engine=engine
        self.planStore=planStore
        QuietHours.configure(engine.p.quietSchedule)
        self.foreground=ForegroundHistory(directory:store.planDirectory)
        super.init()
        AppStrings.configure(engine.p.language)
        connectVoice()
        appearance = life.appearance
        themeState.selected = life.theme
        preferencesState.update(life,settings)
        rhythm.quiet = silent()
        planObserver=planStore.$revision.dropFirst().sink {[weak self] _ in
            guard let self else{return}
            let active=Dictionary(uniqueKeysWithValues:self.planStore.state.items.map{($0.id,$0)})
            self.scheduledQueue.removeAll { delivery in
                guard let current=active[delivery.item.id],!current.isCompleted,current.reminder.isEnabled else{return true}
                return current.done(on:delivery.occurrence,calendar:self.engine.cal) ||
                    current.skippedDays?.contains(LocalClock.day(delivery.occurrence,self.engine.cal))==true ||
                    current.startAt != delivery.item.startAt || current.endAt != delivery.item.endAt ||
                    current.snoozedUntil != delivery.item.snoozedUntil || current.title != delivery.item.title ||
                    current.repeatRule != delivery.item.repeatRule || current.isAllDay ||
                    current.reminder != delivery.item.reminder
            }
            if let visible=self.overlay?.plan,!self.scheduledQueue.contains(where:{$0.id==visible.id}) {
                self.present(nil)
            }
            if !self.changingFocus {self.reconcileFocus()}
            self.sectionCache=nil
            if let token=self.toastUndo,self.undoSetting?.id != token,self.planStore.latestUndo?.id != token {self.toastUndo=nil}
            self.enforceQuiet(at: Date().timeIntervalSince1970)
        }
        reconcileFocus()
    }

    private func connectVoice() {
        assistant.onChange={ [weak self] in self?.assistantUpdated() }
        voice.onText={ [weak self] text in self?.submitVoice(text) }
        voice.onEndWithoutText={ [weak self] in
            self?.diaryStarted=nil
            self?.voiceContinuous=false
            guard let self,quickRecording.visible,voice.unsent.isEmpty else{return}
            if voice.status.isEmpty {quickRecording.close()}
            else {quickRecording.flash(voice.status,seconds:5)}
        }
        voice.onInterrupt={ [weak self] action in
            if action=="下一条" {self?.speech.next()}
            else if action=="停止播报" {self?.stopSpeech()}
            else if self?.speech.playing==true {self?.speech.toggle()}
        }
        speech.onRead={ [weak self] id in self?.markRead(id) }
        speech.onBegin = { [weak self] in
            self?.catSounds.stop()
            // An explicit read or preview supersedes a briefing waiting on the network.
            self?.playBriefTask?.cancel()
            self?.cues.stop()
            if self?.voice.interrupting == true {self?.voice.stop()}
        }
        speech.onFailure = { [weak self] in
            self?.voiceContinuous = false
            if self?.voice.interrupting == true {self?.voice.stop()}
        }
        speech.onFinish={ [weak self] in
            guard let self else{return}
            if self.voice.interrupting {self.voice.stop()}
        }
    }

    func applicationDidFinishLaunching(_ notification:Notification) {
        appLaunchedAt=Date()
        applyDockPreference()
        installStatusItem()
        let tickNow=Date().timeIntervalSince1970
        engine.resumeCompanion(at:tickNow)
        subscribe()
        registerShortcut()
        let timer=Timer(timeInterval:1,repeats:true){[weak self] _ in Task{@MainActor in self?.requestTick()}}
        timer.tolerance = 0.12
        self.timer=timer;RunLoop.main.add(timer,forMode:.common)
        requestTick()
        if !CommandLine.arguments.contains("--background") {
            if CommandLine.arguments.contains("--tasks") {open(.plan)}
            else if settings.startDashboard {open(.today)}
        }
    }
    private func subscribe() {
        let ws=NSWorkspace.shared.notificationCenter
        observerTokens.append(NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,
            object:nil,queue:.main){ [weak self] _ in
            Task { @MainActor in
                self?.catPicker.recoverOnScreen()
                self?.yarn.displaysChanged()
                self?.requestTick(urgent:true)
            }
        })
        observerTokens.append(ws.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main) { [weak self] event in
            guard let app=event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundle=app.bundleIdentifier else{return}
            let pid=app.processIdentifier
            Task { @MainActor in
                guard let self,!self.stopped,self.settings.automaticAttention != false,self.engine.s.armed else{return}
                self.sensors.activated(pid:pid,bundle:bundle)
            }
        })
        let events:[(Notification.Name,Bool,Bool)]=[
            (NSWorkspace.willSleepNotification,true,true),
            (NSWorkspace.didWakeNotification,true,false),
            (NSWorkspace.screensDidSleepNotification,false,true),
            (NSWorkspace.screensDidWakeNotification,false,false)
        ]
        for (name,sleep,value) in events {
            observerTokens.append(ws.addObserver(forName:name,object:nil,queue:.main){[weak self] _ in
                Task{@MainActor in
                    guard let self else{return}
                    if sleep {self.sensorSession.sleeping=value} else {self.sensorSession.displayOff=value}
                    self.shortcuts.clearPressed()
                    if !value && sleep {self.shortcuts.recheck()}
                    if value {self.yarn.hide();self.stopSpeech();self.companion.hide();self.catPicker.close();self.catSounds.stop()}
                    self.scheduleQuietTransition()
                    self.requestTick(urgent: true)
                }
            })
        }
        for (event,locked) in [("com.apple.screenIsLocked",true),("com.apple.screenIsUnlocked",false)] {
            observerTokens.append(DistributedNotificationCenter.default().addObserver(forName:Notification.Name(event),object:nil,queue:.main){[weak self] _ in
                Task{@MainActor in
                    guard let self else{return};self.sensorSession.locked=locked
                    self.shortcuts.clearPressed()
                    if !locked {self.shortcuts.recheck()}
                    if locked {self.yarn.hide();self.stopSpeech();self.companion.hide();self.catPicker.close();self.catSounds.stop()}
                    self.requestTick(urgent: true)
                }
            })
        }
        observerTokens.append(NotificationCenter.default.addObserver(forName:.EKEventStoreChanged,object:nil,queue:.main){[weak self] _ in
            Task{@MainActor in self?.refreshCalendar()}
        })
        for event in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            observerTokens.append(NotificationCenter.default.addObserver(forName:event,object:nil,queue:.main){[weak self] _ in
                Task{@MainActor in self?.scheduleQuietTransition();self?.requestTick(urgent: true)}
            })
        }
        scheduleQuietTransition()
        updateLanguage()
    }
    func refreshQuietPolicy(){
        scheduleQuietTransition()
        if silent(){stopSpeech();cues.stop();catSounds.stop();whiteNoise?.stop();music.setQuiet(true)}
        requestTick(urgent:true)
    }
    private func scheduleQuietTransition() {
        quietTimer?.invalidate()
        let date=Date()
        guard let boundary=engine.p.quietSchedule.nextBoundary(after:date,calendar:engine.cal) else{return}
        let timer=Timer(fire:boundary,interval:0,repeats:false){[weak self] _ in
            Task{@MainActor in self?.requestTick(urgent: true);self?.scheduleQuietTransition()}
        }
        quietTimer=timer;RunLoop.main.add(timer,forMode:.common)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        if CommandLine.arguments.contains("--background"),!sender.isActive,Date().timeIntervalSince(appLaunchedAt)<2{return false}
        open()
        return false
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        guard !stopped else{return .terminateLater}
        stopped=true
        yarn.hide()
        workoutImport.cancel()
        researchTracker.cancel()
        smartPlanner.cancel()
        catSounds.stop()
        assistant.cancel();briefingTask?.cancel();playBriefTask?.cancel();stopSpeech();cues.stop();whiteNoise?.stop()
        archiveTask?.cancel()
        Task {
            await tickTask?.value
            _=await foreground.checkpoint()
            await briefEditTask?.value
            await planStore.flush()
            await archiveTask?.value
            let saved = await store.save(engine.data)
            if !saved {
                stopped=false;queueCheckpoint();report("本机记录写入失败，小鲸会继续重试。")
                sender.reply(toApplicationShouldTerminate:false)
            } else if music.needsCleanup {
                var replied=false
                let finish = {
                    guard !replied else { return };replied=true
                    sender.reply(toApplicationShouldTerminate:true)
                }
                let timeout=DispatchWorkItem(block:finish)
                DispatchQueue.main.asyncAfter(deadline:.now()+8,execute:timeout)
                music.finish{timeout.cancel();finish()}
            } else { sender.reply(toApplicationShouldTerminate:true) }
        }
        return .terminateLater
    }
    func applicationWillTerminate(_ notification:Notification) {
        timer?.invalidate();quietTimer?.invalidate();voice.stop();speech.stop();cues.stop();whiteNoise?.stop()
        shortcuts.remove()
        quickRecording.close()
        yarn.hide();companion.hide();catPicker.close();catSounds.stop()
    }
    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let button = item.button
        if let url=Bundle.main.url(forResource:"CompanionTemplate",withExtension:"png",subdirectory:"art"),
           let icon=NSImage(contentsOf:url) {
            icon.size=NSSize(width:19,height:19)
            icon.isTemplate=true
            button?.image=icon
        } else {
            button?.image=NSImage(systemSymbolName:"water.waves",accessibilityDescription:"鲸鲸有条")
        }
        button?.setAccessibilityLabel("鲸鲸有条")
        button?.toolTip = "点按打开鲸鲸有条，右键打开快捷菜单"
        button?.target = self
        button?.action = #selector(statusItemClicked(_:))
        button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
    }
    @objc private func statusItemClicked(_ sender:NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            if let quickMenu, quickMenu.isShown { quickMenu.close(); return }
            let popover = NSPopover()
            popover.animates = false
            popover.behavior = .transient
            popover.delegate = self
            popover.contentViewController = NSHostingController(rootView: LifeMenu(host:self).whaleAppearance(self))
            popover.appearance = window?.appearance
            quickMenu = popover
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        } else {
            open()
        }
    }
    func popoverDidClose(_ notification:Notification) {
        if notification.object as? NSPopover === quickMenu { quickMenu = nil }
    }
    func windowShouldClose(_ sender:NSWindow)->Bool { sender.attachedSheet == nil }
    func windowWillClose(_ notification:Notification) {
        guard let closing=notification.object as? NSWindow, closing===window || closing===commandWindow else{return}
        if !quickRecording.visible {endConversation(keepDraft:true)}
    }
    func windowDidMiniaturize(_ notification:Notification) {windowWillClose(notification)}
    func applicationDidHide(_ notification:Notification) {catPicker.close();catSounds.stop();endConversation(keepDraft:true)}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func applyDockPreference() {
        let policy:NSApplication.ActivationPolicy = life.hideDockIcon == true ? .accessory : .regular
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }
    func open(_ selected:LifeSection?=nil) {
        quickMenu?.close()
        if let selected, selected != section {section=selected}
        let target:NSWindow
        if let window {target = window}
        else {
            let w=NSWindow(contentViewController:NSHostingController(rootView:LifeWorkspace(host:self).whaleAppearance(self)))
            w.title="鲸鲸有条";w.useWhaleGlass(appearance:appearance);w.isReleasedWhenClosed=false;w.delegate=self
            w.setContentSize(NSSize(width:1090,height:740));w.minSize=NSSize(width:770,height:520)
            w.collectionBehavior.insert(.moveToActiveSpace)
            w.center()
            window=w;target=w
        }
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(target.frame) }) { target.center() }
        applyDockPreference()
        if NSApp.isHidden { NSApp.unhide(nil) }
        if target.isMiniaturized { target.deminiaturize(nil) }
        target.makeKeyAndOrderFront(nil)
        if let sheet = target.attachedSheet { sheet.makeKeyAndOrderFront(nil) }
        if !NSApp.isActive { NSApp.activate(ignoringOtherApps:true) }
    }
    func showCommand() {
        guard !stopped,!sensorSession.sleeping,!sensorSession.displayOff,sensorSession.locked != true else{return}
        quickMenu?.close()
        if commandWindow?.isKeyWindow == true {closeCommand();return}
        if commandWindow==nil {
            let w=NSPanel(contentRect:NSRect(x:0,y:0,width:580,height:270),
                          styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
            w.useWhaleGlass(appearance:appearance)
            w.contentViewController=NSHostingController(rootView:CommandPalette(host:self).whaleAppearance(self))
            w.isReleasedWhenClosed=false;w.level = .floating;w.delegate = self
            commandWindow=w
        }
        commandWindow?.center();commandWindow?.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
    }
    func closeCommand() {
        guard commandWindow?.isVisible == true else {return}
        commandWindow?.close()
    }
    func openCatPicker(near anchor:NSRect?=nil) {
        guard !stopped,sensorSession.locked != true,!sensorSession.sleeping,!sensorSession.displayOff else{return}
        quickMenu?.close()
        catPicker.present(host:self,near:anchor)
    }
    func soundForCat(_ action:CatAction,coat:CatCoat) {
        let prefs=life.desktopCat ?? CatPreferences()
        let play=simulatedActivity==nil && !stopped && !silent() && !voice.active &&
            speech.current==nil && !mediaProtected && sensorSession.locked != true && !sensorSession.sleeping &&
            !sensorSession.displayOff && prefs.sounds != false && prefs.visibility != .hidden
        catSounds.play(action,coat:coat,level:prefs.soundLevel,calendar:engine.cal,allowed:play)
    }
    func openSpeechSettings() {
        settingsGroup="声音与播报"
        open(.settings)
    }
    private func registerShortcut() {
        shortcuts.install(life.recordingShortcut ?? .optionShiftSpace,palette:life.paletteShortcut ?? .optionSpace){[weak self] action in
            switch action {
            case .palette:self?.showCommand()
            case .record:self?.toggleQuickRecording()
            }
        }
    }
    func toggleQuickRecording() {
        guard !stopped,!sensorSession.sleeping,!sensorSession.displayOff,sensorSession.locked != true else{return}
        quickMenu?.close()
        switch RecordingAction.next(voice:voice,busy:assistant.busy) {
        case .start:mic(continuing:!voice.unsent.isEmpty,quick:true)
        case .send:voice.finishTurn()
        case .cancel:endConversation()
        case .ignore:break
        case .busy:
            quickRecording.show(self)
            quickRecording.flash("小鲸正在处理上一条消息，请稍后再录。")
        }
    }

    func report(_ text:String) {
        undoSetting=nil
        toastUndo=nil;toast=L(text);toastTimer?.cancel()
        toastTimer=Task{try? await Task.sleep(nanoseconds:3_500_000_000);if !Task.isCancelled {toast=""}}
    }
    func reportPlanChange(_ message:String,undo:UUID?) {
        report(message);toastUndo=undo
    }
    var mayUpdateSchedule:Bool {
        !stopped && engine.s.armed && !assistant.busy && !voice.active && !changingFocus &&
        modal==nil && overlay==nil && !sensorSession.sleeping && sensorSession.locked != true && !sensorSession.displayOff
    }
    func changed() {
        applyRuntimePreferences()
        if preferencesState.settings.workMinutes != settings.workMinutes,engine.s.due==nil,engine.s.restStart==nil {
            engine.data.session.cycleMinutes=nil
        }
        if preferencesState.life.careTiming != life.careTiming {careWindow=nil}
        if preferencesState.settings.learningMode != settings.learningMode {
            sectionCache=nil;smartPlanner.invalidate();contextState.resetLearning()
        }
        preferencesState.update(life,settings)
        queueCheckpoint()
    }
    private func queueCheckpoint(at now:Double=Date().timeIntervalSince1970) {
        pendingArchive=engine.data
        archiveChanged = .now
        engine.dirty=false;engine.unsavedActivity=false;lastCheckpoint=now
        guard !stopped,archiveTask==nil else{return}
        archiveTask=Task { [weak self] in
            guard let self else {return}
            defer {archiveTask=nil}
            while pendingArchive != nil && !Task.isCancelled {
                let sendAt = archiveChanged.advanced(by: .milliseconds(450))
                try? await ContinuousClock().sleep(until: sendAt)
                guard !Task.isCancelled else {return}
                guard archiveChanged.advanced(by: .milliseconds(450)) <= .now,
                      let value=pendingArchive else {continue}
                pendingArchive=nil
                if !(await store.save(value)) {
                    if pendingArchive == nil {pendingArchive=value}
                    if window?.isVisible == true,toast.isEmpty {report("本机记录暂未写入，正在重试。")}
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        }
    }
    func selectTheme(_ theme:WhaleTheme) {
        var updated=life
        updated.applyTheme(theme)
        guard updated != life else{return}
        let switching=life.desktopCat?.coat != updated.desktopCat?.coat
        if switching {catSounds.stop()}
        editLife{$0=updated}
        if switching,let prefs=updated.desktopCat {
            companion.applyCoat(prefs)
            requestTick(urgent:true)
        }
    }
    func correctAttention(_ mode:String) {
        engine.chooseMode(mode,remember:false,at:Date().timeIntervalSince1970)
        engine.attention=AttentionMonitor()
        changed()
        requestTick(urgent:true)
    }
    func answerIdle(_ observation:IdleMonitor.Return,reading:Bool) {
        let now=Date()
        guard observation==engine.inactivity.recent,(0...600).contains(now.timeIntervalSince1970-observation.ended) else{return}
        engine.correctIdle(observation,reading:reading,at:now.timeIntervalSince1970)
        attentionState.returned=nil
        changed()
        if reading {
            report("已按阅读处理，恢复先前的久坐进度。")
        } else {
            Task {
                await changeWeek("已确认这次休息") { state in
                    _=try HabitLedger.record(title:L("确认离席休息"),key:"confirmedRest",domain:.joy,minutes:nil,
                                             at:Date(timeIntervalSince1970:observation.ended),in:&state)
                }
            }
        }
    }
    func replayReply(_ message:DeskMessage) {
        let reading = speech.replyID == message.id
        stopSpeech()
        guard !reading,!silent(),!assistant.busy else{return}
        let text=message.spokenReply(now:Date(),calendar:engine.cal)
        speech.play([SpokenPart(id:message.id,title:L("小鲸"),text:text)],replyFinished:{})
    }
    func editLife(_ mutate:(inout LifeSettings)->Void) {
        let previous = life
        var value=previous;mutate(&value);engine.data.life=value
        if value.theme != previous.theme || !value.playful || (!value.oceanBreak && (value.desktopCat?.visibility == .hidden || value.desktopCat?.asleep==true)) {yarn.hide()}
        if value.smartPreferences != previous.smartPreferences || value.suggestDayPlan != previous.suggestDayPlan {
            smartPlanner.invalidate()
        }
        if previous.briefs != value.briefs {
            sectionCache=nil
            if value.briefs?.collectsNews == false || (previous.briefs != nil && previous.briefs?.newsKey != value.briefs?.newsKey) {
                cancelNewsFetch()
            }
        }
        if themeState.selected != value.theme {themeState.selected=value.theme}
        // A running narration owns its speaker and speed until the user stops
        // it. Editing the next reading must not cut off a paragraph.
        if previous.speech != value.speech, speech.previewVoice != nil {stopSpeech()}
        if appearance != value.appearance {
            appearance=value.appearance
            window?.applyWhaleAppearance(appearance)
            catPicker.updateAppearance(appearance)
            noticeWindow?.applyWhaleAppearance(appearance)
            commandWindow?.applyWhaleAppearance(appearance)
        }
        if previous.hideDockIcon != value.hideDockIcon {applyDockPreference()}
        if previous.quietUntil != value.quietUntil {enforceQuiet(at:Date().timeIntervalSince1970)}
        changed()
    }
    @discardableResult func editBrief(_ mutate:@escaping (inout BriefPreferences)->Void)->Task<Void,Never> {
        let previous=briefEditTask
        let edit=Task { @MainActor in
            await previous?.value
            var value=briefPrefs
            let old=value.selection, oldKey=value.newsKey
            mutate(&value)
            let changedSelection=old != value.selection
            if changedSelection {
                let current=planStore.state.briefingTopicIDs ?? [:]
                var bindings:[String:String]=[:],titles:[String]=[]
                for id in value.selection {
                    guard let channel=value.channels.first(where:{$0.id==id}) else{continue}
                    let base=current.first(where:{$0.value==id})?.key ?? channel.title
                    var name=base,suffix=2
                    while bindings[name] != nil {name=base+"（\(suffix)）";suffix+=1}
                    bindings[name]=id;titles.append(name)
                }
                do {
                    _=try await planStore.apply("更新简报订阅"){$0.briefingTopics=titles;$0.briefingTopicIDs=bindings}
                } catch {report(error.localizedDescription);return}
                // A user can pause collection while the separate plan store is saving.
                value.newsEnabled=life.briefs?.newsEnabled
            }
            if value != life.briefs {editLife{$0.briefs=value}}
            if value.newsKey != oldKey {
                // Coalesce topic edits. The next foreground view or daily check loads the new selection.
                lastBriefWarmCheck=Date().timeIntervalSince1970
            }
        }
        briefEditTask=edit
        return edit
    }
    func editPrefs(_ mutate:(inout Settings)->Void) {
        mutate(&engine.data.settings);changed()
    }
    func acceptDayDraft(_ draft:DayDraft,at now:Date=Date())async {
        guard !stopped,life.suggestDayPlan != false else{return}
        let context=plannerContext,cal=engine.cal
        do {
            let token=try await planStore.apply("采用预排",expectedRevision:planStore.revision) {state in
                try draft.apply(to:&state,context:context,at:now,calendar:cal)
            }
            if let token {report("已排入"+draft.label+"，共 "+String(draft.items.count)+" 项。");toastUndo=token}
        }catch {
            agenda.revision+=1
            report(error.localizedDescription)
        }
    }
    func changePlan(_ caption:String,_ changes:@escaping (inout PlanState)throws->Void) {
        Task { _ = await commitPlan(caption,changes) }
    }
    @discardableResult
    func commitPlan(_ caption:String,_ changes:@escaping (inout PlanState)throws->Void) async ->Bool {
        guard !stopped else {return false}
        do {_=try await planStore.apply(caption,changes);return true}
        catch {report(error.localizedDescription);return false}
    }
    func routine(_ purpose:PlannedPurpose)->PlannedItem? {plans.first{$0.purpose==purpose}}
    func routineClock(_ purpose:PlannedPurpose)->String {
        routine(purpose)?.startAt.map {String(PlanClock.stamp($0,calendar:engine.cal).suffix(5))} ??
            (purpose == .middayBrief ? "12:30":purpose == .eveningBrief ? "00:00":"09:30")
    }
    func updateRoutine(_ purpose:PlannedPurpose,clock:String?=nil,enabled:Bool?=nil) {
        let old=routine(purpose)
        let names:[PlannedPurpose:String] = [
            .morningBrief:"今日早报",.eveningBrief:"晚间复盘",.middayBrief:"午间简报",.skinMorning:"晨间护理",.skinEvening:"晚间护理",
            .miniDiary:"睡前微日记",.weeklyReflection:"温和周复盘",.microStretch:"微拉伸",.posture:"体态检查",.mindfulSmile:"正念微笑",.breathing:"呼吸留白"
        ]
        let title=old?.title ?? names[purpose] ?? "例行事项"
        guard var item=PlanMigration.routine(title:title,clock:clock ?? routineClock(purpose),purpose:purpose,
                                              enabled:enabled ?? old?.reminder.isEnabled ?? true,
                                              after:Date(),calendar:engine.cal) else{return}
        if let old {item.id=old.id}
        Task {_=await saveItem(item)}
    }
    func addQuick(_ text:String) async ->Bool {
        let input=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !input.isEmpty,!AssistantPrivacy.containsSecret(input),input.count<=1600 else{return false}
        if MilestoneIntents.recognizes(input) {
            guard !assistant.busy else { report("上一条指令正在处理。"); return false }
            drawer=true;submit(input);return true
        }
        let timing=input.range(of:#"明天|后天|下周|每天|每周|每月|工作日|今晚|今天|早上|上午|中午|下午|晚上|提醒|\d\s*[点时分:：月日号]|[一二三四五六七八九十两]+点"#,options:.regularExpression)
        if timing==nil,input.count<=160 {
            do {
                let item=PlannedItem(title:input,domain:LifeDomain.classify(input),reminder:ReminderPolicy(isEnabled:false))
                let undo=try await planStore.apply("添加未排期事项"){$0.items.append(item)}
                report("已放入未排期清单。");toastUndo=undo;return true
            } catch {report(error.localizedDescription);return false}
        }
        guard !assistant.busy else{report("上一条安排正在处理。");return false}
        drawer=true;submit("帮我记一下"+input);return true
    }
    func previewQuick(_ text:String) async ->String? {
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return nil}
        if MilestoneIntents.recognizes(text) { return nil }
        return await QuickPlanPreview.read(text,state:planStore.state,calendar:engine.cal)
    }
    func saveItem(_ task:PlannedItem) async ->Bool {
        var item=task
        item.title=item.title.trimmingCharacters(in:.whitespacesAndNewlines)
        if let previous=plans.first(where:{$0.id==item.id}) {item.refreshReminder(after:previous,calendar:engine.cal)}
        if let start=item.startAt {
            item.reminder.spokenPrompt=item.spoken(at:start,calendar:engine.cal)
            if item.domain == .joy && item.reminder.endWarningMinutes == nil {item.reminder.endWarningMinutes=5}
        } else {
            item.endAt=nil;item.reminder.isEnabled=false
        }
        return await commitPlan("保存事项") { state in
            if let index=state.items.firstIndex(where:{$0.id==item.id}){state.items[index]=item}
            else {state.items.append(item)}
        }
    }
    func toggleTask(_ item:PlannedItem,occurrence:Date?=nil) {
        let now=Date(),date=occurrence ?? Date(),cal=engine.cal
        let complete = !item.done(on:date,calendar:cal)
        let caption=complete ? "已完成事项":"已恢复待办"
        Task {
            guard !stopped else{return}
            do {
                let token=try await planStore.apply(caption){state in
                    guard let i=state.items.firstIndex(where:{$0.id==item.id}),
                          state.items[i].done(on:date,calendar:cal) != complete else{return}
                    try state.setCompletion(index:i,completed:complete,at:now,occurrence:occurrence,calendar:cal)
                }
                if let token {report(caption+" · "+item.title);toastUndo=token}
            } catch {report(error.localizedDescription)}
        }
    }
    func toggleSubtask(_ row:PlannedItem,id:UUID) {
        changePlan("更新子任务") { state in
            guard let item=state.items.firstIndex(where:{$0.id==row.id}),
                  let index=state.items[item].subtasks.firstIndex(where:{$0.id==id}) else{return}
            state.items[item].subtasks[index].isCompleted.toggle()
            state.items[item].subtasks[index].completedAt=state.items[item].subtasks[index].isCompleted ? Date():nil
        }
    }
    func star(_ item:PlannedItem) {
        changePlan("更新优先事项") { state in
            if let index=state.items.firstIndex(where:{$0.id==item.id}) {state.items[index].starred.toggle()}
        }
    }
    func removeTask(_ item:PlannedItem) {changePlan("移除事项"){$0.items.removeAll{$0.id==item.id}}}
    func undoPlan() {
        Task {
            if !stopped,let undo=planStore.latestUndo {
                do{try await planStore.undo(undo.id);report("已撤销整批安排。")}
                catch{report(error.localizedDescription)}
            }
        }
    }
    func rollToday(_ preview:Carryover) {
        let now=Date(),calendar=engine.cal,revision=planStore.revision
        let current=Carryover(at:now,items:plans,calendar:calendar)
        guard preview.source==current.source,preview.count==current.count,current.count>0 else{
            report("日程已变化，请查看最新待办。");return
        }
        Task {
            do {
                let undo=try await planStore.apply("顺延未完成的待办",expectedRevision:revision){state in
                    var tools=AgentToolRun(state:state,now:now,calendar:calendar)
                    _=try tools.call("shift_unfinished_tasks",["from_day":LocalClock.day(current.source,calendar),"to_day":LocalClock.day(current.destination,calendar)])
                    state=tools.state
                }
                if let undo {report("已顺延 \(current.count) 项待办。");toastUndo=undo}
            } catch {report(error.localizedDescription)}
        }
    }

    func submit(_ raw:String,fromVoice:Bool=false) {
        let text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else{return}
        if !fromVoice && (voice.active || speech.isVoiceReply || spokenRequest != nil) {endConversation()}
        if !assistant.busy,ButlerLanguage.shouldRoute(text),AppCommand.parse(text)==nil {
            assistant.submit(text,id:UUID().uuidString)
            return
        }
        // A project update can include a question, dates and recurring meetings.
        // Resolve its explicit destination before the agenda and notebook routes.
        if !assistant.busy,(ProjectGoalFlow.isWrite(text) || text=="补写上次目标" || assistant.messages.last?.projectGoalQuestion != nil ||
            (ProjectGoalFlow.retry(text) && ProjectGoalFlow.source(before:assistant.messages,at:Date(),calendar:engine.cal) != nil)) {
            if fromVoice && ![SpeechMode.offline,.system].contains((life.speech ?? SpeechPreferences()).preferredMode) {
                spokenRequest=nil;voiceContinuous=false
            }
            assistant.submit(text,id:UUID().uuidString)
            return
        }
        if text.count<=600,AgendaSpeech(text).withdrawn,
           text.agendaHas("提醒|安排|日程|改期|取消本次|待办|设个|改到|删除|加个|先别|算了") {
            assistant.submit(text,id:UUID().uuidString)
            return
        }
        if !assistant.busy,!AssistantPrivacy.containsSecret(text) {
            if let answer=smartReply(text) ?? handleResearchNote(text) ?? researchReply(text) ?? contextState.reply(text) {
                // A local notebook result may contain personal text. Read it only
                // through an explicitly offline engine, never a cloud fallback.
                let mode=(life.speech ?? SpeechPreferences()).preferredMode
                if ![SpeechMode.offline,.system].contains(mode) || simulatedActivity != nil {
                    spokenRequest=nil;voiceContinuous=false
                }
                assistant.showAgendaResult(answer,request:text,localOnly:true)
                if quickRecording.visible {quickRecording.flash(String(answer.prefix(42)),seconds:5)}
                return
            }
            if submitSmartGoal(text) {spokenRequest=nil;voiceContinuous=false;return}
        }
        if !assistant.busy,["采用预排","按预排安排","就按预排来","按预排执行","把预排写进计划"].contains(text.trimmingCharacters(in:CharacterSet(charactersIn:"。！!"))) {
            guard let draft=dayDraft(at:Date()) else{
                assistant.showAgendaResult("当前没有可采用的预排。",request:text,localOnly:true);return
            }
            Task {
                await acceptDayDraft(draft)
                assistant.showAgendaResult(toast,request:text,localOnly:true)
            }
            return
        }
        if !assistant.busy,let question=UsageQuestion(text,at:Date(),calendar:engine.cal) {
            let conversation=assistant.selectedConversation
            Task {
                let answer=await localUsageAnswer(question)
                guard assistant.selectedConversation==conversation,!stopped else{return}
                assistant.showAgendaResult(answer,request:text,localOnly:true)
            }
            return
        }
        if !assistant.busy,let query=WeekQuery(text) {
            assistant.showAgendaResult(query.reply(weekProgress(),policy:planStore.state.autonomy),request:text,localOnly:true)
            return
        }
        if !assistant.busy,handleAppCommand(text) {
            if fromVoice,spokenRequest != nil,assistant.messages.last?.id==spokenRequest?.previous {
                spokenRequest=nil;voiceContinuous=false
            }
            return
        }
        if let enabled=BriefPreferences.collectionCommand(text) {
            setNewsEnabled(enabled)
            assistant.showAgendaResult(enabled ? "已开启每日新闻采集。":"已暂停每日新闻，原有收藏已保留。",request:text)
            return
        }
        if ["今日新闻","每日新闻","今天的新闻","看看今日新闻","查看今日资讯","今日资讯"].contains(text) {
            spokenRequest=nil;voiceContinuous=false
            showBrief(.morning)
            return
        }
        if ["今天天气","天气","今天会下雨吗","今天的天气"].contains(text) {
            assistant.showAgendaResult(life.cachedWeather.map{weatherText($0)} ?? "在「今日」选个城市，就能查询天气。",request:text)
            return
        }
        if ["开始专注","开始番茄钟"].contains(text) {
            let conversation=assistant.selectedConversation
            Task {
                let started=await startFocus()
                guard assistant.selectedConversation==conversation,!stopped else{return}
                assistant.showAgendaResult(started ? "开始一轮专注。":"未能启动专注，请检查当前计时。",request:text)
            }
            return
        }
        if ["结束专注","停一下专注","暂停番茄钟"].contains(text) {
            let conversation=assistant.selectedConversation
            Task {
                let ended=await finishFocus()
                guard assistant.selectedConversation==conversation,!stopped else{return}
                assistant.showAgendaResult(ended ? "这一轮专注已结束。":focusEnd==nil ? "当前没有正在进行的专注。":"暂时未能结束计时。",request:text)
            }
            return
        }
        if ["播放音乐","暂停音乐","继续音乐"].contains(text) {
            if text=="暂停音乐" {music.manual("pause")}
            else if !silent() {music.manual("play")}
            assistant.showAgendaResult(silent() ? QuietHours.status:"已把操作交给音乐播放器。",request:text);return
        }
        if ["今日简报","每日资讯","听早报","播报早报","播报今日资讯","听晚报"].contains(text){
            spokenRequest=nil;voiceContinuous=false
            playBrief(text=="听晚报" ? .evening:.morning);return
        }
        if let prefix=["记个灵感","记个便签","随手记"].first(where:{text.hasPrefix($0)}){
            let item=String(text.dropFirst(prefix.count)).trimmingCharacters(in:.punctuationCharacters.union(.whitespaces))
            if AssistantPrivacy.containsSecret(item) {
                assistant.showAgendaResult("这段内容含有密钥，未保存。",request:"",localOnly:true)
            } else if item.isEmpty {
                assistant.showAgendaResult("想记下什么？可以说「随手记，明天核对图三」。",request:text,localOnly:true)
            } else {addNote(item);assistant.showAgendaResult("留在随手记了。",request:text,localOnly:true)}
            return
        }
        assistant.submit(text,id:UUID().uuidString)
    }
    private func submitVoice(_ text:String) {
        if let started=diaryStarted {
            diaryStarted=nil
            saveDiary(text,seconds:Int(Date().timeIntervalSince(started)))
            return
        }
        guard !assistant.busy else {
            voiceContinuous=false
            voice.preserve(text,reason:"上一条还在处理，文字暂未发送。")
            return
        }
        if quickRecording.visible {quickRecording.flash("已发送到「随口说」")}
        spokenRequest=(assistant.selectedConversation,assistant.messages.last?.id ?? "")
        let command=text.trimmingCharacters(in:CharacterSet(charactersIn:"。！!").union(.whitespacesAndNewlines))
        submit(command,fromVoice:true)
        assistantUpdated()
    }
    private func assistantUpdated() {
        if engine.dirty {changed()}
        guard let request=spokenRequest,!assistant.busy else{return}
        guard assistant.selectedConversation == request.conversation else {spokenRequest=nil;voiceContinuous=false;return}
        guard let message=assistant.messages.last,message.id != request.previous,message.role=="assistant" else{return}
        spokenRequest=nil
        let followUp=voiceContinuous
        voiceContinuous=false
        guard !silent(),!stopped else{return}
        let reply=message.spokenReply(now:Date(),calendar:engine.cal)
        speech.play([SpokenPart(id:message.id,title:L("小鲸"),text:reply)]) { [weak self] in
            guard let self,followUp,settings.continuousVoice,!silent(),!assistant.busy,!voice.active,!stopped else{return}
            mic()
        }
    }
    func mic(hold:Bool=false,continuing:Bool=false,quick:Bool=false) {
        if voice.active {endConversation();return}
        guard !assistant.busy else{voice.preserve(voice.unsent,reason:"请先停止当前请求，或等待回复。");return}
        catSounds.stop()
        let prefix=continuing ? voice.unsent:""
        diaryStarted=nil
        stopSpeech()
        cues.stop()
        voiceContinuous = !hold && !quick && settings.continuousVoice && !silent()
        let config=life.speech ?? SpeechPreferences()
        if quick {quickRecording.show(self)}
        voice.start(pause:config.silence,hold:hold,manual:quick || config.manualVoiceSend==true,prefix:prefix)
    }
    func endConversation(keepDraft:Bool=false) {
        quickRecording.close()
        let pending = spokenRequest != nil
        spokenRequest=nil;voiceContinuous=false
        if !keepDraft || voice.active || voice.unsent.isEmpty {voice.stop()}
        diaryStarted=nil
        if speech.isVoiceReply {speech.stop()}
        if pending {assistant.cancel()}
    }
    func cancelTurn() {
        endConversation()
        assistant.cancel()
    }
    func stopSpeech() {
        playBriefTask?.cancel()
        endConversation(keepDraft:true)
        speech.stop()
    }
    func startDiary() {
        catSounds.stop()
        stopSpeech()
        diaryStarted=Date()
        voice.start(hold:true,maxListen:60)
    }
    func endDiary() {voice.finishTurn()}
    func saveDiary(_ text:String,seconds:Int=0) {
        Task {
            if await commitPlan("保存睡前微日记",{try GrowthPlan.diary(text,seconds:seconds,state:&$0,at:Date())}) {
                report("这段日记已收好。")
            }
        }
    }
    func weekProgress(at now:Date=Date())->WeekProgress {
        WeekProgress(state:planStore.state,at:now,calendar:engine.cal,life:life,logs:engine.data.days,moveGoal:settings.moveGoal)
    }
    @discardableResult
    func changeWeek(_ caption:String,expectedRevision:Int?=nil,_ mutate:@escaping (inout PlanState)throws->Void) async->Bool {
        guard !stopped else{return false}
        do {
            let token=try await planStore.apply(caption,expectedRevision:expectedRevision,mutate)
            if let token {report(caption+"，已更新本周进展。");toastUndo=token}
            return true
        } catch {report(error.localizedDescription);return false}
    }

    func completeWeekTask(_ item:PlannedItem) async {
        let cal=engine.cal
        await changeWeek("已完成事项") {state in
            guard let i=state.items.firstIndex(where:{$0.id==item.id}),state.items[i]==item,
                  !item.isCompleted,item.repeatRule==nil else{throw DeskError("这项计划已变化，请查看最新记录。")}
            let now=Date()
            let stamp=item.startAt.flatMap{!cal.isDate($0,inSameDayAs:now) && $0<now ? $0:nil} ?? now
            try state.setCompletion(index:i,completed:true,at:stamp,occurrence:nil,calendar:cal)
        }
    }

    func weekContext(start:Date) async->PlannerContext {
        var context=plannerContext
        if simulatedActivity==nil,calendarStore.calendarEnabled,
           let end=engine.cal.date(byAdding:.day,value:7,to:start) {
            context.calendarItems=await calendarStore.events(from:start,to:end)
            context.calendarRange=DateInterval(start:start,end:end)
        }
        return context
    }

    func acceptReview(_ review:WeekReflection,apply:Bool,at now:Date=Date()) async {
        let calendar=engine.cal,revision=planStore.revision
        let context=await weekContext(start:review.nextWeek)
        guard !Task.isCancelled,review.nextWeek>now else{report("这一周已结束，重新查看本周进展即可。");return}
        if apply && review.proposals.isEmpty {return}
        let assessment=weekProgress(at:now)
        let saved=await changeWeek(apply ? "已排入下周":"已略过下周安排",expectedRevision:revision) { state in
            var growth=state.growth ?? GrowthState()
            guard growth.reviewedWeeks.insert(review.id).inserted else{throw DeskError("本周已经处理过这组安排。")}
            if apply {
                guard let fresh=GrowthPlan.review(state:state,at:now,calendar:calendar,progress:assessment,context:context,userRequested:true),
                      fresh.id==review.id,fresh.proposals==review.proposals else {
                    throw DeskError("任务或空档有变，请重新查看下周安排。")
                }
                for item in fresh.proposals {
                    guard let index=state.items.firstIndex(where:{$0.id==item.id && $0.startAt==nil}) else{
                        throw DeskError("这项待办已经排过时间。")
                    }
                    state.items[index]=item
                }
            }
            state.growth=growth
        }
        if saved && apply {planJump=review.nextWeek;section = .plan}
    }
    func addNote(_ text:String) {
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,!AssistantPrivacy.containsSecret(text) else{return}
        editLife{$0.notes.insert(LifeNote(text:text,at:Date().timeIntervalSince1970),at:0)}
    }
    func removeNote(_ id:String){editLife{$0.notes.removeAll{$0.id==id}}}

    func weatherText(_ weather:WeatherReading)->String {
        "\(weather.city)，\(weather.conditions)，\(Int(weather.temperature.rounded())) 度，体感 \(Int(weather.apparent.rounded())) 度。"+weather.advice
    }
    func eventText(_ event:CalendarItem)->String {
        let time=event.start.map{String(AssistantDates.stamp($0.timeIntervalSince1970,cal:engine.cal).suffix(5))} ?? ""
        return event.allDay ? "全天 \(event.title)" : "\(time) \(event.title)"
    }
    func refreshCalendar() {
        agenda.revision += 1
        calendarRefreshTask?.cancel()
        let start=engine.cal.startOfDay(for:Date())
        let next=engine.cal.date(byAdding:.day,value:1,to:start) ?? start.addingTimeInterval(86400)
        calendarRefreshTask = Task {
            let days = await systemEvents(on: [start, next])
            guard !Task.isCancelled else { return }
            let current = days[start] ?? [], upcoming = days[next] ?? []
            let end=engine.cal.date(byAdding:.day,value:1,to:next) ?? next
            agenda.coverage=calendarStore.calendarEnabled ? DateInterval(start:start,end:end):nil
            if agenda.events != current { agenda.events = current }
            if agenda.tomorrow != upcoming { agenda.tomorrow = upcoming }
            let pending = await calendarStore.reminders()
            if !Task.isCancelled, agenda.reminders != pending { agenda.reminders = pending }
        }
    }
    func chooseWeather(_ city:WeatherCity) {editLife{$0.weatherCity=city};lastWeather=0;refreshWeather()}
    func refreshWeather() {
        guard let city=life.weatherCity,Date().timeIntervalSince1970-lastWeather>900 else{return}
        lastWeather=Date().timeIntervalSince1970
        Task{
            if let weather=try? await WeatherService.read(city),life.weatherCity==city {
                editLife{$0.cachedWeather=weather}
            }
        }
    }
    func sections()->[BriefSection] {
        guard life.briefs?.collectsNews != false else{return []}
        let now=Date(),t=now.timeIntervalSince1970
        if let cache=sectionCache,(0...60).contains(t-cache.0){return cache.1}
        let prefs=briefPrefs
        let result=BriefRelevance(prefs:prefs,state:planStore.state,adaptive:settings.learningMode == .adaptive,at:now)
            .ranked(BriefingEngine.select(prefs,at:now,calendar:engine.cal))
        sectionCache=(t,result);return result
    }
    func markRead(_ id:String,explicit:Bool=false) {
        if explicit {noteNewsAction(id,action:.read)}
        editBrief { prefs in
            let t=Date().timeIntervalSince1970
            prefs.read[id]=t
            if let story=prefs.dailyAgentBrief?.stories.first(where:{$0.id==id}) {
                if explicit {
                    var reads=(prefs.manualReads ?? [:]).filter{t-$0.value<15*86400}
                    let event=AgentBriefings.fingerprint(story)
                    if reads[event]==nil {reads[event]=t}
                    prefs.manualReads=reads
                }
                prefs.read["title|"+BriefingEngine.titleKey(story.title)]=t
            }
        }
    }
    func briefingVault(_ provider:BriefSearchProvider)->WhaleKeychain {
        WhaleKeychain(service:"org.whalebreath.desktop.brief."+provider.rawValue,label:provider.title+" 简报")
    }
    private func secondaryAccess(_ provider:BriefSearchProvider) async ->ModelAccess? {
        switch provider {
        case .gemini:
            guard let endpoint=try? ModelEndpoint(.gemini),let key=try? await assistant.key(for:endpoint,allowInteraction:false) else{return nil}
            return ModelAccess(model:settings.assistantProfiles[endpoint.scope] ?? "gemini-4-hydrogen",key:key)
        case .tavily,.brave:
            if let key=try? await briefingVault(provider).read(allowInteraction:false),!key.isEmpty {return ModelAccess(model:provider.rawValue,key:key)}
            return nil
        default:return nil
        }
    }
    func toggleCapsule(_ id:UUID) {
        changePlan("更新知识本"){state in
            if let index=state.capsules.firstIndex(where:{$0.id==id}) {state.capsules[index].saved.toggle()}
        }
    }
    func findInWorkspace(_ query:String,limit:Int=8) async ->[WorkspaceHit] {
        let state=planStore.state,context=plannerContext
        return await Task.detached(priority:.userInitiated) {
            WorkspaceLookup.search(query,state:state,context:context,limit:limit)
        }.value
    }
    func openMatch(_ hit:WorkspaceHit) {
        closeCommand()
        switch hit.kind {
        case .milestone:
            if let item=(planStore.state.milestones ?? []).first(where:{$0.id.uuidString==hit.target}) {open(.today);modal = .milestone(item)}
        case .task:
            if let row=plans.first(where:{$0.id.uuidString==hit.target}) {open(.plan);modal = .task(row)}
        case .project:
            if let id=UUID(uuidString:hit.target) {projectJump=id;open(.plan)}
        default:
            let reference=hit.link.flatMap{url in AgentReference.safeURL(url.absoluteString).map{AgentReference(url:$0,title:hit.title,summary:hit.detail)}}
            let stamp=hit.date.map{" · "+PlanClock.stamp($0,calendar:engine.cal)} ?? ""
            let detail:String
            switch hit.kind {
            case .note:detail=life.notes.first(where:{$0.id==hit.target})?.text ?? hit.detail
            case .knowledge:detail=planStore.state.capsules.first(where:{$0.id.uuidString==hit.target})?.text ?? hit.detail
            default:detail=hit.detail
            }
            assistant.showLocalRecord(hit.title+stamp+(hit.title==detail ? "":"\n"+detail),reference:reference)
            drawer=true;open()
        }
    }
    func captureReference(_ ref:AgentReference,reading:Bool,origin:String) async {
        do {
            let calendar=engine.cal
            let token=try await planStore.apply(reading ? "加入阅读待办":"收藏来源"){state in
                if reading {_=try ReferenceShelf.reading(ref,summary:ref.summary ?? "",state:&state,calendar:calendar)}
                else {_=try ReferenceShelf.save(ref,summary:ref.summary ?? "",origin:origin,at:Date(),calendar:calendar,state:&state)}
            }
            report(reading ? (token==nil ? "这条阅读待办已在计划里。":"已加入未排期阅读待办。") :
                    (token==nil ? "原文已在资料库。":"已收藏原文。"))
            toastUndo=token
        } catch {report(error.localizedDescription)}
    }
    func placeInOpening(_ id:UUID) async {
        let now=Date(),calendar=engine.cal,context=plannerContext
        do {
            let token=try await planStore.apply("排进空档"){state in
                _=try OpeningPlanner.place(id,from:now,at:now,calendar:calendar,context:context,includeFollowingDay:true,state:&state)
            }
            if let start=plans.first(where:{$0.id==id})?.startAt {
                report("已安排在"+PlanClock.stamp(start,calendar:calendar)+"。");toastUndo=token
            }
        } catch {report(error.localizedDescription)}
    }
    func breakDown(_ item:PlannedItem) {
        guard !assistant.busy else{report("上一条安排正在处理。");return}
        drawer=true
        submit("把事项「"+item.title+"」（"+item.id.uuidString+"）拆成 2 到 4 个具体步骤，更新这项待办并保留已完成的步骤。")
    }
    var habitSuggestion:HabitNudge? {
        let state=planStore.state,now=Date()
        guard state.autonomy.enableHabitCoaching,(state.autonomy.sprintMuteUntil ?? .distantPast)<=now else{return nil}
        let moved=metExerciseGoal(at:now)
        return state.nudges.last{nudge in
            (!moved || nudge.domain != .body) &&
            engine.cal.isDate(nudge.at,inSameDayAs:now) && state.autonomy.coachingDimensions.contains(nudge.domain) &&
            !state.items.contains(where:{$0.id==nudge.id})
        }
    }
    func scheduleSuggestion(_ nudge:HabitNudge) async {
        let now=Date(),calendar=engine.cal,context=plannerContext
        do {
            let token=try await planStore.apply("安排五分钟习惯"){state in
                guard state.nudges.contains(where:{$0.id==nudge.id}),!state.items.contains(where:{$0.id==nudge.id}) else{return}
                let gap=DayAgenda(on:now,state:state,context:context,calendar:calendar)
                    .openings(minutes:5,after:now,state:state,context:context,domain:nudge.domain).first
                state.items.append(PlannedItem(id:nudge.id,title:BriefCopy.title(nudge.text,limit:150),domain:nudge.domain,
                                               startAt:gap?.start,endAt:gap?.end,reminder:ReminderPolicy(isEnabled:gap != nil)))
            }
            if let row=plans.first(where:{$0.id==nudge.id}) {
                report(row.startAt.map{"已安排在"+PlanClock.stamp($0,calendar:calendar)+"。"} ?? "今天没有合适的空档，已放入未排期清单。")
                toastUndo=token
            }
        } catch {report(error.localizedDescription)}
    }
    func changeAppSetting(_ message:String,calendar:CalendarFold?=nil,speech:SpeechPreferences?=nil) {
        let previousFold=life.calendarFold,previousSpeech=life.speech
        editLife {value in
            if let calendar {value.calendarFold=calendar}
            if let speech {value.speech=speech}
        }
        report(message)
        let token=UUID()
        undoSetting=(token,{[weak self] in
            guard let self else{return}
            editLife {value in
                if let calendar,value.calendarFold==calendar {value.calendarFold=previousFold}
                if let speech,value.speech==speech {value.speech=previousSpeech}
            }
            report("已撤销设置。")
        })
        toastUndo=token
    }
    func undoToastAction() {
        guard let token=toastUndo else{return}
        if let undoSetting,undoSetting.id==token {undoSetting.restore();return}
        Task {
            do {try await planStore.undo(token);report("已撤销。")}
            catch {report(error.localizedDescription)}
        }
    }
    func commitMilestone(_ draft: Milestone?, replacing original: Milestone?) async throws {
        guard !stopped else { throw DeskError("小鲸正在退出，请稍后再试。") }
        let caption = draft == nil ? "移除倒数日" : original == nil ? "添加倒数日" : "更新倒数日"
        let token = try await planStore.apply(caption) { state in
            if let draft { try state.saveMilestone(draft, replacing: original) }
            else if let original { try state.removeMilestone(original) }
        }
        report(token == nil ? "倒数日已是最新。" : "已" + caption + "。")
        toastUndo = token
    }
    func listenCapsule(_ item:KnowledgeCapsule) {
        if silent(){assistant.showVoiceResult(item.text);drawer=true}
        else{speech.play([SpokenPart(title:item.title,text:item.text)],briefing:true)}
    }
    func setNewsEnabled(_ enabled:Bool) {
        var prefs=briefPrefs
        guard prefs.collectsNews != enabled else{return}
        prefs.newsEnabled=enabled
        editLife{$0.briefs=prefs}
        if enabled {loadBrief()}
    }

    private func cancelNewsFetch() {
        researchTracker.cancel()
        newsRequestID=nil
        briefingTask?.cancel()
        briefingTask=nil
        updatingBrief=false
    }

    func loadBrief(refresh:Bool=false,at time:Date=Date()) {
        guard !stopped, !updatingBrief, let service=agentBriefings else{return}
        let prefs=briefPrefs, calendar=engine.cal
        guard prefs.shouldCollect(at:time,calendar:calendar,force:refresh) else{return}
        let id=UUID(), provider=prefs.provider
        newsRequestID=id
        updatingBrief=true
        briefingTask=Task { [weak self] in
            guard let self else{return}
            defer {
                if newsRequestID==id {
                    newsRequestID=nil
                    briefingTask=nil
                    updatingBrief=false
                }
            }
            guard !Task.isCancelled, !stopped, newsRequestID==id else{return}
            var access:ModelAccess?,secondary:ModelAccess?
            if simulatedActivity == nil {
                if provider == .openAI {access=try? await assistant.access(allowInteraction:false,for:.openAI)}
                else if provider != .rss {secondary=await secondaryAccess(provider)}
            }
            guard !Task.isCancelled,!stopped,newsRequestID==id else{return}
            let snapshot=await service.prepare(prefs,now:time,calendar:calendar,openAI:access,
                                               secondary:secondary,forceRefresh:refresh)
            guard !Task.isCancelled,!stopped,newsRequestID==id else{return}
            // Recheck inside the serialized edit: a switch-off, new day, provider
            // change or topic edit may have occurred during the network request.
            await editBrief { [weak self] current in
                guard let self,!self.stopped,self.newsRequestID==id,current.collectsNews,
                      snapshot.day==LocalClock.day(Date(),self.engine.cal) else{return}
                AgentBriefings.commit(snapshot,to:&current,at:Date())
            }.value
        }
    }
    func briefParts(_ kind:RoutineKind,at now:Date=Date())->[SpokenPart] {
        let prefs=briefPrefs
        var context=plannerContext
        if kind == .evening,foregroundPrefs.dailySummary,foregroundPrefs.enabled {
            let stats=foreground.day(reviewDate(now),calendar:engine.cal)
            let mode=(life.speech ?? SpeechPreferences()).preferredMode
            if mode == .cloud || mode == .automatic {
                if stats.active>=60 {context.localUsageReview="前台使用"+UsageFormat.duration(stats.active)}
            } else {
                context.localUsageReview=stats.summary
            }
        }
        return ConciseBrief(now:now,calendar:engine.cal,state:planStore.state,context:context,life:life,
                            prefs:prefs,sections:BriefingEngine.select(prefs,at:now,calendar:engine.cal))
            .parts(kind,researchSummary:kind == .evening ? researchDigest(at:reviewDate(now)):nil,
                   personalize:settings.learningMode == .adaptive)
    }
    func showBrief(_ kind:RoutineKind) {
        briefing.selected=kind
        open(.brief)
    }
    func playBrief(_ kind:RoutineKind,scheduled:Bool=false,reminders:[SpokenPart]=[]) {
        guard simulatedActivity==nil else{return}
        playBriefTask?.cancel()
        let wantsNews=briefPrefs.collectsNews && briefPrefs.layout(kind).contains(.headlines)
        if wantsNews {loadBrief()}
        if silent() {
            if !scheduled {showBrief(kind)}
            return
        }
        playBriefTask=Task { [weak self] in
            guard let self else{return}
            // At the scheduled time the personal agenda is available immediately, including offline.
            if !scheduled && wantsNews && updatingBrief {
                let deadline=ContinuousClock.now.advanced(by:.seconds(5))
                while updatingBrief && ContinuousClock.now<deadline && !Task.isCancelled {
                    try? await Task.sleep(for:.milliseconds(100))
                }
            }
            guard !Task.isCancelled,!stopped,!silent(),!sensorSession.sleeping,sensorSession.locked != true else{return}
            if scheduled && (speech.current != nil || voice.active) {return}
            let brief=briefParts(kind)
            let unique = reminders.filter { reminder in
                !brief.contains(where: { $0.text.contains(reminder.title) })
            }
            playBriefTask=nil
            speech.play(unique + brief,briefing:true)
        }
    }
    func enableCalendar() {Task{if (try? await calendarStore.enableCalendar())==true {refreshCalendar()} else{report("可以在系统设置中授权读取日历。")}}}
    func enableReminders() {Task{if (try? await calendarStore.enableReminders())==true {refreshCalendar()} else{report("可以在系统设置中授权读取提醒事项。")}}}
    func syncTaskToCalendar(_ row:PlannedItem) {
        guard plans.first(where:{$0.id==row.id})?.calendarEventID == nil else {report("这件事已经添加到系统日历。");return}
        guard row.startAt != nil,plans.contains(where:{$0.id==row.id}) else {report("请先保存有日期的事项。");return}
        guard calendarSyncs.insert(row.id).inserted else{return}
        Task {
            defer {calendarSyncs.remove(row.id)}
            do {
                let id:String
                if let pending=pendingCalendarIDs[row.id] {id=pending}
                else {id=try await calendarStore.add(row,calendar:engine.cal);pendingCalendarIDs[row.id]=id}
                guard await commitPlan("关联日历",{state in
                    guard let index=state.items.firstIndex(where:{$0.id==row.id}) else{throw DeskError("事项已从计划中移除。")}
                    state.items[index].calendarEventID=id
                }) else{return}
                pendingCalendarIDs[row.id]=nil
                refreshCalendar();report("已添加到日历。")
            }catch{report(error.localizedDescription)}
        }
    }

    func recordHabit(_ id:String) {Task{_=await logHabit(id)}}
    @discardableResult private func logHabit(_ id:String,learn:Bool=true) async ->Bool {
        let date=Date()
        let item=UUID(uuidString:id).flatMap{uuid in plans.first{$0.id==uuid}}
        let title=item?.title ?? HabitLedger.labels[id] ?? CareWindow.names[id] ?? id
        let domain=item?.domain ?? (["move","stretch","posture"].contains(id) ? .body : ["smile","breathing"].contains(id) ? .joy:.selfCare)
        do {
            let write=try await planStore.apply("记录习惯"){state in
                _=try HabitLedger.record(title:title,key:id,domain:domain,minutes:nil,at:date,in:&state)
            }
            if write != nil {
                engine.data.session.pendingCare?[id]=nil
                if learn {_=engine.quickHabit(id,at:date.timeIntervalSince1970)}
                changed()
            }
            return true
        } catch {report(error.localizedDescription);return false}
    }
    @discardableResult
    func startFocus() async ->Bool {
        guard !changingFocus,!stopped else{return false}
        changingFocus=true
        defer{changingFocus=false}
        if focusEnd != nil, !(await clearFocus(leaveReminder:false)) {return false}
        let start=Date().timeIntervalSince1970
        guard await registerFocus(at:start,rest:false) else{return false}
        runShortcut(life.focusOnShortcut)
        if !silent() {
            if life.focusAudio=="music" {music.rest(true)}
            if life.focusAudio=="noise" {whiteNoise=AVAudioPlayerBox()}
        }
        return true
    }
    private func registerFocus(at timestamp:Double,rest:Bool) async ->Bool {
        let end=timestamp+Double((rest ? life.focusRestMinutes:life.focusMinutes)*60)
        let date=Date(timeIntervalSince1970:end)
        let title=rest ? "专注间隔结束":"这一轮专注到点了"
        var row=PlannedItem(kind:.reminder,title:title,domain:.research,startAt:date,purpose:rest ? .focusRestEnd:.focusEnd)
        row.timerBeganAt=rest ? nil:Date(timeIntervalSince1970:timestamp)
        row.reminder.popupLevel=rest ? 1:2
        row.reminder.spokenPrompt=rest ? "这段间隔结束了，可以按你的节奏继续。":"这轮专注结束了。可以接杯水，活动一下。"
        guard await commitPlan("设置专注计时",{$0.items.append(row)}) else{return false}
        focusReminderID=row.id
        focusStarted=rest ? nil:timestamp;focusEnd=end;focusRest=rest
        return true
    }
    // Undo and deletion can remove a timer without going through finishFocus().
    // Keep a due timer until tick() handles its transition.
    private func reconcileFocus() {
        let now=Date()
        func timer(_ item:PlannedItem)->Bool {
            (item.purpose == .focusEnd || item.purpose == .focusRestEnd) &&
                !item.isCompleted && item.reminder.isEnabled && item.startAt != nil
        }
        let active=plans.first(where:{$0.id==focusReminderID && timer($0)}) ??
            plans.last(where:{timer($0) && ($0.startAt ?? .distantPast)>now})
        if let old=focusReminderID,old != active?.id {
            if !focusRest {runShortcut(life.focusOffShortcut)}
            whiteNoise?.stop();whiteNoise=nil;music.rest(false)
        }
        focusReminderID=active?.id
        focusRest=active?.purpose == .focusRestEnd
        focusStarted=active?.timerBeganAt?.timeIntervalSince1970
        focusEnd=active?.startAt?.timeIntervalSince1970
    }
    @discardableResult
    func finishFocus() async ->Bool {
        guard !changingFocus,!stopped,focusReminderID != nil else{return false}
        changingFocus=true
        defer{changingFocus=false}
        return await clearFocus(leaveReminder:false)
    }
    private func clearFocus(leaveReminder:Bool) async ->Bool {
        if let id=focusReminderID,!leaveReminder {
            guard await commitPlan("结束专注",{$0.items.removeAll{$0.id==id}}) else{return false}
        }
        if let began=focusStarted,let id=focusReminderID {
            let start=max(began,creditedFocus[id] ?? began)
            let end=min(focusEnd ?? Date().timeIntervalSince1970,Date().timeIntervalSince1970)
            if end>start {
                creditedFocus=creditedFocus.filter{$0.value>=end-86400}
                creditedFocus[id]=end
                var cursor=start, additions:[String:Int]=[:]
                while cursor<end {
                    let date=Date(timeIntervalSince1970:cursor)
                    let midnight=engine.cal.dateInterval(of:.day,for:date)?.end.timeIntervalSince1970 ?? end
                    let tail=min(midnight,end)
                    guard tail>cursor else{break}
                    additions[engine.day(cursor),default:0]+=Int(tail-cursor)
                    cursor=tail
                }
                editLife { prefs in prefs.focusTimeByDay=(prefs.focusTimeByDay ?? [:]).merging(additions,uniquingKeysWith:+) }
            }
        }
        if !focusRest {runShortcut(life.focusOffShortcut)}
        music.rest(false);whiteNoise?.stop();whiteNoise=nil
        focusEnd=nil;focusStarted=nil;focusRest=false;focusReminderID=nil
        return true
    }
    private func runShortcut(_ shortcut:String?) {
        guard let shortcut,!shortcut.isEmpty else{return}
        let process=Process()
        process.executableURL=URL(fileURLWithPath:"/usr/bin/shortcuts");process.arguments=["run",shortcut]
        process.standardOutput=FileHandle.nullDevice;process.standardError=FileHandle.nullDevice
        try? process.run()
    }
    func silent(at t:Double=Date().timeIntervalSince1970)->Bool {
        QuietHours.contains(t,calendar:engine.cal) || (life.quietUntil ?? 0)>t || (planStore.state.autonomy.sprintMuteUntil?.timeIntervalSince1970 ?? 0)>t
    }
    func quietTonight() {
        let t=Date()
        let end=LocalClock.next(QuietHours.end,rule:"daily",after:t,cal:engine.cal) ?? t.addingTimeInterval(8*3600)
        editLife{$0.quietUntil=end.timeIntervalSince1970};requestTick(urgent:true)
    }
    func playCue(_ name:String) {
        guard simulatedActivity == nil,!silent(),speech.current == nil,!voice.active else{return}
        catSounds.stop()
        let deadline=engine.p.quietSchedule.nextStart(after:Date(),calendar:engine.cal)
        cues.play(name,volume:engine.p.volume,mutedTest:false,endingBefore:deadline){[weak self] in
            guard let self else{return false}
            return !self.silent() && self.speech.current == nil && !self.voice.active
        }
    }
    func previewVoice(_ persona: VoicePersona) {
        let wasPreviewing = speech.previewVoice == persona
        stopSpeech()
        if !wasPreviewing {speech.sample(persona)}
    }
    func useOfflineSpeech() {
        editLife { value in
            var prefs=value.speech ?? SpeechPreferences()
            prefs.selectEngine(.offline)
            value.speech=prefs
        }
    }
    func useEdgeSpeech(_ voice:VoicePersona?=nil) {
        editLife { life in
            var prefs=life.speech ?? SpeechPreferences()
            prefs.useEdge()
            if let voice {
                prefs.conversationVoice=voice
                prefs.briefingVoice=voice
                prefs.separateBriefing=false
            }
            life.speech=prefs
        }
    }
    func handleNotice(_ action:String) {
        guard let overlay,noticeActionID==nil,!stopped else{return}
        yarn.hide()
        noticeActionID=overlay.id
        Task {
            defer {noticeActionID=nil}
            await resolveNotice(overlay,action:action)
        }
    }
    private func resolveNotice(_ overlay:RestPresentation,action:String) async {
        let t=Date().timeIntervalSince1970
        if let scheduled=overlay.plan {
            do {
                if action=="done" {
                    try await planStore.complete(scheduled.item.id,at:Date(timeIntervalSince1970:t),occurrence:scheduled.occurrence)
                } else if action=="snooze" {
                    try await planStore.snooze(scheduled.item.id,until:Date(timeIntervalSince1970:t+600),occurrence:scheduled.occurrence)
                }
            } catch {report(error.localizedDescription);return}
            scheduledQueue.removeAll{$0.id==scheduled.id}
            if self.overlay?.id==overlay.id {present(nil)}
            requestTick(urgent:true);return
        }
        switch action {
        case "rest":requestedRestFocus=true;engine.beginRest(at:t)
        case "finish","moved":
            if let end=engine.s.restEnd,end>t {
                engine.resetCycle(t);engine.addEntry("restStopped","提前结束休息",0,t)
            } else if engine.s.restEnd != nil {
                engine.finish(moved:action=="moved",at:t)
                if action=="finish" {
                    await changeWeek("已确认休息") {state in
                        _=try HabitLedger.record(title:L("完成休息"),key:"confirmedRest",domain:.joy,minutes:nil,
                                                 at:Date(timeIntervalSince1970:t),in:&state)
                    }
                }
            }
            whiteNoise?.stop();whiteNoise=nil;music.rest(false)
        case "delay":
            if let due=engine.s.due {
                let deadline=engine.s.deadline ?? due+Double(max(1,min(10,settings.graceMinutes)))*60
                if t>=deadline {report("本轮宽限已用完，可开始休息或紧急跳过。");return}
                snoozeUntil=min(t+300,deadline);engine.data.session.deadline=deadline
            }
        case "skip":engine.skip(at:t)
        case "done":
            if let item=engine.data.notices.first(where:{$0.id==overlay.id}) {
                let key=item.kind.hasPrefix("custom:") ? String(item.kind.dropFirst(7)):item.kind
                if HabitLedger.labels[key] != nil || item.kind.hasPrefix("custom:") {
                    guard await logHabit(key,learn:false) else{return}
                }
            }
            engine.ack(overlay.id,done:true,at:t)
        case "snooze":
            if let notice=engine.data.notices.first(where:{$0.id==overlay.id}) {
                let start=Date(timeIntervalSince1970:t+600)
                guard await saveItem(PlannedItem(kind:.reminder,title:notice.title,domain:.selfCare,startAt:start)) else{return}
                engine.ack(overlay.id,done:false,at:t)
            }
        default:
            dismissed.insert(overlay.id)
            if careWindow?.id==overlay.id {careWindow=nil}
        }
        changed()
        if self.overlay?.id==overlay.id {present(nil)}
        requestTick(urgent:true)
    }
    func restAudio(_ kind:String) {
        guard !silent(),overlay?.kind == .rest else{return}
        switch kind {
        case "noise":
            if whiteNoise != nil {whiteNoise?.stop();whiteNoise=nil}
            else {whiteNoise=AVAudioPlayerBox()}
        case "music":music.rest(true)
        default:break
        }
    }
    func hoverNotice(_ hover:Bool) {
        let t=Date().timeIntervalSince1970
        if hover {hoverStarted=t}
        else if let start=hoverStarted{shownAt+=t-start;hoverStarted=nil}
    }
    private func showNotices(at t:Double,sample:ActivitySample) {
        let now=Date(timeIntervalSince1970:t)
        let pleasure=ScheduleReminderScheduler(calendar:engine.cal).protectedJoy(at:now,items:plans)
        let gentle=sample.unavailable || mediaProtected
        if sample.unavailable {present(nil);return}
        if let plan=scheduledQueue.first(where:{ !$0.item.isCompleted && (!gentle || $0.phase == .endWarning) &&
            (!pleasure || !interferesWithJoy($0)) }) {
            if overlay?.id==plan.id,hoverStarted==nil,t-shownAt>=12 && plan.item.reminder.popupLevel==1 {
                scheduledQueue.removeAll{$0.id==plan.id};present(nil);return
            }
            let title=plan.phase == .endWarning ? "温和收尾" : plan.item.title
            present(RestPresentation(id:plan.id,kind:plan.item.reminder.popupLevel == 2 ? .reminder:.notice,
                                     title:title,text:plan.spokenPrompt,at:plan.fireAt.timeIntervalSince1970,plan:plan))
            return
        }
        if gentle || pleasure {present(nil);return}
        let paused=engine.inactivity.suspendPrompts || ["uncertain","away","off"].contains(engine.presence.key)
        if !paused,let rest=engine.s.restStart,let end=engine.s.restEnd {
            if end<=t {
                present(RestPresentation(id:"end-\(rest)",kind:.rest,title:L("休息时间已到"),
                    text:"按实际情况记录这次休息，继续下一轮。",at:end))
                return
            }
            let batch=careFor(.rest(rest),at:t,sample:sample)
            let instruction=engine.s.breakInstruction ?? engine.restIdea(at:rest)?.text ?? "松一松肩，慢慢呼吸。"
            let text=batch.map{[engine.s.breakInstruction,$0.text].compactMap{$0}.joined(separator:" ")} ?? instruction
            present(RestPresentation(id:"rest-\(rest)",kind:.rest,title:L("歇一会儿"),text:text,at:end,care:batch?.items ?? []))
            if let batch {speakCareOnce(batch,at:t)}
            return
        }
        if !paused,let due=engine.s.due,t>=snoozeUntil,!dismissed.contains("rest-\(due)") {
            let batch=engine.careTiming == .smart && life.forceBreaks != true ? careFor(.due(due),at:t,sample:sample):nil
            let message="先写下下一步，再起身休息 \(settings.restMinutes) 分钟。"+(batch.map{" "+$0.text} ?? "")
            let start=max(due,snoozeUntil)
            let title=canChase(sample,blocked:pleasure || gentle) ?
                YarnLayout.caption(name:life.chaseCoat.name,ocean:life.oceanBreak,elapsed:t-start,
                                   grace:(engine.s.deadline ?? due+600)-start):"起来活动一下？"
            let item=RestPresentation(id:"rest-\(due)",kind:.reminder,title:title,text:message,at:due,care:batch?.items ?? [])
            present(item)
            if let batch {speakCareOnce(batch,at:t)}
            if presentedContent.insert(item.id).inserted && !silent(at:due) && engine.p.sound && speech.current==nil {playCue(engine.p.cueTone)}
            return
        }
        guard let item=engine.data.notices.first(where:{ notice in
            guard !dismissed.contains(notice.id),notice.kind=="alarm" || (!paused && engine.presence.screen && !contextState.deferOptional) else{return false}
            return !CareWindow.order.contains(notice.kind) && notice.kind != "earlyWindow"
        }) else {
            let trigger=nextCareTrigger(at:t,sample:sample)
            if let trigger,let batch=careFor(trigger,at:t,sample:sample),!dismissed.contains(batch.id) {
                let title=trigger.returned ? "回来啦，顺手照顾一下自己":trigger.onDesk ? "停一小会儿":"休息一下"
                present(RestPresentation(id:batch.id,kind:.notice,title:title,text:batch.text,at:batch.opened,care:batch.items))
                speakCareOnce(batch,at:t)
            }else {showSwitchingHint(at:t,sample:sample)}
            return
        }
        if overlay?.id==item.id,hoverStarted==nil,t-shownAt>=12 {dismissed.insert(item.id);present(nil);return}
        present(RestPresentation(id:item.id,kind:.notice,title:item.title,text:item.body,at:item.at))
        if presentedContent.insert(item.id).inserted && !silent(at:item.scheduledAt ?? item.at) && !silent(at:item.at) && simulatedActivity == nil {
            if engine.p.gentleSound {playCue(engine.p.cueTone)}
        }
    }
    private func speakCareOnce(_ card:CareWindow,at t:Double) {
        guard presentedContent.insert(card.id).inserted,canSpeakCare(card,at:t),simulatedActivity==nil,
              !silent(),spokenRequest==nil,!sensorSession.sleeping,!sensorSession.displayOff,sensorSession.locked != true else{return}
        speech.play([card.spoken])
    }
    private func showSwitchingHint(at t:Double,sample:ActivitySample) {
        let now=Date(timeIntervalSince1970:t),calendar=engine.cal
        let policy=planStore.state.autonomy
        guard contextState.allowsRefocus,settings.automaticAttention != false,settings.switchingHints != false,engine.attention.mode == .switching,
              !silent(at:t),!assistant.busy,!voice.active,speech.current==nil,!focusRest,
              sample.externalForeground,!sample.unavailable,policy.enableHabitCoaching,
              policy.coachingDimensions.contains(.research) else {present(nil);return}
        if let visible=overlay,visible.kind == .attention {
            if t-visible.at>=12 && hoverStarted==nil {present(nil)}
            return
        }
        guard engine.attention.shouldNudge, sample.idle<=12, engine.s.due == nil,
              engine.s.restStart == nil else {present(nil);return}
        let day=engine.day(t)
        var totals=engine.data.days[day]?.attention ?? AttentionTotals()
        let other=planStore.state.nudges.filter{calendar.isDate($0.at,inSameDayAs:now)}.count
        guard AttentionHint.permitted(totals:totals,other:other,limit:policy.maxDailyProactiveNudges,at:t) else {
            present(nil);return
        }
        let agenda=DayAgenda(on:now,state:planStore.state,context:plannerContext,calendar:calendar)
        let step=AttentionHint.nextStep(in:agenda,now:now)
        let count=engine.attention.snapshot(totals).recentChanges
        let hint=RestPresentation(id:"switch-\(Int(t))",kind:.attention,
                                  title:L("近两分钟切换了 \(count) 次"),text:step,at:t)
        engine.attention.acknowledgeNudge()
        totals.nudges+=1;totals.lastNudge=t
        engine.data.days[day,default:DayLog()].attention=totals
        engine.dirty=true
        present(hint)
    }
    private func interferesWithJoy(_ reminder:ScheduledPlanReminder)->Bool {
        reminder.phase != .endWarning && (reminder.item.domain == .research ||
                                         reminder.item.purpose == .posture || reminder.item.purpose == .microStretch)
    }
    private func deliverPlanned(at date:Date,sample:ActivitySample,scheduler:ScheduleReminderScheduler) async {
        let events:[ScheduledPlanReminder]
        do { events = try await planStore.reserveDue(at:date,scheduler:scheduler) }
        catch {report(error.localizedDescription);return}
        guard !stopped,!events.isEmpty else{return}
        let pleasure=scheduler.protectedJoy(at:date,items:plans)
        let t=date.timeIntervalSince1970
        var speechParts:[SpokenPart]=[]
        var wantsCue=false
        var scheduledBrief:RoutineKind?
        for raw in events {
            if let key=CareWindow.key(raw.item.purpose) {
                if raw.phase == .start {engine.queueCare(key,at:t)}
                continue
            }
            if pleasure && interferesWithJoy(raw) {continue}
            var weekText:String?
            if raw.item.purpose == .weeklyReflection {
                guard let review=GrowthPlan.review(state:planStore.state,at:date,calendar:engine.cal,
                    progress:weekProgress(at:date),context:plannerContext) else{continue}
                weekText=review.summary
            }
            let weather=life.cachedWeather.flatMap{abs(t-$0.at)<5400 ? $0:nil}
            let briefKind:RoutineKind? = raw.item.purpose == .eveningBrief ? .evening :
                ([.morningBrief,.middayBrief].contains(raw.item.purpose) ? .morning:nil)
            let caption=weekText ?? briefKind.flatMap{briefParts($0,at:date).first?.text} ??
                GrowthPlan.caption(raw,state:planStore.state,weather:weather,calendar:engine.cal)
            let event=ScheduledPlanReminder(occurrence:raw.occurrence,fireAt:raw.fireAt,phase:raw.phase,item:raw.item,spokenPrompt:caption)
            reminderTrace.append(event)
            if reminderTrace.count>200 {reminderTrace.removeFirst(reminderTrace.count-200)}
            engine.addEntry("scheduleDue",event.item.title,0,t)
            scheduledQueue.append(event)
            guard simulatedActivity==nil,!sample.unavailable,
                  sensorSession.locked != true,!sensorSession.sleeping,!sensorSession.displayOff,!silent(),
                  !silent(at:event.fireAt.timeIntervalSince1970),(!mediaProtected || event.phase == .endWarning) else{continue}
            if event.item.reminder.chimeStyle != "none" {wantsCue=true}
            if event.item.reminder.voiceEnabled && settings.spokenReminders {
                if let briefKind {scheduledBrief = briefKind}
                else {speechParts.append(SpokenPart(title:event.item.title,text:event.spokenPrompt))}
            }
        }
        guard speech.current == nil, !voice.active, spokenRequest == nil else {return}
        if let scheduledBrief {
            playBrief(scheduledBrief,scheduled:true,reminders:speechParts)
        } else if !speechParts.isEmpty {
            speech.play(speechParts)
        } else if wantsCue && settings.alarmSound {
            playCue(settings.alarmTone)
        }
    }
    private func present(_ item:RestPresentation?) {
        if item?.kind != .reminder || item?.plan != nil {
            if !yarn.previewing || item != nil {yarn.hide()}
        }
        guard item != overlay else{return}
        overlay=item
        if simulatedActivity != nil {return}
        noticeFade?.cancel()
        guard let item else{
            noticeWindow?.ignoresMouseEvents=true
            noticeMotion.visible=false
            noticeFade=Task { [weak self] in
                try? await Task.sleep(for:.milliseconds(300))
                guard let self,!Task.isCancelled,overlay==nil else{return}
                noticeWindow?.orderOut(nil)
                noticeWindow?.contentView=nil
            }
            return
        }
        shownAt=Date().timeIntervalSince1970;hoverStarted=nil
        let size=item.windowSize
        if noticeWindow==nil {
            let panel=LifeNoticePanel(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled,.fullSizeContentView,.nonactivatingPanel],
                              backing:.buffered,defer:false)
            panel.useWhaleGlass(appearance:appearance)
            panel.level = .floating;panel.hidesOnDeactivate=false
            panel.hasShadow=true;panel.isMovableByWindowBackground=true
            panel.collectionBehavior=YarnBreak.spaces
            panel.onEscape={[weak self] in self?.handleNotice("finish")}
            noticeWindow=panel
        }
        let screen=NSScreen.screens.first{$0.frame.contains(NSEvent.mouseLocation)} ?? NSScreen.main
        let frame=screen?.visibleFrame ?? NSRect(x:0,y:0,width:900,height:700)
        let x=item.kind == .rest ? frame.midX-size.width/2 : frame.maxX-size.width-18
        let y=item.kind == .rest ? frame.midY-size.height/2 : frame.maxY-size.height-18
        noticeWindow?.level=item.kind == .reminder && item.plan == nil && life.playful ? YarnBreak.controlLevel:.floating
        noticeWindow?.canHide=noticeWindow?.level != YarnBreak.controlLevel
        noticeWindow?.setFrame(NSRect(x:x,y:y,width:size.width,height:size.height),display:false)
        let content=LifeNoticeSurface(host:self,item:item,motion:noticeMotion)
        if let view=noticeWindow?.contentView as? LifeNoticeContent { view.rootView=content }
        else { noticeWindow?.contentView=LifeNoticeContent(rootView:content) }
        noticeWindow?.ignoresMouseEvents=false
        noticeWindow?.guided=item.kind == .rest
        if item.kind == .rest && requestedRestFocus {
            noticeWindow?.makeKeyAndOrderFront(nil);requestedRestFocus=false
        } else {noticeWindow?.orderFrontRegardless()}
        DispatchQueue.main.async { [weak self] in
            if self?.overlay?.id==item.id {self?.noticeMotion.visible=true}
        }
    }

    private func enforceQuiet(at t:Double) {
        let quiet=silent(at:t)
        if lastQuiet != quiet {
            lastQuiet=quiet
            rhythm.quiet=quiet
            if quiet {
                catSounds.stop()
                cues.stop()
                if speech.current != nil {stopSpeech()}
                whiteNoise?.stop();whiteNoise=nil
            }
        }
        music.setQuiet(quiet || silent(at:t+MusicController.transitionLead))
    }

    func requestTick(urgent:Bool=false) {
        guard !stopped else{return}
        if urgent {enforceQuiet(at:Date().timeIntervalSince1970)}
        if tickTask != nil {
            if urgent {tickAgain=true}
            return
        }
        tickTask=Task { [weak self] in
            guard let self else{return}
            repeat {
                tickAgain=false
                await tick()
            } while tickAgain && !stopped
            tickTask=nil
        }
    }

    private func plannedActivity(for sample:ActivitySample,at date:Date) -> ScheduledActivity? {
        guard settings.automaticAttention != false,engine.s.armed,sample.externalForeground,
              sample.audio || sample.videoActivity, ["browser","player"].contains(sample.app) else{return nil}
        let minute=Int(date.timeIntervalSince1970/60)
        if let existing=attentionSchedule,existing.minute==minute,
           existing.plan==planStore.revision,existing.calendar==agenda.revision {return existing.activity}
        let day=DayAgenda(on:date,state:planStore.state,context:plannerContext,calendar:engine.cal)
        let activity=ScheduledActivity.current(day,at:date)
        attentionSchedule=(minute,planStore.revision,agenda.revision,activity)
        return activity
    }

    private func researchActive(_ input:ActivitySample,at date:Date)->Bool {
        guard settings.automaticAttention != false,engine.s.armed,input.externalForeground,
              !input.unavailable,!input.videoActivity,input.idle<90,
              ["document","ai","development","research","browser"].contains(input.app) else{return false}
        let cal=engine.cal,start=cal.startOfDay(for:date)
        if researchWindows?.day != start || researchWindows?.revision != planStore.revision {
            let tasks=plans.filter{$0.domain == .research && $0.kind == .task && $0.purpose==nil && !$0.isAllDay && $0.duration>0}
            let slots=PlanningCalendar(calendar:cal).items(on:start,in:tasks).compactMap{block->DateInterval? in
                guard !block.item.done(on:block.start,calendar:cal) else{return nil}
                return DateInterval(start:block.start,end:block.end)
            }
            researchWindows=(start,planStore.revision,slots)
        }
        return researchWindows?.slots.contains{$0.start<=date && date<$0.end}==true
    }
    func tick(at t:Double=Date().timeIntervalSince1970) async {
        guard !stopped else{return}
        enforceQuiet(at:t)
        let date=Date(timeIntervalSince1970:t)
        let scheduler=ScheduleReminderScheduler(calendar:engine.cal)
        let dueNow = !scheduler.due(plans,at:date,delivered:planStore.delivered).isEmpty
        let sample:ActivitySample
        if let simulatedActivity {sample=simulatedActivity(t)}
        else {
            let session=sensorSession
            let prefs=settings
            let cycleRemaining=Double(engine.s.cycleMinutes ?? prefs.workMinutes)*60-engine.s.desk
            let nearBreak=engine.s.due != nil || engine.s.restEnd != nil || focusRest || engine.foregroundVideo ||
                (engine.s.armed && cycleRemaining <= 60) || dueNow
            sample=await sensors.snapshot(at:t,session:session,nearBreak:nearBreak,
                                          awayAfter:Double(prefs.awayMinutes*60),passiveLimit:Double(prefs.passiveMinutes*60),
                                          watchTyping:engine.data.assistant.pause != nil,
                                          monitorWindows:prefs.automaticAttention != false && engine.s.armed)
            guard !stopped,session==sensorSession else{return}
        }
        let oldRest = engine.s.restStart
        let pleasure=scheduler.protectedJoy(at:date,items:plans)
        engine.tick(t,input:sample,suppressWorkPrompts:pleasure,focusBreak:focusRest,
                    scheduledActivity:plannedActivity(for:sample,at:date),research:researchActive(sample,at:date))
        updateWorkContext(sample,at:date)
        if let deadline=engine.s.deadline,engine.s.due != nil,t>=deadline,engine.s.restStart==nil,
           canChase(sample,blocked:pleasure || focusRest) {
            engine.beginRest(at:t)
        }
        await foreground.tick(sample,engine:engine,plans:plans,at:date,revision:planStore.revision,focusRest:focusRest)
        guard !stopped else{return}
        if attentionState.returned != engine.inactivity.recent {attentionState.returned=engine.inactivity.recent}
        let observed=engine.data.days[engine.day(t)]?.attention ?? AttentionTotals()
        var snapshot=engine.attention.snapshot(observed)
        if snapshot.mode != .disabled && ["uncertain","waitingResult","naturalPause"].contains(engine.presence.key) {
            snapshot.inferredLabel=engine.presence.label
        }
        contextState.decorate(&snapshot)
        attentionState.publish(snapshot,at:t)
        if oldRest != nil && engine.s.restStart==nil {
            whiteNoise?.stop();whiteNoise=nil;music.rest(false)
        }
        let day=engine.day(t)
        if simulatedActivity==nil,settings.useActivityWatch,!sample.unavailable {
            assistant.refreshWatch(at:t,force:day != lastDay)
        }
        if lastDay != day {
            lastDay=day
            agenda.localDay = MilestoneDate(date, calendar:engine.cal)
            sectionCache=nil
            if simulatedActivity == nil {refreshCalendar();refreshWeather()}
        }
        if let end=focusEnd,t>=end,!changingFocus {
            changingFocus=true
            let wasRest=focusRest
            _=await clearFocus(leaveReminder:true)
            if !wasRest,end+Double(life.focusRestMinutes)*60>t {
                _=await registerFocus(at:end,rest:true)
            }
            changingFocus=false
        }
        scheduledQueue.removeAll { t-$0.fireAt.timeIntervalSince1970>900 ||
            ($0.phase == .endWarning && t >= $0.occurrence.timeIntervalSince1970 + $0.item.duration) }
        if simulatedActivity==nil,life.weatherCity != nil,Int(t).isMultiple(of:60),
           scheduler.upcoming(plans.filter{$0.purpose == .skinMorning},from:date,through:date.addingTimeInterval(360)).contains(where:{$0.phase == .start}) {
            refreshWeather()
        }
        if agentBriefings != nil,!sample.unavailable,(t-lastBriefWarmCheck>=30 || t<lastBriefWarmCheck),
           life.briefs?.collectsNews != false {
            lastBriefWarmCheck=t
            // Text collection is independent of whether spoken reminders are enabled.
            if engine.cal.component(.hour,from:date) >= 9 {loadBrief(at:date)}
            let routines=plans.filter{[.morningBrief,.middayBrief,.eveningBrief].contains($0.purpose)}
            if !silent(at:t),let due=scheduler.upcoming(routines,from:date,through:date.addingTimeInterval(300)).first(where:{$0.phase == .start}),
               due.id != warmedBriefKey {
                warmedBriefKey=due.id
                let kind:RoutineKind=due.item.purpose == .eveningBrief ? .evening:.morning
                if briefPrefs.layout(kind).contains(.headlines) {loadBrief()}
            }
        }
        if dueNow {await deliverPlanned(at:date,sample:sample,scheduler:scheduler)}
        guard !stopped else{return}
        engine.gatherCare(at:t)
        if sensorSession.locked == true || sensorSession.sleeping || sensorSession.displayOff {present(nil)}
        else {showNotices(at:t,sample:sample)}
        if let identifier=speech.current?.id,identifier.hasPrefix("care-"),
           overlay?.care.isEmpty != false || identifier != careWindow?.id || life.careVoice != true || voice.active || silent(at:t) {speech.stop()}
        if simulatedActivity==nil {
            let resting=(engine.s.restEnd ?? 0)>t || focusRest
            let blocked=sample.unavailable || mediaProtected || voice.active || sensorSession.sleeping ||
                sensorSession.displayOff || sensorSession.locked==true || pleasure
            if blocked && catSounds.playing {catSounds.stop()}
            if blocked || resting {yarn.hide()}
            else if let due=engine.s.due,let limit=engine.s.deadline,t>=max(due,snoozeUntil)+YarnLayout.noteSeconds,t<limit,
                    overlay?.id=="rest-\(due)",overlay?.kind == .reminder,t>=snoozeUntil,noticeActionID==nil,
                    canChase(sample,blocked:blocked) {
                let start=max(due,snoozeUntil)
                yarn.start(coat:life.chaseCoat,due:start,limit:limit-start,tide:life.oceanBreak)
            }else if !yarn.previewing{yarn.hide()}
            companion.update(host:self,blocked:blocked || yarn.visible,resting:resting)
            if !blocked && !yarn.visible {contextualCat(at:date)}
            if !sample.unavailable,!sensorSession.sleeping,!sensorSession.displayOff,sensorSession.locked != true {
                refreshResearchIfNeeded(at:date)
                refreshWorkoutsIfNeeded(at:date)
                if engine.s.armed,!assistant.busy,!voice.active,!changingFocus,!resting,!mediaProtected,
                   modal==nil,overlay==nil {
                    smartPlanner.consider(host:self,now:date)
                }
            }
        }
        if presentedContent.count>1000 || dismissed.count>1000 {
            let active=Set(engine.data.notices.map(\.id)+[overlay?.id].compactMap{$0})
            presentedContent.formIntersection(active);dismissed.formIntersection(active)
        }
        if engine.dirty || (engine.unsavedActivity && t-lastCheckpoint>25) {
            preferencesState.update(life,settings)
            queueCheckpoint(at:t)
        }
        if section == .health,window?.isVisible == true {
            let byDay = Dictionary(uniqueKeysWithValues: (-6...0).compactMap { offset -> (String, Int)? in
                guard let day=engine.cal.date(byAdding:.day,value:offset,to:date) else{return nil}
                let key=engine.day(day.timeIntervalSince1970)
                return (key,Int((engine.data.days[key]?.night ?? 0)/60))
            })
            if rhythm.nightMinutes != byDay {rhythm.nightMinutes=byDay}
        }
    }
    private func canChase(_ sample:ActivitySample,blocked:Bool)->Bool {
        YarnLayout.allowed(life,work:engine.presence.work,idle:sample.idle,
            blocked:blocked || mediaProtected || voice.active || sample.unavailable ||
                sensorSession.sleeping || sensorSession.displayOff || sensorSession.locked==true ||
                engine.inactivity.suspendPrompts || !engine.s.armed)
    }
    var mediaProtected:Bool {engine.foregroundVideo || ["meeting","meetingApp","course","webVideo","player","media","leisure","game"].contains(engine.presence.key)}
}
