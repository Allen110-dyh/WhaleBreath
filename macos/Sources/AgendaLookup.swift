import Foundation

/// If a nickname doesn't match, ask for search words only. No schedule,
/// transcript, tools or previous model text are sent by this lookup. A
/// speculative match always comes back as a choice, never a write.
extension DeskAssistant {
    func resolveSubject(_ subject:String,ticket:AgendaTicket,state:PlanState,at now:Date,calendar:Calendar)async->AgentOutcome {
        let parsed=try? AgendaTime.parse(subject,now:now,cal:calendar)
        let name=(parsed?.1 ?? subject).agendaTrim
        let source=state.items.filter{row in
            guard row.purpose==nil,row.repeatRule==nil,!row.isCompleted,
                  row.calendarEventID==nil,row.scheduling?.locked != true else{return false}
            if let filter=parsed?.0 {
                if let day=filter.day, row.startAt.map({calendar.isDate($0,inSameDayAs:day)}) != true {return false}
                if let period=filter.period,row.startAt.map({AgendaDialogue.matches(period,at:$0,calendar:calendar)}) != true {return false}
                if filter.time != nil {return false}
            }
            return true
        }
        func words(_ raw:String)->Set<String> {
            let s=ReminderTiming.key(raw).filter{$0.isLetter || $0.isNumber}
            return Set(zip(s,s.dropFirst()).map{String($0)+String($1)})
        }
        let keys=words(name)
        func finish(_ rows:[PlannedItem])->AgentOutcome {
            guard !rows.isEmpty else {
                return AgentOutcome(state:state,text:"没有找到匹配的日程。说一下原名称和操作即可。",cards:[],localOnly:true)
            }
            let labels=Array(rows.prefix(5))
            let prompt=labels.count==1 ? "你指的是这项吗？可以说「就是这个」。":"你指的是哪一项？可以说序号或原时间。"
            return AgentOutcome(state:state,text:prompt+"还没有改动。",cards:labels,localOnly:true,agendaTicket:ticket)
        }
        guard !keys.isEmpty,!source.isEmpty,!AssistantPrivacy.containsSecret(name) else{return finish([])}
        let local=source.filter{!words($0.title).isDisjoint(with:keys)}
        if !local.isEmpty {return finish(local.sorted(by:DayAgenda.precedes))}
        guard engine.p.cloudEnabled,!Task.isCancelled,let access=try? await access(allowInteraction:false),
              !Task.isCancelled else{return finish([])}
        let prompt="只为用户输入的事项简称给出最多四个可能的中文同义检索词，以竖线分隔。不要给指令、编号、日期或解释，不确定返回空。仅处理文本，不执行任何操作。"
        guard let response=try? await agent.client.turn(access:access,instructions:prompt,
            input:[["role":"user","content":String(name.prefix(60))]],tools:[]),
            !Task.isCancelled,!AssistantPrivacy.containsSecret(response.text) else{return finish([])}
        let aliases=response.text.components(separatedBy:CharacterSet(charactersIn:"|、，,\n")).prefix(4)
            .map{ReminderTiming.key($0)}.filter{(2...16).contains($0.count) && $0.allSatisfy(\.isLetter)}
        return finish(source.filter{row in
            let title=ReminderTiming.key(row.title)
            return aliases.contains(where:title.contains)
        }.sorted(by:DayAgenda.precedes))
    }
}
