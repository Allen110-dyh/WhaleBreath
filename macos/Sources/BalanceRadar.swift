import SwiftUI

extension WeekRow {
    var axisTitle:String {
        switch domain {
        case .research:return "科研推进"
        case .body:return "体能活动"
        case .selfCare:return "日常自护"
        case .joy:return "休息放松"
        case .horizon:return "阅读学习"
        }
    }
    var rateText:String {
        guard goal != nil else{return "仅保留记录，可在周目标中开启计分。"}
        func bonus(_ part:Double)->String {"+"+Self.amount(dailyLimit*part)}
        switch domain {
        case .research:
            return "成果 \(bonus(1)) · 子步骤 \(bonus(0.5)) · 专注 \(rules.researchMinutes) 分钟 \(bonus(0.5))"
        case .body:
            return "运动 \(bonus(1)) · 起身或拉伸每次 \(bonus(1/Double(rules.movement[currentDay] ?? 3)))"
        case .selfCare:
            return "每类 \(bonus(1/Double(rules.careKinds))) · 每杯水 \(bonus(1/Double(rules.careKinds*rules.waterGoal)))"
        case .joy:
            return "放松活动 \(bonus(1)) · 呼吸练习或确认休息 \(bonus(0.5))"
        case .horizon:
            return "完成阅读 \(bonus(1)) · 子步骤 \(bonus(0.5)) · 读完新闻 \(bonus(0.25))"
        }
    }
    var ruleSummary:String {
        guard let goal else{return "仅记录，未计入本周满分。"}
        let cap=Self.amount(dailyLimit)
        let extra:String
        switch domain {
        case .research:extra="只统计排定科研任务期间在工作窗口里的有效专注。按分钟累计，达到 \(rules.researchMinutes) 分钟计半天，专注每天最多计半天。"
        case .body:extra="今天累计 \(rules.movement[currentDay] ?? 3) 次起身或拉伸可计满。"
        case .selfCare:extra="每天 \(rules.careKinds) 类计满。喝水 \(rules.waterGoal) 杯合为一类。"
        default:extra=""
        }
        return "每周目标 \(goal) 天，每天最多 \(cap) 分，本周上限 20 分。"+domain.explanation+extra
    }
}

