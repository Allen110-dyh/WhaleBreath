import AppKit
import QuartzCore
import SwiftUI

private final class CatPanel:NSPanel {
    override var canBecomeKey:Bool{false}
    override var canBecomeMain:Bool{false}
}

@MainActor final class CatCompanion:ObservableObject {
    private var window:CatPanel?
    private var surface:CatSurface?
    var visible:Bool {window?.isVisible==true}
    @Published private(set) var available=false
    var frame:NSRect? {visible ? window?.frame:nil}
    func applyCoat(_ prefs:CatPreferences) {
        guard let surface else{return}
        surface.coat=prefs.coat
        if (surface.currentAction == .sleep) != prefs.asleep {
            surface.perform(prefs.asleep ? .sleep:.idle,save:false)
        }
    }

    static func origin(_ wanted:CGPoint?,size:CGSize,screens:[CGRect])->CGPoint {
        let screen=screens.first{rect in
            guard let wanted else{return false}
            return rect.contains(CGPoint(x:wanted.x+size.width/2,y:wanted.y+size.height/2))
        } ?? screens.first ?? CGRect(x:0,y:0,width:1024,height:768)
        let x=wanted?.x ?? screen.maxX-size.width-18
        let y=wanted?.y ?? screen.minY+6
        return CGPoint(x:round(max(screen.minX,min(x,screen.maxX-size.width))),
                       y:round(max(screen.minY,min(y,screen.maxY-size.height))))
    }

    func update(host:LifeHost,blocked:Bool,resting:Bool) {
        let prefs=host.life.desktopCat ?? CatPreferences()
        guard prefs.visible(blocked:blocked,resting:resting) else {hide();return}
        let wasVisible=visible
        if window==nil {
            let panel=CatPanel(contentRect:NSRect(origin:.zero,size:CatMotion.canvas),styleMask:[.nonactivatingPanel,.borderless],
                               backing:.buffered,defer:false)
            panel.title="小鲸 · 桌面小猫"
            panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=false
            panel.hidesOnDeactivate=false;panel.becomesKeyOnlyIfNeeded=true;panel.isReleasedWhenClosed=false
            panel.level = .floating;panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
            let view=CatSurface(frame:NSRect(origin:.zero,size:CatMotion.canvas))
            view.wantsLayer=true
            view.host=host;view.autoresizingMask=[.width,.height]
            panel.contentView=view;surface=view;window=panel
        }
        guard let window,let surface else{return}
        if !surface.dragging {
            let sz=CGSize(width:round(224*prefs.scale),height:round(230*prefs.scale))
            let requested:CGPoint?
            if let x=prefs.x,let y=prefs.y {requested=CGPoint(x:x,y:y)}
            else{requested=nil}
            let pos=Self.origin(requested,size:sz,screens:NSScreen.screens.map(\.visibleFrame))
            let frame=NSRect(origin:pos,size:sz)
            if frame != window.frame {surface.wakeDrawing();window.setFrame(frame,display:true)}
        }
        applyCoat(prefs)
        surface.alwaysShow=prefs.showTools
        surface.reduced=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !host.settings.motion
        if !wasVisible {window.ignoresMouseEvents=true;window.orderFrontRegardless();surface.resume()}
        if available != visible {available=visible}
    }
    func hide(){
        guard let window else{return}
        available=false
        surface?.host?.catSounds.stop()
        surface?.pause()
        window.orderOut(nil)
        window.contentView=nil
        self.window=nil;surface=nil
    }
    func interact(_ action:CatAction) {surface?.perform(action)}
    func suggest(_ cue:ContextCatCue) {surface?.suggest(cue)}
}

extension LifeHost {
    func configureCat(syncTheme:Bool=false,_ change:(inout CatPreferences)->Void){
        var prefs=life.desktopCat ?? CatPreferences()
        change(&prefs)
        let previous=life.desktopCat ?? CatPreferences()
        let theme=(syncTheme || previous.coat != prefs.coat) ? WhaleTheme.allCases.first{$0.coat==prefs.coat}:nil
        guard prefs != previous || (theme != nil && theme != life.theme) else{return}
        if previous.coat != prefs.coat || prefs.sounds==false || prefs.soundLevel==0 || prefs.visibility == .hidden {catSounds.stop()}
        editLife{
            $0.desktopCat=prefs
            if let theme {$0.applyTheme(theme)}
        }
        companion.applyCoat(prefs)
        if prefs.visibility == .hidden {companion.hide()}
        requestTick(urgent:true)
    }
    func selectCompanion(_ cat:CatCoat,reveal:Bool) {
        configureCat(syncTheme:true){prefs in
            prefs.coat=cat
            if reveal && prefs.visibility == .hidden {prefs.visibility = .desktop}
        }
    }
    func toggleCat() {
        let showing=companion.visible
        configureCat{$0.visibility=showing ? .hidden:.desktop}
    }
}

