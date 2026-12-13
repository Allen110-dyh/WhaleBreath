import Foundation

struct SkinCycle: Codable, Equatable {
    var anchor: Date
    var morning = "按晨间护理清单走一遍"
    var evening = ["清洁、保湿","修护","清洁、保湿","修护"]
    var overrides: [String:String] = [:]

    func position(on date: Date, calendar: Calendar) -> Int {
        let elapsed=calendar.dateComponents([.day],from:calendar.startOfDay(for:anchor),to:calendar.startOfDay(for:date)).day ?? 0
        let steps=max(1,evening.count)
        return ((elapsed % steps)+steps)%steps
    }
    func eveningStep(on date: Date, calendar: Calendar) -> String {
        if let text=overrides[LocalClock.day(date,calendar)] { return text }
        return evening.isEmpty ? "按自己的晚间护理清单进行":evening[position(on:date,calendar:calendar)]
    }
}

struct MiniDiary: Identifiable, Codable, Equatable {
    var id = UUID()
    var at: Date
    var duration: Int
    var text: String
}

struct GrowthState: Codable, Equatable {
    var skin: SkinCycle?
    var diaries: [MiniDiary] = []
    var reviewedWeeks: Set<String> = []
    var weeklyGoals: [String:Int]?
    var careKinds:Int?
    var movementTarget:Int?
}

struct GrowthDrill: Equatable {
    let title: String
    let text: String
    let seconds: Int
    var breathing = false
}

struct WeekReflection {
    let id: String
    let nextWeek: Date
    let summary: String
    let proposals: [PlannedItem]
}

enum GrowthPlan {
    static func uvText(_ value: Double?) -> String {
        guard let value,value.isFinite,(0...100).contains(value) else{return "出门前可以看一下当地紫外线预报。"}
        let number=Int(value.rounded())
        if number<3 {return "当前紫外线指数约 \(number)，级别低。"}
        if number<6 {return "当前紫外线指数约 \(number)，级别中等。日间外出可留意遮阳和防晒。"}
        if number<8 {return "当前紫外线指数约 \(number)，级别高。外出记得遮阳，尽量避开正午暴晒。"}
        if number<11 {return "当前紫外线指数约 \(number)，级别很高。日间尽量安排在阴凉处。"}
        return "当前紫外线指数约 \(number)，级别极高。外出时优先选择阴凉。"
    }

    static func overrideSkin(_ raw:String, state:inout PlanState, on date:Date, calendar:Calendar) throws {
        let text=try PlanClock.text(raw,limit:180)
        var growth=state.growth ?? GrowthState(),skin=growth.skin ?? SkinCycle(anchor:calendar.startOfDay(for:date))
        skin.overrides[LocalClock.day(date,calendar)]=text
        growth.skin=skin;state.growth=growth
    }

    static func diary(_ text:String,seconds:Int,state:inout PlanState,at now:Date) throws {
        let note=try PlanClock.text(text,limit:1200)
        var growth=state.growth ?? GrowthState()
        growth.diaries.append(MiniDiary(at:now,duration:min(60,max(0,seconds)),text:note))
        state.growth=growth
        state.wellbeing.append(WellbeingEvent(domain:.joy,title:"写下了睡前微日记",at:now,minutes:1))
        let direct=note.components(separatedBy:CharacterSet(charactersIn:"。！；\n"))
        for sentence in direct where ["更喜欢","更习惯","我希望","我想每天","不要安排","不排"].contains(where:sentence.contains) {
            guard !sentence.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{continue}
            let isBoundary=sentence.contains("不要") || sentence.contains("不排")
            let row=UserMemoryEntry(category:isBoundary ? .boundary:.habitPattern,content:String(sentence.prefix(180)),
                                    source:"用户口述",updatedAt:now)
            try state.memory.upsert(row,automatic:true)
        }
    }

