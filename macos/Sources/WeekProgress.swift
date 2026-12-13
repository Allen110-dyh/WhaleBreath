import Foundation

extension LifeDomain {
    static let reviewOrder:[LifeDomain] = [.research,.body,.selfCare,.joy,.horizon]
    var reviewTitle:String {
        switch self {
        case .research:return "科研推进"
        case .body:return "起身与运动"
        case .selfCare:return "日常自护"
        case .joy:return "休息与放松"
        case .horizon:return "阅读与学习"
        }
    }
    var recordHint:String {
        switch self {
        case .research:return "例如，改完方法部分第一段"
        case .body:return "例如，散步或拉伸"
        case .selfCare:return "例如，做了晚间护肤"
        case .joy:return "例如，和朋友吃了晚饭"
        case .horizon:return "例如，读完一篇文献"
        }
    }
    var recordExample:String {
        switch self {
        case .research:return "完成一项科研任务或一个子步骤"
        case .body:return "记录一次运动，或累计起身和拉伸"
        case .selfCare:return "记录喝水、远眺或护肤"
        case .joy:return "记录一次放松或写微日记"
        case .horizon:return "读完资料或补记学习收获"
        }
    }
    var explanation:String {
        switch self {
        case .research:return "完成科研任务或补记具体成果可计满当天。每个子步骤计半天，科研任务时段内的有效专注最多再计半天。"
        case .body:return "完成一次运动可计满当天。运动子步骤各计半天。起身和拉伸按每天的活动目标折算，重复点击不重复计入。"
        case .selfCare:return "喝水按杯数占每日目标的比例计入，最多一类。远眺、护肤、睡眠目标、其他自护各一类。晨晚护肤合并，用药不计分。"
        case .joy:return "主动记录放松、完成休闲安排或写微日记可计满当天。微笑、呼吸练习和主动确认的休息各计半天，单纯离席不加分。"
        case .horizon:return "完成阅读、学习任务或补记收获可计满当天。子步骤各计半天。主动标记读完一篇新闻计四分之一天，每天最多两篇。"
        }
    }
}

struct WeekRecord {
    enum Source {case task, step, habit, movement, studyFocus, article}
    let day:Int
    let title:String
    let source:Source
    var count=1
    var minutes:Int?
    var key:String?
}

struct WeekTask: Identifiable {
    var id:String {item.id.uuidString+"|"+String(date?.timeIntervalSince1970 ?? -1)}
    let item:PlannedItem
    let date:Date?
    let day:Int?
    let ended:Bool
}

struct WeekRules {
    static let defaultDays=3
    static let axisLimit=20.0
    let movement:[Int:Int]
    let careKinds:Int
    var waterGoal:Int=8
    var researchMinutes:Int=25

    func credit(_ domain:LifeDomain,day:Int,records:[WeekRecord])->Double {
        let today=records.filter{$0.day==day}
        guard !today.isEmpty else{return 0}
        switch domain {
        case .research:
            if today.contains(where:{$0.source == .task || $0.source == .habit}) {return 1}
            let steps=today.filter{$0.source == .step}.count
            let minutes=today.filter{$0.source == .studyFocus}.compactMap(\.minutes).reduce(0,+)
            let focus=min(0.5,0.5*Double(minutes)/Double(max(1,researchMinutes)))
            return min(1,0.5*Double(steps)+focus)
        case .horizon:
            if today.contains(where:{$0.source == .task || $0.source == .habit}) {return 1}
            let steps=today.filter{$0.source == .step}.count
            let articles=today.filter{$0.source == .article}.reduce(0){$0+$1.count}
            return min(1,0.5*Double(steps)+0.25*Double(min(2,articles)))
        case .joy:
            let brief=["smile","breathing","confirmedRest"]
            if today.contains(where:{$0.source != .step && !brief.contains($0.key ?? "")}) {return 1}
            return min(1,0.5*Double(today.reduce(0){$0+$1.count}))
        case .body:
            if today.contains(where:{$0.source != .movement && $0.source != .step && !["move","stretch","posture"].contains($0.key ?? "")}) {return 1}
            let steps=today.filter{$0.source == .step}.count
            let times=today.filter{$0.source != .step}.reduce(0){$0+max(0,$1.count)}
            return min(1,0.5*Double(steps)+Double(times)/Double(max(1,movement[day] ?? 3)))
        case .selfCare:
            let water=today.filter{$0.key=="water"}.reduce(0){$0+$1.count}
            let kinds=Set(today.filter{$0.key != "water"}.map { row -> String in
                switch row.key {
                case "skinAM","skinPM":return "skin"
                case "eye","sleep":return row.key ?? "other"
                default:return "other"
                }
            })
            let waterShare=min(1,Double(water)/Double(max(1,waterGoal)))
            return min(1,(Double(kinds.count)+waterShare)/Double(max(1,careKinds)))
        }
    }
}