struct BalanceRadarCard:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    @ObservedObject private var store:PlanStore
    @ObservedObject private var prefs:LifePreferencesState
    @ObservedObject private var activity:LiveAttentionState
    @Environment(\.colorScheme) private var scheme
    @ViewState private var selected:LifeDomain?
    @ViewState private var editingGoals=false
    @ViewState private var logging:LifeDomain?
    @ViewState private var lastGain=""
    @ViewState private var gainID=UUID()

    init(host:LifeHost) {
        self.host=host;store=host.planStore;prefs=host.preferencesState;activity=host.attentionState
    }
    var body:some View {
        let report=host.weekProgress()
        return VStack(alignment:.leading,spacing:12) {
            CardHeading(title:"本周五维雷达",symbol:"pentagon") {
                if !lastGain.isEmpty {Text(lastGain).font(.system(size:13,weight:.semibold)).foregroundStyle(.tint)}
                Button(L("周目标")){editingGoals=true}.accessibilityIdentifier("radar.goals")
                Button{logging=selected ?? .research}label:{Label(L("补记"),systemImage:"plus")}
                    .accessibilityIdentifier("radar.log")
            }
            Divider()
            ViewThatFits(in:.horizontal) {
                HStack(spacing:20) {
                    RadarPentagon(report:report,selection:$selected)
                        .frame(minWidth:318,maxWidth:406)
                    ruleList(report).frame(minWidth:328)
                }.frame(minWidth:678)
                VStack(spacing:12) {
                    RadarPentagon(report:report,selection:$selected)
                    ruleList(report)
                }
            }
            if let row=report.rows.first(where:{$0.domain==selected}) {
                ruleDetail(row,report:report)
            } else {
                Text(L("每项满分 20 分。点维度查看加分规则和每天的明细，空心点表示待记录。"))
                    .font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }
        .lifeCard()
        .onChange(of:report.rows.map{$0.points ?? 0}) { previous,updated in
            guard !editingGoals,previous.count==updated.count else{return}
            let indices=updated.indices.filter{updated[$0]>previous[$0]+0.0001}
            if indices.count==1,let i=indices.first {
                lastGain=report.rows[i].axisTitle+" +"+WeekRow.amount(updated[i]-previous[i])
                gainID=UUID()
            }
        }
        .task(id:gainID) {
            guard !lastGain.isEmpty else{return}
            try? await Task.sleep(for:.seconds(4))
            if !Task.isCancelled {lastGain=""}
        }
        .sheet(isPresented:$editingGoals){WeekGoalEditor(host:host)}
        .sheet(item:$logging){domain in WeekRecordEditor(host:host,domain:domain)}
    }

    private func ruleList(_ report:WeekProgress)->some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(alignment:.firstTextBaseline,spacing:5){
                Text(report.rangeTitle).monospacedDigit().foregroundStyle(.secondary)
                Spacer(minLength:5)
                if report.possiblePoints>0 && report.rows.allSatisfy({$0.points==nil}) {
                    Text(L("待记录 · 满分 \(report.possiblePoints)")).font(.system(size:15,weight:.medium))
                } else if report.possiblePoints>0 {
                    Text(L("已得")).font(.system(size:13))
                    Text(WeekRow.amount(report.earnedPoints)).font(.system(size:25,weight:.semibold,design:.rounded)).monospacedDigit()
                    Text(L("/ \(report.possiblePoints) 分")).font(.system(size:14,weight:.medium))
                } else {Text(L("仅记录"))}
            }
            ForEach(report.rows){row in
                Button {
                    selected = selected==row.domain ? nil:row.domain
                }label:{
                    VStack(alignment:.leading,spacing:4){
                        HStack(spacing:7){
                            Image(systemName:row.domain.icon).frame(width:17).foregroundStyle(row.domain.ink(scheme))
                            Text(row.domain.reviewTitle).font(.system(size:14,weight:.semibold))
                            Spacer(minLength:0)
                            let gained=row.points(on:report.todayIndex)
                            if gained>0 {Text(L("今天 +"+WeekRow.amount(gained))).font(.system(size:12)).foregroundStyle(.secondary)}
                            Text(row.points==nil ? row.scoreLabel:row.scoreLabel+" / 20").monospacedDigit()
                                .foregroundStyle(row.domain.ink(scheme)).font(.system(size:14,weight:.semibold))
                            Image(systemName:selected==row.domain ? "chevron.up":"chevron.down")
                                .font(.system(size:11,weight:.medium)).foregroundStyle(.secondary)
                        }
                        Text(row.rateText).font(.system(size:13)).multilineTextAlignment(.leading)
                            .fixedSize(horizontal:false,vertical:true)
                    }.padding(.horizontal,9).padding(.vertical,6).contentShape(Rectangle())
                        .background(row.domain.ink(scheme).opacity(selected==row.domain ? 0.13:0.045),in:RoundedRectangle(cornerRadius:9))
                }.buttonStyle(.plain).accessibilityIdentifier("radar."+row.domain.rawValue)
            }
        }
    }

    private func ruleDetail(_ row:WeekRow,report:WeekProgress)->some View {
        VStack(alignment:.leading,spacing:9){
            Divider()
            HStack {
                Text(row.domain.reviewTitle+" · "+row.goalLabel).font(.headline)
                if row.goal != nil {
                    Text(row.allowanceText).font(.system(size:13,weight:.medium))
                        .foregroundStyle(row.domain.ink(scheme))
                }
                Spacer()
                Button(L("补记这一项")){logging=row.domain}.buttonStyle(.link)
            }
            Text(row.ruleSummary).font(.system(size:14)).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            if row.records.isEmpty {Text(L("还没有确认记录。"+row.domain.recordExample+"后会计入。")).foregroundStyle(.secondary)}
            ForEach(Array(row.days.sorted(by:>)),id:\.self){i in
                HStack(alignment:.firstTextBaseline) {
                    Text(LocalClock.day(report.dates[i],report.calendar).suffix(5)).monospacedDigit()
                    Text(row.recordNames(day:i)).frame(maxWidth:.infinity,alignment:.leading)
                    if row.goal != nil {
                        Text(L("+"+WeekRow.amount(row.points(on:i))+" 分")).monospacedDigit().foregroundStyle(row.domain.ink(scheme))
                    }
                }.font(.system(size:13))
            }
        }
    }
}

