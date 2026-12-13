import SwiftUI

@MainActor final class LiveAttentionState: ObservableObject {
    @Published private(set) var snapshot=AttentionSnapshot()
    @Published var returned:IdleMonitor.Return?
    private var lastChange = -Double.infinity

    func publish(_ value:AttentionSnapshot,at time:Double) {
        guard snapshot != value else{return}
        if snapshot.mode == value.mode, (0..<4).contains(time-lastChange) {return}
        lastChange=time
        snapshot=value
    }
}

/// A transient, optional correction. No dialog or additional notification.
struct IdleReturnNote:View {
    let host:LifeHost
    @ObservedObject private var live:LiveAttentionState
    init(host:LifeHost){self.host=host;live=host.attentionState}

    var body:some View {
        if let pause=live.returned {
            HStack(spacing:10) {
                Image(systemName:"cup.and.saucer").foregroundStyle(.tint)
                Text("约 \(max(1,pause.seconds/60)) 分钟无操作，"+(pause.reset ? "久坐计时已重置":"已暂停过久坐计时"))
                    .font(.system(size:14,weight:.medium)).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:0)
                IdleReturnButtons(host:host,pause:pause)
                Button {
                    host.engine.inactivity.dismiss()
                    live.returned=nil
                }label:{
                    Image(systemName:"xmark").frame(width:22,height:22).contentShape(Rectangle())
                }.buttonStyle(.plain).help("忽略这次提示").accessibilityLabel("忽略这次提示")
            }.lifeCard(compact:true)
        }
    }
}

private struct IdleReturnButtons:View {
    let host:LifeHost
    let pause:IdleMonitor.Return
    var body:some View {
        HStack(spacing:7) {
            Button("我在阅读"){host.answerIdle(pause,reading:true)}.help("恢复之前的久坐进度")
            Button("确实休息了"){host.answerIdle(pause,reading:false)}.help("在休息与放松中记一次已确认的休息")
        }.fixedSize(horizontal:true,vertical:false)
    }
}

struct AttentionBadge: View {
    let host:LifeHost
    @ObservedObject private var live:LiveAttentionState
    @ViewState private var expanded=false

    init(host:LifeHost) {self.host=host;live=host.attentionState}

    var body:some View {
        let value=live.snapshot
        if value.mode != .disabled {
            Button {expanded.toggle()} label:{
                HStack(spacing:6) {
                    Image(systemName:value.mode.symbol)
                        .foregroundStyle(value.mode == .switching ? .orange:Color.accentColor)
                    Text(value.title).fontWeight(.semibold)
                    if value.mode == .focused {Text("\(value.continuousMinutes) 分钟").monospacedDigit()}
                    if value.mode == .switching {Text("近 2 分钟 \(value.recentChanges) 次").monospacedDigit()}
                    Image(systemName:"chevron.down").font(.system(size:12,weight:.semibold))
                }.font(.system(size:15,weight:.medium)).foregroundStyle(.primary)
                    .padding(.horizontal,12).frame(minHeight:34)
                    .background(.thickMaterial,in:Capsule()).contentShape(Capsule())
            }.buttonStyle(.plain)
                .help(value.reason)
                .accessibilityLabel("当前状态，"+value.title+"，查看判断依据")
                .popover(isPresented:$expanded,arrowEdge:.bottom) {
                    VStack(alignment:.leading,spacing:12) {
                        AttentionDetails(host:host)
                        Button("查看七天记录") {expanded=false;host.healthPanel = .today;host.open(.health)}
                    }.padding(18).frame(width:342).whaleAppearance(host)
                }
        }
    }
}

struct AttentionDetails: View {
    let host:LifeHost
    @ObservedObject private var live:LiveAttentionState

    init(host:LifeHost) {self.host=host;live=host.attentionState}

    var body:some View {
        let value=live.snapshot
        VStack(alignment:.leading,spacing:12) {
            CardHeading(title:value.title,symbol:value.mode.symbol) {
                if value.mode == .focused {
                    Text("连续 \(value.continuousMinutes) 分钟").monospacedDigit().font(.callout)
                }
                if value.mode != .disabled {
                    Menu("修正") {
                        Button("自动识别"){host.correctAttention("auto")}
                        Button("这次在工作"){host.correctAttention("work")}
                        Button("这次在看课程"){host.correctAttention("course")}
                        Button("这次在娱乐"){host.correctAttention("leisure")}
                        Button("纸笔思考"){host.correctAttention("paper")}
                        Button("这次在开会"){host.correctAttention("meeting")}
                    }.menuStyle(.borderlessButton).fixedSize().font(.callout)
                }
            }
            Text(value.reason).font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if let pause=live.returned {
                VStack(alignment:.leading,spacing:7) {
                    Text("刚才约 \(max(1,pause.seconds/60)) 分钟没有操作，"+(pause.reset ? "已重置久坐计时。":"久坐计时已暂停过。"))
                        .font(.system(size:13)).fixedSize(horizontal:false,vertical:true)
                    IdleReturnButtons(host:host,pause:pause)
                }
            }
            if let pauses=host.engine.data.days[host.today]?.inferredPauses,pauses>0 {
                Text("今天自动识别长间隔 \(pauses) 次，未自动计分。").font(.system(size:13))
            }
            if value.mode != .disabled && (value.focusMinutes>0 || value.bursts>0 || value.leisureMinutes>0 || value.switches>0) {
                HStack(alignment:.top,spacing:8) {
                    metric("自动专注", value.focusMinutes, "分")
                    metric("频繁切换", value.bursts, "段")
                    metric("娱乐", value.leisureMinutes, "分")
                }
                HStack(spacing:10) {
                    Text("今天切换 \(value.switches) 次")
                    Text("最长专注 \(value.longestMinutes) 分钟")
                }.font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func metric(_ name:String,_ number:Int,_ unit:String) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            HStack(alignment:.firstTextBaseline,spacing:4) {
                Text(String(number)).font(.system(size:22,weight:.semibold,design:.rounded)).monospacedDigit()
                Text(unit).font(.caption)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct AttentionSettings: View {
    let host:LifeHost
    @ObservedObject private var prefs:LifePreferencesState
    init(host:LifeHost) {self.host=host;prefs=host.preferencesState}

    var body:some View {
        let settings=prefs.settings
        VStack(alignment:.leading,spacing:10) {
            Toggle("自动识别工作状态",isOn:Binding(get:{settings.automaticAttention != false},set:{flag in
                host.editPrefs{$0.automaticAttention=flag}
                host.requestTick(urgent:true)
            })).font(.headline)
            if settings.automaticAttention != false {
                Toggle("持续频繁切换时，静音提醒我回到当前任务",isOn:Binding(get:{settings.switchingHints != false},set:{flag in
                    host.editPrefs{$0.switchingHints=flag}
                }))
                Picker("切换识别灵敏度",selection:Binding(get:{settings.switchingSensitivity ?? .adaptive},set:{choice in
                    host.editPrefs{$0.switchingSensitivity=choice}
                })) {
                    ForEach(AttentionSensitivity.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }.pickerStyle(.segmented).frame(maxWidth:360)
                Text("自动统计专注、频繁切换和娱乐时长。窗口编号只在本机短暂比较，历史记录仅保存汇总。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}
