import SwiftUI

extension AppKind {
    var hue:Color {
        switch self {
        case .research,.document,.literature:return .blue
        case .work:return .teal
        case .study:return .purple
        case .leisure:return .pink
        case .rest:return .mint
        case .daily:return .indigo
        case .mixed:return .secondary
        case .simulation,.coding:return .teal
        case .ai:return .purple
        case .communication:return .orange
        case .video,.game:return .pink
        case .meeting,.course:return .green
        case .browser:return .indigo
        case .waiting,.idle,.other:return .gray
        }
    }
    var icon:String {
        switch self {
        case .research:return "books.vertical"
        case .work:return "briefcase"
        case .study:return "graduationcap"
        case .leisure:return "play.circle"
        case .rest:return "leaf"
        case .daily:return "safari"
        case .mixed:return "square.stack.3d.up"
        case .document:return "doc.text"
        case .literature:return "books.vertical"
        case .coding:return "chevron.left.forwardslash.chevron.right"
        case .simulation:return "waveform.path.ecg"
        case .ai:return "sparkles"
        case .communication:return "bubble.left.and.bubble.right"
        case .video:return "play.rectangle"
        case .game:return "gamecontroller"
        case .course:return "graduationcap"
        case .meeting:return "video"
        case .browser:return "globe"
        case .other:return "macwindow"
        case .idle:return "cup.and.saucer"
        case .waiting:return "hourglass"
        }
    }
}

struct UsageToolbar:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @Binding var showPrivacy:Bool
    @Binding var compact:Bool
    @ObservedObject private var preferences:LifePreferencesState
    init(host:LifeHost,showPrivacy:Binding<Bool>,compact:Binding<Bool>) {
        self.host=host;_showPrivacy=showPrivacy;_compact=compact;preferences=host.preferencesState
    }
    var body:some View {
        let prefs=preferences.life.foregroundPreferences ?? ForegroundPreferences()
        return HStack(spacing:10){
            LifeSegments(values:CalendarLayer.allCases,selection:Binding(get:{prefs.layer},
                set:{layer in host.changeForeground{$0.layer=layer}}),name:{$0.rawValue}).frame(width:267)
            Spacer(minLength:0)
            if prefs.layer == .overlay {
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:6){
                        RoundedRectangle(cornerRadius:3).strokeBorder(.tint,lineWidth:1.5).frame(width:16,height:12)
                        Text(L("计划"))
                        RoundedRectangle(cornerRadius:3).fill(.blue.opacity(0.32)).frame(width:16,height:12)
                        Text(L("实际活动 · 重合加深"))
                    }.font(.system(size:13)).foregroundStyle(.secondary).fixedSize()
                    Color.clear.frame(width:0,height:1)
                }
            }
            Button{compact.toggle()}label:{
                Image(systemName:compact ? "plus.magnifyingglass":"minus.magnifyingglass").frame(width:20,height:22)
            }.buttonStyle(.plain).help(L(compact ? "放大时间轴":"紧凑显示更多小时")).accessibilityLabel(L("切换时间轴缩放"))
            Button{host.changeForeground{$0.enabled.toggle()}}label:{
                Label(L(prefs.enabled ? "记录中":"已暂停"),systemImage:prefs.enabled ? "record.circle":"pause.circle")
                    .foregroundStyle(prefs.enabled ? Color.accentColor:Color.secondary)
            }.buttonStyle(.borderless).fixedSize().help(L(prefs.enabled ? "暂停按用途记录":"继续按用途记录"))
                .accessibilityIdentifier("usage.recording")
            Button{showPrivacy=true}label:{Image(systemName:"slider.horizontal.3").frame(width:24,height:24)}
                .buttonStyle(.borderless).help(L("前台记录与隐私")).accessibilityLabel(L("前台记录与隐私"))
        }
    }
}

struct UsageInspection:Identifiable {
    let id=UUID()
    var day:Date
    var events:[CalendarItem]=[]
    var focus:ForegroundSpan?
}

