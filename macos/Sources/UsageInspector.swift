import SwiftUI
import UniformTypeIdentifiers

struct UsageInspector:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    let selection:UsageInspection
    @ObservedObject private var history:ForegroundHistory
    @Environment(\.dismiss) private var dismiss
    @ViewState private var rows=[ForegroundSpan]()
    @ViewState private var windows=[UsageWindow]()
    @ViewState private var slot=""
    @ViewState private var filter:AppKind?
    @ViewState private var ready=false
    @ViewState private var oldTotal:Double?
    @ViewState private var removal:ForegroundSpan?
    @ViewState private var expanded=Set<Date>()
    private var cal:Calendar {host.engine.cal}
    init(host:LifeHost,selection:UsageInspection){
        self.host=host;self.selection=selection;history=host.foreground
        _slot=ViewState(initialValue:selection.focus==nil ? "":"selected")
    }
    private var interval:DateInterval? {
        if slot=="selected",let focus=selection.focus {return DateInterval(start:focus.start,end:focus.end)}
        return windows.first{$0.id==slot}?.range
    }
    private var stats:UsageStats {
        guard let interval else{return UsageStats(rows)}
        return UsageStats(rows.compactMap{$0.clipped(interval)})
    }
    var body:some View {
        let usage=stats,all=usage.allPurposes
        let blocks=ActivityBlock.group(usage.rows).filter{item in filter.map{item.totals[$0] != nil} ?? true}
        return VStack(alignment:.leading,spacing:12){
            HStack{
                Label(L("活动时段"),systemImage:"clock.arrow.circlepath").font(.title3.bold())
                Text(LocalClock.day(selection.day,cal)).foregroundStyle(.secondary)
                Spacer()
                Button(L("完成")){dismiss()}.keyboardShortcut(.defaultAction)
            }
            HStack {
                Picker(L("查看"),selection:$slot){
                    Text(L("全天")).tag("")
                    if let focused=selection.focus {
                        Text(UsageFormat.range(focused,cal)+"　所选时段").tag("selected")
                    }
                    ForEach(windows){block in
                        Text(UsageFormat.time(block.range.start,cal)+"　"+block.label).tag(block.id)
                    }
                }.onChange(of:slot){_,_ in filter=nil;expanded=[]}
                if filter != nil {Button(L("清除筛选")){filter=nil}.buttonStyle(.link)}
            }
            if !history.error.isEmpty {Text(history.error).foregroundStyle(.orange)}
            if let oldTotal,rows.isEmpty {
                Text(L("当天只保留了汇总。电脑活动合计 "+UsageFormat.duration(oldTotal)+"。"))
            } else if ready {
                summary(usage)
                if !all.isEmpty {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:132),alignment:.leading)],alignment:.leading,spacing:6){
                        ForEach(all){entry in
                            let purpose=entry.app.kind
                            Button {
                                filter=filter==purpose ? nil:purpose
                            }label:{
                                HStack(spacing:5){
                                    Circle().fill(purpose.hue).frame(width:8,height:8)
                                    Text(L(purpose.rawValue)).fontWeight(.medium)
                                    Text(UsageFormat.duration(entry.seconds)).monospacedDigit()
                                }.font(.system(size:13)).padding(.horizontal,8).padding(.vertical,5)
                                    .background(purpose.hue.opacity(filter==purpose ? 0.26:0.10),in:Capsule())
                            }.buttonStyle(.plain).help(L("仅看含「"+purpose.rawValue+"」的时段"))
                        }
                    }
                }
            }
            Divider()
            if !ready {ProgressView().controlSize(.small)}
            else if blocks.isEmpty {
                Text(L(rows.isEmpty ? "当天还没有活动记录。":"这个时间段没有对应记录。"))
                    .frame(maxWidth:.infinity,maxHeight:.infinity).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:6){
                        ForEach(blocks){block in usageRow(block,rows:usage.rows)}
                    }
                }.id(slot+"|"+(filter?.rawValue ?? ""))
            }
            Spacer(minLength:0)
            Text(L("色块按主要用途合并。短暂切换仍按实际秒数分配，空白间隔不计时。点一行可查看细分。"))
                .font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.padding(20).frame(width:640,height:548)
        .task(id:history.revision){await load()}
        .alert("删除这段活动记录？",isPresented:Binding(get:{removal != nil},set:{if !$0 {removal=nil}}),presenting:removal){row in
            Button(L("取消"),role:.cancel){}
            Button(L("删除"),role:.destructive){Task{await host.removeUsage(DateInterval(start:row.start,end:row.end))}}
        }message:{row in Text(UsageFormat.range(row,cal)+" 内的所有活动记录都会删除。无法恢复，计划仍会保留。")}
    }
    private func summary(_ usage:UsageStats)->some View {
        let outside=usage.outside(windows.map(\.range))
        return HStack(spacing:24) {
            metric("电脑活动",usage.active)
            if slot.isEmpty {metric("计划外活动",outside)}
            else if let interval {metric("时段跨度",interval.duration)}
            metric("休息",usage.rest)
            metric("等待或离席",max(0,usage.absent-usage.rest))
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
            .background(.primary.opacity(0.04),in:RoundedRectangle(cornerRadius:12))
    }
    private func metric(_ title:String,_ duration:Double)->some View {
        VStack(alignment:.leading,spacing:3){
            Text(L(title)).foregroundStyle(.secondary)
            Text(UsageFormat.duration(duration)).font(.system(size:17,weight:.semibold,design:.rounded)).monospacedDigit()
        }
    }
    private func usageRow(_ item:ActivityBlock,rows:[ForegroundSpan])->some View {
        let matches=windows.filter{$0.range.start<item.end && $0.range.end>item.start}.map(\.label)
        let isOpen=expanded.contains(item.id)
        return VStack(alignment:.leading,spacing:6){
            HStack(spacing:8) {
                Button{
                    if isOpen {expanded.remove(item.id)} else {expanded.insert(item.id)}
                }label:{
                    HStack(spacing:10) {
                        Text(UsageFormat.range(item.row,cal)).monospacedDigit().frame(width:103,alignment:.leading)
                        Image(systemName:item.kind.icon).frame(width:19).foregroundStyle(item.kind.hue)
                        VStack(alignment:.leading,spacing:3){
                            Text(item.title).fontWeight(.semibold)
                            Text(L(matches.isEmpty ? "无对应计划":matches.joined(separator:"、")))
                                .font(.system(size:13)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength:0)
                        Text(UsageFormat.duration(item.seconds)).monospacedDigit()
                        Image(systemName:isOpen ? "chevron.up":"chevron.down").font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                Menu{
                    Button(L("删除此时段"),role:.destructive){removal=item.row}
                }label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width:26)
            }
            if item.totals.count>1 || item.hasGaps {
                Text(L(item.breakdown+(item.hasGaps ? "  ·  含未记录间隔":"")))
                    .font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            if isOpen {
                Divider()
                ForEach(rows.filter{$0.start<item.end && $0.end>item.start}){row in
                    HStack{
                        Text(UsageFormat.range(row,cal)).monospacedDigit()
                        Circle().fill(row.app.kind.hue).frame(width:7,height:7)
                        Text(L(row.app.kind.rawValue))
                        Spacer()
                        Text(UsageFormat.duration(row.seconds))
                    }.font(.system(size:13)).padding(.horizontal,6)
                }
            }
        }.font(.system(size:14)).padding(10)
            .background(item.kind.hue.opacity(isOpen ? 0.13:0.06),in:RoundedRectangle(cornerRadius:10))
    }
    private func load()async {
        guard let interval=cal.dateInterval(of:.day,for:selection.day) else{return}
        let all=await history.fetch(interval,calendar:cal)
        guard !Task.isCancelled else{return}
        let data=TimelineDay(day:selection.day,layout:PlanningCalendar(calendar:cal),items:host.plans.filter{$0.purpose==nil && !$0.isAllDay},events:selection.events,includeCompleted:true)
        windows=UsageWindow.list(data);rows=all
        if let filter,!all.contains(where:{$0.app.kind==filter}) {self.filter=nil}
        oldTotal=try? await history.store.total(for:LocalClock.day(selection.day,cal))
        ready=true
    }
}

struct UsagePrivacyEntry:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ViewState private var open=false
    var body:some View {
        VStack(alignment:.leading,spacing:9){
            CardHeading(title:"活动时间线",symbol:"macwindow"){
                Button(L("管理记录")){open=true}
            }
            Toggle(L("自动按用途记录活动"),isOn:Binding(get:{host.foregroundPrefs.enabled},set:{value in host.changeForeground{$0.enabled=value}}))
            Text(L("只在本机按用途记录。短时切换自动归组，可在日历中暂停。"))
                .foregroundStyle(.secondary).font(.system(size:13))
        }.lifeCard(compact:true)
        .sheet(isPresented:$open){UsagePrivacy(host:host).whaleAppearance(host)}
    }
}

struct UsagePrivacy:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var preferences:LifePreferencesState
    @ViewState private var from=Date().addingTimeInterval(-3600)
    @ViewState private var to=Date()
    @ViewState private var deletion:String?
    @ViewState private var message=""
    @ViewState private var archiveDays:Int?
    init(host:LifeHost){self.host=host;preferences=host.preferencesState}
    private var prefs:ForegroundPreferences {host.foregroundPrefs}
    private func setting<T>(_ key:WritableKeyPath<ForegroundPreferences,T>)->Binding<T>{
        Binding(get:{prefs[keyPath:key]},set:{value in host.changeForeground{$0[keyPath:key]=value}})
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15){
            HStack{
                Label(L("前台记录与隐私"),systemImage:"hand.raised").font(.title3.bold())
                Spacer()
                Button(L("完成")){dismiss()}.keyboardShortcut(.defaultAction)
            }
            ScrollView{
                VStack(alignment:.leading,spacing:13){
                    Toggle(L("自动按用途记录活动"),isOn:setting(\.enabled))
                    Text(L("新记录只保留用途和起止时间。应用身份只用于本机判断和你指定的规则。早期记录依保留期清理，仍可按原应用查询。"))
                        .fixedSize(horizontal:false,vertical:true).foregroundStyle(.secondary)
                    Toggle(L("在晚报中总结活动"),isOn:setting(\.dailySummary))
                    Picker(L("保留明细"),selection:Binding(get:{prefs.keepDays},set:{n in
                        if n<prefs.keepDays {archiveDays=n;deletion="缩短到 \(n) 天"} else{host.changeForeground{$0.keepDays=n}}
                    })){
                        ForEach([7,30,90,180],id:\.self){n in Text(L("\(n) 天")).tag(n)}
                    }.frame(width:220)
                    Text(L("到期后只保留活动与非活动汇总。排除只影响今后的记录，旧记录可单独删除。"))
                        .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    Divider()
                    HStack{
                        Text(L("排除应用")).font(.headline)
                        Spacer()
                        Button(L("从应用程序选择")){excludeApplication()}
                    }
                    ForEach(prefs.excluded.keys.sorted(),id:\.self){id in
                        HStack{
                            Text(prefs.excluded[id] ?? id).lineLimit(1)
                            Spacer()
                            Button(L("删除旧版应用历史")){deletion=id}.buttonStyle(.link)
                            Button(L("重新记录")){host.changeForeground{$0.excluded[id]=nil}}
                        }
                    }
                    if prefs.excluded.isEmpty {Text(L("指定的应用不计时，已匿名的记录请按时段删除。")).foregroundStyle(.secondary)}
                    Divider()
                    HStack {
                        Text(L("自定义用途")).font(.headline)
                        Spacer()
                        Menu(L("指定应用的用途")){
                            ForEach(AppKind.assignable,id:\.self){kind in
                                Button(L(kind.rawValue)){excludeApplication(as:kind)}
                            }
                        }.fixedSize()
                    }
                    if !prefs.categoryOverrides.isEmpty {
                        ForEach(prefs.categoryOverrides.keys.sorted(),id:\.self){id in
                            HStack{
                                Text(id).lineLimit(1)
                                Text(L(prefs.categoryOverrides[id]?.rawValue ?? ""))
                                Spacer()
                                Button(L("恢复自动")){host.changeForeground{$0.categoryOverrides[id]=nil}}
                            }
                        }
                    }
                    Divider()
                    Text(L("删除前台记录")).font(.headline)
                    HStack{
                        DatePicker(L("从"),selection:$from,displayedComponents:[.date,.hourAndMinute])
                        DatePicker(L("到"),selection:$to,displayedComponents:[.date,.hourAndMinute])
                    }.datePickerStyle(.field)
                    Text(L("删除时段会保留两侧的记录。若明细已到期，将删除所选日期的汇总。已保存的计划、习惯、聊天和分数各自保留。"))
                        .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    HStack{
                        Button(L("删除所选时段"),role:.destructive){deletion="所选时段"}.disabled(from>=to)
                        Button(L("清空全部记录"),role:.destructive){deletion="全部记录"}
                    }
                    if !message.isEmpty {Text(message).foregroundStyle(.secondary)}
                }.padding(.trailing,10)
            }
        }.padding(22).font(.system(size:14)).frame(width:568,height:526)
        .alert("确认更改前台记录？",isPresented:Binding(get:{deletion != nil},set:{if !$0 {deletion=nil}}),presenting:deletion){value in
            Button(L("取消"),role:.cancel){archiveDays=nil}
            Button(L("确认"),role:.destructive){
                if value.hasPrefix("缩短到"),let n=archiveDays {host.changeForeground{$0.keepDays=n};archiveDays=nil;return}
                let span=value=="所选时段" && from<to ? DateInterval(start:from,end:to):nil
                let id=prefs.excluded[value] != nil ? value:nil
                guard value=="全部记录" || span != nil || id != nil else{return}
                Task{await host.removeUsage(span,app:id);message=host.toast}
            }
        }message:{value in Text(L((prefs.excluded[value].map{"删除「"+$0+"」的前台历史"} ?? value)+"。清除的明细无法恢复。"))}
    }
    private func excludeApplication(as kind:AppKind?=nil){
        let picker=NSOpenPanel()
        picker.directoryURL=URL(fileURLWithPath:"/Applications",isDirectory:true)
        picker.allowedContentTypes=[.applicationBundle];picker.canChooseDirectories=false
        picker.allowsMultipleSelection=false;picker.prompt=kind.map{"归为"+$0.rawValue} ?? "排除应用"
        picker.begin{result in
            guard result == .OK,let url=picker.url,let id=Bundle(url:url)?.bundleIdentifier?.lowercased() else{return}
            host.changeForeground{preferences in
                if let kind {preferences.categoryOverrides[id]=kind}
                else {preferences.excluded[id]=url.deletingPathExtension().lastPathComponent}
            }
        }
    }
}
