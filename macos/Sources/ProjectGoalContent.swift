import Foundation

/// Match a dictation against the user's own active names. Semi-global edit
/// distance ignores surrounding speech, not differences inside a title.
enum ProjectName {
    static func find(in input:String,projects:[LifeProject])->LifeProject? {
        let raw=ProjectIntents.key(ProjectGoalFlow.compact(input))
        let exact=projects.filter{raw.contains(ProjectIntents.key($0.title))}
        if !exact.isEmpty {
            let specific=exact.filter{p in !exact.contains{q in
                p.id != q.id && q.title.count>p.title.count && ProjectIntents.key(q.title).contains(ProjectIntents.key(p.title))
            }}
            return specific.count==1 ? specific[0]:nil
        }
        guard raw.count<=1600 else{return nil}
        let chars=Array(raw)
        let matches=projects.compactMap{p -> (LifeProject,Double)? in
            let key=Array(ProjectIntents.key(p.title))
            guard (5...80).contains(key.count),Set(chars).intersection(Set(key)).count>=4 else{return nil}
            var previous=Array(repeating:0,count:chars.count+1)
            for (i,a) in key.enumerated() {
                var row=[i+1];row.reserveCapacity(previous.count)
                for (j,b) in chars.enumerated() {
                    row.append(min(previous[j+1]+1,row[j]+1,previous[j]+(a==b ? 0:1)))
                }
                previous=row
            }
            let score=1-Double(previous.min() ?? key.count)/Double(key.count)
            return (p,score)
        }.sorted{$0.1>$1.1}
        guard let best=matches.first,best.1>=0.76,
              matches.count==1 || best.1-matches[1].1>=0.15 else{return nil}
        return best.0
    }
    static func hasExplicitName(_ text:String)->Bool {
        text.agendaHas(#"「[^」]+」|“[^”]+”|(?:给|到|进|加入|在)[^，。,！？?]{3,26}(?:这个|那个|的)?课题|(?:方向|算法|实验|设计|分析|调制|单元|研究)(?:这个|那个|的)?课题"#)
    }
}

struct ProjectGoalContent {
    let goal:String
    let assessment:String
    private static let number = #"[零一二两三四五六七八九十0-9]{1,3}"#
    private static let month = #"(?:(明年|今年|[0-9]{4}年))?("#+number+#")月(?:份)?"#