struct UsageWindow:Identifiable,Equatable {
    let id:String
    let label:String
    let range:DateInterval
    static func list(_ data:TimelineDay)->[Self] {
        let items=data.placements.compactMap{entry->Self? in
            guard entry.end>entry.start else{return nil}
            return Self(id:entry.id,label:entry.item.title,range:DateInterval(start:entry.start,end:entry.end))
        }
        let events=data.events.compactMap{entry->Self? in
            guard let start=entry.start else{return nil}
            let end=entry.end ?? start.addingTimeInterval(1800)
            guard end>start else{return nil}
            return Self(id:"cal"+entry.id,label:entry.title,range:DateInterval(start:start,end:end))
        }
        return (items+events).sorted{$0.range.start<$1.range.start}
    }
}

/// One logical activity per mark, with a shared geometry for paint and hit testing.
struct UsagePaint:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let blocks:[ActivityBlock]
    let day:TimelineDay
    let layout:PlanningCalendar
    let axis:CalendarAxis
    let labels:Bool
    let inspect:(ForegroundSpan)->Void
    private struct Slice:Identifiable {
        let block:ActivityBlock
        var row:ForegroundSpan {block.row}
        let y:Double
        let bottom:Double
        let topLabel:Double
        let bottomLabel:Double
        var id:Date {row.id}
    }
    private var slices:[Slice] {
        let windows=UsageWindow.list(day).map{window in
            (axis.y(layout.minute(of:window.range.start,relativeTo:day.day)),axis.y(layout.minute(of:window.range.end,relativeTo:day.day)))
        }
        return blocks.compactMap{block in
            let row=block.row
            let y=axis.y(layout.minute(of:row.start,relativeTo:day.day))
            let bottom=axis.y(layout.minute(of:row.end,relativeTo:day.day))
            guard bottom>y else{return nil}
            var start=y,stop=bottom
            for band in axis.bands where band.y<bottom && band.y+band.height>y {
                if band.y<=start {start=max(start,band.y+band.height)}
                else if band.y-start>stop-band.y-band.height {stop=band.y}
                else {start=band.y+band.height}
            }
            guard stop>start else{return nil}
            for (a,b) in windows where a<stop && b>start {
                let reserved=a+min(b-a,b-a>=42 ? 39:21)
                if a>start && a-start>stop-reserved {stop=a}
                else {start=max(start,reserved)}
                if b<=stop && b>=stop-9 && stop-start>26 {stop=b-9}
            }
            return Slice(block:block,y:y,bottom:bottom,topLabel:start,bottomLabel:stop)
        }
    }
    var body:some View {
        let slices=self.slices
        return GeometryReader {geo in
            let width=geo.size.width
            if !labels {
                Canvas{ctx,size in
                    for piece in slices {
                        let row=piece.row,ink=row.app.kind.hue
                        let h=max(0,piece.bottom-piece.y-0.65)
                        if h<5 || piece.block.seconds<0.5*row.seconds {
                            // Do not paint sub-minute marks as full-width stripes.
                            ctx.fill(Path(ellipseIn:CGRect(x:size.width-9,y:(piece.y+piece.bottom)/2-1.8,width:3.6,height:3.6)),
                                     with:.color(ink.opacity(0.68)))
                            continue
                        }
                        let rect=CGRect(x:3,y:piece.y,width:max(0,size.width-6),height:h)
                        let quiet=row.app.kind == .idle || row.app.kind == .waiting
                        let amount=quiet ? 0.065:row.app.kind == .mixed ? 0.11:0.19
                        ctx.fill(Path(roundedRect:rect,cornerRadius:min(6,h/3)),with:.color(ink.opacity(amount)))
                        ctx.fill(Path(roundedRect:CGRect(x:size.width-7,y:piece.y+1,width:3.5,height:h-2),cornerRadius:1.6),
                                 with:.color(ink.opacity(0.82)))
                        if quiet && h>10 {
                            var stripes=Path()
                            for x in stride(from:rect.minX,through:rect.maxX+h,by:8) {
                                stripes.move(to:CGPoint(x:min(x,rect.maxX),y:rect.minY+max(0,x-rect.maxX)))
                                stripes.addLine(to:CGPoint(x:max(rect.minX,x-h),y:rect.minY+min(h,x-rect.minX)))
                            }
                            ctx.stroke(stripes,with:.color(.secondary.opacity(0.18)),lineWidth:1)
                        }
                    }
                }
            } else {
                ForEach(slices){piece in
                    let row=piece.row,kind=row.app.kind
                    let label=UsageFormat.range(row,layout.calendar)+" · "+piece.block.breakdown
                    if piece.bottomLabel-piece.topLabel>=16 && width>36 {
                        let short=piece.bottomLabel-piece.topLabel<26
                        let tiny=width<72 || (short && width<142)
                        let labelWidth=max(16,short ? width/2-20:width-16)
                        let detail=piece.bottomLabel-piece.topLabel>=47 && width>=180 && piece.block.totals.count>1
                        let labelHeight=min(detail ? 43.0:21.0,piece.bottomLabel-piece.topLabel)
                        Button{inspect(row)}label:{
                            VStack(alignment:.trailing,spacing:3) {
                                if tiny {
                                    Image(systemName:kind.icon).font(.system(size:12,weight:.medium))
                                } else {
                                    ViewThatFits(in:.horizontal) {
                                        HStack(spacing:5){
                                            Image(systemName:kind.icon).foregroundStyle(kind.hue)
                                            Text(piece.block.title).fontWeight(.semibold)
                                            Text(UsageFormat.duration(piece.block.labelSeconds))
                                        }.fixedSize()
                                        HStack(spacing:4) {
                                            Circle().fill(kind.hue).frame(width:6,height:6)
                                            Text(piece.block.title).fontWeight(.medium)
                                        }.fixedSize()
                                        Text(piece.block.title).lineLimit(1).truncationMode(.tail)
                                    }
                                    if detail {
                                        Text(piece.block.subline).font(.system(size:12)).foregroundStyle(.secondary)
                                            .monospacedDigit().lineLimit(1).truncationMode(.tail)
                                    }
                                }
                            }
                            .font(.system(size:13)).padding(.horizontal,3)
                            .frame(width:labelWidth,height:labelHeight,alignment:.trailing)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
                            .offset(x:width-labelWidth-10,y:piece.bottomLabel-labelHeight)
                    } else if piece.bottom-piece.y>=2 {
                        Button{inspect(row)}label:{Color.clear.frame(width:7,height:piece.bottom-piece.y).contentShape(Rectangle())}
                            .buttonStyle(.plain).offset(x:width-8,y:piece.y).help(label).accessibilityLabel(label)
                    }
                }
            }
        }.frame(height:axis.height)
    }
}

