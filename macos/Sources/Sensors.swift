import AppKit
import CoreGraphics
import IOKit

struct SensorSession: Equatable, Sendable {
    var locked:Bool?
    var sleeping = false
    var displayOff = false
}

/// Activation notifications catch two app changes that occur inside a single
/// timer tick. Sampling the same PID again must not count it a second time.
struct ForegroundChanges {
    private var process: pid_t?
    private var changes = 0

    mutating func note(_ pid:pid_t) {
        guard pid>0,pid != process else{return}
        if process != nil {changes = min(16,changes+1)}
        process=pid
    }

    mutating func take(_ pid:pid_t) -> Int {
        note(pid)
        defer {changes=0}
        return changes
    }
}

final class Sensors: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.whalebreath.activity", qos: .utility)
    private var initialLocked:Bool?
    private var lastExternal=""
    private var lastExternalApp:NSRunningApplication?
    private let media=MediaActivity()
    private var activations=ForegroundChanges()
    private var windowPID:pid_t?
    private var windowAt = -Double.infinity
    private var currentWindow:UInt32?
    private var category="other"
    private var hid:io_service_t?
    deinit { if let hid, hid != 0 { IOObjectRelease(hid) } }

    func snapshot(at time:Double, session:SensorSession, nearBreak:Bool, awayAfter:Double,
                  passiveLimit:Double, watchTyping:Bool,monitorWindows:Bool=true) async -> ActivitySample {
        await withCheckedContinuation { continuation in
            queue.async {
                let snapshot = self.sample(time, session: session, nearBreak: nearBreak,
                                           awayAfter: awayAfter, passiveLimit: passiveLimit, watchTyping: watchTyping,monitorWindows:monitorWindows)
                continuation.resume(returning: snapshot)
            }
        }
    }

    private func sample(_ t:Double, session:SensorSession, nearBreak:Bool, awayAfter:Double,
                        passiveLimit:Double, watchTyping:Bool,monitorWindows:Bool) -> ActivitySample {
        dispatchPrecondition(condition: .onQueue(queue))
        if initialLocked == nil {
            let status = CGSessionCopyCurrentDictionary() as? [String:Any]
            initialLocked = status?["CGSSessionScreenIsLocked"] as? Bool ?? false
        }
        if (session.locked ?? initialLocked ?? false) || session.sleeping || session.displayOff {
            activations=ForegroundChanges();currentWindow=nil;windowPID=nil
            return ActivitySample(idle:3600,unavailable:true)
        }
        if hid == nil { hid = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem")) }
        let idle:Double
        if let hid,hid != 0,let n=IORegistryEntryCreateCFProperty(hid,"HIDIdleTime" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? NSNumber {
            idle=n.doubleValue/1_000_000_000
        } else {
            let inputTypes:[CGEventType] = [.keyDown,.flagsChanged,.mouseMoved,.scrollWheel,.leftMouseDown,.leftMouseDragged,.rightMouseDown,.otherMouseDown]
            idle=inputTypes.map {CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:$0)}.min() ?? 3600
        }
        let application=NSWorkspace.shared.frontmostApplication
        let front=(application?.bundleIdentifier ?? "").lowercased()
        let external=Self.external(front)
        if external,let application,application.processIdentifier != lastExternalApp?.processIdentifier || front != lastExternal {
            lastExternal=front
            lastExternalApp=application
            category=Self.category(for:front,app:application)
        }

        // A stationary pointer need not mean absence. Read event ages only.
        var seconds=idle.isFinite ? max(0,idle):3600
        if seconds>=80 {
            for type in [CGEventType.keyDown,.flagsChanged,.mouseMoved,.leftMouseDown,.rightMouseDown,
                         .otherMouseDown,.scrollWheel,.leftMouseDragged,.rightMouseDragged,.otherMouseDragged] {
                let age=CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:type)
                if age.isFinite,age>=0 {seconds=min(seconds,age)}
            }
        }
        var playback=MediaActivity.Playback()
        var changes=0
        if external,let application {
            let pid=application.processIdentifier
            if monitorWindows {
                changes=activations.take(pid)
                if windowPID != pid || (seconds<=2 && !(0..<0.85).contains(t-windowAt)) {
                    windowPID=pid
                    windowAt=t
                    currentWindow=Self.windowID(owner:pid)
                }
            }
            let passiveCheck = seconds>=awayAfter-3 && seconds<passiveLimit
            if ["browser","player","meeting"].contains(category), seconds<passiveLimit,
               monitorWindows || nearBreak || passiveCheck {
                playback=media.playback(in:application,category:category,at:t,refresh:nearBreak ? 4:12)
            }
        }
        if !monitorWindows {
            activations=ForegroundChanges();currentWindow=nil;windowPID=nil
        }
        let queryTyping=watchTyping || (monitorWindows && category=="browser")
        let typing=queryTyping && external ? CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:.keyDown):nil
        return ActivitySample(app:category,idle:seconds,audio:playback.audio,bundle:lastExternal,
                              videoActivity:playback.video,externalForeground:external,keyIdle:typing,
                              windowID:external ? currentWindow:nil,activationChanges:changes)
    }

    func activated(pid:pid_t,bundle:String) {
        guard Self.external(bundle.lowercased()) else{return}
        queue.async {self.activations.note(pid)}
    }

    static func external(_ id:String) -> Bool {
        !id.isEmpty && id != "org.whalebreath.desktop" && !id.hasPrefix("local.whalebreath.") &&
            !["com.apple.loginwindow","com.apple.controlcenter","com.apple.notificationcenterui",
              "com.apple.dock","com.apple.systemuiserver","com.apple.spotlight",
              "com.apple.windowmanager","com.apple.securityagent"].contains(id)
    }

    static func category(for id:String,app:NSRunningApplication?=nil) -> String {
        let bundle=id.lowercased()
        func has(_ terms:[String])->Bool {terms.contains(where:bundle.contains)}
        if has(["openai.codex","openai.chat","anthropic.claude","deepseek","doubao","yuanbao",
                "todesktop.230313mzl4w4u92","cursor","chatgpt","google.gemini","perplexity"]) {return "ai"}
        if has(["zotero","microsoft.word","wpsoffice","kingsoft","apple.preview","acrobat","pdfexpert",
                "apple.iwork","microsoft.powerpoint","microsoft.excel","texstudio","texshop","obsidian",
                "typora","skim-app","marginnote","goodnotes","notion.id","overleaf","adobe.illustrator"]) {return "document"}
        if has(["zoom.us","us.zoom","wemeet","tencentmeeting","microsoft.teams","webex","facetime"]) {return "meeting"}
        if has(["safari","chrome","chromium","firefox","edgemac","thebrowser","brave.browser","vivaldi",
                "openai.atlas","qqbrowser","com.kagi.kagimacork","zen-browser"]) {return "browser"}
        if has(["iina","videolan","quicktime","bilibili","tv.danmaku","iqiyi","apple.tv","infuse","mpv",
                "douyin","tencent.video","tencent.tenvideo","netflix","youku","tiktok"]) {return "player"}
        if has(["terminal","iterm","vscode","jetbrains","mathworks","comsol","xcode","rstudio",
                "ghostty","jupyter","python.launcher","positron","sublimetext","windsurf"]) {return "development"}
        if has(["xinwechat","wechat","telegram","whatsapp","tinyspeck.slack","tencent.qq","apple.ichat","discord"]) {return "communication"}
        if has(["riotgames.leagueoflegends","minecraftlauncher","roblox","mihoyo","hoyoverse"]) {return "game"}
        if let url=app?.bundleURL,let bundle=Bundle(url:url),
           let type=bundle.object(forInfoDictionaryKey:"LSApplicationCategoryType") as? String,
           type.hasPrefix("public.app-category."),type.hasSuffix("games") {return "game"}
        return "other"
    }

    static func windowID(owner:pid_t) -> UInt32? {
        precondition(!Thread.isMainThread)
        guard let windows=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [NSDictionary] else{return nil}
        return firstDocumentWindow(owner:owner,windows:windows)
    }

    static func firstDocumentWindow(owner:pid_t,windows:[NSDictionary]) -> UInt32? {
        for row in windows {
            guard (row[kCGWindowOwnerPID] as? NSNumber)?.int32Value == owner,
                  (row[kCGWindowLayer] as? NSNumber)?.intValue == 0,
                  (row[kCGWindowAlpha] as? NSNumber)?.doubleValue ?? 1 > 0.01,
                  let bounds = row[kCGWindowBounds] as? NSDictionary,
                  let rect=CGRect(dictionaryRepresentation:bounds as CFDictionary),
                  rect.width >= 180,rect.height >= 100,
                  let number=(row[kCGWindowNumber] as? NSNumber)?.uint32Value else {continue}
            return number
        }
        return nil
    }
}

