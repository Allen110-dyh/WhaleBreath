import SwiftUI

enum CareTiming:String,Codable,CaseIterable {
    case smart="智能合并"
    case restOrIdle="休息或空闲时"
    case rest="仅休息时"
    case off="关闭日常提醒"
}

struct CareWindow:Equatable {
    static let order=["water","eye","stretch","posture","smile","breathing"]
    static let names=["water":"喝水","eye":"远眺","stretch":"拉伸","posture":"调整坐姿","smile":"微笑","breathing":"呼吸"]
    static let prompts=["water":"喝几口水","eye":"看看远处","stretch":"伸个懒腰","posture":"松松肩背","smile":"放松眉头","breathing":"慢慢呼吸"]
    static let cooldown:Double=45*60
    static let maxWait:Double=3*60
    static let pause:Double=15
    static let displaySeconds:Double=22
    let opened:Double
    let trigger:Trigger
    let items:[String]
    enum Trigger:Equatable {
        case rest(Double),focus(Double),idle(Double),desk(Double),due(Double),returned(Double)
        var idle:Bool {if case .idle=self {return true};return false}
        var onDesk:Bool {if case .desk=self {return true};return false}
        var joinsReminder:Bool {if case .due=self {return true};return false}
        var returned:Bool {if case .returned=self {return true};return false}
    }
    var id:String {"care-\(opened)"}
    var text:String {items.compactMap{Self.prompts[$0]}.joined(separator:"，")+"。"}
    var spoken:SpokenPart {SpokenPart(id:id,title:"休息提醒",text:"休息一下，"+text)}
    static func key(_ purpose:PlannedPurpose?)->String? {
        switch purpose {
        case .microStretch:return "stretch"
        case .posture:return "posture"
        case .mindfulSmile:return "smile"
        case .breathing:return "breathing"
        default:return nil
        }
    }
}

extension HabitEngine {
    var careTiming:CareTiming {data.life?.careTiming ?? .smart}
    var careIntervals:[(String,Bool,Int)] {
        [("water",p.water,p.waterMinutes),("eye",p.eye,p.eyeMinutes),
         ("stretch",p.stretch,p.stretchMinutes),("smile",p.smile,p.smileMinutes)]
    }
    var careGap:Double {
        guard careTiming == .smart else{return CareWindow.cooldown}
        let shortest=careIntervals.compactMap{$0.1 ? $0.2:nil}.min() ?? 15
        return Double(min(15,max(5,shortest)))*60
    }
    func nextCareAt()->Double? {
        guard let oldest=s.pendingCare?.values.min() else{return nil}
        guard let last=s.lastCareAt,last<=oldest else{return oldest}
        return max(oldest,last+careGap)
    }
    /// Use the first natural pause when possible. An overdue item remains
    /// pending through absence, not just for a short window at the idle limit.
    func smartTrigger(at t:Double,sample:ActivitySample)->CareWindow.Trigger? {
        guard careTiming == .smart,s.armed,s.restStart==nil,s.due==nil,
              !sample.unavailable,!sample.videoActivity,
              !["off","away","paper","meeting","leisure","course"].contains(s.mode),
              !["meeting","meetingApp","course","webVideo","game","player","media","leisure","uncertain","away","off"].contains(presence.key),
              !inactivity.suspendPrompts,presence.screen,
              let first=s.pendingCare?.values.min(),let ready=nextCareAt(),t>=ready,
              sample.idleSinceInteraction<90 else{return nil}
        let remaining=Double(s.cycleMinutes ?? p.workMinutes)*60-s.desk
        if remaining<=CareWindow.maxWait {return nil}
        let pause=sample.idleSinceInteraction>=CareWindow.pause && t-first>=1
        guard pause || t-first>=CareWindow.maxWait else{return nil}
        return .desk(first)
    }
    func careEnabled(_ kind:String)->Bool {
        guard s.armed,careTiming != .off,!["away","off"].contains(s.mode) else{return false}
        switch kind {
        case "water":return p.water
        case "eye":return p.eye
        case "stretch":return p.stretch
        case "smile":return p.smile
        case "breathing","posture":return true
        default:return false
        }
    }
    func queueCare(_ kind:String,at t:Double) {
        guard careEnabled(kind) else{return}
        var queue=s.pendingCare ?? [:]
        if queue[kind]==nil {queue[kind]=t;data.session.pendingCare=queue;dirty=true}
    }
    /// Drain multiple due timers without queuing a series of popups. Original
    /// clocks, habit entries and scoring continue to use individual identifiers.
    func gatherCare(at t:Double) {
        if let pending=s.pendingCare {
            let valid=pending.filter{careEnabled($0.key) && (0...14400).contains(t-$0.value) && day($0.value)==day(t)}
            if valid.count != pending.count {data.session.pendingCare=valid.isEmpty ? nil:valid;dirty=true}
        }
        let queued=data.notices.filter{CareWindow.order.contains($0.kind)}
        guard !queued.isEmpty else{return}
        data.notices.removeAll{CareWindow.order.contains($0.kind)}
        for item in queued where day(item.at)==day(t) {queueCare(item.kind,at:item.at)}
        dirty=true
    }
    func eligibleIdle(at t:Double,sample:ActivitySample)->CareWindow.Trigger? {
        let after=Double(p.awayMinutes)*60
        guard (careTiming == .restOrIdle || careTiming == .smart),s.mode=="auto",s.restStart==nil,
              !sample.unavailable,!sample.videoActivity,!sample.audio,
              !["meeting","player","game"].contains(sample.app),
              inactivity.phase == .away || inactivity.phase == .rested,
              let start=inactivity.observedInactivityStart,
              sample.idleSinceInteraction>=after,(after...after+30).contains(t-start)
        else{return nil}
        return .idle(start)
    }

