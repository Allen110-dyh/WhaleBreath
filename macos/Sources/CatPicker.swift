import AppKit
import SwiftUI

/// Switching companions is a persistent panel, not a transient nested menu.
/// It is owned separately from the pet so that a video, space change or movement
/// off the transparent silhouette cannot tear down the selector mid-click.
private final class CatChoicePanel:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
}
private final class CatChoiceContent:NSHostingView<CatPickerView> {
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}
}
@MainActor final class CatPickerWindow {
    private var panel:CatChoicePanel?
    func updateAppearance(_ appearance:String){panel?.applyWhaleAppearance(appearance)}
    var visible:Bool {panel?.isVisible==true}
    func recoverOnScreen() {
        guard let panel else{return}
        let origin=Self.recoveredOrigin(of:panel.frame,visible:NSScreen.screens.map(\.visibleFrame),pointer:NSEvent.mouseLocation)
        if let origin {panel.setFrameOrigin(origin)}
    }
    static func recoveredOrigin(of frame:NSRect,visible:[CGRect],pointer:CGPoint)->CGPoint? {
        guard !visible.contains(where:{$0.contains(frame)}),
              let screen=visible.first(where:{$0.contains(pointer)}) ?? visible.first else{return nil}
        return position(frame:screen,size:frame.size,anchor:nil,pointer:pointer)
    }
    func present(host:LifeHost,near anchor:NSRect?) {
        if let panel,panel.isVisible {recoverOnScreen();panel.orderFrontRegardless();return}
        let size=CGSize(width:532,height:360)
        let frame=NSRect(origin:.zero,size:size)
        let w=CatChoicePanel(contentRect:frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        w.title="小鲸 · 换只猫";w.isOpaque=false;w.backgroundColor = .clear;w.hasShadow=true
        w.isReleasedWhenClosed=false;w.hidesOnDeactivate=false;w.becomesKeyOnlyIfNeeded=true
        w.isMovableByWindowBackground=true;w.level=NSWindow.Level(rawValue:NSWindow.Level.floating.rawValue+1)
        w.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        w.contentView=CatChoiceContent(rootView:CatPickerView(host:host))
        w.applyWhaleAppearance(host.appearance)
        let pointer=NSEvent.mouseLocation
        if let screen=NSScreen.screens.first(where:{$0.visibleFrame.contains(anchor.map{CGPoint(x:$0.midX,y:$0.midY)} ?? pointer)}) ?? NSScreen.main {
            w.setFrameOrigin(Self.position(frame:screen.visibleFrame,size:size,anchor:anchor,pointer:pointer))
        }
        panel=w
        w.orderFrontRegardless()
    }
    static func position(frame:NSRect,size:CGSize,anchor:NSRect?,pointer:CGPoint)->CGPoint {
        let rect=frame.insetBy(dx:10,dy:10)
        let x:CGFloat,y:CGFloat
        if let anchor {
            x=anchor.minX-size.width-6>=rect.minX ? anchor.minX-size.width-6:anchor.maxX+6
            y=anchor.midY-size.height/2
        }else{x=pointer.x-size.width/2;y=pointer.y-size.height-10}
        return CGPoint(x:max(rect.minX,min(rect.maxX-size.width,x)).rounded(),
                       y:max(rect.minY,min(rect.maxY-size.height,y)).rounded())
    }
    func close(){
        panel?.orderOut(nil);panel?.contentView=nil;panel=nil
    }
}

struct CatPortraits:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    let current:CatCoat
    var reveal=false
    var body:some View {
        HStack(spacing:9){
            ForEach(Array(CatCoat.allCases.enumerated()),id:\.element){index,color in
                Button {host.selectCompanion(color,reveal:reveal)}label:{
                    VStack(spacing:5){
                        Canvas {context,size in
                            context.withCGContext{cg in
                                cg.scaleBy(x:size.width/116,y:size.height/86)
                                var pose=CatMotion();pose.coat=color
                                CatDrawing(g:cg,coat:color).portrait(pose.restingFrame(),index:index)
                            }
                        }.aspectRatio(116.0/86,contentMode:.fit)
                        .clipShape(RoundedRectangle(cornerRadius:10))
                        .overlay{RoundedRectangle(cornerRadius:10).strokeBorder(color==current ? Color.accentColor:Color.clear,lineWidth:3)}
                        Text((current==color ? "✓ ":"")+color.name).font(.system(size:14,weight:.semibold))
                        Text(color.character).font(.system(size:13)).foregroundStyle(.secondary)
                    }.frame(maxWidth:.infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(color.label)
                    .accessibilityAddTraits(current==color ? .isSelected:[])
                    .accessibilityIdentifier("cat.choose."+color.soundName)
            }
        }.frame(maxWidth:630,alignment:.leading)
    }
}

struct CatAudioSettings:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var preferences:LifePreferencesState
    @ObservedObject private var rhythm:LifeRhythmState
    init(host:LifeHost){self.host=host;preferences=host.preferencesState;rhythm=host.rhythm}
    var body:some View {
        let value=preferences.life.desktopCat ?? CatPreferences()
        HStack(spacing:10) {
            Toggle(L("互动声音"),isOn:Binding(get:{value.sounds != false},set:{enabled in
                host.configureCat{$0.sounds=enabled}
            })).fixedSize()
            Image(systemName:"speaker.wave.1").foregroundStyle(.secondary)
            Slider(value:Binding(get:{value.soundLevel},set:{level in host.configureCat{$0.volume=level}}),in:0...1,step:0.01)
                .disabled(value.sounds == false).accessibilityLabel(L("小猫音量")).frame(maxWidth:135)
            Text("\(Int((value.soundLevel*100).rounded()))%").monospacedDigit().frame(width:42)
            Spacer(minLength:0)
            Text(L(rhythm.quiet ? "静音中 · 只做动作":"仅互动时发声")).foregroundStyle(.secondary).fixedSize()
        }.font(.system(size:13))
    }
}

private struct CatPickerView:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var preferences:LifePreferencesState
    @ObservedObject private var companion:CatCompanion
    init(host:LifeHost){self.host=host;preferences=host.preferencesState;companion=host.companion}
    var body:some View {
        let prefs=preferences.life.desktopCat ?? CatPreferences()
        let enabled=companion.available
        let showing=prefs.visibility == .desktop || enabled
        return VStack(alignment:.leading,spacing:11) {
            HStack {
                Label(L("换只猫"),systemImage:"pawprint.fill").font(.system(size:17,weight:.semibold))
                Spacer()
                Button {host.catPicker.close()}label:{
                    Image(systemName:"xmark.circle.fill").font(.system(size:19)).foregroundStyle(.secondary).frame(width:26,height:26)
                }.buttonStyle(.plain).accessibilityLabel(L("关闭换猫面板"))
            }
            CatPortraits(host:host,current:prefs.coat,reveal:true)
            Text(enabled ? prefs.coat.manner:showing ? "小猫暂时收起。会议、影音或录音结束后会显示你的选择。":"已选"+prefs.coat.name+"。可点击「显示到桌面」，也可以保留出现时机。")
                .font(.system(size:13)).lineLimit(2).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:6){
                ForEach([CatAction.meow]+CatAction.tools,id:\.self) {action in
                    let wake=action == .sleep && prefs.asleep
                    Button {
                        host.companion.interact(action)
                    } label:{
                        VStack(spacing:4){
                            Image(systemName:wake ? "sun.max":action.symbol).font(.system(size:16))
                            Text(L(wake ? "叫醒":action.rawValue)).font(.system(size:12,weight:.medium))
                        }.frame(maxWidth:.infinity).frame(height:52)
                            .background(Color.accentColor.opacity(action == .meow ? 0.16:0.065),in:RoundedRectangle(cornerRadius:10))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(!enabled)
                }
            }
            Divider()
            CatAudioSettings(host:host)
            HStack{
                Button(L("移回右下角")){host.configureCat{$0.x=nil;$0.y=nil}}
                Button(L("仅休息时出现")){host.configureCat{$0.visibility = .breaks};host.catPicker.close()}
                Spacer()
                Button(L(showing ? "隐藏小猫":"显示到桌面")){
                    host.configureCat{$0.visibility=showing ? .hidden:.desktop}
                    if showing {host.catPicker.close()}
                }
                Button(L("完成")){host.catPicker.close()}.buttonStyle(WhaleCapsuleButtonStyle(prominent:true))
            }.font(.system(size:13))
        }.padding(.horizontal,18).frame(width:532,height:360)
         .background(.thickMaterial,in:RoundedRectangle(cornerRadius:19,style:.continuous))
         .overlay{RoundedRectangle(cornerRadius:19,style:.continuous).strokeBorder(.primary.opacity(0.11))}
         .whaleAppearance(host)
    }
}
