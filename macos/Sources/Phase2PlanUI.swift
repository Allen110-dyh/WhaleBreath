import SwiftUI

extension Color {
    init(hex value:String) {
        let n=UInt32(value.trimmingCharacters(in:CharacterSet(charactersIn:"#")),radix:16) ?? 0x59708C
        self.init(red:Double((n>>16)&255)/255,green:Double((n>>8)&255)/255,blue:Double(n&255)/255)
    }
}

extension LifeDomain {
    // Retain the stored category colors. Small labels on dark glass need lighter ink.
    func ink(_ scheme: ColorScheme) -> Color {
        guard scheme == .dark else { return Color(hex: colorHex) }
        switch self {
        case .research: return Color(hex:"96CEFF")
        case .body: return Color(hex:"90DEB5")
        case .horizon: return Color(hex:"FFCF83")
        case .joy: return Color(hex:"D4B5FF")
        case .selfCare: return Color(hex:"E1CDBB")
        }
    }
}

struct TaskLine: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @Environment(\.colorScheme) private var scheme
    let host:LifeHost
    let row:PlannedItem
    var shortDate=false
    var occurrence:Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View {
        let date=occurrence ?? TaskBuckets.occurrence(row,on:Date(),calendar:host.engine.cal)
        let checked=row.done(on:date ?? Date(),calendar:host.engine.cal)
        return HStack(alignment:.firstTextBaseline,spacing:8) {
            Button{host.toggleTask(row,occurrence:date)}label:{Image(systemName:checked ? "checkmark.circle.fill":"circle").frame(width:20,height:20).contentShape(Rectangle())}
                .disabled(row.repeatRule != nil && date==nil)
                .buttonStyle(.plain).foregroundStyle(checked ? .green:row.domain.ink(scheme))
                .symbolEffect(.bounce, value: reduceMotion ? false : checked)
                .scaleEffect(row.isCompleted && !reduceMotion ? 1.10 : 1)
                .accessibilityLabel(checked ? "标为待完成":"完成 \(row.title)")
            VStack(alignment:.leading,spacing:3) {
                Text(row.title).font(.system(size:14,weight:.medium)).strikethrough(checked).opacity(checked ? 0.63 : 1)
                let stamp=date.map { date in
                    let text=PlanClock.stamp(date,calendar:host.engine.cal)
                    return shortDate && host.engine.cal.isDateInToday(date) ? String(text.suffix(5)):text
                }
                let caption=([stamp,row.priority == 1 ? "高优先级":nil,row.repeatRule?.pattern.title].compactMap{$0}+row.tags).joined(separator:"  ")
                if !caption.isEmpty {Text(L(caption)).font(.system(size:12)).foregroundStyle(.secondary)}
                if !checked && (row.scheduling?.managed==true || row.scheduling?.locked==true) {
                    HStack(spacing:9) {
                        if row.scheduling?.locked==true {
                            Label(L("固定"),systemImage:"lock")
                        } else {
                            Label(L(date==nil ? "等待空档":"弹性时段"),systemImage:"calendar.badge.clock")
                        }
                        if let due=row.scheduling?.deadline {
                            Text(L("截止 "+String(PlanClock.stamp(due,calendar:host.engine.cal).dropFirst(5))))
                                .monospacedDigit()
                        }
                    }.font(.callout).foregroundStyle(.tint)
                }
                if !row.subtasks.isEmpty && !checked {
                    ForEach(row.subtasks) { task in
                        Button{host.toggleSubtask(row,id:task.id)}label:{
                            Label(task.title,systemImage:task.isCompleted ? "checkmark.square":"square").strikethrough(task.isCompleted)
                        }.buttonStyle(.plain).font(.callout)
                    }
                }
            }
            Spacer(minLength:2)
            Button{host.star(row)}label:{Image(systemName:row.starred ? "star.fill":"star").frame(width:20,height:20).contentShape(Rectangle())}
                .buttonStyle(.plain).foregroundStyle(row.starred ? .orange:.secondary).accessibilityLabel(L("标星"))
            Button{host.modal = .task(row)}label:{Image(systemName:"pencil").frame(width:20,height:20).contentShape(Rectangle())}.buttonStyle(.plain).accessibilityLabel(L("编辑事项"))
        }
        .animation(reduceMotion ? nil:LifeMotion.spring,value:checked)
        .contextMenu{if !row.isCompleted {Button(L("拆成下一步")){host.breakDown(row)}}}
    }
}