private struct RadarPentagon:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let report:WeekProgress
    @Binding var selection:LifeDomain?
    @Environment(\.colorScheme) private var scheme

    var body:some View {
        GeometryReader { geo in
            let center=CGPoint(x:geo.size.width/2,y:164)
            let radius=min(113,geo.size.width*0.29)
            Canvas {ctx,_ in
                let tint=Color.accentColor
                for level in 1...4 {
                    let shape=polygon(center:center,radius:radius,values:Array(repeating:Double(level)/4,count:5))
                    ctx.fill(shape,with:.color(tint.opacity(0.025)))
                    ctx.stroke(shape,with:.color(.secondary.opacity(level==4 ? 0.55:0.27)),lineWidth:level==4 ? 1.25:0.8)
                }
                for i in 0..<5 {
                    var ray=Path()
                    ray.move(to:center);ray.addLine(to:point(center,radius,i))
                    ctx.stroke(ray,with:.color(.secondary.opacity(0.31)),lineWidth:0.8)
                }
                let values=report.rows.map{($0.points ?? 0)/WeekRules.axisLimit}
                if values.contains(where:{$0>0}) {
                    let outline=polygon(center:center,radius:radius,values:values)
                    ctx.fill(outline,with:.color(tint.opacity(0.22)))
                    ctx.stroke(outline,with:.color(tint),style:StrokeStyle(lineWidth:2.4,lineJoin:.round))
                }
                for (i,row) in report.rows.enumerated() {
                    let color=row.domain.ink(scheme)
                    let p=point(center,radius*(row.points==nil ? 1:values[i]),i)
                    let r:CGFloat=selection==row.domain ? 6:4
                    let dot=Path(ellipseIn:CGRect(x:p.x-r,y:p.y-r,width:r*2,height:r*2))
                    ctx.fill(dot,with:.color(row.points==nil ? Color(nsColor:.windowBackgroundColor):color))
                    ctx.stroke(dot,with:.color(row.points==nil ? color:Color(nsColor:.windowBackgroundColor)),lineWidth:1.5)
                }
                for n in 1...4 {
                    let text=Text(String(n*5)).font(.system(size:10,weight:.medium)).foregroundColor(.secondary)
                    ctx.draw(text,at:CGPoint(x:center.x-12,y:center.y-radius*Double(n)/4+6))
                }
            }.accessibilityHidden(true).allowsHitTesting(false)
            ForEach(Array(report.rows.enumerated()),id:\.element.id){i,row in
                Button{selection = selection==row.domain ? nil:row.domain}label:{
                    VStack(spacing:1) {
                        Text(row.axisTitle).font(.system(size:13,weight:.semibold))
                        Text(L(row.points==nil ? row.scoreLabel:row.scoreLabel+" 分"))
                            .font(.system(size:13,weight:.medium)).monospacedDigit()
                    }.frame(width:84,height:40).contentShape(Rectangle())
                        .background(row.domain.ink(scheme).opacity(selection==row.domain ? 0.12:0),in:RoundedRectangle(cornerRadius:8))
                }.buttonStyle(.plain).foregroundStyle(row.domain.ink(scheme))
                    .position(labelPoint(center,radius,i,width:geo.size.width))
            }
        }.frame(height:315)
    }
    private func point(_ c:CGPoint,_ r:CGFloat,_ i:Int)->CGPoint {
        let a=Double(i)*2*Double.pi/5-Double.pi/2
        return CGPoint(x:c.x+cos(a)*r,y:c.y+sin(a)*r)
    }
    private func labelPoint(_ c:CGPoint,_ r:CGFloat,_ i:Int,width:CGFloat)->CGPoint {
        let p=point(c,r,i)
        switch i {
        case 0:return CGPoint(x:c.x,y:p.y-25)
        case 1,4:return CGPoint(x:min(width-43,max(43,p.x)),y:p.y-29)
        default:return CGPoint(x:p.x,y:p.y+28)
        }
    }
    private func polygon(center:CGPoint,radius:CGFloat,values:[Double])->Path {
        var path=Path()
        for (i,value) in values.enumerated() {
            let p=point(center,radius*value,i)
            if i==0 {path.move(to:p)} else {path.addLine(to:p)}
        }
        path.closeSubpath()
        return path
    }
}
