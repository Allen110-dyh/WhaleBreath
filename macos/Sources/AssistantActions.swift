import Foundation

enum WhaleIntent: String, Codable, CaseIterable {
    case timer, at, daily, weekdays, note, pause, retime, cancelLast, morningTime, eveningTime
    var routine: RoutineKind? {
        switch self {
        case .morningTime: return .morning
        case .eveningTime: return .evening
        default: return nil
        }
    }
}

struct WhaleAction: Codable, Equatable {
    var kind:WhaleIntent, text:String, minutes:Int, when:String
    init(_ kind:WhaleIntent,_ text:String="",minutes:Int=0,when:String=""){
        self.kind=kind;self.text=text;self.minutes=minutes;self.when=when
    }
    var suggestion:String? {
        guard !text.isEmpty,!AssistantPrivacy.containsSecret(text),text.count<=180,!text.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains) else{return nil}
        switch kind {
        case .timer:return (1...1440).contains(minutes) ? "\(minutes) 分钟后可以"+text:nil
        case .at:return when.range(of:#"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$"#,options:.regularExpression) != nil ? when+" 可以"+text:nil
        case .daily:return LocalClock.minutes(when) != nil ? "每天 "+when+" 可以"+text:nil
        case .weekdays:return LocalClock.minutes(when) != nil ? "工作日 "+when+" 可以"+text:nil
        case .note:return "回来先做「"+text+"」"
        case .pause:return "停笔时可以"+text
        case .retime,.cancelLast,.morningTime,.eveningTime:return nil
        }
    }
}
struct WorkSlip: Codable, Equatable { var id=UUID().uuidString;var text:String,created:Double }
struct PauseObservation {let cue:String,app:String,since:Double;var lastKey:Double?}
struct Edit<T: Codable & Equatable>: Codable { var before:T?,after:T? }
struct AssistantMemory: Codable { var note: WorkSlip?, pause: WorkSlip? }

