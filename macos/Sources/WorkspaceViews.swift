import SwiftUI

struct ReferenceActions:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    let reference:AgentReference
    let origin:String
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            Link(reference.title,destination:reference.url).font(.callout).lineLimit(2)
            HStack(spacing:12) {
                Button(L("收藏原文")){Task{await host.captureReference(reference,reading:false,origin:origin)}}
                if let row=host.plans.first(where:{!$0.isCompleted && $0.references?.contains(where:{ReferenceShelf.identity($0.url)==ReferenceShelf.identity(reference.url)})==true}) {
                    if row.startAt==nil {Button(L("排进空档")){Task{await host.placeInOpening(row.id)}}}
                    else {Button(L("查看安排")){host.open(.plan);host.modal = .task(row)}}
                } else {Button(L("加入阅读待办")){Task{await host.captureReference(reference,reading:true,origin:origin)}}}
            }.buttonStyle(.link).font(.caption)
        }
    }
}

struct LookupRow:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    let hit:WorkspaceHit
    var body:some View {
        Button{host.openMatch(hit)}label:{
            HStack(spacing:8) {
                Text(L(hit.kind.rawValue)).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Text(hit.title).font(.callout).lineLimit(1)
                Spacer(minLength:0)
                Image(systemName:"arrow.up.forward").font(.caption2).foregroundStyle(.tertiary)
            }.padding(.vertical,2).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(L(hit.kind.rawValue+" "+hit.title))
    }
}

struct WorkspaceLookupField:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var store:PlanStore
    @ObservedObject private var assistant:DeskAssistant
    @ViewState private var query=""
    @ViewState private var results:[WorkspaceHit]=[]
    @ViewState private var finished=""
    @ViewState private var adding=false
    init(host:LifeHost){self.host=host;store=host.planStore;assistant=host.assistant}
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary).frame(width:20)
                TextField(L("搜索、记待办或问小鲸"),text:$query).textFieldStyle(.plain).font(.system(size:14))
                    .accessibilityIdentifier("today.input")
                    .onKeyPress(.return,phases:.down) { key in
                        guard key.modifiers.intersection([.command,.shift,.option,.control]) == .command,
                              (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() != true else{return .ignored}
                        if !adding && !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {add()}
                        return .handled
                    }
                    .onSubmit{
                        if finished==query,let first=results.first {host.openMatch(first)}
                        else if finished==query,let match=SettingsDestination.matches(query).first {match.show(host)}
                    }
                if query.isEmpty {
                    ViewThatFits(in:.horizontal) {
                        HStack {
                            Button(L("找空档")){ask("找今天30分钟空档")}
                            Button(L("规划明天")){ask("规划明天")}
                        }
                        Button(L("规划明天")){ask("规划明天")}
                    }.disabled(assistant.busy)
                    Button {
                        host.drawer=true
                        if !host.voice.active {host.mic(continuing:!host.voice.unsent.isEmpty)}
                    } label:{Image(systemName:"mic.fill").frame(width:18,height:20)}
                    .buttonStyle(WhaleCapsuleButtonStyle(prominent:true))
                    .accessibilityLabel(L("语音问小鲸")).help(L("语音问小鲸")).disabled(assistant.busy)
                } else {
                    Button {query=""} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).accessibilityLabel(L("清空搜索"))
                    Button(L("记待办"),action:add)
                        .disabled(adding || query.trimmingCharacters(in:.whitespaces).isEmpty)
                        .help(L("⌘Return 添加到计划")).accessibilityIdentifier("today.add")
                    Button(L("联网查")){ask("联网搜索 "+query)}.disabled(assistant.busy || adding)
                    Button(L("问小鲸")){ask(query)}.buttonStyle(WhaleCapsuleButtonStyle(prominent:true)).disabled(assistant.busy || adding)
                }
            }
            if !query.isEmpty && finished==query {
                let targets=SettingsDestination.matches(query)
                ForEach(targets){target in DestinationRow(host:host,target:target)}
                ForEach(results){hit in LookupRow(host:host,hit:hit)}
                if results.isEmpty && targets.isEmpty {Text(L("⌘ 回车可记为待办")).font(.callout).foregroundStyle(.secondary)}
            }
        }
        .lifeCard(compact:true)
        .task(id:query+"|"+String(store.revision)) {
            results=[];finished=""
            guard !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
            try? await Task.sleep(for:.milliseconds(140))
            guard !Task.isCancelled else{return}
            let matches=await host.findInWorkspace(query,limit:6)
            if !Task.isCancelled {results=matches;finished=query}
        }
    }
    private func add() {
        let text=query
        guard !adding else{return}
        adding=true
        Task {
            if await host.addQuick(text),query==text {query=""}
            adding=false
        }
    }
    private func ask(_ value:String) {
        guard !assistant.busy,!value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return}
        host.drawer=true
        host.submit(value)
        query=""
    }
}