    func beginCare(_ trigger:CareWindow.Trigger,at t:Double)->CareWindow? {
        guard careTiming != .off,let pending=s.pendingCare,!pending.isEmpty,
              (trigger.joinsReminder && careTiming == .smart) ||
                (s.lastCareAt.map({t-$0>=careGap || t<$0}) ?? true) else{return nil}
        let keys=CareWindow.order.filter{pending[$0] != nil && careEnabled($0)}
        guard !keys.isEmpty else{return nil}
        data.session.pendingCare=nil;data.session.lastCareAt=t
        data.session.lastCareItems=keys
        for key in keys {data.session.soft[key]=0}
        dirty=true
        return CareWindow(opened:t,trigger:trigger,items:keys)
    }
}

extension LifeHost {
    func careStatus(at t:Double)->String {
        let e=engine,s=e.s
        guard s.armed else{return "陪伴已暂停，恢复后继续计时"}
        if e.careTiming == .off {return "日常提醒已关闭"}
        if ["off","away"].contains(s.mode) {return "已离桌或收工，计时暂停"}
        let names=CareWindow.order.filter{s.pendingCare?[$0] != nil && e.careEnabled($0)}.compactMap{CareWindow.names[$0]}
        let queued=names.joined(separator:"、")
        let prefix=queued.isEmpty ? "":queued+"已到点 · "
        if mediaProtected {return prefix+"会议或播放结束后再提醒"}
        if e.inactivity.clockPaused || e.presence.key=="uncertain" {return prefix+"等待恢复操作"}
        if let live=overlay,!live.care.isEmpty {
            return "正在提醒 · "+live.care.compactMap{CareWindow.names[$0]}.joined(separator:"、")
        }
        if voice.active || assistant.busy || speech.current != nil {return prefix+"对话或播报结束后再提醒"}
        if (life.quietUntil ?? 0)>t || (planStore.state.autonomy.sprintMuteUntil?.timeIntervalSince1970 ?? 0)>t {
            return prefix+"免打扰中"
        }
        let minLeft=Double(s.cycleMinutes ?? settings.workMinutes)*60-s.desk
        if !queued.isEmpty {
            if e.careTiming == .rest || (s.due != nil && life.forceBreaks==true) {return prefix+"随休息页显示"}
            if e.careTiming == .restOrIdle {return prefix+"等待休息或连续 \(settings.awayMinutes) 分钟空闲"}
            if minLeft<=CareWindow.maxWait {return prefix+"随起身卡显示"}
            if let ready=e.nextCareAt(),ready>t {return prefix+"约 \(max(1,Int(ceil((ready-t)/60)))) 分钟后合并提醒"}
            return prefix+"等待短暂停顿"
        }
        let next=e.careIntervals.filter{$0.1}.map{($0.0,max(0,Double($0.2*60)-(s.soft[$0.0] ?? 0)))}
            .min{$0.1<$1.1}
        guard let next,let name=CareWindow.names[next.0] else{return "喝水、护眼、拉伸和微笑提醒均未开启"}
        if e.careTiming == .rest {return "仅在休息时合并提醒"}
        return name+" · 再用屏约 \(max(1,Int(ceil(next.1/60)))) 分钟到点"
    }

