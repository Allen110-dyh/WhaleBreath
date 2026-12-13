import AppKit
import Carbon
import SwiftUI

enum AppShortcut:String,CaseIterable,Codable,Identifiable {
    case optionShiftSpace,controlShiftSpace,controlOptionR,controlShiftR
    case optionSpace,controlShiftK,controlOptionK,off
    var id:Self{self}
    var title:String {
        switch self {
        case .optionShiftSpace:return "⌥⇧空格"
        case .controlShiftSpace:return "⌃⇧空格"
        case .controlOptionR:return "⌃⌥R"
        case .controlShiftR:return "⌃⇧R"
        case .optionSpace:return "⌥空格"
        case .controlShiftK:return "⌃⇧K"
        case .controlOptionK:return "⌃⌥K"
        case .off:return "关闭"
        }
    }
    var code:UInt32 {
        switch self {
        case .controlOptionR,.controlShiftR:return UInt32(kVK_ANSI_R)
        case .controlOptionK,.controlShiftK:return UInt32(kVK_ANSI_K)
        default:return UInt32(kVK_Space)
        }
    }
    var modifiers:UInt32 {
        switch self {
        case .optionShiftSpace:return UInt32(optionKey | shiftKey)
        case .controlShiftSpace,.controlShiftR,.controlShiftK:return UInt32(controlKey | shiftKey)
        case .controlOptionR,.controlOptionK:return UInt32(controlKey | optionKey)
        case .optionSpace:return UInt32(optionKey)
        case .off:return 0
        }
    }

    // The live system list and the input-source preferences do not always agree.
    // Reserve the union. Carbon uses a different modifier mask from Cocoa.
    static func reserved(symbolic:[[String:Any]],preferences:[String:Any])->Set<Self> {
        var result=Set<Self>()
        func add(_ code:UInt32,_ mask:UInt32) {
            if let key=allCases.first(where:{$0 != .off && $0.code==code && $0.modifiers==mask}) {result.insert(key)}
        }
        for item in symbolic where item[kHISymbolicHotKeyEnabled as String] as? Bool == true {
            if let code=item[kHISymbolicHotKeyCode as String] as? UInt32,
               let mask=item[kHISymbolicHotKeyModifiers as String] as? UInt32 {add(code,mask)}
        }
        for case let item as [String:Any] in preferences.values where item["enabled"] as? Bool == true {
            guard let value=item["value"] as? [String:Any],let params=value["parameters"] as? [NSNumber],
                  params.count==3 else{continue}
            let flags=NSEvent.ModifierFlags(rawValue:params[2].uintValue).intersection(.deviceIndependentFlagsMask)
            guard flags.subtracting([.control,.option,.shift]).isEmpty else{continue}
            var mask:UInt32=0
            if flags.contains(.control) {mask |= UInt32(controlKey)}
            if flags.contains(.option) {mask |= UInt32(optionKey)}
            if flags.contains(.shift) {mask |= UInt32(shiftKey)}
            add(params[1].uint32Value,mask)
        }
        return result
    }

    @MainActor static func systemKeys()->Set<Self> {
        var keys:Unmanaged<CFArray>?
        let status=CopySymbolicHotKeys(&keys)
        let symbolic=status==noErr ? keys?.takeRetainedValue() as? [[String:Any]]:nil
        let settings=UserDefaults.standard.persistentDomain(forName:"com.apple.symbolichotkeys")
        return reserved(symbolic:symbolic ?? [],preferences:settings?["AppleSymbolicHotKeys"] as? [String:Any] ?? [:])
    }
}

typealias RecordingShortcut = AppShortcut

struct ShortcutPresses {
    enum Action:UInt32 {case palette=1,record=2}
    static let signature:OSType=0x57484C45
    private var down=[UInt32:UInt32]()
    mutating func accept(signature:OSType,id:UInt32,pressed:Bool,physicalKey:UInt32?=nil)->Action? {
        guard signature==Self.signature,let action=Action(rawValue:id) else{return nil}
        if !pressed {down[id]=nil;return nil}
        // Changing Shift while Space is held must not start the other action.
        let physical=physicalKey ?? id
        guard down[id]==nil,!down.values.contains(physical) else{return nil}
        down[id]=physical
        return action
    }
    mutating func clear(_ action:Action){down[action.rawValue]=nil}
    mutating func clear(){down.removeAll()}
}

