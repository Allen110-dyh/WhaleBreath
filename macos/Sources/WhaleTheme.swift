import SwiftUI

@MainActor enum CompanionMark {
    static let sidebar:NSImage = {
        if let url=Bundle.main.url(forResource:"app-icon",withExtension:"png",subdirectory:"art"),
           let mark=NSImage(contentsOf:url) {return mark}
        return NSApp.applicationIconImage ?? NSImage(size:NSSize(width:32,height:32))
    }()
}

enum WhaleTheme: String, CaseIterable, Identifiable {
    case paper, forest, cosmos, berry, amber, tide
    var id: Self { self }
    // Keep the five original preference keys so existing palettes survive an upgrade.
    var coat:CatCoat? {
        switch self {
        case .paper:return .ginger
        case .forest:return .tabby
        case .cosmos:return .black
        case .berry:return .tuxedo
        case .amber:return .rust
        case .tide:return nil
        }
    }
    var character:String {coat?.name ?? "鲸娘"}
    var scene:String {
        switch self {
        case .tide:return "晴海"
        case .forest:return "青松"
        case .amber:return "暮橙"
        case .cosmos:return "星河"
        case .paper:return "墨笺"
        case .berry:return "莓果"
        }
    }
    var name:String {character+" · "+scene}
    func colors(_ scheme: ColorScheme) -> ThemeColors {
        let dark = scheme == .dark
        switch self {
        case .tide:
            return ThemeColors(accent:dark ? "85DBFF":"08639C",button:"096698",
                               sky:dark ? "102D46":"E5F6FF",horizon:dark ? "194866":"ACE4F8",
                               far:dark ? "296889":"70C1E1",near:dark ? "123955":"2783BB")
        case .forest:
            return ThemeColors(accent:dark ? "95E7C0":"136647",button:"186746",
                               sky:dark ? "112E28":"F0F7E9",horizon:dark ? "365747":"D0EACA",
                               far:dark ? "4B7964":"80B196",near:dark ? "163B34":"22644E")
        case .amber:
            return ThemeColors(accent:dark ? "FFB18A":"9C431B",button:"A6441E",
                               sky:dark ? "40222A":"FFF2DF",horizon:dark ? "783A34":"FFC393",
                               far:dark ? "9D5948":"F19262",near:dark ? "4C2531":"BD5138")
        case .berry:
            return ThemeColors(accent:dark ? "FFB1CB":"9A2755",button:"AC315D",
                               sky:dark ? "361D30":"FFF0F3",horizon:dark ? "653048":"F9C3D4",
                               far:dark ? "A04D70":"E688A8",near:dark ? "50233D":"AC386A")
        case .cosmos:
            return ThemeColors(accent:dark ? "CEBEFF":"6033AB",button:"6041AF",
                               sky:dark ? "201C3D":"F1ECFF",horizon:dark ? "43317C":"C6B6FA",
                               far:dark ? "7251BB":"9382E8",near:dark ? "262051":"51439B")
        case .paper:
            return ThemeColors(accent:dark ? "F0CE9F":"604732",button:"594433",
                               sky:dark ? "292825":"FBF7EC",horizon:dark ? "413F38":"E7DDC9",
                               far:dark ? "817A68":"ADA691",near:dark ? "242422":"52574D")
        }
    }
}

