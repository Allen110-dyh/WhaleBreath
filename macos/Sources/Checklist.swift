import SwiftUI

struct TaskBuckets {
    enum Group:String,CaseIterable,Identifiable {
        case today="今天",undated="未排期",past="待核对",future="接下来",done="已完成"
        var id:Self {self}
        var symbol:String {
            switch self {
            case .today:return "sun.max"
            case .undated:return "tray"
            case .past:return "clock.badge.exclamationmark"
            case .future:return "calendar"
            case .done:return "checkmark.circle"
            }
        }
    }
    private var groups:[Group:[PlannedItem]]=[:]
    subscript(_ group:Group)->[PlannedItem] {groups[group] ?? []}
    static func occurrence(_ item:PlannedItem,on now:Date,calendar:Calendar)->Date? {
        guard let start=item.startAt,let rule=item.repeatRule else{return item.startAt}
        let day=calendar.startOfDay(for:now)
        var next=start>=day ? rule.first(onOrAfter:start,calendar:calendar):
            rule.next(after:day.addingTimeInterval(-1),anchoredTo:start,calendar:calendar)
        if let skipped=item.skippedDays {
            for _ in skipped {
                guard let date=next,skipped.contains(LocalClock.day(date,calendar)) else{break}
                next=rule.next(after:date,anchoredTo:start,calendar:calendar)
            }
        }
        return next
    }
    init(items:[PlannedItem],now:Date,calendar:Calendar) {
        let day=calendar.startOfDay(for:now)
        let end=calendar.date(byAdding:.day,value:1,to:day) ?? day
        for item in items where item.purpose==nil {
            let group:Group
            if item.isCompleted {group = .done}
            else if let start=item.startAt {
                let occursToday = !item.starts(between:day,and:end,calendar:calendar).isEmpty
                if item.repeatRule != nil {
                    let done=item.suppressOccurrence.map{calendar.isDate($0,inSameDayAs:day)}==true ||
                        item.completionHistory?[LocalClock.day(day,calendar)] != nil
                    group=occursToday ? (done ? .done:.today):.future
                } else if occursToday || (start<day && (item.endAt ?? start)>day) {
                    group = .today
                } else {group=start<day ? .past:.future}
            } else {group = .undated}
            groups[group,default:[]].append(item)
        }
        for group in Group.allCases {
            groups[group]?.sort {first,second in
                switch group {
                case .done:
                    return (first.completedAt ?? first.lastCompletion ?? .distantPast) >
                        (second.completedAt ?? second.lastCompletion ?? .distantPast)
                case .past:return (first.startAt ?? .distantPast)>(second.startAt ?? .distantPast)
                case .future:
                    return (Self.occurrence(first,on:now,calendar:calendar) ?? .distantFuture) <
                        (Self.occurrence(second,on:now,calendar:calendar) ?? .distantFuture)
                default:return DayAgenda.precedes(first,second)
                }
            }
        }
    }
}

struct Checklist:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var store:PlanStore
    @ViewState private var folded:Set<TaskBuckets.Group>=[.done]
    init(host:LifeHost) {self.host=host;store=host.planStore}

    var body:some View {
        let buckets=TaskBuckets(items:store.state.items,now:Date(),calendar:host.engine.cal)
        let sections=TaskBuckets.Group.allCases.filter{!buckets[$0].isEmpty}
        return VStack(spacing:WorkspaceLayout.gap) {
            if sections.isEmpty {
                Label(L("还没有待办。用上方输入框记下第一件事。"),systemImage:"checklist")
                    .font(.system(size:14)).lifeCard()
            }
            ForEach(sections){section in
                VStack(alignment:.leading,spacing:10) {
                    Button {
                        if !folded.insert(section).inserted {folded.remove(section)}
                    }label:{
                        CardHeading(title:section.rawValue+" · "+String(buckets[section].count),symbol:section.symbol){
                            Image(systemName:folded.contains(section) ? "chevron.down":"chevron.up")
                                .font(.system(size:12,weight:.medium)).foregroundStyle(.secondary)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if !folded.contains(section) {
                        LazyVStack(alignment:.leading,spacing:9) {
                            ForEach(buckets[section]){row in
                                Divider()
                                HStack(spacing:10) {
                                    TaskLine(host:host,row:row,shortDate:section == .today,
                                             occurrence:TaskBuckets.occurrence(row,on:Date(),calendar:host.engine.cal))
                                    if section == .undated {
                                        Button(L("排进空档")){Task{await host.placeInOpening(row.id)}}.fixedSize()
                                    }
                                }
                            }
                        }
                    }
                }.lifeCard(compact:true)
            }
        }
    }
}
