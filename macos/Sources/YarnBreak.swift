import AppKit
import SwiftUI

extension LifeSettings {
    var playful:Bool {yarnBreaks ?? !forceBreaks}
    var oceanBreak:Bool {theme == .tide}
    var chaseCoat:CatCoat {theme.coat ?? desktopCat?.coat ?? .ginger}
}

enum YarnLayout {
    static let count=54
    static let noteSeconds=6.0
    static let chaseOnlyUntil=60.0
    static let fullAt=180.0
    static let cells:[Int]={
        var slots=Array(0..<count)
        var seed:UInt64=6973
        for i in (1..<count).reversed(){
            seed=seed &* 6364136223846793005 &+ 1
            slots.swapAt(i,Int(seed>>32)%(i+1))
        }
        return slots
    }()
    static func progress(elapsed:Double,grace:Double)->Double {
        // Scale only for a deliberately short grace period. Never speed up
        // the cat's gait to match the accumulation of toys.
        let full=grace>=fullAt ? fullAt:max(noteSeconds+1,grace-noteSeconds)
        let first=noteSeconds+(full-noteSeconds)*(chaseOnlyUntil-noteSeconds)/(fullAt-noteSeconds)
        return min(1,max(0,(elapsed-first)/(full-first)))
    }
    static func previewProgress(age:Double)->Double {
        progress(elapsed:age*fullAt/10,grace:600)
    }
    static func caption(name:String,ocean:Bool,elapsed:Double,grace:Double)->String{
        if elapsed<noteSeconds{return "起来活动一下？"}
        let ramp=progress(elapsed:elapsed,grace:grace)
        if ocean {return ramp>0 ? "跟着鲸群，浮上水面换口气":"晴海涨潮了"}
        if ramp==0 {return "\(name)把毛线球叼来了"}
        return ramp<1 ? "\(name)又带来了新玩具":"\(name)把桌面占满了"
    }
    static func allowed(_ life:LifeSettings,work:Bool,idle:Double,blocked:Bool)->Bool {
        life.playful && work && idle<25 && !blocked &&
        (life.oceanBreak || (life.desktopCat?.visibility != .hidden && life.desktopCat?.asleep != true))
    }
    struct Piece {
        var sprite:Int
        var x,y,width,height,angle:Double
        var flip=false
        var pose:Pounce?
    }
    static func toys(size:CGSize,progress:Double,still:Bool)->[Piece] {
        let budget=min(1,max(0,progress))*Double(count)
        let cols=max(3,min(18,Int((sqrt(Double(count)*size.width/max(size.height,1))).rounded())))
        let rows=ceil(Double(count)/Double(cols))
        var result=[Piece]()
        for i in 0..<Int(ceil(budget)) {
            let slot=cells[i]
            let row=slot/cols
            let across=min(cols,count-row*cols)
            let col=slot%cols
            let dx=col==0 ? 0.31:col==across-1 ? 0.69:0.5+0.18*sin(Double(i)*4.6)
            let dy=row==0 ? 0.31:row==Int(rows)-1 ? 0.69:0.5+0.17*cos(Double(i)*5.3)
            let x=(Double(col)+dx)*size.width/Double(across)
            let y=(Double(row)+dy)*size.height/rows
            let unit=sqrt(size.width*size.height/Double(count))
            let diameter=unit*(1.14+0.31*sin(Double(i)*8.1)+progress*0.54)
            let age=still ? 1:min(1,(budget-Double(i))*1.4)
            // Fall, then two successively smaller bounces.
            let drop:Double
            if age<0.6 {drop=(y+diameter)*(1-pow(age/0.6,2))}
            else {drop=abs(sin((age-0.6)*5*Double.pi))*diameter*0.55*(1-age)}
            let kind=i%9==5 ? 6:i%11==9 ? 7:(i*5+i/6)%6
            result.append(Piece(sprite:kind,x:x,y:y-drop,width:diameter,height:diameter,
                                angle:0.67*sin(Double(i)*3.3)+(age-1)*3.4))
        }
        return result
    }
    /// One crossing consists of two uninterrupted runs with a single swat.
    /// The stride clock is distance-based: the planted paw stays on one pixel.
    static func chase(size:CGSize,time:Double,coat:CatCoat,still:Bool)->[Piece] {
        let unit=max(0.01,min(size.width/1080,size.height/780))
        let beat=0.365+0.124*coat.ballBeat
        let step=Pounce.distance*unit
        let steps=ceil((size.width*0.5+222*unit)/step)
        let run=steps+0.5
        let hold=1.8+0.42*coat.ballBeat
        let duration=2*run+hold
        let clock=still ? run:max(0,time)/beat
        let pass=Int(clock/duration)
        let local=clock-Double(pass)*duration-run
        let bat=local>=0 && local<hold
        let direction=pass.isMultiple(of:2) ? 1.0:-1.0
        // Slope 1 when running, 0 at rest, smoothly accelerate on either side.
        let r=max(-local,local-hold,0)
        let d=(local<0 ? -1.0:1.0)*(r>=1 ? r-0.5:r*r*r*(1-r*0.5))
        let f=d-floor(d)
        let phase=bat ? local/hold:f
        let pose=Pounce(phase:phase,bat:bat)
        let x=size.width*0.5+direction*step*d
        // Change lanes only in flight. The landing level is held while feet are down.
        func landing(_ n:Double)->Double {
            let k=(Double(pass)+n*0.32)*1.67
            return size.height*(0.57+0.29*sin(k))
        }
        let ground=landing(floor(d))+(landing(floor(d)+1)-landing(floor(d)))*Pounce.smooth((f-0.18)/0.64)
        let rise=bat ? 0:pose.window(0.18,0.5,0.82)*25
        let y=ground-unit*(83+rise)
        // A resting ball only moves once the paw reaches it. Three parabolic
        // bounces lose height and horizontal speed after contact.
        let elapsed=(local-hold*Pounce.contact)*beat
        let after=max(0,elapsed)
        let distance=56*(1-pow(1-min(1,after/1.04),3))
        var bounce=0.0
        for (start,length,height) in [(0.0,0.44,40.0),(0.44,0.27,15),(0.71,0.16,5)]{
            let u=(after-start)/length
            if u>0 && u<1 {bounce=4*height*u*(1-u);break}
        }
        // Let the cat catch up to a rolling ball rather than carrying the
        // ball along at a fixed distance during the whole approach.
        let lead=40*Pounce.smooth(-d/0.42)
        let gap=112+distance+lead
        let turn=direction*(d*Pounce.distance+distance+lead)/22.5
        let ballX=x+direction*unit*gap
        let ballY=ground-unit*(22.5+bounce)
        let frames=bat ? CatDrawing.batFrames:CatDrawing.runFrames
        let sprite=8+(bat ? CatDrawing.runFrames:0)+min(frames-1,Int(phase*Double(frames)))
        return [Piece(sprite:pass%6,x:ballX,y:ballY,width:unit*63,height:unit*63,angle:turn),
                Piece(sprite:sprite,x:x,y:y,width:unit*240,height:unit*200,angle:0,flip:direction<0,pose:pose)]
    }
}