@MainActor final class CatSurface:NSView {
    weak var host:LifeHost?
    private var displayRefresh:CADisplayLink?
    private var fps=0
    private var previous=0.0
    private var pose=CatMotion()
    private var lastPointer=CGPoint.zero
    private var hoverTime = -30.0
    private var clickedAt:CGPoint?
    private var original:CGPoint?
    private var headTouch=false
    private var pawTouch=false
    private var hovered:Int?
    private var cursorNearby=false
    private var lastMovement=0.0
    private var manualUntil=0.0
    private var resting:CALayer?
    private weak var tailLayer:CALayer?
    private weak var bodyLayer:CALayer?
    private weak var faceLayer:CALayer?
    private weak var lidLayer:CALayer?
    private weak var blinkLayer:CALayer?
    var usingIdleLayers:Bool {resting != nil}
    private var icons=[String:NSImage]()
    private(set) var dragging=false
    var coat=CatCoat.ginger {
        didSet {
            guard coat != oldValue else{return}
            wakeDrawing()
            pose.switchTo(coat)
            clickedAt=nil;headTouch=false;pawTouch=false;dragging=false
            needsDisplay=true
        }
    }
    var alwaysShow=false {didSet{if oldValue != alwaysShow {wakeDrawing()}}}
    var reduced=false {didSet{if oldValue != reduced {if reduced {pose.suggest(.none)};wakeDrawing()}}}
    override var isFlipped:Bool{true}
    override var mouseDownCanMoveWindow:Bool{false}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool{true}
    var currentAction:CatAction {pose.action}
    private var factor:CGFloat {bounds.width/224}
    private var screenPointer:CGPoint {
        guard let window else{return .zero}
        return convert(window.mouseLocationOutsideOfEventStream,from:nil)
    }
    private func local(_ p:CGPoint)->CGPoint {CGPoint(x:p.x/factor,y:p.y/factor)}
    private static let strip=CGRect(x:4,y:191,width:216,height:38)

