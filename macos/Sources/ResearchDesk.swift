import SwiftUI
import AppKit

struct ResearchDesk:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var plan:PlanStore
    @ObservedObject private var preferences:LifePreferencesState
    @ObservedObject private var tracker:ResearchTracker
    @Binding private var tab:Int
    let project:LifeProject
    let edit:()->Void
    @ViewState private var entryKind=ResearchEntry.Kind.progress
    @ViewState private var note=""
    @ViewState private var sourceKind=ResearchSource.Kind.folder
    @ViewState private var term=""
    @ViewState private var query=""
    @ViewState private var pending:ResearchEntry?
    @ViewState private var showMore=false
    @ViewState private var showSources=false
    @ViewState private var recordQuery=""
    @ViewState private var message=""
    init(host:LifeHost,project:LifeProject,tab:Binding<Int>,edit:@escaping ()->Void) {
        self.host=host
        self.project=project;_tab=tab;self.edit=edit
        plan=host.planStore
        preferences=host.preferencesState
        tracker=host.researchTracker
    }
    private var prefs:ResearchPreferences {preferences.life.research ?? ResearchPreferences()}
    private var projects:[LifeProject] {ResearchJournal.projects(plan.state)}
    var body:some View {
        let selected=project
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:14){
                Label(L("科研档案"),systemImage:"books.vertical").font(.headline).fixedSize()
                Spacer(minLength:0)
                Picker(L("选择课题"),selection:Binding(get:{selected.id},set:{id in
                    host.editResearch{$0.selected=id}
                    note="";message="";showMore=false;recordQuery="";query="";term="";pending=nil
                })){
                    ForEach(projects){p in Text(p.title).lineLimit(1).tag(p.id)}
                }.labelsHidden().frame(maxWidth:330)
                Button(L("编辑课题"),action:edit).fixedSize()
            }
            LifeSegments(values:[0,1,2],selection:$tab,name:{["课题进展","资料追踪","科研日报"][$0]})
            if tab==0 {notebook(selected)}
            else if tab==1 {library(selected)}
            else {daily(selected)}
        }
    }
    @ViewBuilder private func notebook(_ project:LifeProject)->some View {
        let goals=ResearchJournal.goals(project,prefs:prefs)
        let lines=ResearchJournal.summary(project,state:plan.state,prefs:prefs,calendar:host.engine.cal,includeGoals:false)
        ResearchGoalTimeline(rows:goals)
        if lines.isEmpty && goals.isEmpty {
            Text(L("记录课题进展、卡点和下一步。也可以对小鲸说「导师反馈，补一组对照实验」。")).foregroundStyle(.secondary)
        } else {
            ForEach(Array(lines.enumerated()),id:\.offset){_,line in
                Text(line).font(.system(size:14)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
            }
        }
        HStack(spacing:8) {
            Picker(L("类型"),selection:$entryKind) {
                ForEach(ResearchEntry.Kind.allCases,id:\.self){Text(L($0.rawValue))}
            }.labelsHidden().frame(width:110)
            TextField(L("给这个课题补一笔"),text:$note,axis:.vertical).lineLimit(1...5)
            Button(L("记录")){
                if let hint=host.addResearchEntry(note,kind:entryKind,project:project.id) {host.report(hint)}
                else {note=""}
            }.disabled(note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }
        let records=prefs.records.filter{$0.project==project.id}
        if !records.isEmpty {
            DisclosureGroup("全部记录（\(records.count)）") {
                VStack(alignment:.leading,spacing:9) {
                    TextField(L("在这个课题中查找"),text:$recordQuery)
                    let matches=records.filter{recordQuery.isEmpty || $0.text.localizedCaseInsensitiveContains(recordQuery)}
                    ForEach(matches.prefix(showMore ? matches.count:6)){record in
                        Divider()
                        HStack(alignment:.firstTextBaseline,spacing:8) {
                            Text(L(record.kind.rawValue)).foregroundStyle(.tint)
                            Text(PlanClock.stamp(record.at,calendar:host.engine.cal)).foregroundStyle(.secondary)
                            Spacer()
                            if record.kind == .next || record.kind == .feedback || record.kind == .block {
                                if record.resolved==nil {
                                    Button(L("转待办")){Task{await host.researchAction(record)}}.help(L("仅把所选文字的前 150 字放进计划"))
                                }
                                Button(L(record.resolved==nil ? "已处理":"重新打开")){
                                    host.editResearch{p in
                                        if let i=p.records.firstIndex(where:{$0.id==record.id}) {
                                            p.records[i].resolved=record.resolved==nil ? Date():nil
                                        }
                                    }
                                }
                            }
                            Button {
                                pending=record
                                host.editResearch{$0.records.removeAll{$0.id==record.id}}
                            }label:{Image(systemName:"trash")}.accessibilityLabel(L("移除记录"))
                        }.font(.callout)
                        if record.kind == .goal {
                            ResearchGoalTimeline(rows:ResearchGoalLine.lines(record.text),compact:true)
                        } else {
                            Text(record.text).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                                .strikethrough(record.resolved != nil)
                        }
                    }
                    if matches.count>6 {Button(L(showMore ? "收起":"展开全部")){showMore.toggle()}}
                }.padding(.top,6)
            }
        }
        if let deleted=pending,deleted.project==project.id {
            Button(L("撤销移除")){
                host.editResearch{$0.records.append(deleted);$0.records.sort{$0.at>$1.at}}
                pending=nil
            }
        }
    }
    @ViewBuilder private func daily(_ project:LifeProject)->some View {
        let now=Date()
        let rows=ResearchJournal.day(now,calendar:host.engine.cal,state:plan.state,prefs:prefs,project:project.id)
        let pending=prefs.records.first{$0.project==project.id && $0.kind == .next && $0.resolved==nil}
        Text(L("今天完成 \(rows.tasks.count) 项科研任务，新增 \(rows.notes.count) 条课题记录。")).font(.body.weight(.medium))
        ForEach(Array(rows.tasks.enumerated()),id:\.offset){_,title in Label(title,systemImage:"checkmark.circle")}
        ForEach(rows.notes){item in
            if item.kind == .goal {ResearchGoalTimeline(rows:ResearchGoalLine.lines(item.text))}
            else {Text(L(item.kind.rawValue+" · "+item.text)).textSelection(.enabled)}
        }
        if let pending,!rows.notes.contains(pending) {Text(L("下次继续 · "+pending.text))}
        Text(L("仅统计勾选完成的事项和课题记录。资料更新和打开应用不计成果。")).font(.callout).foregroundStyle(.secondary)
    }
    @ViewBuilder private func library(_ project:LifeProject)->some View {
        let sources=prefs.sources.filter{$0.project==project.id}
        let sourceIDs=Set(sources.map(\.id))
        let hidden=Set(prefs.hidden)
        let raw=tracker.papers.filter{sourceIDs.contains($0.source) && !hidden.contains($0.id)}
        let list=ResearchPaper.rank(raw,query:query,topic:project.title+" "+(project.goal ?? ""))
        HStack(spacing:8){
            TextField(L("搜标题、摘要、文件或摘录"),text:$query)
            if tracker.refreshing {ProgressView().controlSize(.small)}
            Button(L("刷新")){tracker.refresh(host,at:Date(),manual:true)}
                .disabled(tracker.refreshing || sources.allSatisfy{$0.kind.external && !host.briefPrefs.collectsNews})
            Toggle(L("自动更新"),isOn:Binding(get:{prefs.automatic},set:{enabled in
                host.editResearch{$0.automatic=enabled}
                if enabled {host.refreshResearchIfNeeded(at:Date())} else{tracker.cancel()}
            })).fixedSize().help(L("全部科研课题共用。公开来源每 6 小时更新，目录和 Zotero 每 30 分钟更新。"))
        }
        if !host.briefPrefs.collectsNews {
            Text(L("每日新闻采集已关闭，公开来源同步暂停。本地索引仍可使用。")).font(.callout).foregroundStyle(.secondary)
        }
        if sources.isEmpty {sourceForm(project)}
        else {
            DisclosureGroup("来源管理（\(sources.count)）",isExpanded:$showSources) {
                VStack(alignment:.leading,spacing:10){
                    ForEach(sources){source in
                        HStack(spacing:8){
                            VStack(alignment:.leading,spacing:4){
                                Text(source.label).lineLimit(1).truncationMode(.middle)
                                if let status=tracker.status[source.id] {Text(L(status)).foregroundStyle(.secondary).font(.callout)}
                            }
                            Spacer()
                            Button(L("移除")){
                                tracker.clear(source.id)
                                host.editResearch{$0.sources.removeAll{$0.id==source.id}}
                            }
                        }
                    }
                    sourceForm(project)
                }.padding(.top,8)
            }
            if let warning=sources.compactMap({tracker.status[$0.id]}).first(where:{$0.hasPrefix("请") || $0.contains("失败") || $0.contains("无法")}),!showSources {
                Text(L(warning)).font(.callout).foregroundStyle(.secondary)
            }
            if list.isEmpty && !tracker.refreshing {
                Text(L(query.isEmpty ? "当前没有匹配的资料。":"没有找到相关内容。")).foregroundStyle(.secondary)
            }
            ForEach(list.prefix(showMore ? list.count:5)){item in
                Divider()
                paper(item)
            }
            if list.count>5 {Button(L(showMore ? "收起":"展开全部 \(list.count) 条")){showMore.toggle()}}
            if !prefs.hidden.isEmpty {Button(L("恢复隐藏的资料")){host.editResearch{$0.hidden=[]}}}
        }
    }
    @ViewBuilder private func sourceForm(_ project:LifeProject)->some View {
        HStack(spacing:8) {
            Picker(L("来源"),selection:$sourceKind){ForEach(ResearchSource.Kind.allCases,id:\.self){Text(L($0.rawValue))}}
                .frame(width:155).onChange(of:sourceKind){_,_ in term="";message=""}
            if sourceKind != .folder {TextField(sourceKind.hint,text:$term)}
            Spacer(minLength:0)
            Button(L(sourceKind == .folder ? "选取目录…":"添加")){
                if sourceKind == .folder {
                    let picker=NSOpenPanel()
                    picker.canChooseDirectories=true;picker.canChooseFiles=false;picker.allowsMultipleSelection=false
                    picker.begin { result in
                        if result == .OK,let url=picker.url {addSource(project,.folder,url.resolvingSymlinksInPath().path)}
                    }
                } else {addSource(project,sourceKind,term.trimmingCharacters(in:.whitespacesAndNewlines))}
            }.disabled(tracker.refreshing || (sourceKind.external && !host.briefPrefs.collectsNews))
        }
        if !message.isEmpty {Text(message).font(.callout).foregroundStyle(.orange)}
        Text(sourceHint).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal:false,vertical:true)
    }
    private var sourceHint:String {
        switch sourceKind {
        case .folder:return "只读选定目录，最多 5 层、1,500 个条目中的最近 60 份文档。提取 PDF 首页或文本开头的片段，仅在内存检索。"
        case .zotero:return "只读本机 Zotero 最近修改的 50 条书目。请在 Zotero 设置 → 高级允许本机应用通信。"
        case .arxiv,.crossref:return "只将这里填写的公开关键词发给选定平台。课题、笔记和本机文档不参与请求。"
        case .github:return "追踪所填公开仓库最近的 GitHub Releases，不需要密钥。"
        case .journal:return "只接受公开 HTTPS 订阅。请勿粘贴包含个人令牌的地址。"
        }
    }
    private func addSource(_ project:LifeProject,_ kind:ResearchSource.Kind,_ input:String) {
        let source=ResearchSource(project:project.id,kind:kind,term:input)
        do {
            if kind.external && !host.briefPrefs.collectsNews {throw DeskError("请先开启每日新闻采集。")}
            if kind != .folder {_=try source.endpoint()}
            guard prefs.sources.count<24 else{throw DeskError("已达 24 个来源，请先移除不用的来源。")}
            guard !prefs.sources.contains(where:{$0.project==project.id && $0.kind==kind && $0.term==input}) else{throw DeskError("该来源已添加。")}
            host.editResearch{$0.selected=project.id;$0.sources.append(source)}
            term="";message="";showSources=true
            tracker.refresh(host,at:Date(),manual:true,only:source.id)
        } catch {message=error.localizedDescription}
    }
    @ViewBuilder private func paper(_ paper:ResearchPaper)->some View {
        if let source=prefs.sources.first(where:{$0.id==paper.source}) {
            VStack(alignment:.leading,spacing:6){
                Text(paper.title).font(.body.weight(.semibold)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                if !paper.abstract.isEmpty {
                    Text(L("摘录 · "+paper.abstract)).font(.callout).lineLimit(4).textSelection(.enabled)
                }
                HStack(spacing:10) {
                    Text(L(source.kind.rawValue)).foregroundStyle(.secondary)
                    if let date=paper.date {Text(LocalClock.day(date,host.engine.cal)).foregroundStyle(.secondary)}
                    Spacer(minLength:0)
                    Button(L("原文")){
                        if paper.url.isFileURL {
                            guard paper.url.resolvingSymlinksInPath().path.hasPrefix(source.term+"/") else{host.report("文件已移出授权目录。");return}
                        }
                        if !NSWorkspace.shared.open(paper.url) {host.report("无法打开原文，请检查来源。")}
                    }
                    if let id=prefs.reading[paper.id],let row=plan.state.items.first(where:{$0.id==id}) {
                        Button(L(row.isCompleted ? "已读":"查看待办")){host.modal = .task(row)}
                    } else {
                        Button(L("转阅读待办")){Task{await host.researchReading(paper,project:source.project)}}
                            .help(L(source.kind.external ? "将标题、出处和摘要放入计划":"仅将标题放入计划，文件路径和摘要留在本机"))
                    }
                    Button(L("隐藏")){host.editResearch{$0.hidden.append(paper.id);$0.hidden=Array($0.hidden.suffix(300))}}
                }.font(.callout)
            }
        }
    }
}