struct ThemeColors {
    let accent: Color
    let button: Color
    let sky: Color
    let horizon: Color
    let far: Color
    let near: Color
    init(accent:String,button:String,sky:String,horizon:String,far:String,near:String) {
        self.accent=Color(hex:accent)
        self.button=Color(hex:button)
        self.sky=Color(hex:sky)
        self.horizon=Color(hex:horizon)
        self.far=Color(hex:far)
        self.near=Color(hex:near)
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = WhaleTheme.tide
}
extension EnvironmentValues {
    var whaleTheme: WhaleTheme {
        get {self[ThemeKey.self]}
        set {self[ThemeKey.self]=newValue}
    }
}

private struct ThemeScope: ViewModifier {
    @ObservedObject var appearance: LifeThemeState
    @Environment(\.colorScheme) private var scheme
    func body(content:Content) -> some View {
        let theme=appearance.selected
        let accent=theme.colors(scheme).accent
        content.environment(\.whaleTheme,theme).tint(accent).accentColor(accent)
    }
}

@MainActor final class LifeThemeState: ObservableObject {
    @Published var selected: WhaleTheme = .tide
}
extension View {
    func whaleAppearance(_ host: LifeHost) -> some View {
        modifier(ThemeScope(appearance:host.themeState))
    }
}

/// Resolution-independent artwork shared by the welcome banner and theme previews.
/// The canvas is static; animation of the companion is independent.
struct ThemeScenery: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let theme: WhaleTheme
    var miniature = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let palette=theme.colors(scheme)
        Canvas { canvas,size in
            guard size.width > 0, size.height > 0 else {return}
            let width=size.width, height=size.height
            let bounds=CGRect(origin:.zero,size:size)
            func point(_ x:CGFloat,_ y:CGFloat) -> CGPoint {CGPoint(x:width*x,y:height*y)}
            func disk(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ color:Color) {
                let center=point(x,y)
                canvas.fill(Path(ellipseIn:CGRect(x:center.x-r,y:center.y-r,width:r*2,height:r*2)),with:.color(color))
            }
            func ridge(_ start: CGFloat, _ segments: [(CGFloat,CGFloat,CGFloat,CGFloat,CGFloat,CGFloat)], _ color:Color) {
                var line=Path()
                line.move(to:point(0,start))
                for p in segments {line.addCurve(to:point(p.4,p.5),control1:point(p.0,p.1),control2:point(p.2,p.3))}
                line.addLine(to:point(1,1));line.addLine(to:point(0,1));line.closeSubpath()
                canvas.fill(line,with:.color(color))
            }
            let center: CGFloat=miniature ? 0.58 : 0.67
            let sunY: CGFloat=miniature ? 0.41 : 0.46
            canvas.fill(Path(bounds),with:.linearGradient(Gradient(colors:[palette.sky,palette.horizon]),
                                                        startPoint:point(0.15,0),endPoint:point(0.92,0.85)))
            switch theme {
            case .tide:
                disk(center,0.42,height*0.19,.white.opacity(0.43))
                ridge(0.69,[(0.26,0.30,0.33,0.95,0.60,0.64),(0.78,0.43,0.88,0.65,1,0.46)],palette.far.opacity(0.56))
                ridge(0.93,[(0.31,0.49,0.50,0.57,0.69,0.78),(0.82,0.92,0.90,0.57,1,0.57)],palette.near.opacity(0.45))
                ridge(0.88,[(0.22,0.90,0.43,1.04,0.67,0.82),(0.83,0.67,0.87,0.67,1,0.89)],palette.near.opacity(0.62))
                for i in 0..<5 {
                    let x=0.41+CGFloat(i)*0.091
                    let y:CGFloat = i.isMultiple(of:2) ? 0.39 : 0.24
                    let radius=height*(0.013+CGFloat(i%3)*0.009)
                    canvas.stroke(Path(ellipseIn:CGRect(x:x*width,y:y*height,width:radius*2,height:radius*2)),
                                  with:.color(.white.opacity(0.73)),lineWidth:1.15)
                }
            case .forest:
                disk(center-0.04,0.33,height*0.15,Color(hex:"FFECB6").opacity(0.86))
                ridge(0.78,[(0.29,0.58,0.39,0.13,0.58,0.54),(0.76,0.84,0.89,0.14,1,0.27)],palette.far.opacity(0.62))
                ridge(0.70,[(0.31,0.59,0.41,0.97,0.65,0.63),(0.80,0.40,0.91,0.55,1,0.60)],palette.near.opacity(0.38))
                ridge(0.93,[(0.26,0.72,0.42,0.70,0.62,0.88),(0.74,0.94,0.83,0.76,1,0.68)],palette.near.opacity(0.85))
                let count=miniature ? 8:18
                for i in 0..<count {
                    let x=width*(0.39+0.63*CGFloat(i)/CGFloat(count))
                    let y=height*(0.81+0.08*sin(Double(i)*0.38))
                    let h=height*(0.13+CGFloat((i*7)%11)*0.022)
                    for j in 0..<3 {
                        let dy=CGFloat(j)*h*0.21
                        let spread=h*(0.16+CGFloat(j)*0.035)
                        var pine=Path()
                        pine.move(to:CGPoint(x:x,y:y-h+dy))
                        pine.addLine(to:CGPoint(x:x-spread,y:y-h*0.39+dy))
                        pine.addLine(to:CGPoint(x:x+spread,y:y-h*0.39+dy))
                        pine.closeSubpath()
                        canvas.fill(pine,with:.color(palette.near.opacity(0.92)))
                    }
                }
            case .amber:
                disk(center,sunY,height*0.38,.white.opacity(0.13))
                disk(center,sunY,height*0.27,Color(hex:"FFEAB2"))
                ridge(0.84,[(0.23,0.33,0.39,0.28,0.56,0.57),(0.75,0.81,0.85,0.26,1,0.39)],palette.far.opacity(0.76))
                ridge(0.91,[(0.24,0.75,0.36,0.42,0.62,0.75),(0.85,1.01,0.85,0.54,1,0.50)],palette.near.opacity(0.65))
                ridge(0.96,[(0.24,1.12,0.39,0.78,0.58,0.87),(0.73,0.93,0.90,0.72,1,0.75)],palette.near)
                for i in 0..<3 {
                    let o=point(center-0.21+CGFloat(i)*0.06,0.3-0.06*CGFloat(i%2))
                    let d=height*0.055
                    var wings=Path()
                    wings.move(to:CGPoint(x:o.x-d,y:o.y-d*0.4))
                    wings.addQuadCurve(to:o,control:CGPoint(x:o.x-0.35*d,y:o.y-d*0.5))
                    wings.addQuadCurve(to:CGPoint(x:o.x+d,y:o.y-d*0.5),control:CGPoint(x:o.x+d*0.4,y:o.y-d*0.55))
                    canvas.stroke(wings,with:.color(palette.near.opacity(0.72)),lineWidth:miniature ? 0.8:1.7)
                }
            case .berry:
                ridge(0.7,[(0.24,0.31,0.48,0.95,0.62,0.64),(0.81,0.29,0.9,0.70,1,0.59)],palette.far.opacity(0.45))
                ridge(0.84,[(0.32,0.91,0.48,0.38,0.7,0.78),(0.84,0.95,0.95,0.65,1,0.65)],palette.near.opacity(0.51))
                // A trailing strand and a ball of yarn for 跳豆.
                let origin=point(miniature ? 0.22:center,0.55)
                let radius=height*0.225
                var strand=Path()
                strand.move(to:point(0.22,0.73))
                strand.addCurve(to:point(0.58,0.75),control1:point(0.49,0.9),control2:point(0.56,0.33))
                strand.addCurve(to:point(0.49,0.67),control1:point(0.6,0.99),control2:point(0.45,0.98))
                strand.addCurve(to:origin,control1:point(0.52,0.45),control2:point(0.54,0.84))
                canvas.stroke(strand,with:.color(.white.opacity(0.72)),lineWidth:height*0.017)
                var ball=canvas
                ball.translateBy(x:origin.x,y:origin.y)
                let outline=Path(ellipseIn:.init(x:-radius,y:-radius,width:radius*2,height:radius*2))
                ball.fill(outline,with:.color(palette.near))
                ball.clip(to:outline)
                for i in -4...4 {
                    let x=radius*CGFloat(i)*0.33
                    var thread=Path()
                    thread.move(to:CGPoint(x:x-radius*0.7,y:-radius))
                    thread.addQuadCurve(to:CGPoint(x:x+radius*0.5,y:radius),control:CGPoint(x:x+radius*0.85,y:0))
                    ball.stroke(thread,with:.color(.white.opacity(0.5)),lineWidth:radius*0.066)
                }
                for i in -1...1 {
                    let y=radius*CGFloat(i)*0.22
                    var thread=Path()
                    thread.move(to:CGPoint(x:-radius,y:y+radius*0.5))
                    thread.addQuadCurve(to:CGPoint(x:radius,y:y-radius*0.62),control:CGPoint(x:0,y:y+radius*0.18))
                    ball.stroke(thread,with:.color(palette.far),lineWidth:radius*0.15)
                }
                for i in 0..<5 {disk(0.42+CGFloat(i)*0.1,i%2==0 ? 0.24:0.36,2,.white.opacity(0.8))}
            case .cosmos:
                canvas.fill(Path(bounds),with:.linearGradient(Gradient(colors:[palette.sky,palette.far,palette.near]),
                                                               startPoint:point(0.24,0.25),endPoint:point(1,0.8)))
                for i in 1...(miniature ? 22:86) {
                    disk(CGFloat((i*67)%97)/97,CGFloat((i*i*19)%103)/103,
                         CGFloat(i%3)*0.45+0.45,.white.opacity(0.4+Double(i%5)*0.13))
                }
                let origin=point(center,0.49), radius=height*0.21
                var local=canvas
                local.translateBy(x:origin.x,y:origin.y)
                local.rotate(by:.degrees(-22))
                let orbit=Path(ellipseIn:CGRect(x:-radius*1.82,y:-radius*0.42,width:radius*3.64,height:radius*0.84))
                local.stroke(orbit,with:.color(.white.opacity(0.72)),lineWidth:height*0.018)
                let planet=Path(ellipseIn:CGRect(x:-radius,y:-radius,width:2*radius,height:2*radius))
                local.fill(planet,with:.linearGradient(Gradient(colors:[Color(hex:"FFE5DB"),Color(hex:"B1B1FA"),palette.near]),
                                                       startPoint:CGPoint(x:0,y:-radius),endPoint:CGPoint(x:0,y:radius)))
                local.clip(to:Path(CGRect(x:-2*radius,y:0,width:4*radius,height:radius)))
                local.stroke(orbit,with:.color(.white.opacity(0.9)),lineWidth:height*0.018)
            case .paper:
                let stroke=scheme == .dark ? Color.white:Color.black
                var grid=Path()
                let step=miniature ? 8.0:20.0
                for x in stride(from:0.0,to:width,by:step) {grid.move(to:CGPoint(x:x,y:0));grid.addLine(to:CGPoint(x:x,y:height))}
                for y in stride(from:0.0,to:height,by:step) {grid.move(to:CGPoint(x:0,y:y));grid.addLine(to:CGPoint(x:width,y:y))}
                canvas.stroke(grid,with:.color(stroke.opacity(0.075)),lineWidth:0.65)
                disk(center+0.04,0.29,height*0.115,Color(hex:"C75038").opacity(0.88))
                for i in 0..<3 {
                    var mountain=Path()
                    for j in 0...120 {
                        let x=CGFloat(j)/120
                        let y=0.59+Double(i)*0.16+0.11*sin(x*12+Double(i)*2)+0.055*cos(x*31+Double(i))+0.016*cos(x*217)
                        if j==0 {mountain.move(to:point(x,y))} else {mountain.addLine(to:point(x,y))}
                    }
                    mountain.addLine(to:point(1,1));mountain.addLine(to:point(0,1));mountain.closeSubpath()
                    canvas.fill(mountain,with:.color(stroke.opacity(0.10+Double(i)*0.075)))
                }
            }
            if !miniature {
                let fade:CGFloat = width<610 ? 0.75 : 0.62
                canvas.fill(Path(bounds),with:.linearGradient(Gradient(colors:[palette.sky,palette.sky.opacity(0.99),palette.sky.opacity(0)]),
                                                               startPoint:point(0,0),endPoint:point(fade,0)))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct ThemeSelector: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host: LifeHost
    @ObservedObject private var state: LifeThemeState
    @Environment(\.colorScheme) private var scheme
    init(host:LifeHost) {self.host=host;state=host.themeState}
    var body: some View {
        HStack(spacing:8) {
            ForEach(WhaleTheme.allCases) { theme in
                let selected=state.selected==theme
                Button { host.selectTheme(theme) } label: {
                    VStack(spacing:7) {
                        ThemeScenery(theme:theme,miniature:true).frame(height:65)
                            .overlay {
                                ThemeCompanion(theme:theme,gesture:.wave,preview:true)
                                    .frame(width:74,height:65).offset(y:1)
                            }
                            .clipShape(RoundedRectangle(cornerRadius:10,style:.continuous))
                            .overlay(alignment:.topTrailing) {
                                if selected {
                                    Image(systemName:"checkmark.circle.fill")
                                        .symbolRenderingMode(.palette).foregroundStyle(.white,theme.colors(scheme).button)
                                        .font(.system(size:17,weight:.medium)).padding(6)
                                }
                            }
                        Text(L(theme.name)).font(.system(size:13,weight:.medium)).lineLimit(1).minimumScaleFactor(0.84).frame(height:18)
                    }.frame(minWidth:0,maxWidth:.infinity).padding(5).contentShape(Rectangle())
                        .background(RoundedRectangle(cornerRadius:12).fill(theme.colors(scheme).accent.opacity(selected ? 0.11:0.025)))
                        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(theme.colors(scheme).accent.opacity(selected ? 0.88:0.16),lineWidth:selected ? 1.5:0.5))
                }.buttonStyle(.plain).accessibilityLabel(theme.name+"主题")
                    .accessibilityAddTraits(selected ? .isSelected:[])
            }
        }
    }
}

struct ThemeShortcuts: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host: LifeHost
    @ObservedObject private var state:LifeThemeState
    @Environment(\.colorScheme) private var scheme
    init(host:LifeHost) {self.host=host;state=host.themeState}
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            Text(L("主题")+" · "+L(state.selected.name)).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            HStack(spacing:3) {
                ForEach(WhaleTheme.allCases) { item in
                    let selected=state.selected == item
                    Button {host.selectTheme(item)} label:{
                        ZStack {
                            Circle().fill(item.colors(scheme).button).frame(width:18,height:18)
                            if selected {Image(systemName:"checkmark").font(.system(size:9,weight:.bold)).foregroundStyle(.white)}
                        }.frame(width:20,height:25).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(item.name).accessibilityLabel(L("切换到"+item.name))
                        .accessibilityAddTraits(selected ? .isSelected:[])
                }
            }
        }.padding(.horizontal,3).padding(.bottom,6)
    }
}
