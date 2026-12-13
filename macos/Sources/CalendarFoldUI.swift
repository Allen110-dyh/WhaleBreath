import SwiftUI

struct CalendarFoldEditor:View {
    @ObservedObject private var localization=AppLanguageState.shared
    @Binding var settings:CalendarFold
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Toggle(L("折叠空闲时段"),isOn:$settings.enabled).font(.headline).toggleStyle(.switch)
                .accessibilityIdentifier("plan.fold.enabled")
            Text(L("三日和周视图共用。任意一天有活动，相关时间会自动保留。结束时间早于开始时间表示跨夜。"))
                .font(.system(size:13)).fixedSize(horizontal:false,vertical:true)
            ScrollView {
                VStack(spacing:8) {
                    ForEach(settings.periods.indices,id:\.self) { index in
                        HStack(spacing:10) {
                            DatePicker(L("开始"),selection:clock(index,\.start),displayedComponents:.hourAndMinute)
                                .accessibilityLabel(L("开始时间"))
                            Text(L("至")).foregroundStyle(.secondary)
                            DatePicker(L("结束"),selection:clock(index,\.end),displayedComponents:.hourAndMinute)
                                .accessibilityLabel(L("结束时间"))
                            Spacer(minLength:2)
                            Button {settings.periods.remove(at:index)} label:{Image(systemName:"minus.circle")}
                                .buttonStyle(.plain).accessibilityLabel(L("移除此时段"))
                        }.labelsHidden().environment(\.locale,Locale(identifier:"en_GB")).frame(minHeight:30)
                    }
                }
            }.frame(height:min(174,CGFloat(settings.periods.count)*38)).disabled(!settings.enabled)
            if settings.periods.contains(where:{$0.start==$0.end}) {
                Text(L("起止时间相同的时段会保持展开。")).font(.callout)
            }
            HStack {
                Button(L("添加时段")){
                    let empty=settings.periods.isEmpty
                    settings.periods.append(.init(start:empty ? 0:720,end:empty ? 480:780))
                    settings.enabled=true
                }
                Button(L("恢复默认")){settings=CalendarFold()}.buttonStyle(.link)
                Spacer()
                Button(L("完成")){dismiss()}.keyboardShortcut(.defaultAction)
            }
        }.padding(18).frame(width:364)
    }
    private func clock(_ index:Int,_ key:WritableKeyPath<CalendarFold.Period,Int>)->Binding<Date>{
        let cal=Calendar.autoupdatingCurrent
        let anchor=cal.startOfDay(for:Date(timeIntervalSinceReferenceDate:0))
        return Binding(get:{
            guard settings.periods.indices.contains(index) else{return anchor}
            return cal.date(byAdding:.minute,value:settings.periods[index][keyPath:key],to:anchor) ?? anchor
        },set:{value in
            guard settings.periods.indices.contains(index) else{return}
            settings.periods[index][keyPath:key]=cal.component(.hour,from:value)*60+cal.component(.minute,from:value)
        })
    }
}

struct CalendarRuler:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let axis:CalendarAxis
    var body:some View {
        VStack(alignment:.trailing,spacing:0) {
            Color.clear.frame(height:0).id("topOfDay")
            let hours=axis.hours
            if let first=hours.first {
                Color.clear.frame(height:axis.y(Double(first*60)))
                ForEach(Array(hours.enumerated()),id:\.element) { index,hour in
                    let next=index+1<hours.count ? hours[index+1]:24
                    let height=axis.y(Double(next*60))-axis.y(Double(hour*60))
                    Text(CalendarFold.label(hour*60)).font(.system(size:13,weight:.medium)).monospacedDigit()
                        .padding(.trailing,7).frame(height:height,alignment:.topTrailing).id(hour)
                }
            }
        }.frame(width:CalendarAxis.rulerWidth,height:axis.height,alignment:.topTrailing)
    }
}

struct FoldMarks:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let axis:CalendarAxis
    var used:Set<Range<Int>>=[]
    let expand:()->Void
    var body:some View {
        ZStack(alignment:.topLeading) {
            ForEach(axis.bands){band in
                Button(action:expand) {
                    HStack(spacing:6) {
                        if band.height>=19 {
                            Image(systemName:"arrow.up.and.down")
                            Text(L(band.label+(used.contains(band.id) ? " 有使用记录 · 展开":" 已折叠 · 展开"))).monospacedDigit()
                        } else { Capsule().frame(height:min(2,band.height)) }
                    }.font(.system(size:13,weight:.medium)).foregroundStyle(.tint)
                        .frame(maxWidth:.infinity).frame(height:band.height)
                        .background(Color.accentColor.opacity(0.12),in:RoundedRectangle(cornerRadius:7))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).offset(y:band.y)
                    .accessibilityLabel(L("展开空闲时段 "+band.label))
                    .help(L("临时展开所有折叠时段"))
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}