struct WeekRow:Identifiable {
    var id:LifeDomain {domain}
    let domain:LifeDomain
    let records:[WeekRecord]
    let pending:[WeekTask]
    let goal:Int?
    let previous:Double?
    let credits:[Double]
    let rules:WeekRules
    let currentDay:Int
    func recordNames(day:Int)->String {
        var counts=[String:Int]()
        for record in records where record.day==day {
            let prefix=record.source == .step ? "子任务 · ":record.source == .task ? "完成 · ":""
            let title=prefix+record.title+(record.minutes.map{" \($0) 分钟"} ?? "")
            counts[title,default:0]+=record.count
        }
        return counts.keys.sorted().map { name in
            let n=counts[name] ?? 1
            return n==1 ? name:name+" × \(n)"
        }.joined(separator:"、")
    }
    var days:Set<Int> { Set(records.map(\.day)) }
    var planned:Set<Int> { Set(pending.compactMap(\.day)) }
    var upcoming:Set<Int> { Set(pending.filter{!$0.ended}.compactMap(\.day)).subtracting(days) }
    var total:Double {credits.reduce(0,+)}
    var dailyLimit:Double {goal.map{WeekRules.axisLimit/Double(max(1,$0))} ?? 0}
    var points:Double? {
        guard goal != nil,!records.isEmpty else{return nil}
        return min(WeekRules.axisLimit,total*dailyLimit)
    }
    func points(on day:Int)->Double {
        guard credits.indices.contains(day) else{return 0}
        let prior=credits.prefix(day).reduce(0,+)*dailyLimit
        return max(0,min(credits[day]*dailyLimit,WeekRules.axisLimit-prior))
    }
    var availableToday:Double {
        max(0,min(dailyLimit-points(on:currentDay),WeekRules.axisLimit-(points ?? 0)))
    }
    var allowanceText:String {
        guard goal != nil else{return "仅记录"}
        if (points ?? 0)>=WeekRules.axisLimit-0.00001 {return "本周已满分"}
        if availableToday<0.005 {return "今天已达上限"}
        return "今天还可得 "+Self.amount(availableToday)+" 分"
    }
    var scoreLabel:String {
        guard goal != nil else{return "仅记录"}
        return points.map{Self.amount($0)} ?? "待记录"
    }
    var percent:Int? {
        guard let goal,goal>0,!records.isEmpty else{return nil}
        return Self.percent(total,goal:goal)
    }
    static func percent(_ total:Double,goal:Int)->Int {
        if total+0.000001>=Double(goal) {return 100}
        return min(99,max(0,Int((total*100/Double(max(1,goal))).rounded())))
    }
    static func amount(_ value:Double)->String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }
    var uncovered:Double {
        guard let goal else{return 0}
        return max(0,Double(goal)-total-Double(upcoming.count))
    }
    var progress:String {
        guard goal != nil else{return "仅记录"}
        return percent.map{"\($0)%"} ?? "待记录"
    }
    var goalLabel:String {
        guard let goal else{return "\(days.count) 天有记录"}
        return records.isEmpty ? "目标 \(goal) 天":"\(Self.amount(total)) / \(goal) 天"
    }
    var detail:String {
        var phrases:[String]=[]
        let taskCount=records.filter{$0.source == .task}.count
        let stepCount=records.filter{$0.source == .step}.count
        if taskCount>0 {phrases.append("完成 \(taskCount) 项")}
        if stepCount>0 {phrases.append("推进 \(stepCount) 步")}
        let focus=records.filter{$0.source == .studyFocus}.compactMap(\.minutes).reduce(0,+)
        if focus>0 {phrases.append("科研时段专注 \(focus) 分钟")}
        let extra=records.filter{$0.source != .task && $0.source != .step && $0.source != .studyFocus}
        var counts:[String:Int]=[:]
        for row in extra {counts[row.title,default:0]+=row.count}
        let ordered=counts.keys.sorted{(counts[$0] ?? 0)==(counts[$1] ?? 0) ? $0<$1:(counts[$0] ?? 0)>(counts[$1] ?? 0)}
        for name in ordered.prefix(3) {
            phrases.append(name+" "+String(counts[name] ?? 0)+(name=="喝水" ? " 杯":" 次"))
        }
        let minutes=records.compactMap(\.minutes).reduce(0,+)-focus
        if minutes>0 {phrases.append("实记 \(minutes) 分钟")}
        let overdue=pending.filter(\.ended).count, pool=pending.filter{$0.date==nil}.count
        let future=pending.count-overdue-pool
        if overdue>0 {phrases.append("\(overdue) 项待核对")}
        if future>0 {phrases.append("\(future) 项已排期")}
        if pool>0 {phrases.append("\(pool) 项未排期")}
        if phrases.isEmpty {return domain.recordExample}
        return phrases.joined(separator:" · ")
    }
    var comparison:String? {
        if let previous {return "上周同期折合 \(Self.amount(previous)) 天"}
        return nil
    }
}

