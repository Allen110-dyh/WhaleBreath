import Foundation

// Older archives contain application classes. New time records contain purposes
// only. There is no app-name mapping in the activity database for a new record.
extension AppKind {
    static let purposes:[Self]=[.research,.work,.study,.meeting,.communication,.leisure,.daily,.rest,.waiting,.idle]
    static let assignable:[Self]=purposes.filter{!$0.absent}

    var defaultPurpose:Self {
        switch self {
        case .simulation,.literature:return .research
        case .coding,.document,.ai:return .work
        case .video,.game:return .leisure
        case .course:return .study
        case .browser,.other:return .daily
        default:return self
        }
    }
    var anonymous:FrontApp {
        let usage=defaultPurpose
        return FrontApp(bundle:"",name:usage.rawValue,kind:usage)
    }
}

struct PurposeResolver {
    private var lastStrong:(kind:AppKind,at:Date)?
    private var lastSample:Date?
    mutating func reset(){lastStrong=nil;lastSample=nil}

    mutating func classify(_ input:ActivitySample,engine:HabitEngine,prefs:ForegroundPreferences,
                           enabled:Bool,at now:Date,planned:LifeDomain?,resting:Bool)->FrontApp? {
        guard let app=FrontApp.current(input,presence:engine.presence.key,phase:engine.inactivity.phase,
                                       enabled:enabled,prefs:prefs) else{reset();return nil}
        if let prior=lastSample,!(0...6).contains(now.timeIntervalSince(prior)) || !engine.cal.isDate(prior,inSameDayAs:now) {reset()}
        lastSample=now
        let presence=engine.presence.key
        let kind=app.kind
        if resting && !input.videoActivity && !input.audio && !["meeting","meetingApp","course"].contains(presence) {
            lastStrong=nil
            return AppKind.rest.anonymous
        }
        if kind.absent {lastStrong=nil;return kind.anonymous}
        if let explicit=prefs.categoryOverrides[input.bundle.lowercased()] {
            lastStrong=nil
            return explicit.anonymous
        }
        if ["meeting","meetingApp"].contains(presence) || kind == .meeting {
            lastStrong=nil;return AppKind.meeting.anonymous
        }
        if presence=="course" || kind == .course {lastStrong=nil;return AppKind.study.anonymous}
        if presence=="work" && (engine.s.mode=="work" || engine.data.appRules[input.bundle]=="work") {
            lastStrong=nil
            return (planned == .research ? AppKind.research:.work).anonymous
        }
        if presence=="leisure" || kind == .game || kind == .video {
            lastStrong=nil;return AppKind.leisure.anonymous
        }
        if kind == .communication {return AppKind.communication.anonymous}
        let inWorkGroup=[AppKind.document,.coding,.simulation,.literature,.browser,.ai].contains(kind)
        if inWorkGroup && planned == .horizon {
            lastStrong=(.study,now);return AppKind.study.anonymous
        }
        if kind == .simulation || kind == .literature || (inWorkGroup && (planned == .research || engine.attention.coordinated)) || presence=="reference" {
            lastStrong=(.research,now);return AppKind.research.anonymous
        }
        if inWorkGroup,let last=lastStrong,(0...120).contains(now.timeIntervalSince(last.at)) {
            return last.kind.anonymous
        }
        if kind == .browser && (presence=="work" || engine.attention.mode == .focused) {return AppKind.work.anonymous}
        return kind.anonymous
    }
}

/// Keep exact, consented time intervals for totals and range deletion. Old rows
/// are classified in memory only. Never infer activity in a missing interval.
enum PurposeTimeline {
    static func normalized(_ rows:[ForegroundSpan],calendar:Calendar)->[ForegroundSpan] {
        var output=[ForegroundSpan]()
        var prior:(kind:AppKind,at:Date)?
        for row in rows where row.end>row.start {
            if let end=output.last?.end,(!calendar.isDate(end,inSameDayAs:row.start) || row.start.timeIntervalSince(end)>6) {prior=nil}
            var kind=row.app.kind.defaultPurpose
            if !row.app.bundle.isEmpty {
                if [.document,.coding,.ai,.browser].contains(row.app.kind),
                   let anchor=prior,(0...120).contains(row.start.timeIntervalSince(anchor.at)),row.seconds<=120 {
                    kind=anchor.kind
                }
                if [.simulation,.literature,.course].contains(row.app.kind) {prior=(kind,row.end)}
            }
            if kind.absent || [.leisure,.meeting].contains(kind){prior=nil}
            var start=row.start
            let app=kind.anonymous
            while start<row.end {
                let end=min(row.end,calendar.dateInterval(of:.day,for:start)?.end ?? row.end)
                guard end>start else{break}
                if let previous=output.last,previous.end==start,previous.app==app,calendar.isDate(previous.start,inSameDayAs:start) {
                    output[output.count-1].end=end
                } else {
                    output.append(ForegroundSpan(start:start,end:end,app:app))
                }
                start=end
            }
        }
        return output
    }
}