extension ShortcutPresses.Action {
    var choices:[AppShortcut] {
        switch self {
        case .palette:return [.optionSpace,.controlShiftK,.controlOptionK,.off]
        case .record:return [.optionShiftSpace,.controlOptionR,.controlShiftR,.controlShiftSpace,.off]
        }
    }
    var label:String {self == .record ? "全局录音快捷键":"指令条快捷键"}
}

/// A new binding receives its own event ID. Ignore queued events from registrations
/// that have already been retired, including releases from a previous key.
@MainActor final class GlobalShortcuts:ObservableObject {
    typealias Action=ShortcutPresses.Action
    @Published private(set) var reserved=Set<AppShortcut>()
    @Published private(set) var issues=[Action:String]()
    @Published private var active=[Action:AppShortcut]()
    var recording:AppShortcut {key(.record)}
    var palette:AppShortcut {key(.palette)}
    func key(_ action:Action)->AppShortcut {active[action] ?? .off}
    private var requested=[Action:AppShortcut]()
    private var bindings=[Action:(id:UInt32,ref:EventHotKeyRef)]()
    private var serial:UInt32=0
    private var handler:EventHandlerRef?
    private var presses=ShortcutPresses()
    private var perform:((Action)->Void)?

    func install(_ choice:AppShortcut,palette:AppShortcut = .optionSpace,onAction:@escaping (Action)->Void) {
        remove()
        var events=[kEventHotKeyPressed,kEventHotKeyReleased].map{
            EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32($0))
        }
        let context=Unmanaged.passUnretained(self).toOpaque()
        let error=InstallEventHandler(GetApplicationEventTarget(),{_,event,pointer in
            guard let event,let pointer else{return OSStatus(eventNotHandledErr)}
            var key=EventHotKeyID()
            guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                                    nil,MemoryLayout<EventHotKeyID>.size,nil,&key)==noErr,
                  key.signature==ShortcutPresses.signature else{return OSStatus(eventNotHandledErr)}
            let target=Unmanaged<GlobalShortcuts>.fromOpaque(pointer).takeUnretainedValue()
            let pressed=GetEventKind(event)==UInt32(kEventHotKeyPressed),id=key.id
            DispatchQueue.main.async { [weak target] in target?.receive(id:id,pressed:pressed) }
            return noErr
        },events.count,&events,context,&handler)
        guard error==noErr else{issues[.record]="系统快捷键暂不可用，可以从菜单栏开始录音。";return}
        perform=onAction
        requested=[.record:choice,.palette:palette]
        recheck()
    }

    func recheck() {
        guard handler != nil else{return}
        reserved=AppShortcut.systemKeys()
        for action in [Action.record,.palette] {
            guard let wanted=requested[action] else{continue}
            if reserved.contains(key(action)) {_=bind(.off,to:action)}
            issues[action]=nil
            if bind(wanted,to:action) {continue}
            // Never start listening on a microphone shortcut the user did not choose.
            if action == .palette && key(action) == .off {
                for alternative in action.choices where alternative != .off && alternative != wanted {
                    if bind(alternative,to:action) {break}
                }
            }
            issues[action]=problem(wanted,action)
        }
    }
    private func problem(_ choice:AppShortcut,_ action:Action)->String {
        let reason=reserved.contains(choice) ? "已由系统使用":"被占用或不可用"
        return "\(choice.title) \(reason)。"+(key(action) == .off ? "未启用，请换一个组合键。":"当前使用 \(key(action).title)。")
    }

    @discardableResult func select(_ choice:AppShortcut,for action:Action = .record)->Bool {
        reserved=AppShortcut.systemKeys()
        guard bind(choice,to:action) else {
            issues[action]=problem(choice,action)
            return false
        }
        requested[action]=choice
        issues[action]=nil
        return true
    }
    private func bind(_ choice:AppShortcut,to action:Action)->Bool {
        guard handler != nil,action.choices.contains(choice),!reserved.contains(choice) else{return false}
        if choice==key(action) {return true}
        var replacement:EventHotKeyRef?
        if choice != .off {
            serial &+= 1
            let id=EventHotKeyID(signature:ShortcutPresses.signature,id:serial)
            let status=RegisterEventHotKey(choice.code,choice.modifiers,id,GetApplicationEventTarget(),
                                           UInt32(kEventHotKeyExclusive),&replacement)
            guard status==noErr,replacement != nil else{return false}
        }
        if let old=bindings[action],UnregisterEventHotKey(old.ref) != noErr {
            if let replacement {UnregisterEventHotKey(replacement)}
            return false
        }
        bindings[action]=replacement.map{(serial,$0)}
        active[action]=choice
        presses.clear(action)
        return true
    }
    private func receive(id:UInt32,pressed:Bool) {
        guard let action=bindings.first(where:{$0.value.id==id})?.key,
              presses.accept(signature:ShortcutPresses.signature,id:action.rawValue,pressed:pressed,
                             physicalKey:key(action).code) != nil else{return}
        perform?(action)
    }
    func clearPressed(){presses.clear()}
    func remove() {
        for binding in bindings.values {UnregisterEventHotKey(binding.ref)}
        if let handler {RemoveEventHandler(handler)}
        bindings=[:];handler=nil;perform=nil;requested=[:]
        active=[:];presses.clear();issues=[:]
    }
}

