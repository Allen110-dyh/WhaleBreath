import AppKit
import ImageIO
import QuartzCore
import SwiftUI

enum LifeMotion {
    static let spring = Animation.spring(response: 0.34, dampingFraction: 0.84)
}

@MainActor extension NSWindow {
    func useWhaleGlass(appearance: String) {
        styleMask.insert(.fullSizeContentView)
        titlebarAppearsTransparent=true
        titleVisibility = .hidden
        isOpaque=false
        backgroundColor = .clear
        applyWhaleAppearance(appearance)
    }

    func applyWhaleAppearance(_ name:String) {
        switch name {
        case "light": appearance=NSAppearance(named:.aqua)
        case "dark": appearance=NSAppearance(named:.darkAqua)
        default: appearance=nil
        }
    }
}

struct GlassWindowBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        view.material = material
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        if view.material != material { view.material = material }
    }
}

struct LifeGlassBackdrop: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @Environment(\.whaleTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var solid
    var material: NSVisualEffectView.Material = .underWindowBackground

    var body: some View {
        let palette=theme.colors(scheme)
        GlassWindowBackdrop(material: material)
            .overlay {
                if solid { palette.sky }
                else {
                    LinearGradient(colors:[palette.sky,palette.horizon,palette.sky],
                                   startPoint:.topLeading,endPoint:.bottomTrailing)
                        .opacity(material == .sidebar ? 0.66 : 0.46)
                }
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct LifeCardStyle: ViewModifier {
    @Environment(\.whaleTheme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var solid
    var banner = false
    var fillRow = false
    var compact = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var hovering = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: WorkspaceLayout.radius, style: .continuous)
        let palette=theme.colors(scheme)
        content
            .padding(.horizontal,WorkspaceLayout.inset)
            .padding(.vertical,compact ? WorkspaceLayout.compactInset:WorkspaceLayout.inset)
            .frame(maxWidth:.infinity,maxHeight:fillRow ? .infinity:nil,alignment:.topLeading)
            .background {
                ZStack {
                    if banner {ThemeScenery(theme:theme).clipShape(shape)}
                    else if solid {shape.fill(palette.sky)}
                    else {
                        shape.fill(.thinMaterial)
                            .overlay(shape.fill(palette.sky.opacity(scheme == .dark ? 0.36:0.32)))
                            .overlay(shape.fill(.white.opacity(scheme == .dark ? 0.018:0.17)))
                    }
                }.shadow(color: .black.opacity(scheme == .dark ? 0.13:0.065),radius:9,x:0,y:3)
                    .allowsHitTesting(false)
            }
            .overlay {
                shape.fill(.white.opacity(hovering ? (scheme == .dark ? 0.025 : 0.12) : 0))
                    .allowsHitTesting(false)
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.24 : 0.68),
                                            .white.opacity(0.10), palette.accent.opacity(0.15)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth:0.75)
                    .allowsHitTesting(false)
            }
            .onHover { inside in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { hovering = inside } }
    }
}

extension View {
    func lifeCard(banner:Bool=false,fillRow:Bool=false,compact:Bool=false) -> some View {
        modifier(LifeCardStyle(banner:banner,fillRow:fillRow,compact:compact))
    }
}

struct WhaleCapsuleButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.whaleTheme) private var theme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let palette=theme.colors(scheme)
        let shape=Capsule()
        configuration.label
            .font(.system(size: AppTypography.control, weight: prominent ? .semibold : .medium))
            .symbolRenderingMode(.hierarchical)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .frame(minHeight: 27)
            .foregroundStyle(prominent ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
            .background {
                if prominent {
                    shape.fill(palette.button)
                } else { shape.fill(.ultraThinMaterial).overlay(shape.fill(palette.accent.opacity(0.065))) }
            }
            .overlay {
                shape.fill(.white.opacity(hovering && enabled ? 0.16 : 0))
                    .allowsHitTesting(false)
            }
            .overlay { shape.strokeBorder(.white.opacity(scheme == .dark ? 0.19 : 0.59), lineWidth: 0.5).allowsHitTesting(false) }
            .contentShape(shape)
            .opacity(enabled ? 1 : 0.48)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : LifeMotion.spring, value: configuration.isPressed)
            .onHover { inside in withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { hovering = inside } }
    }
}

struct LifeSegments<Value: Hashable>: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let values:[Value]
    @Binding var selection:Value
    let name:(Value)->String
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(values,id:\.self) { item in
                Button {
                    withAnimation(reduceMotion ? nil : LifeMotion.spring) { selection=item }
                } label: {
                    Text(L(name(item))).lineLimit(1).font(.system(size: AppTypography.control, weight: selection==item ? .semibold : .medium))
                        .fixedSize(horizontal:true,vertical:false)
                        .padding(.horizontal,values.count>4 ? 4:10).padding(.vertical,6).frame(maxWidth:.infinity)
                        .contentShape(Capsule())
                        .background {
                            if selection==item {
                                Capsule().fill(Color.accentColor.opacity(0.15))
                                    .overlay {Capsule().strokeBorder(.white.opacity(0.34),lineWidth:0.5)}
                                    .matchedGeometryEffect(id:"selection",in:highlight)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection==item ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.ultraThinMaterial,in:Capsule())
    }
}

enum WhaleGesture {case wave,stretch}

struct AnimatedGIFView:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let gesture:WhaleGesture
    var motion=true
    var body:some View {
        FluidWhale(motion:motion)
            .scaleEffect(gesture == .stretch ? 1.05:0.88)
    }
}

struct FluidWhale: View {
    @ObservedObject private var localization=AppLanguageState.shared
    var motion=true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().fill(.cyan.opacity(0.10)).frame(width:92,height:92).blur(radius:12)
            Glyph()
                .fill(LinearGradient(colors:[Color(red:0.20,green:0.59,blue:0.85),Color(red:0.35,green:0.80,blue:0.87)],
                                     startPoint:.bottomLeading,endPoint:.topTrailing))
                .frame(width:100,height:66)
                .phaseAnimator(reduceMotion || !motion ? [false] : [false,true]) { body, floating in
                    body.rotationEffect(.degrees(floating ? 3:-3)).offset(y:floating ? -4:3)
                } animation: { _ in .easeInOut(duration:2.4) }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }

    private struct Glyph: Shape {
        func path(in rect:CGRect)->Path {
            func p(_ x:Double,_ y:Double)->CGPoint {CGPoint(x:rect.width*x,y:rect.height*y)}
            var path=Path()
            path.move(to:p(0.04,0.52))
            path.addQuadCurve(to:p(0.48,0.25),control:p(0.16,0.10))
            path.addQuadCurve(to:p(0.76,0.43),control:p(0.65,0.30))
            path.addQuadCurve(to:p(0.83,0.13),control:p(0.79,0.30))
            path.addQuadCurve(to:p(0.93,0.35),control:p(0.90,0.16))
            path.addQuadCurve(to:p(0.99,0.34),control:p(0.97,0.30))
            path.addQuadCurve(to:p(0.78,0.61),control:p(0.97,0.54))
            path.addQuadCurve(to:p(0.40,0.84),control:p(0.68,0.84))
            path.addQuadCurve(to:p(0.04,0.52),control:p(0.15,0.85))
            path.closeSubpath()
            return path
        }
    }
}
