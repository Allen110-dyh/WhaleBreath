import Foundation

struct PlannerContext {
    var controls:ButlerProfile?
    var calendarItems:[CalendarItem] = []
    var reminders:[CalendarItem] = []
    var notes:[LifeNote] = []
    var stories:[StoredStory] = []
    var calendarRange:DateInterval?
    var workStart="09:30"
    var sleep="23:45"
    var shareSummary=false
    var focusMinutes=0
    var deskMinutes=0
    var activeInputMinutes:Int?
    var breaks=0
    var habitCounts:[String:Int]=[:]
    var attention:AttentionSnapshot?
    var priorAutoMinutes=0
    var localNudges=0
    var appStatus:[String:String]=[:]
    var localPattern=UsagePattern()
    var localUsageReview:String?
    var uiLanguage="zh"

    func namedCalendar(_ query:String,on day:Date?=nil,calendar:Calendar)->[(name:String,event:CalendarItem,after:Bool)] {
        let relations=["结束之后","结束以后","结束后","之后","以后","散会后","后","开始之前","开始前","之前","以前","前"]
        var result:[(String,CalendarItem,Bool)]=[],seen=Set<String>()
        for item in calendarItems {
            guard let start=item.start,day.map({calendar.isDate(start,inSameDayAs:$0)}) ?? true,!item.title.isEmpty else{continue}
            // Only echo a phrase the user actually supplied. Other calendar titles stay local.
            let names=[item.title]+["课题组会","组会","答辩","讲座","面试","课程","会议","汇报","开题","例会","seminar","meeting"]
            for name in names where name.count>=2 && item.title.localizedCaseInsensitiveContains(name) {
                guard let suffix=relations.first(where:{query.localizedCaseInsensitiveContains(name+$0)}) else{continue}
                if seen.insert(item.id+"|"+String(Int(start.timeIntervalSince1970))).inserted {
                    result.append((name,item,suffix.contains("后")))
                }
                break
            }
        }
        return result
    }
}

enum OpeningPlanner {
    static func estimate(_ row:PlannedItem,context:PlannerContext)->Int {
        if [.research,.horizon].contains(row.domain),let topic=UsagePattern.topic(row.title),
           let learned=context.localPattern.minutesByTask[topic] {return learned}
        return row.references?.isEmpty==false ? 30:row.domain.defaultMinutes(for:row.title)
    }
    static func bestSlot(_ row:PlannedItem,minutes:Int,agenda:DayAgenda,after now:Date,
                         state:PlanState,context:PlannerContext,spaceAroundEvents:Bool=false)->DateInterval? {
        if [.research,.horizon].contains(row.domain),let hour=context.localPattern.hour,
           let from=agenda.calendar.date(bySettingHour:hour,minute:0,second:0,of:agenda.day),
           let preferred=agenda.openings(minutes:minutes,after:max(now,from),state:state,context:context,domain:row.domain,spaceAroundEvents:spaceAroundEvents)
                .first(where:{$0.end<=from.addingTimeInterval(7200)}) {return preferred}
        return agenda.openings(minutes:minutes,after:max(now,agenda.day),state:state,context:context,domain:row.domain,spaceAroundEvents:spaceAroundEvents).first
    }
    static func place(_ id:UUID,from firstDay:Date,at now:Date,calendar:Calendar,context:PlannerContext,
                      includeFollowingDay:Bool,state:inout PlanState)throws -> PlannedItem {
        guard let i=state.items.firstIndex(where:{$0.id==id && !$0.isCompleted && $0.startAt==nil}) else {
            throw DeskError("这项待办已变更，请查看最新计划。")
        }
        let row=state.items[i]
        let minutes=estimate(row,context:context)
        for n in 0...(includeFollowingDay ? 1:0) {
            guard let day=calendar.date(byAdding:.day,value:n,to:calendar.startOfDay(for:firstDay)) else{continue}
            let agenda=DayAgenda(on:day,state:state,context:context,calendar:calendar)
            if let slot=bestSlot(row,minutes:minutes,agenda:agenda,after:now,state:state,context:context) {
                state.items[i].startAt=slot.start;state.items[i].endAt=slot.end
                state.items[i].reminder.isEnabled=true
                state.items[i].reminder.spokenPrompt=nil;state.items[i].snoozedUntil=nil
                return state.items[i]
            }
        }
        throw DeskError("作息范围内没有连续 "+String(minutes)+" 分钟的空档。事项仍在未排期清单。")
    }
}

