import Foundation

/// A protection clause for one item must not suppress an unrelated explicit
/// instruction. The model resolves targets; stable, named records stay guarded.
enum AgentRequestScope {
    static func clauses(_ raw:String)->[String] {
        raw.components(separatedBy:CharacterSet(charactersIn:",，。;；")).map{$0.agendaTrim}.filter{!$0.isEmpty}
    }
    static func hasScopedChange(_ raw:String)->Bool {
        guard !raw.agendaHas("只(?:是)?(?:讨论|问问|举例|咨询)|仅(?:讨论|举例|咨询)|只给建议|不要执行|先别执行|先不执行|不要实际操作|不做任何修改") else{return false}
        let parts=clauses(raw)
        guard parts.count>1,parts.contains(where:{$0.agendaHas("别动|不要动|不动|别改|不要改|不修改|不要修改|别删|不要删|不删除|保留")}) else{return false}
        return parts.contains{line in
            let speech=AgendaSpeech(line)
            return !speech.readOnly && !speech.withdrawn &&
                line.agendaHas("帮我|请|把|将|安排|提醒我|新增|添加|创建|删除|取消|改到|改成|修改|调到|关闭|打开|换成")
        }
    }
    static func validate(_ raw:String,before:PlanState,after:PlanState)throws {
        for clause in clauses(raw) {
            guard clause.agendaHas("别动|不要动|不动|别改|不要改|不修改|不要修改|别删|不要删|不删除|保留") else{continue}
            let named=before.items.filter{!$0.title.isEmpty && clause.contains($0.title)}
            for item in named {
                guard let current=after.items.first(where:{$0.id==item.id}) else{throw DeskError("本轮要求保留「"+item.title+"」，整批未修改。")}
                if clause.agendaHas("别删|不要删|不删除|保留"){continue}
                if clause.agendaHas("时间|日期|时长|排期|时段") {
                    guard current.startAt==item.startAt,current.endAt==item.endAt,current.repeatRule==item.repeatRule else{throw DeskError("「"+item.title+"」的时间需要保留，整批未修改。")}
                } else if current != item {throw DeskError("本轮要求不动「"+item.title+"」，整批未修改。")}
            }
        }
    }
}