/// One cell per local calendar day. A plan, a detected session and a completed
/// activity are separate facts. Neither missing data nor a full schedule is a score.
struct WeekProgress {
    let now:Date
    let calendar:Calendar
    let dates:[Date]
    let nextWeek:Date
    let todayIndex:Int
    let rows:[WeekRow]
    let trackedDays:Int
    let autoMinutes:Int
    let timerMinutes:Int
    let nightMinutes:Int
    let restCount:Int
    let skippedBreaks:Int
    let otherTasks:Int

    static func start(for now:Date,calendar:Calendar)->Date {
        let today=calendar.startOfDay(for:now)
        let sinceMonday=(calendar.component(.weekday,from:today)+5)%7
        return calendar.date(byAdding:.day,value:-sinceMonday,to:today) ?? today
    }

    init(state:PlanState,at now:Date,calendar:Calendar,life:LifeSettings=LifeSettings(),logs:[String:DayLog]=[:],moveGoal:Int=3) {
        self.calendar=calendar
        self.now=now
        let start=Self.start(for:now,calendar:calendar)
        let end=calendar.date(byAdding:.day,value:7,to:start)!
        let lastMonday=calendar.date(byAdding:.day,value:-7,to:start)!
        let lastCut=calendar.date(byAdding:.day,value:-7,to:now)!
        let days=PlanningCalendar(calendar:calendar).days(starting:start,count:7)
        dates=days;nextWeek=end
        let today=calendar.dateComponents([.day],from:start,to:calendar.startOfDay(for:now)).day ?? 0
        todayIndex=today
        var records:[LifeDomain:[WeekRecord]]=[:],prior:[LifeDomain:[WeekRecord]]=[:]
        var pending:[LifeDomain:[WeekTask]]=[:]
        var linked:[UUID:Set<Int>]=[:]
        var other=0
        func dayIndex(_ stamp:Date)->Int {
            calendar.dateComponents([.day],from:start,to:calendar.startOfDay(for:stamp)).day ?? 0
        }
        func record(_ domain:LifeDomain,_ row:WeekRecord,at stamp:Date) {
            if stamp>=start && stamp<=now {records[domain,default:[]].append(row)}
            else if stamp>=lastMonday && stamp<=lastCut {prior[domain,default:[]].append(row)}
        }
        var loggedKeys:[Int:[String:Int]]=[:]
        for event in state.wellbeing where event.at>=lastMonday && event.at<=now {
            let index=dayIndex(event.at)
            let key=Self.category(event.habitKey,title:event.title,domain:event.domain)
            if key=="meds" {continue}
            let domain=Self.group(key,default:event.domain)
            let name=key.flatMap{HabitLedger.labels[$0]} ?? event.title
            if let key {loggedKeys[index,default:[:]][key,default:0]+=1}
            record(domain,WeekRecord(day:index,title:name,source:.habit,minutes:event.minutes,key:key),at:event.at)
            if let id=event.plannedItemID {linked[id,default:[]].insert(index)}
        }

        var observed=0,automatic=0.0,timers=0,night=0.0,rests=0,skips=0,targets:[Int:Int]=[:]
        for n in -7...today {
            let day=calendar.date(byAdding:.day,value:n,to:start)!
            let key=LocalClock.day(day,calendar)
            let log=logs[key]
            targets[n]=max(1,min(12,state.growth?.movementTarget ?? log?.goal ?? moveGoal))
            let focus=max(0,life.focusTimeByDay?[key] ?? 0)
            let moves=max(0,log?.moves ?? 0)
            let breaks=max(0,log?.breaks ?? moves)
            if n>=0 {
                if let log {
                    if log.desk>0 || log.work>0 || log.night>0 || breaks>0 || (log.attention?.focused ?? 0)>0 {observed+=1}
                    automatic+=max(0,log.attention?.focused ?? 0)
                    night+=max(0,log.night)
                    skips+=max(0,log.skips)
                }
                timers+=focus;rests+=breaks
            }
            // A past day's aggregate has no time stamps. Do not compare the
            // whole day to the partial day currently in progress.
            if n<0 && n>=today-7 {continue}
            let minutes=Int(max(0,min(log?.attention?.researchSeconds ?? 0,log?.attention?.focused ?? 0))/60)
            if minutes>0 {record(.research,WeekRecord(day:n,title:"科研时段专注",source:.studyFocus,minutes:minutes),at:day)}
            let legacy=life.habitMarks[key] ?? [:]
            for (habit,count) in legacy where count>0 && habit != "meds" {
                let title=HabitLedger.labels[habit] ?? "自定义习惯"
                let extra=max(0,count-(loggedKeys[n]?[habit] ?? 0))
                if extra>0 {
                    record(Self.group(habit,default:.selfCare),WeekRecord(day:n,title:title,source:.habit,count:extra,key:habit),at:day)
                }
            }
            let additional=moves-max(loggedKeys[n]?["move"] ?? 0,legacy["move"] ?? 0)
            if additional>0 {record(.body,WeekRecord(day:n,title:"已确认起身",source:.movement,count:additional),at:day)}
        }
        for item in state.items where item.purpose==nil {
            let key=Self.category(nil,title:item.title,domain:item.domain)
            let domain=Self.group(key,default:item.domain)
            guard item.kind != .reminder && item.kind != .routine,key != "meds" else{continue}
            guard item.kind != .event || (domain != .research && domain != .horizon) else{continue}
            var stamps=Set((item.completionHistory ?? [:]).values)
            if let stamp=item.isCompleted ? item.completedAt:item.lastCompletion {stamps.insert(stamp)}
            for stamp in stamps where stamp>=lastMonday && stamp<=now {
                let n=dayIndex(stamp)
                guard linked[item.id]?.contains(n) != true else{continue}
                if domain == .selfCare && key==nil {
                    if stamp>=start {other+=1}
                    continue
                }
                record(domain,WeekRecord(day:n,title:item.title,source:.task,key:key),at:stamp)
            }
            if domain != .selfCare {
                for step in item.subtasks where step.isCompleted {
                    if let stamp=step.completedAt {
                        record(domain,WeekRecord(day:dayIndex(stamp),title:step.title,source:.step,key:key),at:stamp)
                    }
                }
            }
            guard !item.isCompleted,domain != .selfCare || key != nil else{continue}
            if item.startAt==nil {
                if item.kind == .task {
                    pending[domain,default:[]].append(WeekTask(item:item,date:nil,day:nil,ended:false))
                }
                continue
            }
            for occurrence in item.starts(between:start,and:end,calendar:calendar) {
                let key=LocalClock.day(occurrence,calendar)
                if item.completionHistory?[key] != nil || item.suppressOccurrence.map({calendar.isDate($0,inSameDayAs:occurrence)}) == true {continue}
                let finished=item.isAllDay ? calendar.startOfDay(for:occurrence)<calendar.startOfDay(for:now)
                    : occurrence.addingTimeInterval(item.duration)<=now
                pending[domain,default:[]].append(WeekTask(item:item,date:occurrence,day:dayIndex(occurrence),ended:finished))
            }
        }
        for t in (life.briefs?.manualReads ?? [:]).values {
            let stamp=Date(timeIntervalSince1970:t)
            guard stamp>=lastMonday && stamp<=now else{continue}
            record(.horizon,WeekRecord(day:dayIndex(stamp),title:"主动读完新闻",source:.article),at:stamp)
        }
        let rules=WeekRules(movement:targets,careKinds:max(1,min(5,state.growth?.careKinds ?? 2)),
                            waterGoal:max(1,life.hydrateGoal),researchMinutes:max(1,life.focusMinutes))
        rows=LifeDomain.reviewOrder.map{domain in
            let target=state.growth?.weeklyGoals?[domain.rawValue] ?? WeekRules.defaultDays
            let goal=(1...7).contains(target) ? target:nil
            let actual=(records[domain] ?? []).sorted{$0.day>$1.day}
            let tasks=(pending[domain] ?? []).sorted{a,b in
                if a.date != b.date {return (a.date ?? .distantFuture)<(b.date ?? .distantFuture)}
                return DayAgenda.precedes(a.item,b.item)
            }
            let past=prior[domain] ?? []
            let comparison=past.isEmpty || actual.isEmpty ? nil:(-7...today-7).reduce(0.0){$0+rules.credit(domain,day:$1,records:past)}
            return WeekRow(domain:domain,records:actual,pending:tasks,goal:goal,
                           previous:comparison,credits:(0...6).map{rules.credit(domain,day:$0,records:actual)},rules:rules,currentDay:today)
        }
        trackedDays=observed;autoMinutes=Int(automatic/60);timerMinutes=timers/60
        nightMinutes=Int(night/60);restCount=rests;skippedBreaks=skips;otherTasks=other
    }

