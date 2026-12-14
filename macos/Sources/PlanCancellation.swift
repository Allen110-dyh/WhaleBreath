import Foundation

/// Applies a bounded set of stable IDs as one edit. Parsing and model text
/// cannot select records inside this transaction.
enum PlanCancellation {
    struct Target {
        let id:UUID
        var scope="item"
        var day:String?
    }
    static func instruction(_ raw:String)->String? {
        func command(_ text:String)->String? {
            let lower=text.lowercased()
            let s=AgendaSpeech(lower)
            let english=lower.agendaHas(#"^(?:please\s+|(?:can|could|would) you (?:please )?|help me |i want you to )?(?:delete|remove|cancel)\b"#)
            guard (!s.readOnly || english),!s.withdrawn,
                  !lower.agendaHas(#"\b(?:do not|don't|never|what if|hypothetically|should we|should i|how to|why|explain)\b"#),
                  !(s.text.agendaHas("取消.*提醒|关掉.*提醒|关闭.*提醒|只关.*提醒|日程留着|保留日程") && !s.text.agendaHas("删除|删掉|移除")),
                  s.text.agendaHas("删除|删掉|移除|取消|撤掉|撤下|去掉|删了|delete|remove|cancel"),
                  !s.text.agendaHas("文件|文件夹|资料库|密钥|记忆|清空记录|笔记|收藏|倒数日|纪念日|通知权限") else{return nil}
            return s.text
        }
        if let result=command(raw){return result}
        // A question followed by a new, explicit imperative is a new intent.
        let clauses=raw.components(separatedBy:CharacterSet(charactersIn:",，。!?！？;；")).filter{!$0.agendaTrim.isEmpty}
        if clauses.count>1,let last=clauses.last,(AgendaSpeech(last).requested || last.lowercased().agendaHas(#"^(?:please |(?:can|could|would) you )?(?:delete|remove|cancel)\b"#)){return command(last)}
        return nil
    }
    static func plural(_ raw:String)->Bool {
        instruction(raw) != nil && raw.agendaHas("这些|那些|这几|那几|几个|几项|这批|那批|所有|全部|全都|都删|都取消|关键词|包含|相关|以及|还有|、|和")
    }
    static func allSelection(_ raw:String)->Bool {
        let s=AgendaSpeech(raw)
        guard !s.readOnly,!s.withdrawn else{return false}
        return s.text.agendaHas("^(?:这几项|那几项|这些|那些|这几个|那几个|这批|那批|所有这些|全部这些|全部|全都|都|全选)(?:全|都|是|要|的|取消|删除|删掉|一起|处理|没错|对|掉)*$")
    }
    static func preservesSchedule(_ raw:String)->Bool {
        let s=raw.lowercased()
        return s.agendaHas("日程留着|保留日程|保留安排|只关.*提醒") ||
            (s.agendaHas("取消.*提醒|关掉.*提醒|关闭.*提醒") && !s.agendaHas("删除|删掉|移除"))
    }
    static func permitsCompleted(_ raw:String)->Bool {
        let s=raw.lowercased()
        return !s.agendaHas("保留.*已完成|已完成.*(?:不删|不要|别动|保留)|(?:不要|别删|不删).*已完成") &&
            s.agendaHas(#"已完成|完成记录|(?<!未|没|不)完成的|\b(?:completed|finished)\b"#)
    }
    static func apply(_ targets:[Target],includeCompleted:Bool=false,to state:PlanState,
                      now:Date,calendar:Calendar)throws->(PlanState,[PlannedItem]) {
        guard (1...100).contains(targets.count),Set(targets.map(\.id)).count==targets.count else {
            throw DeskError("请查询后一次提交不同的事项编号，最多 100 项。")
        }
        var draft=state,affected:[PlannedItem]=[]
        let removed=Set(targets.filter{$0.scope != "occurrence"}.map(\.id))
        for target in targets {
            guard let i=draft.items.firstIndex(where:{$0.id==target.id}) else{throw DeskError("事项已经变化，请重新查询；本批未删除。")}
            let item=draft.items[i]
            guard item.purpose==nil,item.calendarEventID==nil,item.scheduling?.locked != true else {
                throw DeskError("「"+item.title+"」已锁定或属于专用提醒、系统日历；本批未删除。")
            }
            guard includeCompleted || !item.isCompleted else{throw DeskError("「"+item.title+"」已完成，请明确是否也要删除完成记录；本批未删除。")}
            guard ["item","occurrence","series"].contains(target.scope) else{throw DeskError("请选择删除单项、某次重复或整个系列。")}
            if target.scope=="occurrence" {
                guard item.repeatRule != nil,let key=target.day,
                      key.agendaHas("^\\d{4}-\\d{2}-\\d{2}$"),
                      let day=PlanClock.date(key+" 00:00",calendar:calendar),
                      LocalClock.day(day,calendar)==key,
                      let end=calendar.date(byAdding:.day,value:1,to:day),
                      !item.starts(between:day,and:end,calendar:calendar).isEmpty else {
                    throw DeskError("这一天没有该重复安排，请重新查询；本批未删除。")
                }
                if !includeCompleted && (item.completionHistory?[key] != nil || item.lastCompletion.map{calendar.isDate($0,inSameDayAs:day)}==true) {
                    throw DeskError("这次安排已完成，请明确是否删除完成记录；本批未删除。")
                }
                draft.items[i].skippedDays=(item.skippedDays ?? []).union([key])
                if let delayed=item.snoozedOccurrence,calendar.isDate(delayed,inSameDayAs:day){draft.items[i].snoozedUntil=nil}
            } else {
                guard target.day==nil,item.repeatRule==nil ? target.scope=="item":target.scope=="series" else{
                    throw DeskError("重复日程需要指定取消哪一天，或明确删除整个系列；本批未删除。")
                }
                guard !state.items.contains(where:{!$0.isCompleted && !removed.contains($0.id) && $0.scheduling?.dependsOn==item.id}) else{
                    throw DeskError("还有未选中的后续任务依赖「"+item.title+"」，本批未删除。")
                }
                draft.items.remove(at:i)
            }
            affected.append(item)
        }
        return (draft,affected)
    }
    static func receipt(_ targets:[Target],items:[PlannedItem])->String {
        let names=items.map{"「"+$0.title+"」"}.joined(separator:"、")
        return (targets.allSatisfy{$0.scope=="occurrence"} ? "已取消 "+String(items.count)+" 次安排：" : "已删除 "+String(items.count)+" 项：")+names+"。"
    }
}