    func resume(){
        previous=ProcessInfo.processInfo.systemUptime
        setAnimationRate(60);needsDisplay=true
    }
    func pause(){
        displayRefresh?.invalidate();displayRefresh=nil;fps=0
        wakeDrawing()
        clickedAt=nil;dragging=false;headTouch=false;pawTouch=false
    }
    func wakeDrawing(){
        if let resting {
            let transform=tailLayer?.presentation()?.transform ?? CATransform3DIdentity
            let eye=max(0.55*Double(lidLayer?.presentation()?.opacity ?? 0),Double(blinkLayer?.presentation()?.opacity ?? 0))
            let y=(faceLayer?.presentation()?.transform.m42 ?? 0)/max(0.1,factor)
            pose.resumePose(rotation:atan2(transform.m12,transform.m11),blink:eye,faceOffset:y,bodyScale:Double(bodyLayer?.presentation()?.transform.m22 ?? 1))
            CATransaction.begin();CATransaction.setDisableActions(true)
            resting.removeFromSuperlayer();self.resting=nil
            CATransaction.commit()
        }
        lastMovement=ProcessInfo.processInfo.systemUptime
        needsDisplay=true
    }
    /// Once idle, small surfaces are rendered once and composited by macOS.
    /// Moving the pointer or starting a gesture resumes articulated rendering.
    private func beginIdle(){
        guard resting==nil,let layer else{return}
        let scale=max(1,(window?.backingScaleFactor ?? 2)*factor)
        guard let pieces=CatIdleLayers.make(pose:pose,bounds:bounds,scale:scale,reduced:reduced) else{return}
        tailLayer=pieces.tail;bodyLayer=pieces.body;faceLayer=pieces.face;lidLayer=pieces.half;blinkLayer=pieces.shut
        let group=pieces.group
        CATransaction.begin();CATransaction.setDisableActions(true)
        layer.addSublayer(group);resting=group;needsDisplay=true
        CATransaction.commit()
    }
    private func setAnimationRate(_ n:Int) {
        guard n != fps else{return}
        fps=n
        if let displayRefresh {displayRefresh.preferredFrameRateRange=CAFrameRateRange(minimum:Float(min(n,30)),maximum:Float(n),preferred:Float(n));return}
        let link=displayLink(target:self,selector:#selector(displayFrame(_:)))
        link.preferredFrameRateRange=CAFrameRateRange(minimum:Float(min(n,30)),maximum:Float(n),preferred:Float(n))
        displayRefresh=link;link.add(to:.main,forMode:.common)
    }
    @objc private func displayFrame(_ sender:CADisplayLink){frameTick()}
    private func frameTick(){
        guard let window,window.isVisible else{pause();return}
        let now=ProcessInfo.processInfo.systemUptime,dt=now-previous
        previous=now
        let p=local(screenPointer)
        let overCat=Self.contains(p,head:pose.head)
        let hovering=overCat || (pose.toolAlpha>0.25 && Self.strip.insetBy(dx:0,dy:-10).contains(p))
        if hovering {hoverTime=now}
        let tools=alwaysShow || now-hoverTime<2.6
        let tool=tools ? Self.visibleTool(at:p,alpha:pose.toolAlpha,alwaysShow:alwaysShow):nil
        if hovered != tool {hovered=tool}
        let accepts=overCat || tool != nil || clickedAt != nil
        if window.ignoresMouseEvents == accepts {window.ignoresMouseEvents = !accepts}
        let near=hypot(p.x-103,p.y-105)<235
        if (near || cursorNearby) && p != lastPointer {lastMovement=now}
        cursorNearby=near
        lastPointer=p
        let activeGesture=pose.animatingCue || (pose.action != .idle && pose.action != .sleep)
        let live=activeGesture || clickedAt != nil || now-lastMovement<2.4 || pose.elapsed<2 ||
            (pose.action == .idle && pose.closed>0.62 && pose.cue.restLid<0.6 && resting==nil && coat != .rust) ||
            (tools ? pose.toolAlpha<0.98:pose.toolAlpha>0.02)
        if !live {
            beginIdle()
            if resting != nil {setAnimationRate(24);return}
        } else if resting != nil {wakeDrawing()}
        let target=near ? CGPoint(x:(p.x-103)/83,y:(p.y-103)/81):nil
        pose.advance(dt,target:target,tools:tools,reduced:reduced,callPosition:pose.action == .meow ? host?.catSounds.callPosition:nil)
        let interacting=pose.animatingCue || (pose.action != .idle && pose.action != .sleep)
        let lively=interacting || clickedAt != nil || now-lastMovement<0.7 || pose.transition<1 ||
            (tools ? pose.toolAlpha<0.98:pose.toolAlpha>0.02)
        let active=lively ? min(120,window.screen?.maximumFramesPerSecond ?? 60):(pose.action == .sleep ? 24:60)
        setAnimationRate(reduced ? min(active,20):active)
        needsDisplay=true
    }
    static func contains(_ p:CGPoint,head:CGPoint)->Bool {
        let x=p.x-head.x,y=p.y-head.y
        let face=pow(x/41,2)+pow(y/33,2)<1 || (y < -12 && y > -42 && abs(x)>13 && abs(x)<40)
        let body=pow((p.x-122)/51,2)+pow((p.y-142)/42,2)<1 ||
            (p.x>47 && p.x<103 && p.y>min(head.y+12,151) && p.y<184) ||
            (p.y>max(head.y+29,92) && p.y<150 && p.x>96 && p.x<130)
        let tail=p.x>=153 && p.x<=211 && p.y>96 && p.y<182
        return face || body || tail
    }
    static func tool(at p:CGPoint)->Int? {
        guard strip.contains(p) else{return nil}
        let edge=max(0,abs(p.x-strip.midX)-(strip.width-strip.height)*0.5)
        guard hypot(edge,p.y-strip.midY)<=strip.height*0.5 else{return nil}
        return min(5,max(0,Int((p.x-strip.minX)/36)))
    }
    static func visibleTool(at p:CGPoint,alpha:Double,alwaysShow:Bool)->Int? {
        guard alwaysShow || alpha>0.2 else{return nil}
        return tool(at:p)
    }

    func suggest(_ cue:ContextCatCue) {
        guard !reduced,clickedAt==nil,!dragging,ProcessInfo.processInfo.systemUptime>=manualUntil,
              pose.suggest(cue) else{return}
        wakeDrawing()
        if displayRefresh != nil {setAnimationRate(60)}
    }
    func perform(_ action:CatAction,save:Bool=true){
        if save {manualUntil=ProcessInfo.processInfo.systemUptime+10}
        wakeDrawing()
        let chosen:CatAction=action == .sleep && pose.action == .sleep ? .idle:action
        pose.perform(chosen)
        if save {host?.soundForCat(chosen,coat:coat)}
        if save,let host,(host.life.desktopCat?.asleep ?? false) != (chosen == .sleep) {
            host.configureCat{$0.asleep=chosen == .sleep}
        }
        if displayRefresh != nil {setAnimationRate(reduced ? 20:60)}
        needsDisplay=true
    }
    override func mouseDown(with event:NSEvent){
        if event.modifierFlags.contains(.control) {rightMouseDown(with:event);return}
        let point=local(convert(event.locationInWindow,from:nil))
        if pose.action != .sleep && hypot(point.x-pose.head.x+1,point.y-pose.head.y-12)<9.5 {
            perform(.meow);return
        }
        if let index=Self.visibleTool(at:point,alpha:pose.toolAlpha,alwaysShow:alwaysShow) {
            perform(CatAction.tools[index]);return
        }
        guard Self.contains(point,head:pose.head) else{return}
        clickedAt=window?.convertPoint(toScreen:event.locationInWindow);original=window?.frame.origin;dragging=false
        pawTouch=point.y>=166 && point.x>39 && point.x<100
        headTouch = !pawTouch && point.y<pose.head.y+32 && abs(point.x-pose.head.x)<41
        if headTouch {perform(.stroke)}
    }
    override func mouseDragged(with event:NSEvent) {
        guard let anchor=clickedAt,let original,let window else{return}
        if headTouch && !event.modifierFlags.contains(.option) {
            let delta=event.deltaX/factor
            pose.rub(delta);return
        }
        let cur=window.convertPoint(toScreen:event.locationInWindow)
        let x=cur.x-anchor.x,y=cur.y-anchor.y
        if !dragging && hypot(x,y)<3 {return}
        dragging=true
        let whereTo=CatCompanion.origin(CGPoint(x:original.x+x,y:original.y+y),size:window.frame.size,
                                       screens:NSScreen.screens.map(\.visibleFrame))
        window.setFrameOrigin(whereTo)
    }
    override func mouseUp(with event:NSEvent) {
        guard clickedAt != nil else{return}
        defer{dragging=false;clickedAt=nil;headTouch=false;pawTouch=false}
        if dragging,let whereTo=window?.frame.origin {
            host?.configureCat{$0.x=whereTo.x;$0.y=whereTo.y}
        } else if !headTouch {
            perform(pawTouch ? .paw:.yarn)
        }
    }
    override func rightMouseDown(with event:NSEvent){
        clickedAt=nil;dragging=false;headTouch=false;pawTouch=false
        host?.openCatPicker(near:window?.frame)
    }
    override func draw(_ dirtyRect:NSRect){
        guard let g=NSGraphicsContext.current?.cgContext else{return}
        g.clear(bounds)
        g.saveGState();g.scaleBy(x:factor,y:factor)
        if resting==nil {CatDrawing(g:g,coat:coat).draw(pose)}
        let visible=pose.toolAlpha
        let guide=pose.action == .breathe
        if guide || (visible>0.04 && cursorNearby && (hovered != nil || pose.action == .idle)) {
            let label:String
            if let hovered,!guide {
                let action=CatAction.tools[hovered]
                label=action == .sleep && pose.action == .sleep ? "叫醒":action.rawValue
            }else{label=pose.action == .idle ? coat.name:pose.prompt}
            g.saveGState();g.setAlpha(guide ? 1:visible)
            let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:13,weight:.medium),
                                                     .foregroundColor:NSColor(calibratedWhite:0.15,alpha:1)]
            let width=(label as NSString).size(withAttributes:attrs).width
            let anchor=min(160,210-width/2)
            let r=CGRect(x:anchor-width/2-10,y:3,width:width+20,height:25)
            NSColor(calibratedWhite:1,alpha:0.97).setFill()
            NSBezierPath(roundedRect:r,xRadius:12,yRadius:12).fill()
            (label as NSString).draw(at:CGPoint(x:anchor-width/2,y:7),withAttributes:attrs)
            g.restoreGState()
        }
        if visible>0.02 {drawTools(visible)}
        g.restoreGState()
    }

    private func drawTools(_ alpha:Double) {
        guard let g=NSGraphicsContext.current?.cgContext else{return}
        g.saveGState();defer{g.restoreGState()}
        g.setAlpha(alpha)
        NSColor(calibratedWhite:1,alpha:0.97).setFill()
        let shape=NSBezierPath(roundedRect:Self.strip.insetBy(dx:1,dy:1),xRadius:18,yRadius:18)
        shape.fill();NSColor(calibratedWhite:0.15,alpha:0.19).setStroke();shape.lineWidth=1;shape.stroke()
        for (i,action) in CatAction.tools.enumerated(){
            let x=22+CGFloat(i)*36
            let selected=hovered==i || action==pose.action
            if selected {
                NSColor(srgbRed:0.84,green:0.91,blue:0.89,alpha:1).setFill()
                NSBezierPath(ovalIn:CGRect(x:x-15,y:195,width:30,height:30)).fill()
            }
            let name=action == .sleep && pose.action == .sleep ? CatAction.idle.symbol:action.symbol
            let tint=NSColor(srgbRed:0.25,green:0.25,blue:0.23,alpha:1)
            if icons[name]==nil {
                let config=NSImage.SymbolConfiguration(pointSize:16,weight:.medium).applying(.init(paletteColors:[tint]))
                let icon=NSImage(systemSymbolName:name,accessibilityDescription:action.rawValue) ?? NSImage(systemSymbolName:"circle.fill",accessibilityDescription:action.rawValue)
                icons[name]=icon?.withSymbolConfiguration(config)
            }
            if let icon=icons[name] {
                let box=icon.size
                icon.draw(in:CGRect(x:x-box.width/2,y:210-box.height/2,width:box.width,height:box.height),from:.zero,
                          operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            }
        }
    }
}