/// A display block may contain short interruptions. Its clock extent is used
/// solely for placement. All counts come from the original recorded seconds.
struct ActivityBlock:Identifiable,Equatable {
    var start:Date
    var end:Date
    var totals:[AppKind:Double]
    var id:Date{start}
    init(_ row:ForegroundSpan) {
        start=row.start;end=row.end;totals=[row.app.kind.defaultPurpose:row.seconds]
    }
    var seconds:Double {totals.values.reduce(0,+)}
    var ranked:[(key:AppKind,value:Double)] {
        totals.sorted{a,b in a.value==b.value ? a.key.rawValue<b.key.rawValue:a.value>b.value}
    }
    var kind:AppKind {
        guard let top=ranked.first,top.value>=seconds*0.6 else{return .mixed}
        return top.key
    }
    var title:String {kind.rawValue+(totals.count>1 && kind != .mixed ? "为主":"")}
    var labelSeconds:Double {totals[kind] ?? seconds}
    var breakdown:String {
        ranked.map{$0.key.rawValue+" "+UsageFormat.duration($0.value)}.joined(separator:" · ")
    }
    var subline:String {
        let main=kind
        let rest=ranked.filter{$0.key != main}
        let parts=rest.prefix(2).map{piece in
            let value=piece.value>=60 ? "\(Int(piece.value/60))分":"\(max(1,Int(piece.value)))秒"
            return piece.key.rawValue+" "+value
        }
        return parts.joined(separator:"  ·  ")+(rest.count>2 ? " 等":"")
    }
    var row:ForegroundSpan {ForegroundSpan(start:start,end:end,app:kind.anonymous)}
    var hasGaps:Bool {end.timeIntervalSince(start)-seconds>1}
    mutating func include(_ next:Self){
        start=min(start,next.start);end=max(end,next.end)
        for (key,value) in next.totals {totals[key,default:0]+=value}
    }
    private func adjacent(_ other:Self)->Bool {
        let gap=other.start.timeIntervalSince(end)
        guard gap >= -0.001,gap<=75 else{return false}
        if kind.absent || other.kind.absent {return kind==other.kind && gap<1}
        return true
    }

    /// Work in wall-clock order. Keep sustained changes, meetings and rest
    /// boundaries, then roll neighboring short switches up at the current zoom.
    static func byDay(_ rows:[ForegroundSpan],calendar:Calendar)->[Self] {
        let grouped=Dictionary(grouping:rows){calendar.startOfDay(for:$0.start)}
        return grouped.keys.sorted().flatMap{group(grouped[$0] ?? [])}
    }
    static func group(_ rows:[ForegroundSpan],pointsPerHour:Double=112)->[Self] {
        let target=max(540,min(1500,18*3600/max(1,pointsPerHour)))
        let anchor=max(240,min(600,target*0.55))
        var runs=[Self]()
        for row in rows where row.end>row.start {
            let block=Self(row)
            if let last=runs.last,last.kind==block.kind,last.adjacent(block) {
                runs[runs.count-1].include(block)
            }else{runs.append(block)}
        }
        var clusters=[Self](),short:Self?
        func flush(){
            if let part=short {clusters.append(part);short=nil}
        }
        for next in runs {
            if let waiting=short,!waiting.adjacent(next) {flush()}
            if next.seconds>=anchor || next.kind.absent || (next.kind == .meeting && next.seconds>=120) {
                flush();clusters.append(next)
            } else {
                if short==nil {short=next}
                else {short?.include(next)}
                if let part=short,part.seconds>=target {flush()}
            }
        }
        flush()
        var result=[Self]()
        for i in clusters.indices {
            let next=clusters[i]
            if let last=result.last,last.adjacent(next),
               !(last.kind == .meeting && last.seconds>=120),!(next.kind == .meeting && next.seconds>=120) {
                let same=last.kind==next.kind
                let tiny=min(last.seconds,next.seconds)<min(150,target/4)
                let joinsFollowing=i+1<clusters.count && next.kind==clusters[i+1].kind && next.adjacent(clusters[i+1])
                if same || (tiny && !joinsFollowing) || (last.kind == .mixed && last.seconds<target && next.seconds<target) {
                    result[result.count-1].include(next);continue
                }
            }
            result.append(next)
        }
        return result
    }
}
