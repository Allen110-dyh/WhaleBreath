import Foundation

struct ScheduledPlanReminder: Identifiable, Equatable {
    enum Phase: String { case start, endWarning, postponed }
    let occurrence: Date
    let fireAt: Date
    let phase: Phase
    let item: PlannedItem
    let spokenPrompt: String
    var id: String { "\(item.id.uuidString)|\(phase.rawValue)|\(Int(fireAt.timeIntervalSince1970.rounded()))" }
}

struct ScheduleReminderScheduler {
    let calendar: Calendar
    let grace: TimeInterval = 15 * 60

    private func warningText(_ item:PlannedItem,minutes:Int)->String {
        item.domain == .joy ? "这一段娱乐还有\(minutes)分钟。可以挑个舒服的停顿，准备接下一件事。" :
            "「\(item.title)」还有\(minutes)分钟。留一点时间收尾。"
    }

    private func origin(_ item:PlannedItem,start:Date,snooze:Date,offset:TimeInterval)->Date {
        if let stored=item.snoozedOccurrence {return stored}
        guard item.repeatRule != nil else{return start}
        // Older archives only recorded when the ten-minute delay expires.
        let reference=snooze.addingTimeInterval(-600-offset)
        let lower=calendar.date(byAdding:.day,value:-1,to:reference) ?? reference
        return item.starts(between:lower,and:reference.addingTimeInterval(1),calendar:calendar).last ?? start
    }

    func upcoming(_ items: [PlannedItem], from lower: Date, through upper: Date) -> [ScheduledPlanReminder] {
        guard upper >= lower else { return [] }
        return items.flatMap { item -> [ScheduledPlanReminder] in
            guard item.reminder.isEnabled, !item.isCompleted, !item.isAllDay, let start = item.startAt else { return [] }
            let offset = TimeInterval(item.reminder.triggerOffsetMinutes) * 60
            var rows:[ScheduledPlanReminder]=[]
            let snooze=item.snoozedUntil.flatMap{$0 >= lower ? $0:nil}
            let delayed=snooze.map{origin(item,start:start,snooze:$0,offset:offset)}
            if let snooze,let delayed,snooze<=upper,!item.done(on:delayed,calendar:calendar),
               item.skippedDays?.contains(LocalClock.day(delayed,calendar)) != true {
                rows.append(ScheduledPlanReminder(occurrence:delayed,fireAt:snooze,phase:.postponed,item:item,
                                                  spokenPrompt:item.spoken(at:delayed,calendar:calendar)))
            }
            let warning = item.reminder.endWarningMinutes
            let endDelta = warning.map { item.duration - Double($0) * 60 }
            let first = lower.addingTimeInterval(-max(offset, endDelta ?? offset))
            let last = upper.addingTimeInterval(-min(offset, endDelta ?? offset) + 1)
            for occurrence in item.starts(between:first,and:last,calendar:calendar) {
                guard !item.done(on:occurrence,calendar:calendar) else{continue}
                // A migrated single task can have a notification marker without being complete.
                if item.repeatRule==nil,let stamp=item.suppressOccurrence,calendar.isDate(stamp,inSameDayAs:occurrence) {continue}
                let hold=delayed == occurrence ? snooze:nil
                let due = occurrence.addingTimeInterval(offset)
                if due >= lower && due <= upper && due > (hold ?? .distantPast) {
                    rows.append(ScheduledPlanReminder(occurrence: occurrence, fireAt: due, phase: .start, item: item,
                                                      spokenPrompt: item.spoken(at: occurrence, calendar: calendar)))
                }
                if let endDelta, let warning, endDelta > 0 {
                    let transition = occurrence.addingTimeInterval(endDelta)
                    if transition >= lower && transition <= upper && transition > (hold ?? .distantPast) {
                        let text=warningText(item,minutes:warning)
                        rows.append(ScheduledPlanReminder(occurrence: occurrence, fireAt: transition, phase: .endWarning,
                                                          item: item, spokenPrompt: text))
                    }
                }
            }
            return rows
        }.sorted { ($0.fireAt, $0.id) < ($1.fireAt, $1.id) }
    }

    func due(_ items: [PlannedItem], at now: Date, delivered: [String: Date]) -> [ScheduledPlanReminder] {
        upcoming(items, from:now.addingTimeInterval(-grace), through:now).compactMap { event in
            guard delivered[event.id]==nil else{return nil}
            guard event.phase == .endWarning else{return event}
            let remaining=event.occurrence.addingTimeInterval(event.item.duration).timeIntervalSince(now)
            guard remaining>0 else{return nil}
            return ScheduledPlanReminder(occurrence:event.occurrence,fireAt:event.fireAt,phase:event.phase,item:event.item,
                spokenPrompt:warningText(event.item,minutes:Int(ceil(remaining/60))))
        }
    }

    func protectedJoy(at now: Date, items: [PlannedItem]) -> Bool {
        items.contains { item in
            guard item.domain == .joy, !item.isCompleted, item.duration > 0 else { return false }
            return item.starts(between: now.addingTimeInterval(-item.duration), and: now.addingTimeInterval(1), calendar: calendar).contains {
                $0 <= now && now < $0.addingTimeInterval(item.duration) && !item.done(on:$0,calendar:calendar)
            }
        }
    }
}
