import Foundation

/// A project goal is a patch to one existing project. Neither a progress
/// note nor a calendar event is a substitute for this transaction.
struct ProjectGoalDraft:Equatable {
    let project:LifeProject
    let goal:String
    let assessment:String
    let append:Bool

    func outcome(_ state:PlanState)throws ->AgentOutcome {
        guard let i=state.projects.firstIndex(where:{$0.id==project.id && $0==project && !$0.isArchived}) else {
            throw DeskError("课题已变化。请重新选择课题，未覆盖现有内容。")
        }
        var next=state
        let previous=project.goal ?? ""
        let value:String
        if append && !previous.isEmpty {
            let known=Set(ResearchGoalLine.lines(previous).map{$0.raw.agendaTrim})
            let added=ResearchGoalLine.lines(goal).map(\.raw).filter{!known.contains($0.agendaTrim)}
            value=added.isEmpty ? previous:ResearchGoalLine.orderedText(([previous]+added).joined(separator:"\n"))
        } else {
            value=ResearchGoalLine.orderedText(goal)
        }
        guard value.count<=600,!AssistantPrivacy.containsSecret(value) else{
            throw DeskError("目标过长或含有敏感字段。请只说目标和时间，保留了原课题。")
        }
        next.projects[i].goal=value
        let intro=next==state ? "「"+project.title+"」已有这份目标，未重复添加。" :
            "已更新「"+project.title+"」的课题目标。"
        let summary=[intro,ResearchGoalLine.orderedText(value),assessment].filter{!$0.isEmpty}.joined(separator:"\n")
        return AgentOutcome(state:next,text:summary,cards:[],replan:previous != value && !previous.isEmpty,
                            matches:[next.projects[i].projectHit],localOnly:true)
    }
}

enum ProjectGoalFlow {
    private static let topic = #"课题|研究项目|项目计划|科研项目|研究目标"#
    private static let subject = #"目标|计划|节点|里程碑|时间表|汇报|收尾|结题"#
    private static let verb = #"写进|写到|写入|写上|记录到|录入|记到|记入|记进|记上|保存到|存到|加进|加入|加到|放到|放进|补充到|补进|更新到|添加到|填进|填到|列入|登记到|落实到|保存|记下来|记一下|记下|补上|更新|设成|改为|改成|设为|设置为|新增"#
    private static let blocked = #"不要|不需要|别写|别改|别加|不用|先别|不必|先不|暂不|取消|算了|撤销|只是问|只想问|只问|只讨论|仅讨论|只给建议|只是举例|举个例子|如果|假设|假如|能否不|这句话|解释一下|怎么写|如何写|怎么改|怎么才能|帮我润色|为什么不能|有没有写|写进去了吗|保存了吗|成功了吗"#
    private static let pronoun = #"这个|这些|这份|这组|刚才|前面|上面|该|刚刚|上次|上一个|那个|那份|那些"#
    private static let question = #"觉得|现实吗|合理吗|来得及|合适吗|可行吗|能行吗|怎么样|[？?]"#

