import Foundation
import Combine

enum UsageFormat {
    static func duration(_ seconds:Double)->String {
        let sec=max(0,Int(seconds.rounded(.down))),minutes=sec/60
        if sec==0 {return seconds>0 ? "不足1秒":"0分钟"}
        if minutes==0 {return "\(sec)秒"}
        if minutes<60 {return "\(minutes)分钟"}
        return "\(minutes/60)小时"+(minutes%60>0 ? "\(minutes%60)分钟":"")
    }
    static func time(_ date:Date,_ calendar:Calendar)->String {
        String(PlanClock.stamp(date,calendar:calendar).suffix(5))
    }
    static func range(_ row:ForegroundSpan,_ cal:Calendar)->String {
        let start=time(row.start,cal),end=cal.isDate(row.start,inSameDayAs:row.end) ? time(row.end,cal):"24:00"
        return start==end ? start:start+"–"+end
    }
}

struct AppTotal:Identifiable {
    var app:FrontApp
    var seconds:Double
    var id:String {app.bundle+"|"+app.kind.rawValue}
}

struct UsageStats {
    let rows:[ForegroundSpan]
    let apps:[AppTotal]
    let active:Double
    let absent:Double
    let research:Double
    var top:AppTotal? {apps.first}
    var allPurposes:[AppTotal] {
        let totals=Dictionary(grouping:rows,by:{$0.app.kind.defaultPurpose})
        return totals.map{AppTotal(app:$0.key.anonymous,seconds:$0.value.reduce(0){$0+$1.seconds})}
            .sorted{a,b in a.seconds==b.seconds ? a.id<b.id:a.seconds>b.seconds}
    }
    var rest:Double {rows.filter{$0.app.kind == .rest}.reduce(0){$0+$1.seconds}}
    init(_ rows:[ForegroundSpan]) {
        self.rows=rows
        var totals=[FrontApp:Double](),active=0.0,absent=0.0,tools=0.0
        for row in rows {
            if row.app.kind.absent {absent+=row.seconds;continue}
            active+=row.seconds
            if row.app.kind.researchTool {tools+=row.seconds}
            totals[row.app,default:0]+=row.seconds
        }
        self.active=active;self.absent=absent;research=tools
        apps=totals.map{AppTotal(app:$0.key,seconds:$0.value)}.sorted{
            if $0.seconds != $1.seconds {return $0.seconds>$1.seconds}
            return $0.id<$1.id
        }
    }
    var summary:String? {
        guard active>=60,let top else{return nil}
        return "电脑活动"+UsageFormat.duration(active)+"，其中"+top.app.name+UsageFormat.duration(top.seconds)
    }
    /// Only count the union of scheduled intervals, including when plans overlap.
    func outside(_ blocks:[DateInterval])->Double {
        let sorted=blocks.sorted{$0.start<$1.start}
        var outside=0.0
        for row in rows where !row.app.kind.absent {
            var cursor=row.start
            for block in sorted where block.end>cursor && block.start<row.end {
                outside+=max(0,block.start.timeIntervalSince(cursor))
                cursor=max(cursor,block.end)
                if cursor>=row.end {break}
            }
            outside+=max(0,row.end.timeIntervalSince(cursor))
        }
        return outside
    }
    func dominant(_ app:String)->Double {
        apps.filter{$0.app.name.localizedCaseInsensitiveContains(app)}.reduce(0){$0+$1.seconds}
    }
}

