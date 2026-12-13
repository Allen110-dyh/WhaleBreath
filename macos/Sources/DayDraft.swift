import SwiftUI

/// A read-only projection of available time. Nothing is scheduled or announced
/// until the user accepts the dates, then the whole change has one undo entry.
struct DayDraft:Equatable {
    let day:Date
    let label:String
    let items:[PlannedItem]
    let calendarIncluded:Bool

    static func make(state:PlanState,context:PlannerContext,at now:Date,calendar:Calendar)->Self? {
        guard state.items.contains(where:{$0.kind == .task && $0.startAt==nil && ReminderTiming.isEditable($0)}) else{return nil}
        let today=calendar.startOfDay(for:now)
        let tomorrow=calendar.date(byAdding:.day,value:1,to:today)!
        let dialogue=TaskDialogue(state:state,context:context,history:[],now:now,calendar:calendar)
        for date in calendar.component(.hour,from:now)>=18 ? [tomorrow]:[today,tomorrow] {
            let agenda=DayAgenda(on:date,state:state,context:context,calendar:calendar)
            let rows=dialogue.propose(agenda,automatic:true).cards
            if !rows.isEmpty {
                let covered=context.calendarRange.map{$0.start<=date && $0.end>=agenda.end} ?? false
                return Self(day:date,label:date==today ? "今天":"明天",items:rows,calendarIncluded:covered)
            }
        }
        return nil
    }

    func apply(to state:inout PlanState,context:PlannerContext,at now:Date,calendar:Calendar)throws {
        guard state.autonomy.executionMode != .adviseOnly else{throw DeskError("纯顾问模式只提供建议。")}
        guard Self.make(state:state,context:context,at:now,calendar:calendar)==self else{
            throw DeskError("可用时间已变化，预排已重新计算，请看最新时段。")
        }
        var next=state
        for proposal in items {
            guard let a=proposal.startAt,let b=proposal.endAt,b>a,a>=now,
                  let index=next.items.firstIndex(where:{$0.id==proposal.id && $0.startAt==nil && ReminderTiming.isEditable($0)}) else {
                throw DeskError("有待办刚刚变化，整批保留原样。")
            }
            // Retain the task's own reminder preference, links and checklist.
            next.items[index].startAt=a;next.items[index].endAt=b
            next.items[index].isAllDay=false
        }
        state=next
    }
}

extension LifeHost {
    func dayDraft(at now:Date)->DayDraft? {
        guard life.suggestDayPlan != false else{return nil}
        guard let draft=DayDraft.make(state:planStore.state,context:plannerContext,at:now,calendar:engine.cal) else{return nil}
        let declined=Set(planStore.automaticRuns.filter{($0.undoneAt ?? .distantPast)>now.addingTimeInterval(-86400)}.flatMap{$0.changes.map(\.id)})
        return draft.items.contains(where:{declined.contains($0.id)}) ? nil:draft
    }
}

struct DayDraftView:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    let draft:DayDraft
    @ViewState private var saving=false
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:6){
                Label(draft.label+"预排",systemImage:"calendar.badge.clock")
                    .font(.system(size:14,weight:.semibold)).foregroundStyle(.tint)
                Spacer(minLength:0)
                if host.planStore.state.autonomy.executionMode != .adviseOnly {
                    Button(L("一键排入")){
                        guard !saving else{return}
                        saving=true
                        Task {await host.acceptDayDraft(draft);saving=false}
                    }.buttonStyle(WhaleCapsuleButtonStyle(prominent:true)).disabled(saving)
                        .accessibilityIdentifier("today.acceptDraft")
                }
            }
            ForEach(draft.items){row in
                if let start=row.startAt,let end=row.endAt {
                    Button {
                        if let original=host.plans.first(where:{$0.id==row.id}) {host.modal = .task(original)}
                    }label:{
                        HStack(spacing:9) {
                            Text(UsageFormat.time(start,host.engine.cal)+"–"+UsageFormat.time(end,host.engine.cal))
                                .monospacedDigit().font(.system(size:13,weight:.medium)).foregroundStyle(.secondary)
                            Text(row.title).font(.system(size:14,weight:.medium)).lineLimit(1)
                            Spacer(minLength:0)
                            if row.starred || row.priority==1 {Image(systemName:"star.fill").font(.caption).foregroundStyle(.orange)}
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help(L("编辑原待办 · "+row.title))
                }
            }
            Text(L(host.canPlanAutomatically ? "小鲸会根据最新空档自动安排，也可提前采用。" :
                 draft.calendarIncluded ? "已避开固定安排和已同步的日历。":"根据已知日程预排，采用后生效。"))
                .font(.system(size:12)).foregroundStyle(.secondary)
        }.padding(11).background(Color.accentColor.opacity(0.065),in:RoundedRectangle(cornerRadius:12))
    }
}