    static func compact(_ raw:String)->String {
        TurnTiming.normalizeDictation(raw).folding(options:.widthInsensitive,locale:nil)
            .replacingOccurrences(of:#"\s+"#,with:"",options:.regularExpression)
            .replacingOccurrences(of:#"(这个|那个|然后|直接|目标|调|现在|计划|我我|就是)\1+"#,with:"$1",options:.regularExpression)
    }
    static func isWrite(_ raw:String)->Bool {
        guard raw.count<=1600,raw.agendaHas(subject),raw.agendaHas("目标|节点|里程碑|课题计划|课题的计划|项目计划|时间表"),!AssistantPrivacy.containsSecret(raw) else{return false}
        let s=compact(raw)
        guard !s.agendaHas(blocked),!WorkspaceIntents.forbidsWrites(s) else{return false}
        let named=s.agendaHas(topic)
        let reference=s.agendaHas(pronoun) && s.agendaHas("目标|节点|时间表")
        guard named || reference else{return false}
        if s.agendaHas(#"新建.{0,6}课题|添加一个课题|新增课题|我的研究课题是|我要研究的课题是|第一个.{0,10}课题.{1,1000}第二|帮我写(?:一段|一份|一个)|应该怎么|请问怎么|目标是什么|查看.{0,10}目标"#) {return false}
        let command="(?:"+verb+")"
        if let last=s.range(of:command,options:[.regularExpression,.backwards]) {
            let suffix=String(s[last.lowerBound...])
            if suffix.agendaHas(#"你觉得|现实吗|合适吗|来得及|怎么样|是否可行|行不行|会不会|是否应该|你看行吗"#) {return false}
            if s.agendaHas(#"^(?:请问)?(?:我想知道|你能不能告诉|你会不会|你是否|可不可以先不)"#) {return false}
            if suffix.agendaHas(#"^(?:设成|设为|设置为|改为|改成)"#) && s.agendaHas("打算|计划把|想把") && s.agendaHas(question) {return false}
            return s.agendaHas(command+".{0,28}(?:目标|课题|节点|计划|项目)") ||
                s.agendaHas("(?:目标|项目|课题|节点).{0,22}"+command) ||
                (s.agendaHas("目标") && suffix.agendaHas("写进|写入|加入|记下|保存"))
        }
        return named && s.agendaHas(#"(?:课题|项目|研究).{0,15}(?:研究)?目标(?:就是|是|为|:)"#) && !s.agendaHas(question)
    }

    static func retry(_ raw:String)->Bool {
        let s=compact(raw)
        guard s.count<=90,!s.agendaHas(blocked),!s.agendaHas(#"明天|后天|今天|下周|周[一二三四五六日]|小时|分钟|点钟|删除|移除|另外|另一个|新建|提醒我"#) else{return false}
        return s.agendaHas(#"(?:直接|继续|重新|再|现在|赶紧|就按|马上|立刻|刚才|给我|按上面|按这个|按你说的).{0,15}(?:落实|执行|写入|安排|保存|加进|加入|添加|记上|记下|写进|补上|记录|更新|录入|重试)"#) ||
            s.agendaHas(#"^(?:安排|重试|继续|就这么办|照办|执行|写入课题目标|补写上次目标)[啊呀吧呢。!！]*$"#)
    }

    /// Current session only. Never use the assistant's free text as goal
    /// content. Stop at edits, unrelated subjects, retractions and expiry.
    static func source(before history:[DeskMessage],at now:Date,calendar:Calendar,allowDiscussion:Bool=false)->DeskMessage? {
        var prior=history[...]
        for _ in 0..<4 {
            guard let answer=prior.popLast(),answer.role=="assistant",!answer.reversed,answer.proposalID==nil,
                  answer.operationID==nil,answer.previewOnly != true,answer.agendaTicket==nil,
                  let user=prior.popLast(),user.role=="user",let stamp=user.sentAt,
                  (0...1800).contains(now.timeIntervalSince(stamp)),!AssistantPrivacy.containsSecret(user.text) else{return nil}
            let line=compact(user.text)
            if line.agendaHas(blocked) {return nil}
            if isWrite(line) || (allowDiscussion && line.agendaHas(topic) && line.contains("目标")) {
                if ProjectGoalContent.extract(line,at:stamp,calendar:calendar) != nil {
                    return user
                }
            }
            if !retry(line) && !isWrite(line) {break}
        }
        return nil
    }

    static func pendingRecovery(_ history:[DeskMessage],state:PlanState,now:Date,calendar:Calendar)->LifeProject? {
        guard let last=history.last,last.role=="assistant",let stamp=last.sentAt,
              last.operationID==nil,last.proposalID==nil,last.projectGoalQuestion==nil,!last.reversed,
              (0...604800).contains(now.timeIntervalSince(stamp)),
              last.text.agendaHas("已保留原计划|还不能.{0,10}保存|无法.{0,12}写入|没有可用的课题写入|没有写入|未能保存"),
              let result=try? evaluate("直接落实",state:state,history:history,now:stamp,calendar:calendar),
              let changed=result.state.projects.first(where:{!state.projects.contains($0)}) else{return nil}
        return changed
    }

    static func evaluate(_ text:String,state:PlanState,history:[DeskMessage],now:Date,calendar:Calendar)throws->AgentOutcome? {
        if text.agendaTrim=="补写上次目标",let row=pendingRecovery(history,state:state,now:now,calendar:calendar),
           let previous=state.projects.first(where:{$0.id==row.id}),let goal=row.goal {
            return try ProjectGoalDraft(project:previous,goal:goal,assessment:"",append:false).outcome(state)
        }
        let explicit=isWrite(text)
        let retrying=retry(text)
        let selecting=history.last?.projectGoalQuestion != nil
        guard explicit || retrying || selecting else{return nil}
        let projects=ResearchJournal.projects(state)
        guard !projects.isEmpty else{return nil}
        if let pending=history.last?.projectGoalQuestion,!explicit,!retrying,
           (0...1800).contains(now.timeIntervalSince(pending.at)),!text.agendaHas(blocked) {
            let choice=compact(text).agendaTrim.agendaDrop(#"^(?:就|选|是)+"#).agendaDrop(#"(?:吧|那个|这个|课题)$"#)
            let selected:UUID?
            if let n=TaskDialogue.ordinal(choice),pending.ids.indices.contains(n) {selected=pending.ids[n]}
            else {selected=projects.first(where:{pending.ids.contains($0.id) && ProjectIntents.key($0.title)==ProjectIntents.key(choice)})?.id}
            if let selected,let row=projects.first(where:{$0.id==selected}) {
                guard let old=pending.snapshots.first(where:{$0.id==selected}),old==row else{
                    return AgentOutcome(state:state,text:"课题内容刚刚有变化，这次没有覆盖。请重新指定目标。",cards:[],localOnly:true)
                }
                return try ProjectGoalDraft(project:row,goal:pending.goal,assessment:pending.assessment,append:pending.append).outcome(state)
            }
            return nil
        }
        guard explicit || retrying else{return nil}
        let raw=compact(text)
        let prior=source(before:history,at:now,calendar:calendar,allowDiscussion:explicit)
        let own=explicit ? ProjectGoalContent.extract(raw,at:now,calendar:calendar):nil
        let reused=own==nil ? prior:nil
        let content=own ?? reused.flatMap{ProjectGoalContent.extract($0.text,at:$0.sentAt ?? now,calendar:calendar)}
        guard let content else {
            if explicit && raw.agendaHas("课题|研究目标") && raw.contains("目标") && !raw.agendaHas(#"课题(?:是|叫|为)|第[一二三四五]个课题"#) {
                return AgentOutcome(state:state,text:"还缺目标内容。可以说「把月底前完成验证写进某某课题的目标」。",cards:[],localOnly:true)
            }
            return nil
        }
        let selectionText=reused.map{compact($0.text)} ?? raw
        let named=ProjectName.find(in:raw,projects:projects) ?? ProjectName.find(in:selectionText,projects:projects)
        let contextID=history.suffix(2).last?.matches?.filter{$0.kind == .project}.onlyProject
        let choice:LifeProject?
        if let named {choice=named}
        else if let number=selectionText.agendaMatch(#"第([一二三四五六七八九十0-9]+)个?(?:研究)?课题"#).flatMap({TaskDialogue.ordinal("第"+$0[1]+"个")}),projects.indices.contains(number) {
            choice=projects[number]
        } else if selectionText.agendaHas(pronoun) && !ProjectName.hasExplicitName(selectionText) {
            let mentions=history.suffix(6).filter{$0.role=="user" && $0.text.agendaHas(topic) && $0.sentAt.map{(0...1800).contains(now.timeIntervalSince($0))}==true}
            if let last=mentions.last,history.last?.operationID==nil,let row=ProjectName.find(in:last.text,projects:projects) {
                choice=row
            } else {choice=projects.first(where:{$0.id.uuidString==contextID}) ?? (projects.count==1 ? projects.first:nil)}
        } else {choice=projects.count==1 && !ProjectName.hasExplicitName(selectionText) ? projects.first:nil}
        let append = !raw.agendaHas("替换|覆盖|改为|改成|改成了|换成|更新为|重设")
        guard let choice else {
            let options=Array(projects.prefix(12))
            return AgentOutcome(state:state,text:"目标已整理好，写入哪个课题？可以直接说序号。\n"+content.goal,cards:[],
                matches:options.map(\.projectHit),localOnly:true,
                projectGoalQuestion:ProjectGoalQuestion(at:now,goal:content.goal,assessment:content.assessment,append:append,snapshots:options))
        }
        return try ProjectGoalDraft(project:choice,goal:content.goal,assessment:content.assessment,append:append).outcome(state)
    }
}

private extension Array where Element==WorkspaceHit {
    var onlyProject:String? {count==1 ? first?.target:nil}
}

struct ProjectGoalQuestion:Codable,Equatable {
    let at:Date
    let goal:String
    let assessment:String
    let append:Bool
    let snapshots:[LifeProject]
    var ids:[UUID]{snapshots.map(\.id)}
}