struct AssistantPlan: Codable {
    var type:String,reply:String,actions:[WhaleAction]
    private static func approval(_ sentence:String)->Bool {
        sentence.range(of:#"(?:是否|要不要|需不需要|需要我|要我|可以帮你).{0,24}(?:执行|创建|设置|添加|采纳|落实|安排|开始|提醒|继续|代办|展开|详细说).{0,30}(?:[？?]|吗|呢)|(?:确认|采纳|同意)后.{0,8}(?:执行|生效|设置|计时)|(?:请|等你)(?:点击|先)?确认.{0,8}(?:安排|执行|开始)|^(?:请确认(?:一下)?[。！!]?|(?:你)?确认(?:吗|么)[？?]?)$|(?:would you like me to|shall I) (?:set|create|schedule|proceed|apply)"#,options:[.regularExpression,.caseInsensitive]) != nil
    }
    var asksForApproval:Bool {Self.approval(reply)}
    var answerText:String {
        guard asksForApproval else{return reply}
        return reply.replacingOccurrences(of:#"([。！？!?])"#,with:"$1\n",options:.regularExpression)
            .split(whereSeparator:\.isNewline).map{String($0).trimmingCharacters(in:.whitespaces)}
            .filter{!Self.approval($0)}.joined(separator:"\n")
    }
}
struct DeskError: LocalizedError {
    let message:String
    let needsKeychainAccess:Bool
    init(_ message:String, needsKeychainAccess:Bool=false) {
        self.message=message
        self.needsKeychainAccess=needsKeychainAccess
    }
    var errorDescription:String? {message}
}
enum AssistantPrivacy {
    static func containsSecret(_ text:String)->Bool {
        text.range(of:#"(?i)(?:sk-(?:proj-|svcacct-)?[a-z0-9_-]{12,}|bearer\s+[a-z0-9_.-]{12,}|AIza[a-z0-9_-]{25,})"#,options:.regularExpression) != nil
    }
}
enum AssistantDates {
    static func stamp(_ t:Double,cal:Calendar)->String {
        let c=cal.dateComponents([.year,.month,.day,.hour,.minute],from:Date(timeIntervalSince1970:t))
        return String(format:"%04d-%02d-%02d %02d:%02d",c.year ?? 0,c.month ?? 0,c.day ?? 0,c.hour ?? 0,c.minute ?? 0)
    }
    static func date(_ text:String,cal:Calendar)->Double? {
        guard text.range(of:#"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$"#,options:.regularExpression) != nil else{return nil}
        let c=text.split(whereSeparator:{"- :".contains($0)}).compactMap{Int($0)}
        guard c.count==5,let d=cal.date(from:DateComponents(year:c[0],month:c[1],day:c[2],hour:c[3],minute:c[4])),
              stamp(d.timeIntervalSince1970,cal:cal)==text else{return nil}
        return d.timeIntervalSince1970
    }
}
extension HabitEngine {
    func advancePauseCue(_ t:Double,input:ActivitySample,allow:Bool) {
        guard let cue=data.assistant.pause else{typingWindow=nil;return}
        if t<cue.created || t-cue.created>4*3600 {data.assistant.pause=nil;typingWindow=nil;dirty=true;return}
        guard allow,s.armed,input.externalForeground,!input.unavailable,presence.screen,
              !["off","away","meeting","meetingApp","player","leisure","webVideo","course","media"].contains(presence.key),
              s.due==nil,s.restStart==nil,let idle=input.keyIdle,idle.isFinite,idle>=0 else{typingWindow=nil;return}
        if typingWindow?.cue != cue.id || typingWindow?.app != input.bundle {
            typingWindow=PauseObservation(cue:cue.id,app:input.bundle,since:t);return
        }
        let keyTime=t-idle
        if keyTime>(typingWindow?.since ?? t) && keyTime>cue.created+0.25 && idle<=2 {typingWindow?.lastKey=keyTime}
        guard let previous=typingWindow?.lastKey,abs(previous-keyTime)<1.2,(5...30).contains(idle),input.idle>=3 else{return}
        data.notices.removeAll{$0.kind=="assistantPause"};notify("assistantPause","正好停笔了",cue.text,t)
        data.assistant.pause=nil;typingWindow=nil;dirty=true
    }
    func offerReturnNote(at t:Double) {
        guard let n=data.assistant.note else{return}
        data.notices.removeAll{$0.kind=="returnNote"};notify("returnNote","回来先做这一件",n.text,t)
    }
    func carryPauseIntoBreak(at t:Double) {
        let pending=data.assistant.pause
        let shown=data.notices.last{$0.kind=="assistantPause" && (0...900).contains(t-$0.at)}
        if let pending,(0...14400).contains(t-pending.created) {data.session.breakInstruction=pending.text}
        else if let shown {data.session.breakInstruction=shown.body}
        if pending != nil || shown != nil {
            data.assistant.pause=nil;typingWindow=nil
            data.notices.removeAll{$0.kind=="assistantPause"};dirty=true
        }
    }
    func clearWorkSlip(_ id:String) {
        if data.assistant.note?.id==id {data.assistant.note=nil;data.notices.removeAll{$0.kind=="returnNote"};dirty=true}
        if data.assistant.pause?.id==id {data.assistant.pause=nil;typingWindow=nil;dirty=true}
    }
}

struct BreakIdea: Codable {let id:String,kind:String,text:String}
struct ActivityCards {
    private let ideas:[BreakIdea]
    init(file:URL?=WhaleResources.url(forResource:"stretchly-ideas",withExtension:"json",subdirectory:"ThirdParty")){
        if let file,let bytes=try? Data(contentsOf:file),let list=try? JSONDecoder().decode([BreakIdea].self,from:bytes){ideas=list}else{ideas=[]}
    }
    func idea(_ kind:String,at t:Double)->BreakIdea? {
        let group=ideas.filter{$0.kind==kind}
        guard !group.isEmpty,t.isFinite,t>=0 else{return nil}
        return group[Int(t/60)%group.count]
    }
}