    // Apply the same test to a planner entry, a button and a spoken record.
    private static func category(_ key:String?,title:String,domain:LifeDomain)->String? {
        guard domain == .body || domain == .selfCare || key != nil else{return nil}
        var kind=key
        if key==nil || UUID(uuidString:key ?? "") != nil {kind=HabitLedger.key(title) ?? key}
        if kind=="move" && ["散步","走路","步行","跑步","健身","慢跑","快走"].contains(where:title.contains) {return "exercise"}
        if kind==nil && title.contains("护肤") {return "skinAM"}
        if kind==nil && title.contains("体态检查") {return "posture"}
        return kind
    }
    static func group(_ key:String?,default domain:LifeDomain)->LifeDomain {
        switch key {
        case "stretch","move","posture","exercise":return .body
        case "smile","breathing":return .joy
        case "water","eye","skinAM","skinPM","meds","sleep":return .selfCare
        default:return domain
        }
    }

    var possiblePoints:Int {rows.filter{$0.goal != nil}.count*Int(WeekRules.axisLimit)}
    var earnedPoints:Double {rows.compactMap(\.points).reduce(0,+)}
    var rangeTitle:String {
        String(LocalClock.day(dates[0],calendar).suffix(5))+" – "+String(LocalClock.day(dates[6],calendar).suffix(5))
    }
    var contextLine:String {
        var facts:[String]=[]
        if trackedDays>0 {facts.append("用屏记录 \(trackedDays) 天")}
        if autoMinutes>0 {facts.append("自动专注 \(autoMinutes) 分钟")}
        if timerMinutes>0 {facts.append("番茄计时 \(timerMinutes) 分钟")}
        if nightMinutes>0 {facts.append("夜间用屏 \(nightMinutes) 分钟")}
        if restCount>0 {facts.append("休息时段 \(restCount) 次")}
        if skippedBreaks>0 {facts.append("跳过休息 \(skippedBreaks) 次")}
        if otherTasks>0 {facts.append("其他已完成 \(otherTasks) 项")}
        return facts.joined(separator:" · ")
    }