    func careSummary(at t:Double)->String {
        let names=engine.careIntervals.filter{$0.1}.map{(CareWindow.names[$0.0] ?? $0.0)+" \($0.2) 分钟"}
        var lines=[careStatus(at:t),"本轮久坐 \(Int(engine.s.desk/60)) / \(engine.s.cycleMinutes ?? settings.workMinutes) 分钟"]
        if engine.careTiming != .off {
            lines.append(engine.careTiming.rawValue+" · "+names.joined(separator:"、"))
            if let last=engine.s.lastCareAt,let items=engine.s.lastCareItems,engine.day(last)==engine.day(t) {
                lines.append("上次显示 "+UsageFormat.time(Date(timeIntervalSince1970:last),engine.cal)+" · "+items.compactMap{CareWindow.names[$0]}.joined(separator:"、"))
            }
        }
        return lines.joined(separator:"\n")
    }

    func nextCareTrigger(at t:Double,sample:ActivitySample)->CareWindow.Trigger? {
        if focusRest,let end=focusEnd {return .focus(end)}
        if [.smart,.restOrIdle].contains(engine.careTiming),!engine.inactivity.suspendPrompts,
           let current=careWindow,!sample.unavailable,!mediaProtected,!voice.active,!assistant.busy,
           (life.quietUntil ?? 0)<=t,(planStore.state.autonomy.sprintMuteUntil?.timeIntervalSince1970 ?? 0)<=t {
            if current.trigger.returned && (0..<CareWindow.displaySeconds).contains(t-current.opened) {
                return current.trigger
            }
            if (current.trigger.idle || current.trigger.onDesk),let gap=engine.inactivity.recent,
               (0...30).contains(t-gap.ended),current.opened>gap.ended-Double(gap.seconds),current.opened<gap.ended,
               !(engine.s.pendingCare?.isEmpty==false) {
                // The whole card fell inside an observed absence. Re-offer it
                // once, silently, without restarting any clock or granting credit.
                let keys=current.items.filter{engine.careEnabled($0) && !(gap.reset && $0=="eye")}
                if !keys.isEmpty {
                    let trigger=CareWindow.Trigger.returned(gap.ended)
                    careWindow=CareWindow(opened:t,trigger:trigger,items:keys)
                    return trigger
                }
            }
        }
        if engine.careTiming == .restOrIdle {return engine.eligibleIdle(at:t,sample:sample)}
        guard engine.careTiming == .smart,engine.s.armed,!engine.inactivity.suspendPrompts,
              engine.presence.screen,sample.idleSinceInteraction<90,
              engine.s.due==nil,engine.s.restStart==nil,!sample.unavailable,!mediaProtected,
              (life.quietUntil ?? 0)<=t,(planStore.state.autonomy.sprintMuteUntil?.timeIntervalSince1970 ?? 0)<=t
              else{return nil}
        if let current=careWindow,current.trigger.onDesk,
           (0..<CareWindow.displaySeconds).contains(t-current.opened) {return current.trigger}
        guard speech.current==nil else{return nil}
        return engine.smartTrigger(at:t,sample:sample)
    }
    /// Deciding when to surface care is independent of the audio switch.
    func careFor(_ trigger:CareWindow.Trigger,at t:Double,sample:ActivitySample)->CareWindow? {
        guard engine.s.armed,!sample.unavailable,!mediaProtected,!voice.active,!assistant.busy,
              engine.careTiming != .off,!["meeting","away","off","paper"].contains(engine.s.mode) else{return nil}
        if let current=careWindow,current.trigger==trigger {
            let items=current.items.filter(engine.careEnabled)
            if items.isEmpty {return nil}
            if !trigger.joinsReminder && (trigger.idle || engine.s.restStart==nil) {
                guard (0..<((trigger.onDesk || trigger.returned) ? CareWindow.displaySeconds:14)).contains(t-current.opened) else{return nil}
            }
            return CareWindow(opened:current.opened,trigger:trigger,items:items)
        }
        if case .rest=trigger,let old=careWindow,old.trigger.joinsReminder,
           case .due(let due)=old.trigger,engine.s.due==due {
            let card=CareWindow(opened:old.opened,trigger:trigger,items:old.items.filter(engine.careEnabled))
            careWindow=card
            return card.items.isEmpty ? nil:card
        }
        if let next=engine.beginCare(trigger,at:t) {
            careWindow=next
            return next
        }
        return nil
    }
    func canSpeakCare(_ card:CareWindow,at t:Double)->Bool {
        !card.trigger.returned && life.careVoice==true && engine.careTiming != .off && !silent(at:t) && !silent(at:card.opened) &&
        !voice.active && !assistant.busy && !mediaProtected && speech.current==nil &&
        (0...2).contains(t-card.opened)
    }
}

