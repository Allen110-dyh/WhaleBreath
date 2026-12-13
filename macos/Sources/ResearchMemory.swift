import Foundation
import Combine

/// Project notes and explicitly selected sources are local preferences, not part of the
/// assistant's cloud context or agent_memory.json. Extracted documents stay in RAM.
struct ResearchPreferences:Codable,Equatable {
    var selected:UUID?
    var records:[ResearchEntry]=[]
    var sources:[ResearchSource]=[]
    var automatic=true
    var hidden:[String]=[]
    var reading:[String:UUID]=[:]
}

struct ResearchEntry:Identifiable,Codable,Equatable {
    enum Kind:String,Codable,CaseIterable {
        case goal="目标",stage="阶段",progress="进展",block="待解决",feedback="导师反馈",next="下一步"
    }
    var id=UUID()
    var project:UUID
    var kind:Kind
    var text:String
    var at:Date
    var resolved:Date?
}

enum ResearchJournal {
    static func projects(_ state:PlanState)->[LifeProject] {
        state.projects.filter{!$0.isArchived && $0.domain == .research}
    }
    static func select(_ state:PlanState,_ prefs:ResearchPreferences,query:String="")->LifeProject? {
        let list=projects(state)
        let explicit=list.filter{!$0.title.isEmpty && query.localizedCaseInsensitiveContains($0.title)}
        if !explicit.isEmpty {
            let specific=explicit.filter{row in !explicit.contains{$0.id != row.id && $0.title.count>row.title.count && $0.title.localizedCaseInsensitiveContains(row.title)}}
            return specific.count==1 ? specific.first:nil
        }
        if let selected=list.first(where:{$0.id==prefs.selected}) {return selected}
        return list.count==1 ? list.first:nil
    }
    /// A narrow command grammar keeps ordinary agenda edits and questions out of the notebook.
    static func parse(_ raw:String)->(ResearchEntry.Kind,String)? {
        let clean=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard clean.count<=560,!clean.hasSuffix("?"),!clean.hasSuffix("？") else{return nil}
        let keys:[(ResearchEntry.Kind,[String])]=[
            (.feedback,["导师反馈","导师意见","导师建议","导师说","老师说"]),
            (.block,["科研阻塞","课题卡在","卡点","阻塞","待解决","研究问题"]),
            (.next,["科研下一步","课题下一步","下一步"]),
            (.progress,["课题进展","科研进展","研究进展","实验进展","已完成"]),
            (.goal,["课题目标","研究目标"]),(.stage,["课题阶段","研究阶段"])]
        for (kind,aliases) in keys {
            for word in aliases where clean.hasPrefix(word) {
                var content=String(clean.dropFirst(word.count)).trimmingCharacters(in:.whitespacesAndNewlines)
                for connector in ["是","为","：",":","，",","] where content.hasPrefix(connector) {content.removeFirst()}
                content=content.trimmingCharacters(in:.whitespacesAndNewlines.union(.punctuationCharacters))
                guard !content.isEmpty,!["是什么","什么","怎么样","如何","多少","吗"].contains(content),
                      !content.hasSuffix("吗"),!content.hasPrefix("做什么") else{return nil}
                return (kind,content)
            }
        }
        return nil
    }
    static func day(_ date:Date,calendar:Calendar,state:PlanState,prefs:ResearchPreferences,project:UUID?=nil)->(tasks:[String],notes:[ResearchEntry]) {
        let tasks=state.items.filter{ item in
            guard item.domain == .research,item.purpose==nil,project==nil || item.projectID==project else{return false}
            if item.repeatRule != nil {
                return item.completionHistory?.values.contains(where:{calendar.isDate($0,inSameDayAs:date)}) == true ||
                    item.lastCompletion.map{calendar.isDate($0,inSameDayAs:date)} == true
            }
            return item.isCompleted && item.completedAt.map{calendar.isDate($0,inSameDayAs:date)} == true
        }
        let notes=prefs.records.filter{(project==nil || $0.project==project) && calendar.isDate($0.at,inSameDayAs:date)}
        return (tasks.map(\.title),notes)
    }
    static func goals(_ project:LifeProject,prefs:ResearchPreferences)->[ResearchGoalLine] {
        let rows=ResearchGoalLine.lines(project.goal)
        if !rows.isEmpty {return rows}
        return ResearchGoalLine.lines(prefs.records.first{$0.project==project.id && $0.resolved==nil && $0.kind == .goal}?.text)
    }
    static func summary(_ project:LifeProject,state:PlanState,prefs:ResearchPreferences,calendar:Calendar,includeGoals:Bool=true)->[String] {
        let entries=prefs.records.filter{$0.project==project.id && $0.resolved==nil}
        var result=[String]()
        func add(_ label:String,_ value:String?) {
            if let value,!value.isEmpty {result.append(label+" · "+String(value.prefix(100)))}
        }
        if includeGoals {
            let rows=goals(project,prefs:prefs)
            for (index,row) in rows.enumerated() {
                let label=rows.count>1 ? "目标 \(index+1)":"目标"
                result.append(label+" · "+row.raw)
            }
        }
        add("阶段",entries.first{$0.kind == .stage}?.text ?? project.stage)
        if let end=project.endDate {add("截止",LocalClock.day(end,calendar))}
        let linked=state.items.filter{$0.purpose==nil && $0.projectID==project.id}
        let done=linked.filter{$0.isCompleted}.sorted{($0.completedAt ?? .distantPast)>($1.completedAt ?? .distantPast)}
        add("已完成",done.first?.title)
        add("进展",entries.first{$0.kind == .progress}?.text ?? project.notes)
        add("导师反馈",entries.first{$0.kind == .feedback}?.text)
        add("待解决",entries.first{$0.kind == .block}?.text)
        let pending=linked.filter{!$0.isCompleted && $0.repeatRule==nil}.sorted(by:DayAgenda.precedes)
        add("下一步",entries.first{$0.kind == .next}?.text ?? pending.first?.title)
        return result
    }
}

