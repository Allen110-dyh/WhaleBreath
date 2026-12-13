import Foundation

extension LifeProject {
    var projectDetail:String {
        var parts=[String]()
        if priority==1 {parts.append("第一优先级")}
        if let stage,!stage.isEmpty {parts.append(stage)}
        if let goal,!goal.isEmpty {parts.append("目标 "+ResearchGoalLine.orderedText(goal))}
        if let notes,!notes.isEmpty {parts.append(notes)}
        if startDate==nil {parts.append("未排期")}
        return parts.isEmpty ? domain.title:parts.joined(separator:" · ")
    }
    var projectHit:WorkspaceHit {
        WorkspaceHit(kind:.project,target:id.uuidString,title:title,detail:projectDetail,date:startDate)
    }
}

enum ProjectIntents {
    private struct Draft {
        var name:String
        var detail:String
        var memoryID:UUID?
    }

    private static let trim=CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
    private static let ordinal=#"[一二三四五六七八九十1-9]"#
    private static let memoryHeader=#"^(?:研究|科研)?课题(?:[一二三四五六七八九十1-9]+)?\s*[：:]"#
    private static func cut(_ pattern:String,_ value:String)->String {
        value.replacingOccurrences(of:pattern,with:"",options:.regularExpression)
    }
    static func cleanTitle(_ value:String)->String {
        let token=cut(#"^(?:我是|是我|我在做的|我现在在做的|叫做|叫|是|关于|一个)+"#,value.trimmingCharacters(in:trim))
        let clean=cut(#"(?:这个|的)?(?:研究)?课题(?:啊|吧|呢)?$"#,token)
        return clean.trimmingCharacters(in:trim)
    }
    static func key(_ value:String)->String {
        cleanTitle(value).lowercased().filter{!$0.isWhitespace && !$0.isPunctuation}
    }
    private static func usable(_ name:String)->Bool {
        guard (2...160).contains(name.count),!AssistantPrivacy.containsSecret(name),
              !["什么","哪个","啥","这个","那个","一下","第二个","第一个","怎么","如何","为什么","一下这个问题"].contains(where:name.hasPrefix)
        else{return false}
        return !["待补充","还没定","没想好","待确定","如下","待定","暂时没有","名字","名称","课题","研究","一个","几个","两个","哪些","这几个","一个新的"].contains(name)
    }
    private static func draft(_ raw:String)->Draft? {
        let body=raw.trimmingCharacters(in:trim)
        let end=body.range(of:#"[，。；,;\n！!]|(?:然后|现在主要|当前主要|优先级是|目标是|目前在|目前是|现阶段|我现在正在|我现在主要|这是我)"#,options:.regularExpression)?.lowerBound ?? body.endIndex
        let name=cleanTitle(String(body[..<end]))
        guard usable(name) else{return nil}
        return Draft(name:name,detail:String(body[end...]).trimmingCharacters(in:trim))
    }
    private static func split(_ raw:String)->[Draft] {
        let text=raw.trimmingCharacters(in:trim)
        guard !WorkspaceIntents.forbidsWrites(raw),!raw.contains("？"),!raw.contains("?"),!text.hasSuffix("吗"),
              !["先不记","不用记","别记","不要记","不要建","不保存","别保存","不要添加","仅讨论","只是举例","只讨论","假设","例如","帮我想","帮我推荐","建议我","是否","可不可以","能不能推荐","怎么做","怎么办","如何做","帮我分析","帮我查","帮我搜","先别建","仅作讨论","先听我说"].contains(where:text.contains)
        else{return []}
        guard text.contains("课题") || text.contains("研究") else{return []}
        let short=text.contains("课题") ? "|第"+ordinal+"个(?:是|叫|为|：|:)":""
        let pattern="(?:第"+ordinal + #"个?(?:(?:研究|科研)?课题|研究方向)(?:\s*(?:就是|是|叫做|叫|为|[：:]))?|(?:研究|科研)?课题"# + ordinal + #"\s*[：:]"# + short + #")\s*"#
        let matches=(try? NSRegularExpression(pattern:pattern))?.matches(in:text,range:NSRange(text.startIndex...,in:text)) ?? []
        let ranges=matches.compactMap{Range($0.range,in:text)}
        if !ranges.isEmpty && (ranges.count>=2 || text.contains("是") || text.contains("叫") || text.contains("：") || text.contains("记下")) {
            var drafts=[Draft]()
            for i in ranges.indices {
                let stop=i+1<ranges.count ? ranges[i+1].lowerBound:text.endIndex
                let part=String(text[ranges[i].upperBound..<stop])
                guard !["的","怎么","有什么","要不要","改为","改成","先做","加一个","帮我"].contains(where:part.hasPrefix) else{continue}
                if let value=draft(part){drafts.append(value)}
            }
            return drafts
        }
        let head=#"^(?:麻烦你|请|帮我|给我|小鲸|现在|先|我想|我准备|我要|我计划|我打算|我目前的?|我现在的?|我的|我们|我|，|,|\s){0,10}(?:(?:记下|记住|记录|记一下|新建|创建|添加|新增|登记|做)(?:一个|一下|这个|一项|个|我的)?(?:新的?)?(?:研究|科研)?(?:课题|研究方向)(?:叫做|叫|是|为|[：:])?|(?:研究课题|研究方向|科研课题|课题)(?:就是|是|叫做|叫|为|[：:])|(?:正在|要|想|准备|打算)?研究(?:的是|的课题是)?(?!方向|课题))\s*"#
        let body=cut(head,text)
        guard body != text else{return []}
        if text.hasPrefix("研究") && !text.hasPrefix("研究课题") && !text.hasPrefix("研究方向") {return []}
        if text.contains("研究生") && !text.contains("课题") && !text.contains("研究方向") {return []}
        if text.hasPrefix("请研究") || text.contains("帮我研究") || text.contains("研究一下") {return []}
        if text.hasSuffix("吗") || text.hasSuffix("怎么办") || text.hasSuffix("可以吗") || text.contains("提醒我") {return []}
        if body.contains("、") && !body.contains("目标") && !body.contains("然后") {
            return body.components(separatedBy:"、").compactMap(draft)
        }
        return draft(body).map{[$0]} ?? []
    }

    static func isSpokenProject(_ entry:UserMemoryEntry)->Bool {
        entry.category == .activeProject && entry.source=="用户口述" && !entry.pinnedByUser &&
        entry.content.range(of:memoryHeader,options:.regularExpression) != nil
    }
    static func restore(in state:inout PlanState,only changedID:UUID?=nil)throws {
        let list=state.memory.entries.filter{isSpokenProject($0) && (changedID==nil || changedID==$0.id)}
        for entry in list {
            guard var parsed=draft(cut(memoryHeader,entry.content)),
                  !state.projects.contains(where:{$0.id==entry.id || key($0.title)==key(parsed.name)}) else{continue}
            parsed.memoryID=entry.id
            _=try save(parsed,in:&state)

        }
    }
    private static func goal(in text:String)->String? {
        guard let range=text.range(of:#"(?:研究目标|目标|下一步)(?:就是|是|为|改成|改为|[：:])"#,options:.regularExpression) else{return nil}
        let value=String(text[range.upperBound...]).trimmingCharacters(in:trim)
        guard value.count>=2,!TurnTiming.unfinished(value),!value.contains("待补充"),!value.contains("还没说完"),value.count<=240 else{return nil}
        return value
    }
    @discardableResult private static func save(_ draft:Draft,in state:inout PlanState)throws->LifeProject {
        let existing=state.projects.firstIndex{!$0.isArchived && key($0.title)==key(draft.name)}
        let name=try PlanClock.text(draft.name,limit:160)
        var row=existing.map{state.projects[$0]} ?? LifeProject(id:draft.memoryID ?? UUID(),
            title:name,domain:.research,colorHex:LifeDomain.research.colorHex,
            startDate:nil,endDate:nil)
        let detail=draft.detail
        if ["第一优先","最高优先","最重要","最主要","最优先","优先级最高"].contains(where:detail.contains) {
            row.priority=1
        }
        if let goal=goal(in:detail){row.goal=ResearchGoalLine.orderedText(goal)}
        if let note=detail.agendaMatch(#"(?:备注|说明)[：:]([^；;\n]{1,200})"#),row.notes==nil {
            row.notes=note[1]
        }
        if detail.contains("修改论文") || detail.contains("改论文") {
            if row.stage==nil {row.stage="修改论文"}
            let candidates=state.items.indices.filter{i in
                let item=state.items[i]
                return item.kind == .task && item.domain == .research && !item.isCompleted && item.purpose==nil &&
                    (item.projectID==nil || item.projectID==row.id) && ["修改论文","改论文"].contains(item.title)
            }
            if candidates.count==1,let i=candidates.first {
                state.items[i].projectID=row.id
                if row.priority==1 {state.items[i].priority=1}
            }
        }
        if let existing {state.projects[existing]=row} else {state.projects.append(row)}
        return row
    }

    static func handle(_ raw:String,state:PlanState,history:[DeskMessage])throws->AgentOutcome? {
        let text=raw.trimmingCharacters(in:trim)
        let active=state.projects.filter{!$0.isArchived}
        if ["我的课题","我有哪些课题","有哪些研究课题","我现在的研究课题","查看我的课题","我在研究什么","我在做什么课题","我的研究课题有哪些","我的课题有哪些","列出我的课题","我说过哪些课题","我现在有哪些课题","现在在做哪些课题"].contains(text) {
            let answer=active.isEmpty ? "课题列表还是空的。可以说「新建课题」加上课题名。":"「计划 → 课题」中有 \(active.count) 个进行中的课题。"
            return AgentOutcome(state:state,text:answer,cards:[],matches:active.map(\.projectHit),localOnly:true)
        }
        guard !WorkspaceIntents.forbidsWrites(text),!AssistantPrivacy.containsSecret(raw),!raw.contains("?"),!raw.contains("？") else{return nil}
        var next=state
        if let match=text.firstMatch(of:#/^(?:然后|补充一下|补充|把|那个|我说的)*第([一二三四五六七八九1-9])个?(?:研究)?课题的?(?:研究目标|目标|下一步)(?:就是|是|为|改为|改成|：|:)/#) {
            let digits=Array("一二三四五六七八九")
            let number=Int(match.1) ?? digits.firstIndex(of:match.1.first!).map{$0+1} ?? 0
            let recent=history.suffix(8).reversed().compactMap{message in
                message.matches?.filter{$0.kind == .project}.compactMap{UUID(uuidString:$0.target)}
            }.first(where:{$0.count>=number})
            let ids=recent ?? active.map(\.id)
            guard number>0,number<=ids.count,let i=next.projects.firstIndex(where:{$0.id==ids[number-1] && !$0.isArchived}),
                  let value=goal(in:text) else{return AgentOutcome(state:state,text:"请补充课题名称和具体目标。",cards:[])}
            next.projects[i].goal=ResearchGoalLine.orderedText(value)
            return AgentOutcome(state:next,text:"课题目标已记录。",cards:[],matches:[next.projects[i].projectHit],localOnly:true)
        }
        var drafts=split(raw)
        if drafts.isEmpty,text.agendaHas(#"^(?:请|帮我|你先)?把(?:刚才说的|这[几两三四五六七八九十\d]个)课题(?:整理|记录|记)(?:下来|好|了)?吧?$"#),
           let previous=history.suffix(4).last(where:{$0.role=="user"}),previous.text.contains("课题") {
            drafts=split(previous.text)
        }
        guard !drafts.isEmpty else{return nil}
        var projects=[LifeProject]()
        for draft in drafts {
            let project=try save(draft,in:&next)
            if !projects.contains(where:{$0.id==project.id}) {projects.append(project)}
        }
        let message=next==state ? "这些课题已在「计划 → 课题」中，没有重复添加。":"已记录 \(projects.count) 个课题。"
        return AgentOutcome(state:next,text:message,cards:[],matches:projects.map(\.projectHit),localOnly:true)
    }
}
