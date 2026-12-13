import SwiftUI

struct AutonomySpace: View {
    @ObservedObject var host: LifeHost
    @ObservedObject private var preferences:LifePreferencesState
    init(host:LifeHost){self.host=host;preferences=host.preferencesState}
    private var control: AgentAutonomySettings {host.planStore.state.autonomy}
    var body: some View {
        VStack(alignment:.leading,spacing:WorkspaceLayout.gap){
            VStack(alignment:.leading,spacing:12) {
                Text("智能管家与自由度").font(.headline)
                Toggle("根据空档安排待办",isOn:Binding(get:{preferences.life.suggestDayPlan != false},
                    set:{value in host.editLife{$0.suggestDayPlan=value}}))
                Text("自动执行时优先排重要事项，只调整小鲸安排的弹性时间。固定日程保持原位。可在下方查看或撤销。")
                    .font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Picker("执行方式",selection:setting(\.executionMode)){
                    Text("自动执行").tag(AgentAutonomySettings.ExecutionMode.autoExecute)
                    Text("重排前确认").tag(AgentAutonomySettings.ExecutionMode.confirmReplan)
                    Text("纯顾问").tag(AgentAutonomySettings.ExecutionMode.adviseOnly)
                }
                Picker("缺少时间时",selection:setting(\.completionStyle)){
                    Text("主动补全").tag(AgentAutonomySettings.CompletionStyle.proactiveFill)
                    Text("缺少细节时询问").tag(AgentAutonomySettings.CompletionStyle.askWhenMissing)
                }
                Toggle("主动改善生活节律",isOn:setting(\.enableHabitCoaching))
                Picker("提醒语气",selection:setting(\.coachingTone)){
                    Text("温和").tag(AgentAutonomySettings.CoachingTone.gentle)
                    Text("科学").tag(AgentAutonomySettings.CoachingTone.scientific)
                    Text("直接").tag(AgentAutonomySettings.CoachingTone.strictCoach)
                }
                if control.enableHabitCoaching {
                    Stepper("每天最多 \(control.maxDailyProactiveNudges) 次",value:setting(\.maxDailyProactiveNudges),in:0...8)
                    HStack {
                        ForEach(LifeDomain.allCases){domain in
                            Toggle(domain.title,isOn:Binding(get:{control.coachingDimensions.contains(domain)},set:{enabled in
                                host.changePlan("更新陪伴分域"){
                                    if enabled {$0.autonomy.coachingDimensions.insert(domain)}
                                    else {$0.autonomy.coachingDimensions.remove(domain)}
                                }
                            })).toggleStyle(.checkbox)
                        }
                    }
                }
                HStack {
                    Button("赶稿免打扰 1 小时"){setting(\.sprintMuteUntil).wrappedValue=Date().addingTimeInterval(3600)}
                    if let end=control.sprintMuteUntil,end>Date() {
                        Text("静音至 "+String(PlanClock.stamp(end,calendar:host.engine.cal).suffix(5))).font(.caption)
                        Button("结束免打扰"){setting(\.sprintMuteUntil).wrappedValue=nil}
                    }
                }
            }.lifeCard()
            SmartProfile(host:host)
            SmartHistory(host:host)
            MemoryInspector(host:host)
        }
    }
    private func setting<T>(_ keyPath:WritableKeyPath<AgentAutonomySettings,T>)->Binding<T> {
        Binding(get:{control[keyPath:keyPath]},set:{updated in host.changePlan("更新自由度"){$0.autonomy[keyPath:keyPath]=updated}})
    }
}

struct MemoryInspector: View {
    @ObservedObject var host:LifeHost
    @ViewState private var editing:UserMemoryEntry?
    var body: some View {
        VStack(alignment:.leading,spacing:13) {
            HStack {
                Text("记忆本").font(.headline);Spacer()
                Button("记一条"){editing=UserMemoryEntry(category:.preference,content:"",source:"用户口述")}
            }
            let memory=host.planStore.state.memory
            memoryRows("个人资料与边界",memory.profileLayer)
            memoryRows("对话里记下的事",memory.conversationLayer)
            memoryRows("习惯观察",memory.learningLayer)
            if memory.entries.isEmpty {Text("有特别的时间偏好，可以在这里记下。").foregroundStyle(.secondary)}
            if let message=host.planStore.projectionError {Text(message).font(.caption)}
        }.lifeCard()
        .sheet(item:$editing){row in MemoryEntrySheet(host:host,original:row)}
    }
    @ViewBuilder
    private func memoryRows(_ title:String,_ rows:[UserMemoryEntry])->some View {
        if !rows.isEmpty {
            Text(title).font(.caption).foregroundStyle(.secondary)
            ForEach(rows){entry in
                HStack {
                    VStack(alignment:.leading,spacing:3){
                        Text(entry.content)
                        Text(entry.category.title+"  "+entry.source).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button{editing=entry}label:{Image(systemName:"pencil")}.accessibilityLabel("编辑记忆")
                    Button {
                        var next=entry;next.pinnedByUser.toggle();next.updatedAt=Date()
                        host.changePlan("更新记忆锁定"){try $0.memory.upsert(next,automatic:false)}
                    }label:{Image(systemName:entry.pinnedByUser ? "lock.fill":"lock.open")}.accessibilityLabel(entry.pinnedByUser ? "解锁":"锁定")
                    Button(role:.destructive){host.changePlan("移除记忆"){$0.memory.entries.removeAll{$0.id==entry.id}}}
                    label:{Image(systemName:"trash")}.accessibilityLabel("删除记忆")
                }.buttonStyle(.borderless)
            }
        }
    }
}

private struct MemoryEntrySheet: View {
    @ObservedObject var host:LifeHost
    let original:UserMemoryEntry
    @Environment(\.dismiss) private var dismiss
    @ViewState private var content=""
    @ViewState private var category=UserMemoryEntry.Category.preference
    @ViewState private var pinned=false
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("编辑记忆").font(.title2.bold())
            Picker("用途",selection:$category){ForEach(UserMemoryEntry.Category.allCases,id:\.self){Text($0.title).tag($0)}}
            TextField("例如 上午 10 点前不排深度科研",text:$content,axis:.vertical).lineLimit(3...5)
            Toggle("锁定这条记忆",isOn:$pinned)
            HStack {
                Spacer();Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    var row=original;row.content=content;row.category=category;row.pinnedByUser=pinned;row.updatedAt=Date()
                    Task {
                        let saved=await host.commitPlan("保存记忆"){try $0.memory.upsert(row,automatic:false)}
                        if saved {dismiss()}
                    }
                }.keyboardShortcut(.defaultAction).disabled(content.trimmingCharacters(in:.whitespaces).isEmpty)
            }
        }.padding(20).frame(width:430).onAppear{content=original.content;category=original.category;pinned=original.pinnedByUser}
    }
}