extension LifeHost {
    var researchPrefs:ResearchPreferences {life.research ?? ResearchPreferences()}
    func editResearch(_ edit:(inout ResearchPreferences)->Void) {
        var current=researchPrefs
        edit(&current)
        if current != researchPrefs {editLife{$0.research=current}}
    }
    func addResearchEntry(_ text:String,kind:ResearchEntry.Kind,project:UUID,at date:Date=Date())->String? {
        let name=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty,name.count<=500,!AssistantPrivacy.containsSecret(name) else{return "请填写 1 至 500 字的记录，勿包含密钥。"}
        guard ResearchJournal.projects(planStore.state).contains(where:{$0.id==project}) else{return "课题已归档或移除。"}
        let note=ResearchEntry(project:project,kind:kind,text:name,at:date)
        editResearch{$0.selected=project;$0.records.insert(note,at:0)}
        return nil
    }
    func handleResearchNote(_ raw:String)->String? {
        let state=planStore.state,prefs=researchPrefs
        var query=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        for prefix in ["帮我","请","记录一下","记录","记下","记到","记一下"] where query.hasPrefix(prefix) {
            query=String(query.dropFirst(prefix.count)).trimmingCharacters(in:.whitespaces.union(.punctuationCharacters))
        }
        let named=ResearchJournal.projects(state).filter{query.hasPrefix($0.title) || query.hasPrefix("「"+$0.title+"」")}.max{$0.title.count<$1.title.count}
        if let named {
            let quoted=query.hasPrefix("「"+named.title+"」")
            query=String(query.dropFirst(named.title.count+(quoted ? 2:0))).trimmingCharacters(in:.whitespaces.union(.punctuationCharacters))
            if query.hasPrefix("的") {query.removeFirst()}
        }
        guard let (kind,content)=ResearchJournal.parse(query) else{return nil}
        // "下一步..." without a notebook cue can be an ordinary assistant request.
        if named==nil && (query.hasPrefix("已完成") || query.hasPrefix("下一步")) && raw==query {return nil}
        guard let selected=named ?? ResearchJournal.select(state,prefs,query:query) else {
            return "请在科研档案中选一个课题，或在记录前加上课题名。这条还未保存。"
        }
        if let error=addResearchEntry(content,kind:kind,project:selected.id) {return error}
        return "已记入「"+selected.title+"」的"+kind.rawValue+"。"
    }
    func researchDigest(at date:Date)->String? {
        let rows=ResearchJournal.day(date,calendar:engine.cal,state:planStore.state,prefs:researchPrefs)
        var parts=[String]()
        if !rows.tasks.isEmpty {parts.append("完成 \(rows.tasks.count) 项科研任务")}
        if !rows.notes.isEmpty {parts.append("新增 \(rows.notes.count) 条课题记录")}
        return parts.isEmpty ? nil:parts.joined(separator:"，")+"。"
    }
    func researchReply(_ text:String)->String? {
        let state=planStore.state,prefs=researchPrefs,now=Date(),calendar=engine.cal
        let clean=text.trimmingCharacters(in:.whitespacesAndNewlines.union(.punctuationCharacters))
        if ["科研日报","今天的科研日报","今日科研日报","今天科研做了什么","昨天的科研日报","昨天科研做了什么","昨天科研日报"].contains(clean) {
            let date=clean.hasPrefix("昨天") ? calendar.date(byAdding:.day,value:-1,to:now) ?? now:now
            let rows=ResearchJournal.day(date,calendar:calendar,state:state,prefs:prefs)
            guard let head=researchDigest(at:date) else{return "这天还没有已勾选的科研任务或课题记录。"}
            return ([head]+rows.tasks.prefix(3).map{"完成 · "+$0}+rows.notes.prefix(4).map{$0.kind.rawValue+" · "+String($0.text.prefix(90))}).joined(separator:"\n")
        }
        if let prefix=["搜索科研资料","搜科研资料","搜课题资料","查科研资料","查课题资料"].first(where:clean.hasPrefix) {
            let query=String(clean.dropFirst(prefix.count)).trimmingCharacters(in:.whitespaces.union(.punctuationCharacters))
            let papers=ResearchPaper.rank(researchTracker.papers,query:query,topic:"")
            let notes=prefs.records.filter{query.isEmpty || $0.text.localizedCaseInsensitiveContains(query)}
            let hits=notes.prefix(3).map{$0.kind.rawValue+" · "+String($0.text.prefix(90))}+papers.prefix(4).map{String($0.title.prefix(110))+" · "+String($0.abstract.prefix(75))}
            return hits.isEmpty ? "本机尚未找到匹配资料，可在科研档案中添加目录或订阅。":hits.joined(separator:"\n")
        }
        guard ["课题进展","科研进展","我的课题","我的课题进展","我的课题进展如何"].contains(clean) ||
                ["上次这个课题做到哪里了","做到哪了","做到哪里了","课题进度怎么样","还有哪些卡点","有哪些导师反馈","研究进展如何"].contains(where:clean.hasSuffix) else{return nil}
        guard let project=ResearchJournal.select(state,prefs,query:clean) else {
            let names=ResearchJournal.projects(state).prefix(4).map(\.title)
            return names.isEmpty ? "还没有进行中的科研课题。":"要查看哪个课题？"+names.joined(separator:"、")
        }
        let lines=ResearchJournal.summary(project,state:state,prefs:prefs,calendar:calendar)
        return "「"+project.title+"」\n"+(lines.isEmpty ? "还没有进展记录。可说「科研进展，已核对图三」。":lines.joined(separator:"\n"))
    }
}