struct AgendaEntry:Identifiable {
    let id:String
    let title:String
    let start:Date
    let end:Date
    let allDay:Bool
    let blocksTime:Bool
    var task:PlannedItem?
}

struct DayAgenda {
    let entries:[AgendaEntry]
    let pool:[PlannedItem]
    let day:Date
    let end:Date
    let calendar:Calendar

    init(on date:Date,state:PlanState,context:PlannerContext,calendar:Calendar) {
        self.calendar=calendar
        let day=calendar.startOfDay(for:date)
        let end=calendar.date(byAdding:.day,value:1,to:day) ?? day.addingTimeInterval(86400)
        self.day=day;self.end=end
        pool=state.items.filter{$0.startAt==nil && !$0.isCompleted && $0.purpose==nil}
            .sorted(by:Self.precedes)
        var rows:[AgendaEntry]=[],aliases=Set<String>(),fingerprints=Set<String>()
        let placements=PlanningCalendar(calendar:calendar).items(on:day,in:state.items)
        for placement in placements {
            let item=placement.item
            guard item.purpose==nil || item.purpose == .focusEnd,
                  item.suppressOccurrence.map({!calendar.isDate($0,inSameDayAs:placement.start)}) ?? true else{continue}
            // A focus-end reminder marks the end of an interval, not a second task.
            if item.purpose == .focusEnd,let began=item.timerBeganAt,let finish=item.startAt,finish>began {
                rows.append(AgendaEntry(id:item.id.uuidString,title:"专注",start:began,end:finish,allDay:false,blocksTime:true))
                continue
            }
            let start=placement.start
            let finish=item.isAllDay ? max(placement.end,end):placement.end
            let entry=AgendaEntry(id:placement.id,title:item.title,start:start,end:finish,allDay:item.isAllDay,
                                  blocksTime:!item.isAllDay || item.kind == .event,task:item)
            rows.append(entry)
            if let linked=item.calendarEventID {aliases.insert(linked)}
            fingerprints.insert(Self.fingerprint(item.title,start))
        }
        for item in context.calendarItems where item.overlaps(day,end) {
            guard let start=item.start,!aliases.contains(item.id),
                  fingerprints.insert(Self.fingerprint(item.title,start)).inserted else{continue}
            rows.append(AgendaEntry(id:"calendar|"+item.id+"|"+String(Int(start.timeIntervalSince1970)),title:item.title,
                                    start:start,end:item.end ?? (item.allDay ? end:start.addingTimeInterval(1800)),
                                    allDay:item.allDay,blocksTime:true))
        }
        for item in context.reminders {
            guard let start=item.start,calendar.isDate(start,inSameDayAs:day),
                  fingerprints.insert(Self.fingerprint(item.title,start)).inserted else{continue}
            rows.append(AgendaEntry(id:"reminder|"+item.id,title:item.title,start:start,end:start,
                                    allDay:item.allDay,blocksTime:false))
        }
        entries=rows.sorted{($0.start,$0.title,$0.id)<($1.start,$1.title,$1.id)}
    }

