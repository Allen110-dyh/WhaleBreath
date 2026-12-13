import Foundation

/// A short, volatile sequence of roles. It contains no paths, titles, bundle identifiers or keys.
struct ContextFlow {
    private var current:AppKind?
    private var started=0.0
    private var recent:[(role:AppKind,left:Double)]=[]
    private var disconnected:Double?
    private(set) var related=false

    static func allows(_ input:ActivitySample,prefs:ForegroundPreferences)->Bool {
        guard input.externalForeground,!input.unavailable,prefs.enabled else{return false}
        let bundle=input.bundle.lowercased()
        if let category=prefs.categoryOverrides[bundle],category != .research && category != .work && category != .study {return false}
        return FrontApp.current(input,presence:"",phase:.active,enabled:true,prefs:prefs) != nil
    }

    mutating func update(_ input:ActivitySample,presence:Presence,timestamp t:Double,
                         planned:Bool,transitions:Int,enabled:Bool) {
        guard enabled,!input.videoActivity,!input.audio,input.idleSinceInteraction<90 else{self=Self();return}
        let role=AppKind.classify(input,presence:presence.key)
        guard [.document,.literature,.simulation,.coding,.browser,.ai].contains(role) else {
            self=Self();return
        }
        // A bunch of activations between samples is ambiguous. A same-tool window
        // hop gives no evidence of a return to the paper or experiment either.
        if transitions>1 || (current != nil && transitions>0 && (t-started<4 || current==role)) {
            recent.removeAll(keepingCapacity:true);disconnected=t;started=t
        }
        if current != role {
            if let current,t-started>=4 {recent.append((current,t))}
            current=role;started=t
        }
        recent.removeAll{t-$0.left>120}
        guard recent.count>=2,disconnected.map({t-$0>=25}) ?? true,
              role != .browser || t-started<=45 else {related=false;return}
        let roles=Set(recent.map(\.role)+[role])
        let reference=roles.contains(.literature) || roles.contains(.simulation)
        let writing=roles.contains(.document) || roles.contains(.coding)
        // Repeated switching inside just one app or between AI and a browser
        // never satisfies this, even in a scheduled research block.
        let pair=reference && (writing || roles.contains(.ai))
        let workChain=writing && roles.count>=3 && (planned || reference)
        related=(pair || workChain) && (role != .browser || writing || planned)
    }
}