struct CareSettings:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var preferences:LifePreferencesState
    init(host:LifeHost){self.host=host;preferences=host.preferencesState}
    var body:some View {
        let timing=preferences.life.careTiming ?? .smart
        VStack(alignment:.leading,spacing:10){
            Picker(L("提醒时机"),selection:Binding(get:{timing},set:{value in
                host.editLife{$0.careTiming=value};host.requestTick(urgent:true)
            })){ForEach(CareTiming.allCases,id:\.self){Text(L($0.rawValue)).tag($0)}}
                .pickerStyle(.segmented).frame(maxWidth:535)
            Toggle(L("语音播报合并的休息提醒"),isOn:Binding(get:{preferences.life.careVoice==true},set:{enabled in
                host.editLife{$0.careVoice=enabled};host.requestTick(urgent:true)
            })).disabled(timing == .off)
            Text(explanation(timing)).font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if timing != .off {
                TimelineView(.periodic(from:.now,by:5)){clock in
                    VStack(alignment:.leading,spacing:5) {
                        Label(host.careStatus(at:clock.date.timeIntervalSince1970),systemImage:"timer")
                            .font(.system(size:14,weight:.medium)).foregroundStyle(.tint)
                        if let last=host.engine.s.lastCareAt,let items=host.engine.s.lastCareItems {
                            Text(L("上次显示 "+PlanClock.stamp(Date(timeIntervalSince1970:last),calendar:host.engine.cal)+" · "+items.compactMap{CareWindow.names[$0]}.joined(separator:"、")))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                LazyVGrid(columns:[GridItem(.adaptive(minimum:216),alignment:.leading)],alignment:.leading,spacing:8){
                    interval("喝水",\.waterMinutes,15...240,preferences.settings.water)
                    interval("护眼",\.eyeMinutes,5...120,preferences.settings.eye)
                    interval("拉伸",\.stretchMinutes,15...180,preferences.settings.stretch)
                    interval("微笑",\.smileMinutes,30...360,preferences.settings.smile)
                }
            }
        }
    }
    private func interval(_ title:String,_ key:WritableKeyPath<Settings,Int>,_ range:ClosedRange<Int>,_ enabled:Bool)->some View {
        Stepper(L("\(title)每 \(preferences.settings[keyPath:key]) 分钟"),value:Binding(
            get:{preferences.settings[keyPath:key]},set:{value in host.editPrefs{$0[keyPath:key]=value}}
        ),in:range,step:5).disabled(!enabled).monospacedDigit()
    }
    private func explanation(_ timing:CareTiming)->String {
        switch timing {
        case .smart:return "到点后优先等停顿 15 秒。连续使用时等 3 分钟再轻提醒，临近起身时合并显示。两批轻提醒至少间隔 \(Int(host.engine.careGap/60)) 分钟。会议、播放、离席时暂缓，按你设置的静音时段保持安静。"
        case .restOrIdle:return "开始休息或连续 \(preferences.settings.awayMinutes) 分钟没有操作时提醒。两批至少间隔 45 分钟。"
        case .rest:return "只在休息时提醒。两批至少间隔 45 分钟。"
        case .off:return "暂停日常提醒，手动设置的日程和闹钟仍然有效。"
        }
    }
}
