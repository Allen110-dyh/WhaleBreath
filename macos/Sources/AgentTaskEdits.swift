import Foundation

enum AgentTaskEdits {
    static func apply(_ changes:[[String:Any]],to state:PlanState,now:Date,calendar:Calendar)throws->(PlanState,[PlannedItem]) {
        guard (1...64).contains(changes.count) else{throw DeskError("请给出 1 至 64 项具体修改。")}
        var draft=state,affected:[PlannedItem]=[],seen=Set<UUID>()
        for change in changes {
            guard let raw=change["id"] as? String,let id=UUID(uuidString:raw),seen.insert(id).inserted,
                  let index=draft.items.firstIndex(where:{$0.id==id}) else{throw DeskError("事项编号已变化或重复，请重新查询；整批未修改。")}
            let original=draft.items[index]
            guard original.purpose==nil,original.calendarEventID==nil else{throw DeskError("这项是系统日历或专用提醒，请使用对应入口。")}
            let scope=change["scope"] as? String ?? "item"
            let patchKeys=["title","notes","priority","minutes","project_id","starred","repeat_rule","reminder_enabled","voice_enabled","trigger_offset_minutes","end_warning_minutes","chime_style","popup_level","spoken_prompt","step_completion"]
            guard change["detach_project"] as? Bool==true || patchKeys.contains(where:{change[$0] != nil && !(change[$0] is NSNull)}) else{throw DeskError("请指出实际要修改的字段。")}
            guard ["item","occurrence","series"].contains(scope) else{throw DeskError("请明确改这一次还是整个系列。")}
            var item=original
            var separate=false,occurrence:Date?
            if original.repeatRule != nil {
                if scope=="occurrence" {
                    guard let day=change["occurrence_day"] as? String,day.agendaHas(#"^\d{4}-\d{2}-\d{2}$"#),
                          let lower=PlanClock.date(day+" 00:00",calendar:calendar),LocalClock.day(lower,calendar)==day,
                          let upper=calendar.date(byAdding:.day,value:1,to:lower),
                          let stamp=original.starts(between:lower,and:upper,calendar:calendar).first,
                          original.completionHistory?[day]==nil else{throw DeskError("没有找到未完成的这次重复安排；整批未修改。")}
                    occurrence=stamp;separate=true
                    item.id=UUID();item.startAt=stamp
                    item.endAt=original.endAt==nil ? nil:stamp.addingTimeInterval(original.duration)
                    item.repeatRule=nil;item.skippedDays=nil;item.completionHistory=nil;item.lastCompletion=nil
                    item.snoozedUntil=nil;item.suppressOccurrence=nil
                } else if scope != "series" {throw DeskError("重复日程请指定某一天或整个系列。")}
            } else if scope != "item" || change["occurrence_day"] is String {throw DeskError("这项不是重复安排。")}
            let baseline=item
            let timing=change["minutes"] is Int || change["repeat_rule"] is String
            if timing && (original.scheduling?.locked==true || original.isCompleted){throw DeskError("已完成或固定事项的时间保持不变。")}
            if let title=change["title"] as? String{item.title=try PlanClock.text(title,limit:160)}
            if let notes=change["notes"] as? String{
                guard notes.count<=4000,!AssistantPrivacy.containsSecret(notes) else{throw DeskError("备注过长或含有敏感字段。")}
                item.notes=notes
            }
            if let priority=change["priority"] as? Int{
                guard (1...3).contains(priority) else{throw DeskError("优先级为 1 至 3。")}
                item.priority=priority
            }
            if let minutes=change["minutes"] as? Int {
                guard (1...1440).contains(minutes),let start=item.startAt,!item.isAllDay else{throw DeskError("先确定开始时间，再设置 1 至 1440 分钟的时长。")}
                let end=start.addingTimeInterval(Double(minutes*60))
                if let due=item.scheduling?.deadline,end>due{throw DeskError("新时长超过截止时间；整批未修改。")}
                if draft.items.contains(where:{!$0.isCompleted && $0.scheduling?.dependsOn==original.id && ($0.startAt ?? .distantFuture)<end}){throw DeskError("新时长会占用后续依赖事项；整批未修改。")}
                item.endAt=end
            }
            if change["detach_project"] as? Bool==true {
                guard !(change["project_id"] is String) else{throw DeskError("不能同时移除和更换所属课题。")}
                item.projectID=nil
            } else if let raw=change["project_id"] as? String{
                guard let project=UUID(uuidString:raw),draft.projects.contains(where:{$0.id==project && !$0.isArchived}) else{throw DeskError("请选择已有的有效课题。")}
                item.projectID=project
            }
            if let starred=change["starred"] as? Bool{item.starred=starred}
            if let raw=change["repeat_rule"] as? String {
                guard !separate,item.startAt != nil else{throw DeskError("修改长期重复前先确定开始时间，某次例外不能另设长期规则。")}
                if raw=="none" {item.repeatRule=nil}
                else {
                    let days=change["repeat_weekdays"] as? [Int] ?? []
                    guard let pattern=RepeatRule.Pattern(rawValue:raw),pattern != .custom || (!days.isEmpty && days.allSatisfy{(1...7).contains($0)}) else{throw DeskError("请选择有效重复方式及星期。")}
                    item.repeatRule=RepeatRule(pattern:pattern,weekdays:Set(days))
                }
            }
            item.refreshReminder(after:original,calendar:calendar)
            let reminderFields=["reminder_enabled","voice_enabled","trigger_offset_minutes","end_warning_minutes","chime_style","popup_level","spoken_prompt"]
            if reminderFields.contains(where:{change[$0] != nil && !(change[$0] is NSNull)}) {
                let enabled=change["reminder_enabled"] as? Bool ?? item.reminder.isEnabled
                guard !enabled || (item.startAt != nil && !item.isAllDay && !item.isCompleted) else{throw DeskError("请给未完成的定时事项设置提醒。")}
                if let enabled=change["reminder_enabled"] as? Bool{item.reminder.isEnabled=enabled}
                if let voice=change["voice_enabled"] as? Bool{item.reminder.voiceEnabled=voice}
                if let offset=change["trigger_offset_minutes"] as? Int{
                    guard (-1440...60).contains(offset) else{throw DeskError("提前提醒不能超过一天。")}
                    item.reminder.triggerOffsetMinutes=offset
                }
                if let warning=change["end_warning_minutes"] as? Int{
                    guard warning == -1 || (1...240).contains(warning) else{throw DeskError("结束预警为 1 至 240 分钟，关闭用 -1。")}
                    item.reminder.endWarningMinutes=warning == -1 ? nil:warning
                }
                if let chime=change["chime_style"] as? String{
                    guard ["none","gentle_chime"].contains(chime) else{throw DeskError("请选择静音或柔和提示音。")}
                    item.reminder.chimeStyle=chime
                }
                if let level=change["popup_level"] as? Int{
                    guard [1,2].contains(level) else{throw DeskError("提醒窗口级别为 1 或 2。")}
                    item.reminder.popupLevel=level
                }
                if let prompt=change["spoken_prompt"] as? String {
                    item.reminder.spokenPrompt=prompt.isEmpty ? nil:try PlanClock.text(prompt,limit:220)
                }
            }
            if let steps=change["step_completion"] as? [[String:Any]] {
                guard steps.count<=32 else{throw DeskError("请分批更新子步骤。")}
                var stepIDs=Set<UUID>()
                for step in steps {
                    guard let raw=step["id"] as? String,let id=UUID(uuidString:raw),stepIDs.insert(id).inserted,
                          let i=item.subtasks.firstIndex(where:{$0.id==id}),let done=step["completed"] as? Bool else{
                        throw DeskError("子步骤已经变化，请重新查询；整批未修改。")
                    }
                    item.subtasks[i].isCompleted=done;item.subtasks[i].completedAt=done ? now:nil
                }
            }
            guard !AssistantPrivacy.containsSecret(item.title) else{throw DeskError("事项名称不能含有密钥。")}
            if item==baseline {continue}
            if separate,let stamp=occurrence {
                draft.items[index].skippedDays=(original.skippedDays ?? []).union([LocalClock.day(stamp,calendar)])
                draft.items.append(item);affected.append(item)
            } else if item != original {draft.items[index]=item;affected.append(item)}
        }
        return (draft,affected)
    }
    static func receipt(before:PlanState,after:PlanState,cards:[PlannedItem],calendar:Calendar,language:String="zh")->String? {
        let changed=after.items.filter{row in !before.items.contains(row)}
        guard !changed.isEmpty else{return nil}
        return changed.prefix(8).map{row in
            let old=before.items.first{$0.id==row.id}
            let time=row.startAt.map{PlanClock.stamp($0,calendar:calendar)} ?? "未排期"
            if old==nil{return (language=="en" ? "Added “":"已添加「")+row.title+(language=="en" ? "” · ":"」 · ")+time}
            if language=="en"{return "Updated “"+row.title+"” · "+time}
            if old!.isCompleted != row.isCompleted{return "「"+row.title+"」"+(row.isCompleted ? "已完成。":"已恢复待办。")}
            if old!.startAt != row.startAt || old!.endAt != row.endAt{return "「"+row.title+"」已调整 · "+time}
            if old!.reminder.isEnabled != row.reminder.isEnabled{return "「"+row.title+"」的提醒"+(row.reminder.isEnabled ? "已开启。":"已关闭，日程保留。")}
            return "「"+row.title+"」已更新。"
        }.joined(separator:"\n")+(changed.count>8 ? "\n另有 "+String(changed.count-8)+" 项已处理。":"")
    }
}
