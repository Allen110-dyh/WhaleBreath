import AppKit
import SwiftUI

/// The banner and desktop share one native animation. No per-frame SwiftUI timer.
@MainActor struct CatIdleLayers {
    let group:CALayer
    let tail:CALayer
    let body:CALayer
    let face:CALayer
    let half:CALayer?
    let shut:CALayer?
    static func make(pose:CatMotion,bounds:CGRect,scale:CGFloat,reduced:Bool)->Self? {
        let coat=pose.coat
        let factor=bounds.width/CatMotion.canvas.width
        var lidLayer:CALayer?,blinkLayer:CALayer?
        let group=CALayer()
        group.frame=bounds
        let nap=pose.action == .sleep
        func add(_ part:CatDrawing.RestLayer,_ parent:CALayer,_ pivot:CGPoint)->CALayer? {
            guard let image=CatDrawing.renderIdle(pose,part:part,scale:scale) else{return nil}
            let tile=CALayer();tile.bounds=bounds;tile.anchorPoint=pivot
            tile.position=CGPoint(x:bounds.width*pivot.x,y:bounds.height*pivot.y)
            tile.contents=image;tile.contentsScale=scale;parent.addSublayer(tile)
            return tile
        }
        func loop(_ layer:CALayer,_ path:String,_ from:Double,_ to:Double,_ seconds:Double){
            guard !reduced else{return}
            let anim=CABasicAnimation(keyPath:path)
            anim.fromValue=from;anim.toValue=to;anim.duration=seconds
            anim.autoreverses=true;anim.repeatCount = .infinity
            anim.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut)
            layer.add(anim,forKey:path)
        }
        guard let tail=add(.tail,group,CGPoint(x:0.65,y:0.72)),
              let body=add(.body,group,CGPoint(x:0.50,y:0.80)) else{return nil}
        let face=CALayer();face.frame=bounds;group.addSublayer(face)
        let center=CGPoint(x:0.5,y:0.5)
        guard add(.face,face,center) != nil else{return nil}
        let swing=nap ? 0.018:coat == .black ? 0.048:0.095
        loop(tail,"transform.rotation.z",0,swing,nap ? 3.0:coat.ballBeat*2.5)
        loop(body,"transform.scale.y",1,1.013,nap ? 2.1:1.6)
        loop(face,"transform.translation.y",0,-1.4*factor,nap ? 2.1:1.6)
        if !nap,!reduced,let half=add(.half,face,center),let shut=add(.blink,face,center) {
            lidLayer=half;blinkLayer=shut
            let period=coat == .rust ? 5.0:coat == .black ? 7.8:6.4
            for (tile,values) in [(half,[0,0,1,1,1,1,1,0,0]),(shut,[0,0,0,1,1,1,0,0,0])] {
                let anim=CAKeyframeAnimation(keyPath:"opacity")
                anim.keyTimes=[0,0.41,0.425,0.442,0.46,0.468,0.491,0.516,1]
                anim.values=values
                anim.duration=period;anim.repeatCount = .infinity
                tile.opacity=0;tile.add(anim,forKey:"blink")
            }
        }
        return Self(group:group,tail:tail,body:body,face:face,half:lidLayer,shut:blinkLayer)
    }
}

private final class BannerCatView:NSView {
    override var isFlipped:Bool {true}
    var coat:CatCoat? {didSet{if oldValue != coat {rebuild()}}}
    var reduced=false {didSet{if oldValue != reduced {rebuild()}}}
    private var drawing:CALayer?
    private var drawnSize=CGSize.zero
    override func layout() {
        super.layout()
        if bounds.size != drawnSize {rebuild()}
    }
    override func viewDidChangeBackingProperties(){super.viewDidChangeBackingProperties();rebuild()}
    override func viewDidMoveToWindow(){super.viewDidMoveToWindow();rebuild()}
    private func rebuild(){
        guard let layer else{return}
        CATransaction.begin();CATransaction.setDisableActions(true)
        defer{CATransaction.commit()}
        drawing?.removeFromSuperlayer();drawing=nil
        guard let coat,let window,bounds.width>0,bounds.height>0 else{return}
        drawnSize=bounds.size
        var pose=CatMotion();pose.coat=coat
        let factor=min(bounds.width/211,bounds.height/185)
        let sz=CGSize(width:224*factor,height:230*factor)
        guard let pieces=CatIdleLayers.make(pose:pose,bounds:.init(origin:.zero,size:sz),
                                           scale:max(1,window.backingScaleFactor*factor),reduced:reduced) else{return}
        pieces.group.frame.origin=CGPoint(x:bounds.midX-106*factor,y:bounds.midY-95*factor)
        layer.addSublayer(pieces.group)
        drawing=pieces.group
    }
}
private struct BannerCat:NSViewRepresentable {
    let coat:CatCoat
    let reduced:Bool
    func makeNSView(context:Context)->BannerCatView{let view=BannerCatView();view.wantsLayer=true;return view}
    func updateNSView(_ view:BannerCatView,context:Context){view.reduced=reduced;view.coat=coat}
}

struct ThemeCompanion:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let theme:WhaleTheme
    let gesture:WhaleGesture
    var preview=false
    var motion=true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View {
        Group {
            if let coat=theme.coat {
                if preview {
                    Canvas { context,size in
                        context.withCGContext {cg in
                            let k=min(size.width/101,size.height/85)
                            var pose=CatMotion();pose.coat=coat
                            let frame=pose.restingFrame()
                            cg.translateBy(x:size.width/2,y:size.height*0.605)
                            cg.scaleBy(x:k,y:k)
                            cg.translateBy(x:-frame.head.x,y:-frame.head.y)
                            CatDrawing(g:cg,coat:coat).draw(frame)
                        }
                    }
                } else {
                    BannerCat(coat:coat,reduced:reduceMotion || !motion)
                }
            } else {
                AnimatedGIFView(gesture:gesture,motion:motion && !preview)
            }
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}