/// One click-through panel per display. Static toys share the same textures.
/// Only the running cat and its ball need to change on most frames.
@MainActor final class YarnCanvas:NSView {
    private var sprites=[CALayer]()
    private let art:[CGImage]
    private let coat:CatCoat
    private var lastPose:Pounce?
    private var lastProgress = -1.0
    init(size:CGSize,coat:CatCoat,art:[CGImage]){
        self.art=art;self.coat=coat
        super.init(frame:CGRect(origin:.zero,size:size))
        wantsLayer=true
        for i in 0..<(YarnLayout.count+2) {
            let piece=CALayer()
            piece.isHidden=true
            piece.opacity=i<YarnLayout.count ? 0.94:1
            layer?.addSublayer(piece);sprites.append(piece)
        }
    }
    required init?(coder:NSCoder){nil}
    func render(time:Double,progress:Double,still:Bool){
        CATransaction.begin();CATransaction.setDisableActions(true)
        defer{CATransaction.commit()}
        func place(_ item:YarnLayout.Piece,_ index:Int){
            let l=sprites[index]
            l.isHidden=false
            if let pose=item.pose {
                if lastPose != pose {
                    l.contents=CatDrawing.poseImage(pose,coat:coat,scale:1.25)
                    lastPose=pose
                }
            }else{
                l.contents=art[item.sprite]
                if index==YarnLayout.count {l.anchorPoint=CGPoint(x:59/128.0,y:73/128.0)}
            }
            l.bounds=CGRect(x:0,y:0,width:item.width,height:item.height)
            l.position=CGPoint(x:item.x,y:bounds.height-item.y)
            l.setAffineTransform(CGAffineTransform(rotationAngle:-item.angle).scaledBy(x:item.flip ? -1:1,y:1))
        }
        if progress != lastProgress {
            layer?.backgroundColor=CGColor(srgbRed:0.07,green:0.14,blue:0.19,alpha:0.48*progress)
            let toys=YarnLayout.toys(size:bounds.size,progress:progress,still:still)
            for (i,piece) in toys.enumerated(){place(piece,i)}
            if progress<lastProgress {for i in toys.count..<YarnLayout.count{sprites[i].isHidden=true}}
            lastProgress=progress
        }
        for (i,piece) in YarnLayout.chase(size:bounds.size,time:time,coat:coat,still:still).enumerated(){
            place(piece,YarnLayout.count+i)
        }
    }
}

