import SwiftUI

struct EveningUsageCard:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    let day:Date
    let stats:UsageStats
    let inspect:()->Void
    private var calendar:Calendar{host.engine.cal}
    var body:some View {
        let plan=TimelineDay(day:day,layout:PlanningCalendar(calendar:calendar),
                             items:host.plans.filter{$0.purpose==nil && !$0.isAllDay},
                             events:calendar.isDateInToday(day) ? host.agenda.events:[],includeCompleted:true)
        let extra=stats.outside(UsageWindow.list(plan).map(\.range))
        return VStack(alignment:.leading,spacing:11){
            CardHeading(title:"时间复盘",symbol:"clock.arrow.circlepath"){
                Text(String(LocalClock.day(day,calendar).suffix(5))).foregroundStyle(.secondary)
                Button(L("时段明细"),action:inspect).buttonStyle(.link)
            }
            ViewThatFits(in:.horizontal) {
                HStack(spacing:28){figures(extra)}.fixedSize()
                LazyVGrid(columns:[GridItem(.adaptive(minimum:130),alignment:.leading)],alignment:.leading,spacing:9){figures(extra)}
            }
            if stats.active>0 {
                GeometryReader{geo in
                    HStack(spacing:0){
                        ForEach(stats.apps){item in
                            Rectangle().fill(item.app.kind.hue.opacity(0.83))
                                .frame(width:geo.size.width*item.seconds/stats.active)
                                .help(item.app.name+" · "+UsageFormat.duration(item.seconds))
                        }
                    }.clipShape(Capsule())
                }.frame(height:8).accessibilityHidden(true)
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:17){
                        ForEach(stats.apps.prefix(5)){item in
                            Label(item.app.name+" "+UsageFormat.duration(item.seconds),systemImage:item.app.kind.icon)
                                .labelStyle(.titleAndIcon).font(.system(size:13))
                        }
                    }
                }
            }
            if let hint=host.learnedUsage.prompt {
                Text(L(hint)).font(.system(size:14)).fixedSize(horizontal:false,vertical:true)
            }
            Text(L("按实际用途分配时间，等待和离席单列。计划外也可能有临时工作。"))
                .font(.system(size:13)).foregroundStyle(.secondary)
        }.lifeCard(compact:true)
    }
    @ViewBuilder private func figures(_ outside:Double)->some View {
        metric("电脑活动",stats.active)
        metric("科研",stats.research)
        metric("计划外使用",outside)
        metric("休息",stats.rest)
        if stats.absent>stats.rest {metric("等待或离席",stats.absent-stats.rest)}
    }
    private func metric(_ title:String,_ value:Double)->some View {
        VStack(alignment:.leading,spacing:4){
            Text(title).font(.system(size:13)).foregroundStyle(.secondary)
            Text(UsageFormat.duration(value)).font(.system(size:18,weight:.semibold,design:.rounded)).monospacedDigit()
        }
    }
}
