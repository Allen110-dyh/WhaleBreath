import Foundation

/// The foreground app owns playback. This policy only decides how to present our own window.
struct VideoRestPolicy {
    private var cycle: Double?
    private var selectedApp: String?
    private var immersive = false
    private var lastSignal: (app: String, time: Double)?
    private(set) var visible = false
    private(set) var protectAudio = false

    static func eligible(_ category: String, _ bundle: String) -> Bool {
        !bundle.isEmpty && (category == "browser" || category == "player")
    }

    mutating func reset() { self = VideoRestPolicy() }

    private mutating func enter(_ start: Double?) {
        if cycle != start { reset(); cycle=start }
    }

    mutating func choose(keep: Bool, start: Double?, category: String, bundle: String, enabled: Bool) {
        guard start != nil, enabled, Self.eligible(category,bundle) else { return }
        enter(start)
        selectedApp=keep ? bundle : nil
        immersive = !keep
        visible=keep
        if keep { protectAudio=true }
    }

    mutating func update(start: Double?, at t: Double, input: ActivitySample,
                         enabled: Bool, declaredVideo: Bool, quietContext: Bool, allowAutomatic:Bool=true) {
        enter(start)
        guard start != nil else { visible=false; return }
        if input.unavailable || !Self.eligible(input.app,input.bundle) {
            selectedApp=nil;lastSignal=nil;visible=false;return
        }
        if !input.externalForeground {visible=false;lastSignal=nil;return}
        if let pinned=selectedApp,pinned != input.bundle {selectedApp=nil}
        if lastSignal?.app != input.bundle {lastSignal=nil}
        // A muted or unrecognized player may still be running. Do not let a second
        // audio app seize playback while the user decides whether to keep the picture.
        if enabled {protectAudio=true}
        let reported=input.videoActivity || declaredVideo
        if reported { lastSignal=(input.bundle,t);protectAudio=true }
        let briefGap=lastSignal.map{$0.app==input.bundle && (0...3).contains(t-$0.time)} ?? false
        visible=enabled && !immersive && !quietContext && (selectedApp==input.bundle || (allowAutomatic && (reported || briefGap)))
        if !enabled {selectedApp=nil}
    }
}