/// Learned on device from multiple days. Never labels a task complete or alters a timed task.
struct UsagePattern:Equatable {
    var hour:Int?
    var sampleDays=0
    var minutesByTask=[String:Int]()
    var daysObserved=0
    var minutesByHour=[Int:Int]()
    var samplesByTask=[String:Int]()
    var prompt:String? {
        guard let hour else{return nil}
        return "近 28 天有 \(sampleDays) 天在 \(hour):00–\(hour+2):00 集中做科研。"
    }
    static func topic(_ title:String)->String? {
        if ["写作","论文","图注","摘要","审稿","返修","初稿"].contains(where:title.contains){return "写作"}
        if ["仿真","建模","数据分析","计算","代码","编程"].contains(where:title.contains){return "仿真与编程"}
        if ["文献","综述","阅读"].contains(where:title.contains){return "文献"}
        return nil
    }
    static func learn(_ rows:[ForegroundSpan],tasks:[PlannedItem],now:Date,calendar:Calendar)->Self {
        let from=calendar.date(byAdding:.day,value:-27,to:calendar.startOfDay(for:now)) ?? now
        let window=DateInterval(start:from,end:now)
        let samples=rows.filter{$0.app.kind.researchTool}.compactMap{$0.clipped(window)}
        var pattern=Self(),bins=[Int:[String:Double]](),activeDays=Set<String>()
        for row in rows where !row.app.kind.absent && row.end>from && row.start<now {
            activeDays.insert(LocalClock.day(row.start,calendar))
        }
        pattern.daysObserved=activeDays.count
        for row in samples {
            var cursor=row.start
            while cursor<row.end {
                guard let interval=calendar.dateInterval(of:.hour,for:cursor),interval.end>cursor else{break}
                let hour=calendar.component(.hour,from:cursor),end=min(row.end,interval.end)
                if hour>=6 {bins[hour/2*2,default:[:]][LocalClock.day(cursor,calendar),default:0]+=end.timeIntervalSince(cursor)}
                cursor=end
            }
        }
        var best=0.0
        for hour in bins.keys.sorted() {
            let qualifying=(bins[hour] ?? [:]).filter{$0.value>=1200}
            let total=qualifying.reduce(0.0){value,pair in
                let day=PlanClock.date(pair.key+" 00:00",calendar:calendar) ?? from
                return value+pair.value*pow(0.5,max(0,now.timeIntervalSince(day))/(14*86400))
            }
            pattern.minutesByHour[hour]=Int((bins[hour] ?? [:]).values.reduce(0,+)/60)
            if qualifying.count>=3 && total>best {
                pattern.hour=hour;pattern.sampleDays=qualifying.count;best=total
            }
        }
        var durations=[String:[String:Int]]()
        let ordered=tasks.compactMap{item->(DateInterval,String?)? in
            guard item.kind == .task,item.repeatRule==nil,!item.isAllDay,item.purpose==nil,
                  let start=item.startAt,let end=item.endAt,end>start,end>from,start<now else{return nil}
            let valid=item.isCompleted && [.research,.horizon].contains(item.domain) &&
                item.completedAt.map{$0>=start && $0<=now && $0<=end.addingTimeInterval(3600)}==true
            let upper=valid ? (item.completedAt ?? end):end
            guard upper>start else{return nil}
            return (DateInterval(start:start,end:upper),valid ? topic(item.title):nil)
        }.sorted{$0.0.start<$1.0.start}
        for (slot,key) in ordered {
            guard let key,slot.duration<=14400,slot.start>=from,
                  !ordered.contains(where:{$0.0 != slot && $0.0.start<slot.end && $0.0.end>slot.start}),
                  ordered.filter({$0.0==slot}).count==1 else{continue}
            let duration=samples.compactMap{$0.clipped(slot)}.reduce(0){$0+$1.seconds}
            if duration>=max(600,slot.duration*0.6) {
                durations[key,default:[:]][LocalClock.day(slot.start,calendar)]=Int(ceil(duration/300))*5
            }
        }
        for (key,dict) in durations where dict.count>=3 {
            pattern.samplesByTask[key]=dict.count
            let sorted=dict.values.sorted()
            pattern.minutesByTask[key]=min(120,max(15,sorted[sorted.count/2]))
        }
        return pattern
    }
}

@MainActor final class ForegroundHistory:ObservableObject {
    let store:ForegroundStore
    @Published private(set) var revision=0
    @Published private(set) var error=""
    private(set) var recent=[ForegroundSpan]()
    private(set) var pattern=UsagePattern()
    private var dateKey=""
    private var learnedAt=Date.distantPast
    private var since=Date.distantPast
    private var generation=0
    private var previousEnabled=false
    private var resolver=PurposeResolver()
    private var contextWindows:(day:Date,revision:Int,slots:[CalendarPlacement])?
    init(directory:URL?){store=ForegroundStore(directory:directory)}