    private static func monthStart(_ year:String,_ month:String,after date:Date,cal:Calendar)->Date? {
        guard let m=DeskLanguage.number(month),(1...12).contains(m) else{return nil}
        let y=cal.component(.year,from:date)
        let explicit=Int(year.dropLast())
        let plus=year=="明年" || (year.isEmpty && m<cal.component(.month,from:date))
        return cal.date(from:DateComponents(year:explicit ?? y+(plus ? 1:0),month:m,day:1))
    }
    private static func label(_ d:Date,_ cal:Calendar)->String {
        let parts=cal.dateComponents([.year,.month,.day],from:d)
        return "\(parts.year!)年\(parts.month!)月\(parts.day!)日"
    }
    private static func lastMeeting(_ s:String,now:Date,cal:Calendar)->(Date,String,String)? {
        guard let day=s.agendaMatch(#"每(?:周|星期|礼拜)([一二三四五六日天1-7])"#),
              let limit=s.agendaMatch(month+#"(?:的)?(?:最后|末尾)(?:一|1)?(?:回|次|场|个)?(?:的)?(组会|例会|周会|讨论会|会议|汇报|答辩)"#),
              let start=monthStart(limit[1],limit[2],after:now,cal:cal),
              let next=cal.date(byAdding:.month,value:1,to:start) else{return nil}
        let digits=["日":1,"天":1,"一":2,"二":3,"三":4,"四":5,"五":6,"六":7]
        let weekday=digits[day[1]] ?? ((Int(day[1]) ?? 7)%7+1)
        guard let target=(1...7).compactMap({cal.date(byAdding:.day,value:-$0,to:next)}).first(where:{cal.component(.weekday,from:$0)==weekday}) else{return nil}
        let time=s.agendaMatch(#"每(?:周|星期|礼拜)[一二三四五六日天1-7](?:的)?((?:早上|早晨|上午|中午|下午|晚上|傍晚)?[0-9一二两三四五六七八九十]{1,3}(?:[:：]\d{2}|点(?:半|一刻|三刻|[0-9零一二三四五六七八九十]{1,3}分?)?))"#)
        let exact=time.flatMap{ReminderTiming.changeClock($0[1],base:target,now:now,calendar:cal,atEnd:true)?.date}
        let clock=exact.map{" "+UsageFormat.time($0,cal)} ?? ""
        return (exact ?? target,label(target,cal)+clock,limit[3])
    }

    static func onlyReference(_ value:String)->Bool {
        let references = #"(?:把|将|这个|那个|这|那|刚才|我|你|了|的|说过|说|之前|上次|上面|前面|这组|份|些|该|个|几个|直接|现在|课题|项目|研究|科研|计划|目标|时间表|内容|节点|和|到|里边|里面|里|再|加入|加进去|写入|写进|记录|保存|补上|给|安排|一下|吧|啊|呀|请|[,。！?])"#
        return value.agendaTrim.agendaDrop(references).isEmpty
    }
    static func extract(_ raw:String,at now:Date,calendar cal:Calendar)->Self? {
        let text=ProjectGoalFlow.compact(raw.replacingOccurrences(of:"\n",with:"；"))
        let meeting=lastMeeting(text,now:now,cal:cal)
        var lines=[String]()
        if let meeting {
            let result=text.agendaHas("初步|初算|初版|初稿|第一轮|初次")
            let action:String
            if result && text.agendaHas("计算|仿真|算出|跑出") {
                action="前取得初步计算结果"+(text.contains("汇报") ? "并汇报":"")
            } else if result && text.contains("实验") {action="前取得初步实验结果"+(text.contains("汇报") ? "并汇报":"")}
            else {action=text.contains("汇报") ? "汇报进展":"准备阶段成果"}
            lines.append(meeting.1+" "+meeting.2+action)
        }

        let proposal = text.agendaMatch(#"(?:目标|计划)(?:就是|是|设为|定为|设置为|更新为|改成|改为|为|:)(.+)"#)?[1]
        var body=proposal ?? text
        if let delim=body.range(of:#"(?:[，,。!?]|然后)*(?:你觉得|你看这样|你认为|现实吗|能行吗|可以吗|这样行吗|合适吗|然后你把|把(?:这个|这些|该|那个)目标|(?:请|直接|帮我|给我|麻烦你)?(?:写进|写到|写入|写上|添加到|放进|存进|记到|记进|保存到)(?:我|这|那|该|课题|项目|计划|研究|「))"#,options:.regularExpression) {
            body=String(body[..<delim.lowerBound])
        }
        body=body.agendaTrim.agendaDrop(#"^(?:先|在|那个|这个|是|要|把这个课题的目标|目标|就|我想|我打算|帮我把|请把|把|[,，:])+"#)
        body=body.agendaDrop(#"[,，。]?(?:然后)?(?:请你|帮我|给我|麻烦你|你)?(?:直接)?(?:记录下来|写进去|记下来|保存下来|保存|写进计划|记下)(?:吧|啊)?$"#).agendaTrim
        let stages=ResearchGoalLine.lines(body)
        if proposal != nil && stages.count>1 && (meeting==nil || stages.filter(\.hasDate).count>1) {
            // A single "N 月前" phrase must not erase the other dated milestones.
            lines.append(contentsOf:stages.map(\.raw))
        } else if let month=body.agendaMatch(Self.month+#"(?:到来)?(?:之前|以前|前)(.+)"#),
           let boundary=monthStart(month[1],month[2],after:now,cal:cal),
           let last=cal.date(byAdding:.day,value:-1,to:boundary) {
            let clause=month[3]
            let closing=clause.agendaHas("完结|结束|收尾|结题|做完这个课题|完成这个课题|完成课题|收官")
            if closing {
                lines.append(label(last,cal)+"前完成课题收尾")
                if clause.agendaHas("写论文|论文写作|撰写论文|论文撰写|写文章|写作") {
                    lines.append("收尾后开始撰写论文")
                } else if let follow=clause.agendaMatch(#"(?:然后|接着|之后|再)(.{2,80})$"#) {
                    lines.append("收尾后"+follow[1].agendaTrim)
                }
            } else if !clause.isEmpty {lines.append(label(last,cal)+"前"+clause.agendaTrim)}
        } else if proposal != nil && body.count>=2 && !body.agendaHas(#"^(?:什么|啥|哪个|不明确|还没|没想好|待定|写入|写进|加入|保存)"#) {
            lines.append(body)
        } else if let g=text.agendaMatch(#"(?:把|将)(.{2,140}?)(?:写进|写到|写入|记入|记到|加入|加到|添加到|放到|放进|保存到|记录到|设为|定为)(?:我|这|那|该|课题|项目|计划|研究|「|目标)"#) {
            let detail=g[1].agendaTrim
            if !detail.agendaHas(#"^(?:我|我说的|上面|刚才|那个|这个|这些|这组|这份|该|之前|这|那|上次)*(?:课题)?(?:计划|目标|内容|安排|时间表|节点|研究目标|几个目标|目标和计划)?$"#),
               !detail.contains("课题"),lines.isEmpty {lines.append(detail)}
        } else if let g=text.agendaMatch(#"(?:目标|[课项]题计划)[，,:](.{3,190})"#),!g[1].agendaHas("直接|写入|保存") {
            lines.append(g[1].agendaTrim)
        }
        let goal=lines.map(\.agendaTrim).filter{!$0.isEmpty && !onlyReference($0)}.joined(separator:"\n")
        guard (2...600).contains(goal.count),!TurnTiming.unfinished(goal),!AssistantPrivacy.containsSecret(goal) else{return nil}
        var assessment=""
        if let meeting,text.agendaHas("你觉得|可行|现实|来得及|你看|怎么样"),
           let days=cal.dateComponents([.day],from:cal.startOfDay(for:now),to:cal.startOfDay(for:meeting.0)).day,days>=0 {
            assessment="距这次"+meeting.2+"还有 \(days) 天。能否按时完成，还要看剩余工作量和实际进度。"
        }
        return Self(goal:ResearchGoalLine.orderedText(goal),assessment:assessment)
    }
}
