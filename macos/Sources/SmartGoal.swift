import Foundation

/// A narrow, offline grammar for a week of work. Leave questions, negation,
/// edits and precise appointment times to the existing dialogue handlers.
struct SmartGoal {
    struct Step {
        var title:String
        var domain:LifeDomain
        var minutes:Int?
        var after:Date
        var deadline:Date
        var dependency:Int?
        var priority:Int
        var subtasks:[String]
        var delivery:Bool
    }
    let firstDay:Date
    let end:Date
    let goal:String
    var steps:[Step]
    let daily:(title:String,minutes:Int)?
    let wantsAdvice:Bool

    static func parse(_ text:String,now:Date,calendar:Calendar)->Self? {
        guard (8...500).contains(text.count),!AssistantPrivacy.containsSecret(text) else{return nil}
        let stripped=text.replacingOccurrences(of:"\n",with:"，").filter{!$0.isWhitespace}
        func has(_ pattern:String)->Bool {stripped.range(of:pattern,options:.regularExpression) != nil}
        guard has(#"本周|这周|下周|这个星期|本星期|下个星期|接下来一周|未来(?:七|7)天"#),
              has(#"我要|我想|我需要|我打算|计划|待办|目标|完成|安排|规划|排一下|帮我排|拆解|任务"#),
              !has(#"不要|不想|不用|暂时不|还没决定|取消|删掉|删除|撤销|调整|修改时间|改到|重新排|如果|假如|例如|比如|示例|怎么|是否|总结|回顾|复盘|统计|查询|发生了|已完成|已经|[？?]|吗|「|」|“|”|https?://|[0-9一二三四五六七八九十两]点|[0-9][:：][0-9]|今天|明天|后天|[0-9]月[0-9]"#)
        else{return nil}
        let monday=WeekProgress.start(for:now,calendar:calendar)
        let today=calendar.startOfDay(for:now)
        let next=has(#"下周|下个星期"#),rolling=has(#"接下来一周|未来(?:七|7)天"#)
        guard !(next && has(#"本周|这周|这个星期|本星期"#)) else{return nil}
        func plus(_ days:Int,_ date:Date)->Date {calendar.date(byAdding:.day,value:days,to:date) ?? date}
        let mondayOfWeek=next ? plus(7,monday):monday
        let first=next ? mondayOfWeek:today
        let limit=plus(7,rolling ? today:mondayOfWeek)
        guard !has(#"完成了|上周|昨天|上星期|请勿|已做|跑完了|写完了|记个便签|随手记|打算不|不同意|没完成|未完成|能否|列出|有哪些|多少|哪天|什么时候"#) else{return nil}
        let prefix=#"^(?:小鲸|帮我|请|给我|替我|一下|安排|规划|拆解|排一下|计划|我的|我要|我想|我需要|我打算|我准备|另外|并且|同时|还要|本周|这周|下周|这个星期|本星期|下个星期|接下来一周|未来(?:七|7)天|的目标是|目标是|的任务|的计划|目标|待办|任务|[:：])+"#
        // Local recognizers sometimes return one continuous line. Split only
        // on a clear transition, a deliverable deadline or a second action.
        let normalized=stripped
            .replacingOccurrences(of:#"(?:另外|还要|并且|接着|随后|然后|之后再|(?:最后|再)(?=整理|跑完|分析|提交|写|改|把|发给|做|核对|阅读|复查))"#,with:"，$0",options:.regularExpression)
            .replacingOccurrences(of:#"(?<![这下本在至晚到])(?:周|星期)[一二三四五六日天](?:之前|以前|前)(?=把|提交|发给|给|交给|完成|发送|汇报)"#,with:"，$0",options:.regularExpression)
            .replacingOccurrences(of:#"(?:和|并)(?=跑完|分析|提交|整理|完成|写完|复习|阅读|准备|核对|复查)"#,with:"，",options:.regularExpression)
            .replacingOccurrences(of:#"(?<=[章图稿表篇项文献据告码验料])(?:跑完仿真|完成仿真|每天运动|每天锻炼)"#,with:"，$0",options:.regularExpression)
        let parts=normalized.components(separatedBy:CharacterSet(charactersIn:"，,、。;；！!"))
        guard parts.count<=18 else{return nil}
        var steps=[Step]()
        var exercise:(String,Int)?
        var sequence=false
        for part in parts where !part.isEmpty {
            var raw=part.replacingOccurrences(of:prefix,with:"",options:.regularExpression)
            if raw.isEmpty {continue}
            if ["只给建议","先给建议","先出方案","请排好","按优先级","先列计划"].contains(raw) {continue}
            var priority=2
            if raw.range(of:#"^(?:优先|重要|紧急|务必|最重要的)"#,options:.regularExpression) != nil {
                priority=1
                raw=raw.replacingOccurrences(of:#"^(?:优先|重要|紧急|务必|最重要的)"#,with:"",options:.regularExpression)
            }
            let linked=raw.range(of:#"^(?:然后|随后|接着|之后再|再|最后)"#,options:.regularExpression) != nil
            if raw.hasPrefix("先") {sequence=true}
            raw=raw.replacingOccurrences(of:#"^(?:然后|随后|接着|之后再|最后|先|再)+"#,with:"",options:.regularExpression)
            var after=first,deadline=limit
            if let range=raw.range(of:#"(?:截止到|截至|最晚|在)?(?:周|星期)[一二三四五六日天](?:之前|以前|前|为止|当天)?"#,options:.regularExpression) {
                let marker=String(raw[range])
                guard let digit=marker.first(where:{"一二三四五六日天".contains($0)}),
                      let index=Array("一二三四五六日天").firstIndex(of:digit) else{return nil}
                var target=plus(min(index,6),mondayOfWeek)
                if rolling && target<first {target=plus(7,target)}
                let before=marker.hasSuffix("前")
                if !before && !marker.hasPrefix("截至") && !marker.hasPrefix("截止") && !marker.hasPrefix("最晚") {
                    after=max(first,target)
                }
                deadline=min(limit,before ? target:plus(1,target))
                raw.removeSubrange(range)
            }
            var minutes:Int?
            if let range=raw.range(of:#"半(?:个)?小时|[0-9一二三四五六七八九十百零两]+(?:分钟|个?小时)"#,options:.regularExpression) {
                let part=String(raw[range])
                if part.hasPrefix("半"){minutes=30}
                else if let number=DeskLanguage.number(String(part.prefix(while:{"0123456789一二三四五六七八九十百零两".contains($0)}))) {
                    minutes=number*(part.hasSuffix("小时") ? 60:1)
                }
                guard let minutes,(5...480).contains(minutes) else{return nil}
                raw.removeSubrange(range)
                raw=raw.replacingOccurrences(of:#"(?:需要|预计|用时|大约|至少|约|用|花)$"#,with:"",options:.regularExpression)
            }
            if raw.contains("每天") || raw.contains("每日") {
                guard let label=["运动","跑步","健身","散步","游泳","骑行","瑜伽","锻炼"].first(where:raw.contains),
                      exercise==nil,!raw.contains("早上"),!raw.contains("上午") else{return nil}
                exercise=(label,minutes ?? 30)
                continue
            }
            guard (2...85).contains(raw.count),raw.range(of:#"上午|下午|中午|晚上|早上|每周|工作日|截止|期限|周[一二三四五六日天]|星期[一二三四五六日天]"#,options:.regularExpression)==nil else{return nil}
            let delivery=raw.range(of:#"发给|交给|汇报给|提交给|传给|寄给|发送|提交|投稿|上交"#,options:.regularExpression) != nil
            let simulation=["仿真","模拟","计算","建模","COMSOL","MATLAB"].contains(where:raw.localizedCaseInsensitiveContains)
            let writing=["论文","章节","写作","修稿","返修","草稿","初稿","摘要","报告","开题"].contains(where:raw.contains)
            let analysis=["分析","对比","绘图","画图","结果","数据"].contains(where:raw.contains)
            let literature=["文献","论文阅读","综述","查资料"].contains(where:raw.contains)
            guard simulation || writing || delivery || analysis || literature ||
                    raw.range(of:#"完成|整理|修改|撰写|写|复习|阅读|学习|准备|实验|核对|复现|调试|代码|编程|组会|PPT|课件|训练|跑步|健身|运动|打印|校对|备份"#,options:.regularExpression) != nil else{return nil}
            let title=raw
            let domain:LifeDomain = delivery || writing || analysis || simulation ? .research:literature ? .horizon:LifeDomain.classify(raw)
            var prerequisite:Int?
            if linked || (sequence && !steps.isEmpty) || delivery || (analysis && !simulation) {prerequisite=steps.indices.last}
            if (delivery || analysis) && ["结果","数据","仿真"].contains(where:raw.contains),
               let upstream=steps.lastIndex(where:{step in ["仿真","计算","模拟","数据","分析","绘图","实验"].contains(where:step.title.contains)}) {
                prerequisite=upstream
            }
            if delivery {priority=1}
            let checklist:[String]
            if delivery {checklist=["核对版本和收件人","检查附件，亲自提交"]}
            else if simulation {checklist=["核对参数和边界条件","运行计算并保存日志","检查结果是否收敛"]}
            else if literature {checklist=["筛选相关资料","摘录证据和出处","记下可用于课题的结论"]}
            else if writing {checklist=["确定本节要回答的问题","补齐论证和图表","核对引用并校读"]}
            else if analysis {checklist=["核对数据和单位","检查异常值并整理结果"]}
            else {checklist=[]}
            steps.append(Step(title:title,domain:domain,minutes:minutes ?? (delivery ? 15:nil),after:after,deadline:deadline,
                              dependency:prerequisite,priority:priority,subtasks:checklist,delivery:delivery))
        }
        guard !steps.isEmpty,steps.count+(exercise==nil ? 0:1)>=2,steps.count<=10 else{return nil}
        // Bring the deadline of each prerequisite forward. A dependent task can
        // start only once a planned predecessor has ended.
        for i in steps.indices.reversed() {
            guard let upstream=steps[i].dependency else{continue}
            let boundary=steps[i].deadline.addingTimeInterval(-Double((steps[i].minutes ?? 5)+5)*60)
            if boundary<steps[upstream].deadline {steps[upstream].deadline=boundary}
        }
        let key=LocalClock.day(rolling ? first:mondayOfWeek,calendar)+" · "+String(steps[0].title.prefix(36))
        return Self(firstDay:first,end:limit,goal:key,steps:steps,daily:exercise,
                    wantsAdvice:has(#"只给建议|先给建议|先出方案|先列计划"#))
    }
}