    func checkpoint()async->Bool {
        do {try await store.flush(interrupt:true);return true}
        catch {failed();return false}
    }
    private func failed(){
        if error.isEmpty {error="前台使用记录读写失败，请检查可用空间和文件权限。"}
    }
    func tick(_ input:ActivitySample,engine:HabitEngine,plans:[PlannedItem],at now:Date,revision:Int=0,focusRest:Bool=false)async {
        since=engine.data.life?.smartPreferences?.learnSince ?? .distantPast
        let prefs=engine.data.life?.foregroundPreferences ?? ForegroundPreferences()
        let cal=engine.cal,key=LocalClock.day(now,cal)+"-\(prefs.keepDays)"
        let enabled=prefs.enabled && engine.s.armed && !["off","away","paper"].contains(engine.s.mode)
        let start=cal.startOfDay(for:now)
        if contextWindows?.day != start || contextWindows?.revision != revision {
            let timed=plans.filter{$0.kind == .task && $0.purpose==nil && !$0.isAllDay && $0.duration>0}
            let slots=PlanningCalendar(calendar:cal).items(on:start,in:timed).filter{!$0.item.done(on:$0.start,calendar:cal)}
            contextWindows=(start,revision,slots)
        }
        let domains=Set((contextWindows?.slots ?? []).filter{$0.start<=now && now<$0.end}.map(\.item.domain))
        let active=domains.count==1 && engine.p.automaticAttention != false ? domains.first:nil
        let app=resolver.classify(input,engine:engine,prefs:prefs,enabled:enabled,at:now,planned:active,
                                  resting:focusRest || (engine.s.restEnd ?? 0)>now.timeIntervalSince1970)
        do {
            let maintenance=key != dateKey
            if maintenance {
                try await store.maintain(now:now,days:prefs.keepDays,calendar:cal)
                dateKey=key
            }
            var updated=false
            if enabled || previousEnabled {updated=try await store.capture(app,at:now,calendar:cal)}
            previousEnabled=enabled
            let adaptive=engine.p.learningMode == .adaptive && prefs.enabled
            if !adaptive && learnedAt != .distantPast {pattern=UsagePattern();learnedAt = .distantPast}
            if updated || maintenance {
                try await refresh(now:now,calendar:cal,plans:plans,learn:adaptive)
            }
        } catch {failed()}
    }
    func refresh(now:Date,calendar:Calendar,plans:[PlannedItem],learn:Bool)async throws {
        generation+=1
        let stamp=generation
        let today=calendar.startOfDay(for:now)
        let window=DateInterval(start:calendar.date(byAdding:.day,value:-1,to:today)!,end:now)
        let rows=try await store.read(window)
        guard stamp==generation else{return}
        recent=PurposeTimeline.normalized(rows,calendar:calendar)
        if !error.isEmpty {error=""}
        revision+=1
        if learn,now.timeIntervalSince(learnedAt)>1800 {
            let from=min(now,max(since,calendar.date(byAdding:.day,value:-27,to:today)!))
            let history=try await store.read(DateInterval(start:from,end:now))
            let learned=await Task.detached(priority:.utility){
                let clipped=history.compactMap{$0.clipped(DateInterval(start:from,end:now))}
                return UsagePattern.learn(PurposeTimeline.normalized(clipped,calendar:calendar),tasks:plans,now:now,calendar:calendar)
            }.value
            if stamp==generation {pattern=learned;learnedAt=now}
        }
    }
    func day(_ date:Date,calendar:Calendar)->UsageStats {
        guard let slot=calendar.dateInterval(of:.day,for:date) else{return UsageStats([])}
        return UsageStats(recent.compactMap{$0.clipped(slot)})
    }
    func fetch(_ interval:DateInterval,calendar:Calendar = .autoupdatingCurrent,legacyNames:Bool=false)async->[ForegroundSpan] {
        do {
            let rows=try await store.read(interval)
            if legacyNames {return rows}
            return await Task.detached(priority:.userInitiated){PurposeTimeline.normalized(rows,calendar:calendar)}.value
        }
        catch {failed();return []}
    }
    func resetLearning(){
        generation+=1;learnedAt = .distantPast;pattern=UsagePattern();resolver.reset()
    }
}

extension LifeHost {
    var foregroundPrefs:ForegroundPreferences {life.foregroundPreferences ?? ForegroundPreferences()}
    var learnedUsage:UsagePattern {
        let prefs=life.smartPreferences ?? SmartPreferences()
        var pattern=settings.learningMode == .adaptive && foregroundPrefs.enabled ? foreground.pattern:UsagePattern()
        if prefs.ignoreTimePattern {pattern.hour=nil}
        if prefs.ignoreDurations {pattern.minutesByTask=[:]}
        if let manual=prefs.preferredHour,(6...22).contains(manual){pattern.hour=manual}
        pattern.minutesByTask.merge(prefs.durations){_,manual in manual}
        return pattern
    }
    func changeForeground(_ mutation:(inout ForegroundPreferences)->Void) {
        let old=foregroundPrefs
        var prefs=old;mutation(&prefs)
        guard prefs != old else{return}
        editLife{$0.foregroundPreferences=prefs}
        if old.layer != prefs.layer {return}
        foreground.resetLearning()
        Task {
            _=await foreground.checkpoint()
            do {try await foreground.store.maintain(now:Date(),days:prefs.keepDays,calendar:engine.cal)}
            catch {report("前台记录保留期限更新失败。")}
            requestTick(urgent:true)
        }
    }
    func removeUsage(_ interval:DateInterval?,app:String?=nil)async {
        do {
            if let app {try await foreground.store.forget(app)}
            else {try await foreground.store.erase(interval,calendar:engine.cal)}
            foreground.resetLearning()
            try await foreground.refresh(now:Date(),calendar:engine.cal,plans:plans,learn:settings.learningMode == .adaptive && foregroundPrefs.enabled)
            report("已删除相应的前台使用记录，原计划保持不变。")
        }catch {report("删除未完成，请检查本机存储。")}
    }
    func reviewDate(_ date:Date)->Date {
        if QuietHours.contains(date.timeIntervalSince1970,calendar:engine.cal) {
            return engine.cal.date(byAdding:.day,value:-1,to:date) ?? date
        }
        return date
    }
}