struct RecordingShortcutSettings:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var keys:GlobalShortcuts
    init(host:LifeHost){self.host=host;keys=host.shortcuts}
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            row(.record)
            row(.palette)
            HStack {
                Text(L(keys.recording == .off ? "也可以右键点菜单栏图标，选择「一键录音」。":"按一次开始录音，再按一次发送。停顿不会自动发送。"))
                    .font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Spacer()
                Button(L("重新检测")){keys.recheck()}.buttonStyle(.link).fixedSize()
            }
        }.onAppear{keys.recheck()}
    }

    @ViewBuilder private func row(_ action:ShortcutPresses.Action)->some View {
        HStack {
            Label(L(action.label),systemImage:action == .record ? "mic":"command")
            Spacer()
            Menu {
                ForEach(action.choices){key in
                    Button {
                        if keys.select(key,for:action) {
                            host.editLife{if action == .record {$0.recordingShortcut=key} else {$0.paletteShortcut=key}}
                        }
                    } label:{
                        if keys.reserved.contains(key) {Text(key.title+"（系统占用）")}
                        else if keys.key(action)==key {Label(L(key.title),systemImage:"checkmark")}
                        else {Text(L(key.title))}
                    }.disabled(keys.reserved.contains(key))
                }
            } label:{Text(L(keys.key(action).title))}
            .frame(width:148).accessibilityLabel(action.label).accessibilityValue(keys.key(action).title)
            .accessibilityIdentifier(action == .record ? "voice.globalShortcut":"command.globalShortcut")
        }
        if let issue=keys.issues[action] {
            Text(L(issue)).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
        }
    }
}

struct PaletteButton:View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    @ObservedObject var keys:GlobalShortcuts
    var body:some View {
        Button {host.drawer.toggle()} label:{
            Label(L("随口说"),systemImage:host.drawer ? "sidebar.right" : "bubble.left.and.text.bubble.right")
        }
        .help(keys.palette == .off ? "打开或收起对话":"在其他应用按 \(keys.palette.title) 打开指令条")
        .fixedSize()
    }
}

struct RecordingMenuButton:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var voice:VoiceInput
    @ObservedObject private var keys:GlobalShortcuts
    init(host:LifeHost){self.host=host;voice=host.voice;keys=host.shortcuts}
    var body:some View {
        Button{host.toggleQuickRecording()}label:{
            HStack {
                Label(L(voice.phase == .permission ? "取消录音":voice.active ? "结束并发送":voice.unsent.isEmpty ? "一键录音":"继续说"),systemImage:"mic.fill")
                Spacer()
                if keys.recording != .off {Text(keys.recording.title).foregroundStyle(.secondary)}
            }
        }.disabled(voice.held || voice.interrupting || voice.phase == .finishing)
        if !keys.issues.isEmpty {
            Button(L("快捷键被占用，查看设置")){host.openSpeechSettings()}.buttonStyle(.link)
        }
    }
}

enum RecordingAction:Equatable {
    case start,send,cancel,ignore,busy
    @MainActor static func next(voice:VoiceInput,busy:Bool)->Self {
        if voice.held || voice.interrupting {return .ignore}
        switch voice.phase {
        case .permission:return .cancel
        case .finishing:return .ignore
        case .listening:return .send
        case .idle:return busy ? .busy:.start
        }
    }
}

private final class RecordingPanel:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
}
private final class RecordingSurface:NSHostingView<QuickRecordingView> {
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}
}