/// Keep the physical screen bounds even when macOS reserves a strip for Dock / menu bar.
final class DisplayOverlay:NSPanel {
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect {frameRect}
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
}

@MainActor final class YarnBreak:ObservableObject {
    @Published private(set) var previewing=false
    private var windows=[NSPanel]()
    private var stopControl:NSPanel?
    private var animation:Task<Void,Never>?
    private var clock:CADisplayLink?
    private var origin=0.0
    private var lastFrame = -1.0
    private var started=0.0,grace=0.0
    private var current:CatCoat?
    private var ocean=false
    var visible:Bool {!windows.isEmpty}
    private var frames:[CGRect] {NSScreen.screens.map(\.frame)}
    private var now:Double {Date().timeIntervalSince1970}
    static let controlLevel=NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+1)
    static let spaces:NSWindow.CollectionBehavior=[.canJoinAllSpaces,.canJoinAllApplications,.fullScreenAuxiliary,.ignoresCycle,.stationary]

    @objc func hide(){
        clock?.invalidate();clock=nil
        animation?.cancel();animation=nil
        for p in windows {p.orderOut(nil);p.contentView=nil}
        windows.removeAll();current=nil
        stopControl?.orderOut(nil);stopControl=nil
        if previewing{previewing=false}
    }
    private func addStopButton(){
        guard let screen=NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)}) ?? NSScreen.main else{return}
        let f=screen.visibleFrame
        let panel=DisplayOverlay(contentRect:NSRect(x:f.maxX-150,y:f.maxY-56,width:130,height:38),
                                 styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        panel.title="小鲸 · 停止预览"
        panel.level=Self.controlLevel;panel.collectionBehavior=Self.spaces
        panel.isReleasedWhenClosed=false;panel.canHide=false;panel.hidesOnDeactivate=false
        panel.isOpaque=false;panel.backgroundColor = .clear
        let button=NSButton(title:"结束加速预览",target:self,action:#selector(hide))
        button.bezelStyle = .rounded;button.controlSize = .large
        panel.contentView=button;panel.orderFrontRegardless();stopControl=panel
    }
    func start(coat:CatCoat,due:Double,limit:Double,preview:Bool=false,tide:Bool=false){
        if visible && previewing==preview && started==due && current==coat && ocean==tide &&
            frames==windows.map(\.frame){return}
        hide()
        started=due;grace=limit;current=coat;previewing=preview;ocean=tide
        build()
        guard let canvas=windows.first?.contentView else {hide();return}
        origin=CACurrentMediaTime()-max(0,now-started)
        lastFrame = -1
        let link=(canvas.window?.screen ?? NSScreen.main)?.displayLink(target:self,selector:#selector(drawFrame(_:)))
            ?? canvas.displayLink(target:self,selector:#selector(drawFrame(_:)))
        link.preferredFrameRateRange=CAFrameRateRange(minimum:30,maximum:60,preferred:60)
        clock=link
        link.add(to:.main,forMode:.common)
        // Keep the expiry independent of display refresh (sleep, occlusion).
        animation=Task{[weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for:.milliseconds(250))
                guard !Task.isCancelled,let self else{return}
                if CACurrentMediaTime()-self.origin>=self.lifetime {self.hide();return}
            }
        }
    }
    func displaysChanged(){
        guard visible,let current else{return}
        start(coat:current,due:started,limit:grace,preview:previewing,tide:ocean)
    }
    private func build(){
        guard let current else{return}
        let art=ocean ? []:(0..<8).map{CatDrawing.toyImage($0,coat:current)}
        for rect in frames{
            let panel=DisplayOverlay(contentRect:rect,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
            panel.title="小鲸 · 全屏休息"
            panel.isReleasedWhenClosed=false;panel.hasShadow=false;panel.isOpaque=false;panel.backgroundColor = .clear
            panel.level = .statusBar
            panel.hidesOnDeactivate=false;panel.canHide=false;panel.ignoresMouseEvents=true
            panel.collectionBehavior=Self.spaces
            if ocean {panel.contentView=TideCanvas(size:rect.size)}
            else {panel.contentView=YarnCanvas(size:rect.size,coat:current,art:art)}
            panel.setFrame(rect,display:false)
            panel.orderFrontRegardless();windows.append(panel)
        }
        if previewing{addStopButton()}
    }
    private var lifetime:Double {previewing ? 12:grace+2}
    @objc private func drawFrame(_ link:CADisplayLink){
        let age=max(0,link.targetTimestamp-origin)
        if age>=lifetime || windows.isEmpty {hide();return}
        let still=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if still && age-lastFrame<0.5 {return}
        lastFrame=age
        let progress=previewing ? YarnLayout.previewProgress(age:age):YarnLayout.progress(elapsed:age,grace:grace)
        for (i,panel) in windows.enumerated(){
            let time=max(0,previewing ? age:age-YarnLayout.noteSeconds)+Double(i)*1.2
            (panel.contentView as? YarnCanvas)?.render(time:time,progress:progress,still:still)
            (panel.contentView as? TideCanvas)?.render(time:time,progress:progress,still:still)
        }
    }
}

struct YarnPreferences:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject var yarn:YarnBreak
    @ObservedObject var preferences:LifePreferencesState
    var body:some View {
        let tide=preferences.life.oceanBreak
        VStack(alignment:.leading,spacing:8){
            HStack{
                Toggle(L(tide ? "全屏催休息 · 晴海涨潮":"全屏催休息 · 小猫拆家"),isOn:Binding(get:{preferences.life.playful},set:{value in
                    host.editLife{$0.yarnBreaks=value;if value{$0.forceBreaks=false}}
                    if !value{yarn.hide()}
                }))
                Spacer()
                Button(L(yarn.previewing ? "结束预览":"加速预览 12 秒")){
                    if yarn.previewing{yarn.hide()}
                    else{yarn.start(coat:preferences.life.chaseCoat,due:Date().timeIntervalSince1970,limit:12,preview:true,tide:tide)}
                }.disabled(!yarn.previewing && (yarn.visible || host.mediaProtected || host.voice.active || host.engine.s.restStart != nil))
            }
            Text(L((tide ? "海水从屏幕底部升起，鲸和鱼群游过桌面。":"默认先留 6 秒写下一步，再追球。第 1 分钟起增加玩具，第 3 分钟堆满。")+"宽限结束进入休息页。预览只加快场景变化。"))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }
}