    func nextStep(policy:AgentAutonomySettings)->WeekTask? {
        guard policy.enableHabitCoaching,(policy.sprintMuteUntil ?? .distantPast)<=now else{return nil}
        let usable=rows.filter{policy.coachingDimensions.contains($0.domain) && $0.goal != nil}
        let all=usable.flatMap(\.pending)
        if let due=all.filter({$0.ended && $0.item.repeatRule==nil}).max(by:{($0.date ?? .distantPast)<($1.date ?? .distantPast)}) {return due}
        let gaps=Set(usable.filter{$0.uncovered>0}.map(\.domain))
        if let candidate=all.filter({$0.date==nil}).sorted(by:{a,b in
            if a.item.starred != b.item.starred {return a.item.starred}
            if gaps.contains(a.item.domain) != gaps.contains(b.item.domain) {return gaps.contains(a.item.domain)}
            return DayAgenda.precedes(a.item,b.item)
        }).first {return candidate}
        return all.filter{!$0.ended && $0.date != nil}.min{($0.date ?? .distantFuture)<($1.date ?? .distantFuture)}
    }

    func summary(policy:AgentAutonomySettings,enabledOnly:Bool=false)->String {
        let actual=rows.filter{$0.percent != nil && (!enabledOnly || policy.coachingDimensions.contains($0.domain))}.map{$0.domain.reviewTitle+$0.progress}
        var lines=[actual.isEmpty ? "本周还没有可计算的进度。":"本周目标进度，"+actual.joined(separator:"，")+"。"]
        if !contextLine.isEmpty {lines.append(contextLine+"。")}
        if let task=nextStep(policy:policy) {
            let title=BriefCopy.title(task.item.title,limit:26)
            if task.ended {lines.append("「\(title)」的时间已过，可以核对是否完成。")}
            else if task.date==nil {lines.append("「\(title)」还没排期。")}
            else if let date=task.date {lines.append("接下来是 \(PlanClock.stamp(date,calendar:calendar)) 的「\(title)」。")}
            if let step=task.item.subtasks.first(where:{!$0.isCompleted}) {lines.append("下一步，"+BriefCopy.title(step.title,limit:28)+"。")}
        }
        return lines.joined(separator:"\n")
    }
}