    private static func fingerprint(_ title:String,_ start:Date)->String {
        title.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()+"|"+String(Int(start.timeIntervalSince1970/60))
    }
    static func precedes(_ a:PlannedItem,_ b:PlannedItem)->Bool {
        (a.starred ? 0:1,a.priority,a.startAt ?? .distantFuture,a.title,a.id.uuidString) <
            (b.starred ? 0:1,b.priority,b.startAt ?? .distantFuture,b.title,b.id.uuidString)
    }
    func next(at now:Date)->AgendaEntry? {
        entries.first{ !$0.allDay && (($0.end>now && $0.start<=now) || $0.start>=now) }
    }
    func priority(excluding: Set<UUID> = [])->PlannedItem? {
        let timed=entries.compactMap(\.task).filter{$0.kind == .task && !excluding.contains($0.id)}.sorted(by:Self.precedes)
        return timed.first ?? pool.first{($0.starred || $0.priority==1) && !excluding.contains($0.id)}
    }
    func conflict(after lower:Date)->(AgendaEntry,AgendaEntry)? {
        let timed=entries.filter{!$0.allDay && $0.blocksTime && $0.end>lower}
        var latest:AgendaEntry?
        for row in timed {
            if let prior=latest,prior.end>row.start {return (prior,row)}
            latest=row
        }
        return nil
    }
    func openings(minutes:Int,after moment:Date,state:PlanState,context:PlannerContext,domain:LifeDomain,spaceAroundEvents:Bool=false) -> [DateInterval] {
        guard (5...480).contains(minutes) else{return []}
        func at(_ minute:Int)->Date {
            calendar.date(bySettingHour:minute/60,minute:minute%60,second:0,of:day) ?? day
        }
        let work=LocalClock.minutes(context.workStart) ?? 570, bedtime=LocalClock.minutes(context.sleep) ?? 1425
        let stop=bedtime<=work ? end:at(bedtime)
        var cursor=max(moment,at(work))
        cursor=AgentPlanning.honorBoundary(cursor,domain:domain,state:state,calendar:calendar)
        let duration=Double(minutes*60)
        var gaps:[DateInterval]=[]
        func append(_ boundary:Date) {
            let rounded=Date(timeIntervalSince1970:ceil(cursor.timeIntervalSince1970/300)*300)
            if rounded.addingTimeInterval(duration)<=boundary {
                gaps.append(DateInterval(start:rounded,duration:duration))
            }
        }
        for entry in entries where entry.blocksTime && entry.start<stop {
            let after=spaceAroundEvents ? (entry.end.timeIntervalSince(entry.start)>=3000 ? 600.0:300.0):0
            let before=spaceAroundEvents ? (minutes>=50 ? 600.0:300.0):0
            guard entry.end.addingTimeInterval(after)>cursor else{continue}
            append(min(entry.start.addingTimeInterval(-before),stop))
            cursor=max(cursor,entry.end.addingTimeInterval(after))
            if cursor>=stop || gaps.count==3 {return gaps}
        }
        append(stop)
        return gaps
    }
    func time(_ date:Date)->String {String(PlanClock.stamp(date,calendar:calendar).suffix(5))}
}

enum HabitLedger {
    static let labels=["water":"喝水","eye":"远眺","stretch":"拉伸","smile":"微笑","move":"起身活动",
                       "skinAM":"晨间护肤","skinPM":"晚间护肤","meds":"服药或补剂","sleep":"睡眠目标"]
    static func key(_ title:String)->String? {
        if let match=labels.first(where:{$0.value==title}) {return match.key}
        let groups=[("water",["喝水","补水","喝了一杯","喝了水"]),("eye",["远眺","远望"]),
                    ("stretch",["拉伸","伸展"]),("smile",["微笑"]),("move",["散步","走路","起身活动","健身","跑步","步行"])]
        return groups.first{ pair in pair.1.contains{title.contains($0)} }?.0
    }
    @discardableResult
    static func record(title:String,key:String?,domain:LifeDomain,minutes:Int?,at date:Date,in state:inout PlanState)throws->Bool {
        let name=try PlanClock.text(title,limit:160)
        if let minutes,!(1...1440).contains(minutes) {throw DeskError("活动时长应为 1 至 1440 分钟。")}
        let identity=key ?? Self.key(name)
        if state.wellbeing.suffix(32).contains(where:{ event in
            let elapsed=date.timeIntervalSince(event.at)
            return (0..<60).contains(elapsed) && (identity.map{event.habitKey==$0} ?? (event.title==name))
        }) {return false}
        state.wellbeing.append(WellbeingEvent(domain:domain,title:name,at:date,minutes:minutes,habitKey:identity))
        return true
    }
    static func counts(on date:Date,calendar:Calendar,state:PlanState,legacy:[String:Int])->[String:Int] {
        var older:[String:Int]=[:],result=legacy
        var current:[String:Int]=[:]
        for event in state.wellbeing where calendar.isDate(event.at,inSameDayAs:date) {
            if let key=event.habitKey {current[key,default:0]+=1}
            else if let key=key(event.title) {older[key,default:0]+=1}
        }
        for (key,value) in older {result[key]=max(result[key] ?? 0,value)}
        for (key,value) in current {result[key,default:0]+=value}
        return result
    }
}
