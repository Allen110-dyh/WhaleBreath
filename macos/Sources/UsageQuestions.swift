import Foundation

struct UsageQuestion {
    let text:String
    let from:Date
    let end:Date
    let period:String
    let pattern:Bool
    let unplanned:Bool
    let appToken:String?
    let purpose:AppKind?
    init?(_ input:String,at now:Date,calendar cal:Calendar){
        let s=input.lowercased().replacingOccurrences(of:" ",with:"").trimmingCharacters(in:.punctuationCharacters.union(.whitespacesAndNewlines))
        guard !s.isEmpty,s.count<=95,!["提醒我","帮我安排","添加","新建","删除","暂停记录","打开","开启","关闭"].contains(where:s.contains) else{return nil}
        pattern=["效率最高","适合写论文","高效时段","最专注的时段","适合做科研","什么时候写论文"].contains(where:s.contains)
        unplanned=["计划外","没计划的时间","没有安排的时候"].contains(where:s.contains)
        let hasUsage=["前台记录","前台应用","前台时长","使用时长","时间花在","用了哪些","用哪些","哪个app","app使用","应用使用","干了什么","干了啥","我的时间去哪","都在用什么","时间复盘","时间分配","用过哪些","用得最多","用的最多","做了什么工作","哪些应用","哪些app","用什么app","用什么应用","用了什么软件","哪些软件","哪个时间段用","什么时候用","几点用","用了什么app","用的什么app"].contains(where:s.contains)
        let duration=["用了多久","用了多长时间","使用了多久","开了多久","花了多久","花了多少时间","用了多少分钟","用了几小时","用了多长","用多久"].contains(where:s.contains)
        let times=["多久","多长时间","多少分钟","几小时","几分钟","多长","几个小时","多少时间","时长","多少小时","哪些时段"].contains(where:s.contains)
        let purposes:[(String,AppKind)]=[("科研",.research),("娱乐",.leisure),("学习",.study),("沟通",.communication),("开会",.meeting),("会议",.meeting),("休息",.rest),("离席",.idle),("等待",.waiting),("日常浏览",.daily),("工作",.work)]
        let matches=purposes.filter{s.contains($0.0)}
        let multiple=Set(matches.map{$0.1}).count>1
        let subject=times && !multiple ? matches.first?.1:nil
        if !matches.isEmpty && ["应该","还要","还有多久","可以","明天","提醒","建议","适合","安排","计划做","需要","下次","还剩","之后","以后","之前"].contains(where:s.contains) && !pattern {return nil}
        purpose=subject
        guard pattern || unplanned || hasUsage || duration || (times && !matches.isEmpty) || ["活动概览","时间都去哪","时间都用在","时间花哪","活动时段"].contains(where:s.contains) else{return nil}
        let today=cal.startOfDay(for:now)
        func shifted(_ n:Int)->Date {cal.date(byAdding:.day,value:n,to:today)!}
        var start=today,stop=now,label="今天"
        if s.contains("昨天") || s.contains("昨日"){start=shifted(-1);stop=today;label="昨天"}
        else if s.contains("前天"){start=shifted(-2);stop=shifted(-1);label="前天"}
        else if s.contains("上周"){stop=WeekProgress.start(for:now,calendar:cal);start=cal.date(byAdding:.day,value:-7,to:stop)!;label="上周"}
        else if s.contains("本周") || s.contains("这周"){start=WeekProgress.start(for:now,calendar:cal);label="本周"}
        else if ["最近一周","近7天","近七天"].contains(where:s.contains){start=shifted(-6);label="近七天"}
        else if s.contains("一个月") || s.contains("近30天"){start=shifted(-29);label="近30天"}
        if ["今天","昨天","前天"].contains(label) {
            for (name,l,r) in [("上午",6,12),("下午",12,18),("晚上",18,24),("凌晨",0,6)] where s.contains(name) {
                stop=min(stop,cal.date(byAdding:.hour,value:r,to:start)!)
                start=cal.date(byAdding:.hour,value:l,to:start)!
                label+=name;break
            }
        }
        if ["今天","昨天","前天"].contains(label),
           let match=s.firstMatch(of:#/([01]?[0-9]|2[0-3])[:：]([0-5][0-9])(?:到|至|–|-)([01]?[0-9]|2[0-3])[:：]([0-5][0-9])/#),
           let a=Int(match.1),let b=Int(match.2),let c=Int(match.3),let e=Int(match.4),a*60+b<c*60+e {
            stop=min(stop,cal.date(bySettingHour:c,minute:e,second:0,of:start)!)
            start=cal.date(bySettingHour:a,minute:b,second:0,of:start)!
            label+=" "+String(match.0)
        }
        from=start;end=stop;period=label;text=s
        let core=s.replacingOccurrences(of:#"^(?:我|查一下|帮我查一下|请问|看看|今天|今日|昨天|昨日|前天|上午|下午|晚上|凌晨|本周|上周|这周|最近一周|近7天|近七天|最近一个月|近30天|在|使用|的)+"#,with:"",options:.regularExpression)
        let candidate=core.replacingOccurrences(of:#"(?:上)?(?:用了多久|用了多长时间|使用了多久|开了多久|花了多久|花了多少时间|用了多少分钟|用了几小时|用了多长|用多久|的?使用时长).*$"#,with:"",options:.regularExpression)
        let generic=["电脑","mac","电脑上","时间","app","应用","前台","应用程序","工作","专注","手机"]
        if duration && ["专注","手机"].contains(candidate){return nil}
        if subject==nil && !multiple && !s.contains("哪些"),!candidate.isEmpty && candidate != core && !generic.contains(candidate) && (duration || s.contains("使用时长")) {
            appToken=candidate
        }else{appToken=nil}
    }
    func answer(_ stats:UsageStats,pattern learned:UsagePattern,blocks:[DateInterval],cal:Calendar)->String {
        if pattern {
            guard let prompt=learned.prompt else{return "还不能判断高效时段。开启自适应学习后，至少三个不同日期在同一时段记录科研活动各满 20 分钟，才会给出建议。"}
            return prompt+"可以优先试试这个时段。这个时段反映实际习惯，写作效果要结合成果判断。"
        }
        guard end>from,!stats.rows.isEmpty else{return period+"没有可用的前台记录。未记录的时间不会推算。"}
        if let purpose {
            let rows=stats.rows.filter{$0.app.kind.defaultPurpose==purpose}
            guard !rows.isEmpty else{return period+"没有记录到「"+purpose.rawValue+"」时段。"}
            let total=rows.reduce(0){$0+$1.seconds}
            let sessions=ActivityBlock.byDay(stats.rows,calendar:cal).filter{$0.totals[purpose] != nil}
            let largest=sessions.sorted{($0.totals[purpose] ?? 0)>($1.totals[purpose] ?? 0)}.prefix(3)
            let times=largest.sorted{$0.start<$1.start}.map{block in
                let stamp=(end.timeIntervalSince(from)>86400 ? String(LocalClock.day(block.start,cal).suffix(5))+" ":"")
                return stamp+UsageFormat.range(block.row,cal)+"（"+UsageFormat.duration(block.totals[purpose] ?? 0)+"）"
            }
            if let only=sessions.first,sessions.count==1 {
                let stamp=end.timeIntervalSince(from)>86400 ? String(LocalClock.day(only.start,cal).suffix(5))+" ":""
                return period+purpose.rawValue+"共 "+UsageFormat.duration(total)+"，集中在 "+stamp+UsageFormat.range(only.row,cal)+"。"
            }
            return period+purpose.rawValue+"共 "+UsageFormat.duration(total)+"。主要时段为 "+times.joined(separator:"、")+"。"
        }
        let explicit=appToken ?? stats.apps.first(where:{!$0.app.bundle.isEmpty && text.contains($0.app.name.lowercased().replacingOccurrences(of:" ",with:""))})?.app.name
        if let explicit {
            let match=stats.rows.filter{!$0.app.bundle.isEmpty && !$0.app.kind.absent && $0.app.name.lowercased().replacingOccurrences(of:" ",with:"").contains(explicit.lowercased().replacingOccurrences(of:" ",with:""))}
            guard let name=match.first?.app.name else{return "现在只按用途记时，无法还原具体应用。可以问“今天科研了多久”。"}
            let times=match.sorted{$0.seconds>$1.seconds}.prefix(3).sorted{$0.start<$1.start}.map{row in
                (end.timeIntervalSince(from)>86400 ? String(LocalClock.day(row.start,cal).suffix(5))+" ":"")+UsageFormat.range(row,cal)
            }
            return period+"的旧版明细中，"+name+" 在前台共 "+UsageFormat.duration(match.reduce(0){$0+$1.seconds})+"。主要时段为 "+times.joined(separator:"、")+"。"
        }
        if unplanned {
            return period+"有 "+UsageFormat.duration(stats.outside(blocks))+" 前台记录处于小鲸定时计划以外。这里按时段计算，不判断当时做的事是否有用。"
        }
        let apps=stats.apps.prefix(8).map{$0.app.name+" "+UsageFormat.duration($0.seconds)}
        var lines=[period+"电脑活动共 "+UsageFormat.duration(stats.active)+"。"]
        if !apps.isEmpty {lines.append(apps.joined(separator:"、")+"。")}
        if stats.rest>0 {lines.append("休息 "+UsageFormat.duration(stats.rest)+"。")}
        if stats.absent-stats.rest>=60 {lines.append("另有等待或可能离席 "+UsageFormat.duration(stats.absent-stats.rest)+"。")}
        if text.contains("app") || text.contains("应用") || text.contains("软件") {lines.append("现在按用途汇总，不再记录应用名称。")}
        if let longest=ActivityBlock.byDay(stats.rows,calendar:cal).filter({!$0.kind.absent}).max(by:{$0.seconds<$1.seconds}),longest.seconds>=60 {
            let date=end.timeIntervalSince(from)>86400 ? String(LocalClock.day(longest.start,cal).suffix(5))+" ":""
            lines.append("最长时段 "+date+UsageFormat.range(longest.row,cal)+"，"+longest.title+"。")
        }
        return lines.joined(separator:"\n")
    }
}

extension LifeHost {
    func localUsageAnswer(_ question:UsageQuestion)async->String {
        let cal=engine.cal
        var blocks=[DateInterval]()
        if question.unplanned {
            var day=cal.startOfDay(for:question.from)
            let layout=PlanningCalendar(calendar:cal)
            while day<question.end {
                for entry in layout.timedPlacements(on:day,items:plans.filter{$0.purpose==nil},includeCompleted:true) where entry.end>entry.start {
                    blocks.append(DateInterval(start:entry.start,end:entry.end))
                }
                guard let next=cal.date(byAdding:.day,value:1,to:day),next>day else{break}
                day=next
            }
        }
        let interval=DateInterval(start:question.from,end:max(question.from,question.end))
        let rows=await foreground.fetch(interval,calendar:cal,legacyNames:question.appToken != nil)
        if !foreground.error.isEmpty {return foreground.error}
        return question.answer(UsageStats(rows),pattern:learnedUsage,blocks:blocks,cal:cal)
    }
}