struct UsageFootnote:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    let day:Date
    let records:[ForegroundSpan]
    let inspect:()->Void
    var body:some View {
        let stats=UsageStats(records)
        return VStack(spacing:9){
            Divider()
            HStack(spacing:8) {
                let title=host.engine.cal.isDateInToday(day) ? "今日":String(LocalClock.day(day,host.engine.cal).suffix(5))
                Image(systemName:"clock.arrow.circlepath").foregroundStyle(.tint)
                Text(title+"活动").fontWeight(.medium)
                if !host.foreground.error.isEmpty {Text(host.foreground.error).foregroundStyle(.secondary)}
                else if !records.isEmpty {
                    Text(UsageFormat.duration(stats.active)).monospacedDigit().fontWeight(.semibold)
                    if let first=stats.top {
                        Text("· "+first.app.name+" "+UsageFormat.duration(first.seconds)).foregroundStyle(.secondary).lineLimit(1)
                    } else if stats.absent>0 {
                        Text(L("· "+(stats.allPurposes.first?.app.name ?? "等待")+" "+UsageFormat.duration(stats.allPurposes.first?.seconds ?? 0))).foregroundStyle(.secondary)
                    }
                } else {
                    Text(L(!host.foregroundPrefs.enabled ? "记录已暂停":(day>Date() ? "尚未到来":"暂无记录"))).foregroundStyle(.secondary)
                }
                Spacer(minLength:0)
                Button(L("时段明细"),action:inspect).buttonStyle(.link).fixedSize().accessibilityIdentifier("usage.details")
            }.font(.system(size:14))
        }
    }
}
