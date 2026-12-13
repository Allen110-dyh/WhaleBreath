import Foundation

struct CalendarFold: Codable, Equatable {
    struct Period: Codable, Equatable {
        var start: Int
        var end: Int

        // Clock minutes in local time. Midnight splits a cross-day preference.
        var intervals:[Range<Int>] {
            guard (0..<1440).contains(start),(0...1440).contains(end),start != end else{return []}
            if start<end {return [start..<end]}
            return [0..<end,start..<1440].filter{!$0.isEmpty}
        }
    }
    var enabled=true
    var periods=[Period(start:0,end:480)]

    static func label(_ minute:Int)->String {String(format:"%02d:%02d",minute/60,minute%60)}

    func freeIntervals(excluding busy:[Range<Int>])->[Range<Int>] {
        guard enabled else{return []}
        var result:[Range<Int>]=[]
        for part in periods.flatMap(\.intervals).sorted(by:{$0.lowerBound<$1.lowerBound}) {
            if let last=result.last,last.upperBound>=part.lowerBound {
                result[result.count-1]=last.lowerBound..<max(part.upperBound,last.upperBound)
            } else {result.append(part)}
        }
        for range in busy where !range.isEmpty {
            result=result.flatMap { slot -> [Range<Int>] in
                guard slot.overlaps(range) else{return [slot]}
                var pieces:[Range<Int>]=[]
                if slot.lowerBound<range.lowerBound {pieces.append(slot.lowerBound..<range.lowerBound)}
                if slot.upperBound>range.upperBound {pieces.append(range.upperBound..<slot.upperBound)}
                return pieces
            }
        }
        return result
    }
}

/// The hour scale and every day column use the same coordinate transforms.
struct CalendarAxis: Equatable {
    static let hourHeight=50.0
    static let rulerWidth=54.0
    let pointsPerHour:Double
    private var scale:Double {pointsPerHour/60}
    struct Band:Identifiable, Equatable {
        let range:Range<Int>
        let y:Double
        let height:Double
        var id:Range<Int>{range}
        var label:String {CalendarFold.label(range.lowerBound)+" – "+CalendarFold.label(range.upperBound)}
        let saving:Double
    }
    let bands:[Band]
    let height:Double

    init(folding:CalendarFold,busy:[Range<Int>]=[],expanded:Bool=false,pointsPerHour:Double=Self.hourHeight) {
        let scale=max(30,pointsPerHour)/60
        self.pointsPerHour=scale*60
        var savings=0.0
        var collapsed:[Band]=[]
        if !expanded {
            for range in folding.freeIntervals(excluding:busy) {
                let original=Double(range.count)*scale
                let band=Band(range:range,y:Double(range.lowerBound)*scale-savings,height:min(28,original*0.56),saving:original-min(28,original*0.56))
                collapsed.append(band)
                savings+=band.saving
            }
        }
        bands=collapsed
        height=1440*scale-savings
    }
    func y(_ minute:Double)->Double {
        var offset=0.0
        for band in bands {
            if minute<=Double(band.range.lowerBound) {break}
            if minute<Double(band.range.upperBound) {
                return band.y+(minute-Double(band.range.lowerBound))/Double(band.range.count)*band.height
            }
            offset+=band.saving
        }
        return minute*scale-offset
    }
    func minute(_ y:Double)->Double? {
        var offset=0.0
        for band in bands {
            if y<band.y {break}
            if y<band.y+band.height {return nil}
            offset+=band.saving
        }
        return (y+offset)/scale
    }
    func crossesFold(_ start:Double,_ end:Double)->Bool {
        bands.contains{min(start,end)<$0.y+$0.height && max(start,end)>$0.y}
    }
    var hours:[Int] {
        (0..<24).filter{hour in
            let t=hour*60
            return !bands.contains{$0.range.contains(t) || ($0.range.lowerBound>t && $0.range.lowerBound-t<20)}
        }
    }
    // Always keep a complete half-hour row around timed content, including short reminders.
    static func occupied(start:Date,end:Date?,on day:Date,layout:PlanningCalendar)->Range<Int>? {
        let lower=layout.minute(of:start,relativeTo:day)
        let upper=layout.minute(of:end ?? start.addingTimeInterval(1800),relativeTo:day)
        guard lower<1440,upper>0 || start>=layout.calendar.startOfDay(for:day) else{return nil}
        let from=Int(floor(lower/30))*30
        let to=min(1440,Int(ceil(max(upper,lower+1)/30))*30)
        return from..<max(to,from)
    }
}

struct TimelineDay:Identifiable {
    let day:Date
    let placements:[CalendarPlacement]
    let events:[CalendarItem]
    let busy:[Range<Int>]
    var id:Date{day}
    init(day:Date,layout:PlanningCalendar,items:[PlannedItem],events:[CalendarItem],includeCompleted:Bool=false) {
        self.day=day
        placements=layout.timedPlacements(on:day,items:items,includeCompleted:includeCompleted)
        self.events=events.filter{!$0.allDay && $0.start != nil}
        busy=placements.compactMap{CalendarAxis.occupied(start:$0.start,end:$0.end,on:day,layout:layout)}
            + self.events.compactMap{event in
                guard let start=event.start else{return nil}
                return CalendarAxis.occupied(start:start,end:event.end,on:day,layout:layout)
            }
    }
}