/// The recorder stays on the current space and never takes focus from the editor.
@MainActor final class QuickRecordingOverlay:ObservableObject {
    @Published private(set) var feedback=""
    private var panel:RecordingPanel?
    private var dismissal:Task<Void,Never>?
    var visible:Bool{panel?.isVisible==true}
    func show(_ host:LifeHost) {
        dismissal?.cancel();feedback=""
        if panel==nil {
            let frame=NSRect(x:0,y:0,width:416,height:94)
            let w=RecordingPanel(contentRect:frame,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
            w.title="小鲸快捷录音"
            w.backgroundColor = .clear;w.isOpaque=false;w.hasShadow=true
            w.hidesOnDeactivate=false;w.becomesKeyOnlyIfNeeded=true
            w.isMovableByWindowBackground=true;w.level = .floating;w.isReleasedWhenClosed=false
            w.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
            w.contentView=RecordingSurface(rootView:QuickRecordingView(host:host))
            panel=w
        }
        guard let panel else{return}
        panel.applyWhaleAppearance(host.appearance)
        if !visible,let screen=NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)}) ?? NSScreen.main {
            let area=screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x:(area.midX-panel.frame.width/2).rounded(),y:area.minY+42))
        }
        panel.orderFrontRegardless()
    }
    func flash(_ message:String,seconds:Double=2.4) {
        guard panel != nil else{return}
        dismissal?.cancel();feedback=message
        dismissal=Task{[weak self] in
            try? await Task.sleep(for:.seconds(seconds))
            if !Task.isCancelled {self?.close()}
        }
    }
    func close() {
        dismissal?.cancel();dismissal=nil
        panel?.orderOut(nil);panel?.contentView=nil;panel=nil
        feedback=""
    }
}

private struct QuickRecordingView:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var voice:VoiceInput
    @ObservedObject private var overlay:QuickRecordingOverlay
    @ObservedObject private var keys:GlobalShortcuts
    init(host:LifeHost){self.host=host;voice=host.voice;overlay=host.quickRecording;keys=host.shortcuts}
    var body:some View {
        let draft = !voice.active && !voice.unsent.isEmpty
        let listening=voice.phase == .listening
        return VStack(alignment:.leading,spacing:9){
            HStack(spacing:9){
                Image(systemName:listening ? "mic.fill":"waveform")
                    .foregroundStyle(listening ? Color.red:Color.accentColor)
                    .font(.system(size:16,weight:.semibold)).frame(width:23,height:23)
                if !overlay.feedback.isEmpty {
                    Text(overlay.feedback).font(.system(size:14,weight:.medium)).lineLimit(2)
                    Spacer(minLength:0)
                    Button{overlay.close()}label:{Image(systemName:"xmark")}.accessibilityLabel(L("关闭窗口"))
                } else {
                    Text(L(listening ? "正在录音":draft ? "未发送":voice.status))
                        .font(.system(size:15,weight:.semibold)).lineLimit(1)
                    if listening {
                        TimelineView(.periodic(from:.now,by:0.5)){_ in
                            Text(String(format:"%d:%02d",Int(voice.elapsed)/60,Int(voice.elapsed)%60))
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength:0)
                    if draft {
                        Button(L("继续说")){host.toggleQuickRecording()}
                        Button(L("就这样发")){voice.sendUnfinished()}
                    }
                    if listening {Button(L("结束并发送")){voice.finishTurn()}.buttonStyle(WhaleCapsuleButtonStyle(prominent:true))}
                    Button(L(draft ? "丢弃":"取消")){host.endConversation()}
                }
            }
            if overlay.feedback.isEmpty {
                let hint=keys.recording == .off ? "点「结束并发送」交给小鲸":"再按 \(keys.recording.title) 结束并发送"
                Text(draft ? voice.unsent:voice.words.isEmpty ? L(listening ? hint:"请稍候…"):voice.words)
                    .font(.system(size:14)).foregroundStyle(.secondary).lineLimit(2).truncationMode(.head)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
        }
        .buttonStyle(WhaleCapsuleButtonStyle())
        .padding(.horizontal,16).frame(width:416,height:94,alignment:.center)
        .background(.thickMaterial,in:RoundedRectangle(cornerRadius:20,style:.continuous))
        .overlay{RoundedRectangle(cornerRadius:20,style:.continuous).strokeBorder(.primary.opacity(0.10))}
    }
}