enum WeekQuery:Equatable {
    case overview, rules, detail(LifeDomain)
    init?(_ raw:String) {
        guard raw.count<=48 else{return nil}
        let text=raw.trimmingCharacters(in:.punctuationCharacters.union(.whitespacesAndNewlines))
        if ["本周复盘","这周怎么样","本周进展","本周评分","这周的评分","我的本周进度","这周的简报","这周还差什么","这周的习惯怎么样","本周几分","本周多少分","五维得分","我的五维得分"].contains(text) {
            self = .overview;return
        }
        if ["这五项怎么算","五项进度怎么算","每周评分怎么算","评分规则","本周评分规则","周目标怎么算","五个维度怎么算","雷达图怎么算","五维怎么加分","五维满分多少","雷达图满分多少分"].contains(text) {
            self = .rules;return
        }
        let names:[(LifeDomain,[String])]=[
            (.research,["科研","科研产出","科研专注"]),(.body,["运动","体能体态","体能活动","起身","拉伸"]),(.selfCare,["自护","形象自护","喝水","喝一杯水","护肤"]),
            (.joy,["放松","情绪松弛","休息放松","休息"]),(.horizon,["阅读","学习","视野认知","阅读学习","读新闻"])
        ]
        for (domain,aliases) in names {
            let titles=aliases+[domain.reviewTitle]
            let subject=text.replacingOccurrences(of:#"^(?:我的|我)?(?:本周|这周)?"#,with:"",options:.regularExpression)
            if titles.contains(where:{name in
                guard subject.hasPrefix(name) else{return false}
                let tail=String(subject.dropFirst(name.count))
                if ["怎么加分","加多少分","能加多少分","今天还能得多少分","今天还差多少分","今天还能加几分"].contains(tail) {return true}
                if ["进度","进度怎么样","怎么样","几天","多少分"].contains(tail) {return text.contains("周")}
                return tail.range(of:#"^(?:的)?(?:目标|得分|分数|评分|进度)?(?:怎么算|怎么评|怎么算分|怎么计算|为什么只有[0-9.]+[%％]?)$"#,options:.regularExpression) != nil
            }) {
                self = .detail(domain);return
            }
        }
        return nil
    }

    func reply(_ progress:WeekProgress,policy:AgentAutonomySettings)->String {
        switch self {
        case .overview:
            let earned=WeekRow.amount(progress.earnedPoints)
            let head=progress.possiblePoints==0 ? "五项均为仅记录。":
                (progress.rows.allSatisfy{$0.points==nil} ? "本周待记录，满分 \(progress.possiblePoints) 分。":"本周已得 \(earned) 分，满分 \(progress.possiblePoints) 分。")
            return head+"\n"+progress.summary(policy:policy)
        case .rules:
            return "每项 20 分，本周满分 \(progress.possiblePoints) 分。每项每天最多计 1 天，按各自周目标换算。仅记录的项目不参与计分。" +
                "\n"+progress.rows.map{$0.domain.reviewTitle+" · "+$0.rateText}.joined(separator:"\n")
        case .detail(let domain):
            guard let row=progress.rows.first(where:{$0.domain==domain}) else{return "暂时没有这一项的记录。"}
            let value:String
            if let goal=row.goal {
                if let score=row.percent {value="本周折合 \(WeekRow.amount(row.total)) 天，目标 \(goal) 天，进度 \(score)%。"}
                else {value="本周目标 \(goal) 天，尚无完成记录。"}
            } else {value="这一项只记录，不计算百分比。"}
            let amount=domain == .selfCare ? "每天完成 \(row.rules.careKinds) 类计满。":
                domain == .body ? "今天的起身和拉伸目标为 \(row.rules.movement[progress.todayIndex] ?? 3) 次。":""
            let points=row.points.map{"已得 "+WeekRow.amount($0)+" / 20 分。"} ?? ""
            let balance=row.goal==nil ? "":row.allowanceText+"。"
            return domain.reviewTitle+"，"+points+value+balance+"\n"+row.detail+"。\n"+amount+domain.explanation+"\n"+row.rateText
        }
    }
}