    static func drill(_ variant:String,at date:Date,calendar:Calendar)->GrowthDrill {
        switch variant {
        case "posture":
            return GrowthDrill(title:"体态检查",text:"脚掌轻落地面。放松肩膀，调整椅背或坐姿，让身体找到舒服的位置。",seconds:60)
        case "smile":
            return GrowthDrill(title:"正念微笑",text:"把视线从屏幕移开，松开眉头和下巴。不必用力，愿意的话轻轻微笑。",seconds:60)
        case "breathing":
            return GrowthDrill(title:"4-7-8 呼吸",text:"轻吸、停留、慢呼。跟不上时用自己的节奏，不用勉强停留。",seconds:57,breathing:true)
        default:
            let rotations=[
                ("肩颈","放松肩膀，缓慢向两侧看一看。动作在舒服的范围内。"),
                ("手腕前臂","手臂放松，轻轻活动手腕，然后张开、合拢手指。"),
                ("髋和腿","站起来缓慢交替移动重心，活动脚踝和膝盖。"),
                ("背与胸肩","轻轻将两侧肩胛骨向后靠拢，然后自然放松。")
            ]
            let index=(calendar.ordinality(of:.day,in:.era,for:date) ?? 0)%rotations.count
            return GrowthDrill(title:rotations[index].0+"微拉伸",text:rotations[index].1,seconds:60)
        }
    }

    static func caption(_ reminder:ScheduledPlanReminder,state:PlanState,weather:WeatherReading?,calendar:Calendar)->String {
        let date=reminder.occurrence,skin=state.growth?.skin ?? SkinCycle(anchor:calendar.startOfDay(for:date))
        switch reminder.item.purpose {
        case .skinMorning:
            return "早间护理。"+skin.morning+"。"+uvText(weather?.uvIndex)
        case .skinEvening: return "晚间护理。今晚这一轮是：\(skin.eveningStep(on:date,calendar:calendar))。"
        case .microStretch: let move=drill("stretch",at:date,calendar:calendar);return move.title+"。"+move.text
        case .posture: return drill("posture",at:date,calendar:calendar).text
        case .mindfulSmile: return drill("smile",at:date,calendar:calendar).text
        case .breathing: return drill("breathing",at:date,calendar:calendar).text
        case .weeklyReflection:
            return review(state:state,at:date,calendar:calendar)?.summary ?? "可以回看这一周，给下周留一点余地。"
        default: return reminder.spokenPrompt
        }
    }

    static func review(state:PlanState,at now:Date,calendar:Calendar,
                       progress:WeekProgress?=nil,context:PlannerContext=PlannerContext(),userRequested:Bool=false)->WeekReflection? {
        let policy=state.autonomy
        guard policy.enableHabitCoaching,!policy.coachingDimensions.isEmpty,policy.maxDailyProactiveNudges>0,
              (policy.sprintMuteUntil ?? .distantPast)<=now,
              userRequested || state.nudges.filter({calendar.isDate($0.at,inSameDayAs:now)}).count+context.localNudges < policy.maxDailyProactiveNudges else{return nil}
        let week=progress ?? WeekProgress(state:state,at:now,calendar:calendar)
        let id=LocalClock.day(week.nextWeek,calendar)
        guard state.growth?.reviewedWeeks.contains(id) != true else{return nil}
        let enabled=week.rows.filter{policy.coachingDimensions.contains($0.domain) && $0.goal != nil}
        let candidates=enabled.flatMap(\.pending).filter{$0.date==nil && $0.item.repeatRule==nil}.map(\.item)
        guard enabled.contains(where:{!$0.records.isEmpty || !$0.pending.isEmpty}) else{return nil}
        let needsTime=Set(enabled.filter{$0.uncovered>0 && !$0.records.isEmpty}.map(\.domain))
        let ordered=candidates.sorted {a,b in
            if a.starred != b.starred {return a.starred}
            if a.priority != b.priority {return a.priority<b.priority}
            if needsTime.contains(a.domain) != needsTime.contains(b.domain) {return needsTime.contains(a.domain)}
            return DayAgenda.precedes(a,b)
        }
        // Schedule only existing undated tasks, keeping IDs and dependencies.
        // Never manufacture work just to fill an empty category.
        var proposals=[PlannedItem](),draft=state
        var daysUsed=Set<Date>()
        let next=PlanningCalendar(calendar:calendar).days(starting:week.nextWeek,count:7)
        for item in ordered where proposals.count<2 {
            for day in next where !daysUsed.contains(day) {
                guard let scheduled=try? OpeningPlanner.place(item.id,from:day,at:now,calendar:calendar,
                    context:context,includeFollowingDay:false,state:&draft) else{continue}
                proposals.append(scheduled)
                daysUsed.insert(day)
                break
            }
        }
        return WeekReflection(id:id,nextWeek:week.nextWeek,summary:week.summary(policy:policy,enabledOnly:true),
                              proposals:proposals)
    }
}