struct TaskEditor: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    let row:PlannedItem?
    @Environment(\.dismiss) private var dismiss
    @ViewState private var title=""
    @ViewState private var notes=""
    @ViewState private var extra=""
    @ViewState private var priority=2
    @ViewState private var domain=LifeDomain.selfCare
    @ViewState private var projectID:UUID?
    @ViewState private var date=Date()
    @ViewState private var scheduled=false
    @ViewState private var pinned=false
    @ViewState private var allDay=false
    @ViewState private var duration=60
    @ViewState private var pattern:RepeatRule.Pattern?
    @ViewState private var weekdays=Set<Int>()
    @ViewState private var reminder=ReminderPolicy()
    @ViewState private var saving=false
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(L(host.plans.contains(where:{$0.id==row?.id}) ? "编辑事项":"新建事项")).font(.title2.bold())
            Form {
                TextField(L("事项"),text:$title)
                TextField(L("备注"),text:$notes,axis:.vertical).lineLimit(2...)
                if let links=row?.references {
                    ForEach(links){ref in Link(ref.title,destination:ref.url)}
                }
                Picker(L("分域"),selection:$domain){ForEach(LifeDomain.allCases){Text($0.title).tag($0)}}
                if !host.planStore.state.projects.isEmpty {
                    Picker(L("所属课题"),selection:$projectID) {
                        Text(L("个人事项")).tag(UUID?.none)
                        ForEach(host.planStore.state.projects.filter{!$0.isArchived || $0.id==projectID}){Text($0.title).tag(Optional($0.id))}
                    }
                }
                Picker(L("优先级"),selection:$priority){Text(L("高")).tag(1);Text(L("中")).tag(2);Text(L("低")).tag(3)}
                Toggle(L("安排时间"),isOn:$scheduled)
                if row?.purpose==nil && pattern==nil {
                    Toggle(L(scheduled ? "固定这个时段":"保留在未排期，不自动安排"),isOn:$pinned)
                        .help(L("小鲸只自动调整未锁定的弹性任务。"))
                }
                if scheduled {
                    Toggle(L("全天"),isOn:$allDay)
                    DatePicker(L("开始"),selection:$date,displayedComponents:allDay ? .date:[.date,.hourAndMinute])
                    if !allDay {Stepper(L("时长 \(duration) 分钟"),value:$duration,in:5...1440,step:5)}
                    RepeatControls(pattern:$pattern,weekdays:$weekdays)
                    Toggle(L("到点提醒"),isOn:$reminder.isEnabled)
                    if reminder.isEnabled {
                        Stepper(L("触发偏移 \(reminder.triggerOffsetMinutes) 分钟"),value:$reminder.triggerOffsetMinutes,in:-120...0,step:5)
                        Toggle(L("语音念出事项"),isOn:$reminder.voiceEnabled)
                        Picker(L("提示音"),selection:$reminder.chimeStyle){Text(L("轻铃")).tag("gentle_chime");Text(L("静音")).tag("none")}
                        Picker(L("提醒样式"),selection:$reminder.popupLevel){Text(L("轻提醒")).tag(1);Text(L("节奏卡")).tag(2)}
                    }
                }
                TextField(L("子任务，一行一项"),text:$extra,axis:.vertical).lineLimit(2...)
            }.formStyle(.grouped)
            HStack {
                if let row,host.plans.contains(where:{$0.id==row.id}) {
                    Button(L("添加到系统日历")){host.syncTaskToCalendar(row)}
                    Button(L("删除"),role:.destructive){host.removeTask(row);dismiss()}
                }
                Spacer()
                Button(L("取消")){dismiss()}.keyboardShortcut(.cancelAction)
                Button(L("保存"),action:save).buttonStyle(WhaleCapsuleButtonStyle(prominent:true)).keyboardShortcut(.defaultAction)
                    .disabled(saving || title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ||
                        (scheduled && pattern == .custom && weekdays.isEmpty))
            }
        }.padding(20).frame(width:570).frame(minHeight:380,maxHeight:670)
        .onAppear{
            guard let row else{return}
            title=row.title;notes=row.notes;priority=row.priority;domain=row.domain
            projectID=row.projectID
            extra=row.subtasks.map(\.title).joined(separator:"\n")
            scheduled=row.startAt != nil;allDay=row.isAllDay
            pinned=row.scheduling?.locked==true || (scheduled && row.scheduling?.managed != true)
            if let start=row.startAt {date=start}
            if row.duration>0 {duration=max(5,Int(row.duration/60))}
            pattern=row.repeatRule?.pattern;weekdays=row.repeatRule?.weekdays ?? []
            reminder=row.reminder
        }
    }
    private func save(){
        var item=row ?? PlannedItem(title:title,domain:domain)
        item.title=title;item.notes=notes;item.priority=priority;item.domain=domain
        item.projectID=projectID
        let normalized=allDay ? host.engine.cal.startOfDay(for:date):(host.engine.cal.dateInterval(of:.minute,for:date)?.start ?? date)
        item.isAllDay=scheduled && allDay
        item.startAt=scheduled ? normalized:nil
        item.endAt=scheduled ? (allDay ? host.engine.cal.date(byAdding:.day,value:1,to:normalized):normalized.addingTimeInterval(Double(duration*60))):nil
        item.repeatRule=scheduled ? pattern.map{RepeatRule(pattern:$0,weekdays:weekdays)}:nil
        item.reminder=reminder
        if item.kind == .task && item.purpose==nil {
            var policy=item.scheduling ?? TaskScheduling()
            let explicitlyTimed=scheduled && (row?.startAt != item.startAt || row?.endAt != item.endAt)
            policy.locked=pinned || explicitlyTimed
            policy.managed=scheduled && !policy.locked
            item.scheduling=policy
        }
        item.subtasks=SubtaskItem.edited(extra,keeping:item.subtasks)
        saving=true
        Task {
            if await host.saveItem(item){dismiss()}
            saving=false
        }
    }
}

struct RepeatControls: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @Binding var pattern:RepeatRule.Pattern?
    @Binding var weekdays:Set<Int>
    var body:some View {
        Picker(L("重复"),selection:$pattern){
            Text(L("单次")).tag(RepeatRule.Pattern?.none)
            ForEach(RepeatRule.Pattern.allCases,id:\.self){Text($0.title).tag(Optional($0))}
        }
        if pattern == .custom {
            HStack{ForEach([2,3,4,5,6,7,1],id:\.self){day in
                Toggle(["日","一","二","三","四","五","六"][day-1],isOn:Binding(get:{weekdays.contains(day)},set:{if $0{weekdays.insert(day)}else{weekdays.remove(day)}})).toggleStyle(.checkbox)
            }}
            if weekdays.isEmpty {Text(L("请至少勾选一天。")).font(.callout).foregroundStyle(.secondary)}
        }
    }
}