struct CatMenu:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    var body:some View {
        Button {host.openCatPicker()}label:{Label(L("换只猫"),systemImage:"pawprint.fill")}
            .help(L("切换小猫、互动或调整音量")).accessibilityIdentifier("companion.menu")
    }
}

struct CatSettings:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var preferences:LifePreferencesState
    init(host:LifeHost){self.host=host;preferences=host.preferencesState}
    var body:some View {
        let prefs=preferences.life.desktopCat ?? CatPreferences()
        return VStack(alignment:.leading,spacing:12) {
            CardHeading(title:"桌面小猫",symbol:"pawprint"){
                Button(L("移回右下角")){host.configureCat{$0.x=nil;$0.y=nil}}
            }
            Picker(L("出现时机"),selection:Binding(get:{prefs.visibility},set:{value in host.configureCat{$0.visibility=value}})){
                ForEach(CatVisibility.allCases,id:\.self){item in Text(L(item.rawValue)).tag(item)}
            }.pickerStyle(.segmented).frame(maxWidth:415)
            if prefs.visibility != .hidden {
                Button(L("换只猫")){host.openCatPicker()}
                Text(L(prefs.coat.name+"是"+prefs.coat.rawValue+"。"+prefs.coat.manner)).font(.system(size:14)).fixedSize(horizontal:false,vertical:true)
                HStack {
                    Picker(L("大小"),selection:Binding(get:{prefs.scale},set:{value in host.configureCat{$0.scale=value}})){
                        Text(L("小")).tag(0.8);Text(L("中")).tag(1.0);Text(L("大")).tag(1.25)
                    }.pickerStyle(.segmented).frame(width:205)
                    Spacer()
                    Toggle(L("常显互动按钮"),isOn:Binding(get:{prefs.showTools},set:{value in host.configureCat{$0.showTools=value}}))
                }
                CatAudioSettings(host:host)
                Text(L("点鼻子听猫叫，摸头听呼噜，拖动身体换位置。右键打开换猫面板，点头像即可切换。"))
                    .font(.system(size:14)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }.lifeCard(compact:true)
    }
}
