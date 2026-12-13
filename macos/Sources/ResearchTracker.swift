import Foundation
import Combine

@MainActor final class ResearchTracker:ObservableObject {
    @Published private(set) var papers=[ResearchPaper]()
    @Published private(set) var status=[UUID:String]()
    @Published private(set) var refreshing=false
    private var lastCheck=Date.distantPast
    private var lastAttempt=[UUID:Date]()
    private var token=UUID()
    private var job:Task<Void,Never>?
    private var lastArxiv:Date?

    func cancel() {
        token=UUID()
        job?.cancel();job=nil;refreshing=false
        lastCheck = .distantPast
    }
    func clear(_ id:UUID){
        cancel()
        papers.removeAll{$0.source==id}
        lastAttempt[id]=nil;status[id]=nil
    }
    static func eligible(_ source:ResearchSource,prefs:ResearchPreferences,collect:Bool,now:Date,
                         last:Date?,manual:Bool)->Bool {
        guard !source.kind.external || collect else{return false}
        if manual {return true}
        guard prefs.automatic else{return false}
        guard let last else{return true}
        let age=now.timeIntervalSince(last)
        return age<0 || age >= (source.kind.external ? 21600:1800)
    }
    func refresh(_ host:LifeHost,at now:Date,manual:Bool=false,only:UUID?=nil) {
        guard !refreshing else{return}
        let age=now.timeIntervalSince(lastCheck)
        if !manual && age>=0 && age<60 {return}
        lastCheck=now
        let prefs=host.researchPrefs,active=Set(ResearchJournal.projects(host.planStore.state).map(\.id))
        let candidates=prefs.sources.filter{active.contains($0.project)}
        let ids=Set(candidates.map(\.id))
        if papers.contains(where:{!ids.contains($0.source)}) {papers.removeAll{!ids.contains($0.source)}}
        let work=candidates.filter{row in
            (only==nil || only==row.id) && Self.eligible(row,prefs:prefs,collect:host.briefPrefs.collectsNews,now:now,
                                                       last:lastAttempt[row.id],manual:manual)
        }
        guard !work.isEmpty else{return}
        let generation=UUID()
        token=generation;refreshing=true
        job=Task { [weak self,weak host] in
            guard let self else{return}
            defer{if self.token==generation {self.job=nil;self.refreshing=false}}
            for source in work {
                guard !Task.isCancelled,self.token==generation,let host else{return}
                guard host.researchPrefs.sources.contains(source),
                      !source.kind.external || host.briefPrefs.collectsNews else{continue}
                if source.kind == .arxiv,let previous=self.lastArxiv {
                    let wait=max(0,min(3.2,3.2-Date().timeIntervalSince(previous)))
                    if wait>0 {try? await Task.sleep(for:.seconds(wait))}
                }
                guard !Task.isCancelled,self.token==generation else{return}
                if source.kind == .arxiv {self.lastArxiv=Date()}
                self.lastAttempt[source.id]=now
                do {
                    let rows=try await ResearchProvider.fetch(source)
                    guard !Task.isCancelled,self.token==generation else{return}
                    guard host.researchPrefs.sources.contains(source),
                        !source.kind.external || host.briefPrefs.collectsNews else{continue}
                    self.papers=self.papers.filter{$0.source != source.id}+Array(rows.prefix(60))
                    let stamp=PlanClock.stamp(now,calendar:host.engine.cal)
                    self.status[source.id]="\(min(60,rows.count)) 条 · "+stamp
                } catch {
                    guard !Task.isCancelled,self.token==generation else{return}
                    self.lastAttempt[source.id]=now.addingTimeInterval(source.kind.external ? -18000:-1200)
                    if source.kind == .zotero {self.status[source.id]="请打开 Zotero，在设置 → 高级允许本机应用通信。"}
                    else if source.kind == .folder {self.status[source.id]="目录无法读取，请重新选择。"}
                    else {self.status[source.id]="刷新失败，已保留上次结果。"}
                }
            }
        }
    }
}

extension LifeHost {
    private func storeResearchTask(_ caption:String,_ change:@escaping (inout PlanState)throws->Void) async->Bool {
        do {
            let undo=try await planStore.apply(caption,change)
            reportPlanChange(undo==nil ? "待办已在计划里。":caption+"。",undo:undo)
            return true
        } catch {report(error.localizedDescription);return false}
    }
    func refreshResearchIfNeeded(at date:Date) {
        guard life.research?.sources.isEmpty==false else{return}
        researchTracker.refresh(self,at:date)
    }

    func researchReading(_ paper:ResearchPaper,project:UUID) async {
        guard let source=researchPrefs.sources.first(where:{$0.id==paper.source && $0.project==project}) else{return}
        let calendar=engine.cal
        let key=paper.id
        let previous=researchPrefs.reading[key]
        let label="阅读「"+String(paper.title.prefix(142))+"」"
        if let previous,planStore.state.items.contains(where:{$0.id==previous}) {report("阅读任务已经在计划里。");return}
        var id:UUID?
        let saved=await storeResearchTask("已加入阅读待办"){state in
            guard state.projects.contains(where:{$0.id==project && !$0.isArchived}) else{throw DeskError("该课题已经归档。")}
            if source.kind.external {
                let ref=AgentReference(url:paper.url,title:paper.title,summary:paper.abstract)
                let row=try ReferenceShelf.reading(ref,summary:paper.abstract,state:&state,calendar:calendar)
                id=row.id
                if let index=state.items.firstIndex(where:{$0.id==row.id && $0.projectID==nil}) {state.items[index].projectID=project}
            } else {
                // Never copy PDF excerpts, local paths or Zotero addresses into the agenda.
                if let item=state.items.first(where:{$0.title==label && $0.projectID==project}) {id=item.id;return}
                let row=PlannedItem(title:label,domain:.horizon,projectID:project,reminder:ReminderPolicy(isEnabled:false),tags:["阅读"])
                state.items.append(row);id=row.id
            }
        }
        if saved,let id {editResearch{$0.reading[key]=id}}
    }

    func researchAction(_ entry:ResearchEntry) async {
        let title=String(entry.text.prefix(150))
        _=await storeResearchTask("已加入课题待办"){state in
            guard state.projects.contains(where:{$0.id==entry.project && !$0.isArchived}) else{throw DeskError("该课题已经归档。")}
            guard !state.items.contains(where:{$0.title==title && $0.projectID==entry.project && !$0.isCompleted}) else{throw DeskError("该课题已有这条待办。")}
            state.items.append(PlannedItem(title:title,domain:.research,projectID:entry.project))
        }
    }
}
