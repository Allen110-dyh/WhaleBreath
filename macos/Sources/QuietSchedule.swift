import Foundation

struct QuietSchedule:Codable,Equatable,Sendable {
    var enabled:Bool
    var start:String
    var end:String
    init(enabled:Bool=true,start:String="00:00",end:String="09:00"){
        self.enabled=enabled
        self.start=Self.minute(start)==nil ? "00:00":start
        self.end=Self.minute(end)==nil ? "09:00":end
    }
    static func minute(_ text:String)->Int? {
        let bits=text.split(separator:":",omittingEmptySubsequences:false)
        guard bits.count==2,bits[0].count==2,bits[1].count==2,
              let h=Int(bits[0]),let m=Int(bits[1]),(0..<24).contains(h),(0..<60).contains(m) else{return nil}
        return h*60+m
    }
    var startMinute:Int {Self.minute(start)!}
    var endMinute:Int {Self.minute(end)!}
    func contains(minute:Int)->Bool {
        guard enabled else{return false}
        let m=((minute%1440)+1440)%1440,a=startMinute,b=endMinute
        if a==b{return true}
        return a<b ? m>=a && m<b:m>=a || m<b
    }
    func contains(_ date:Date,calendar:Calendar)->Bool {contains(minute:LocalClock.minute(date,calendar))}
    func nextBoundary(after date:Date,calendar:Calendar)->Date? {
        guard enabled,start != end else{return nil}
        return LocalClock.next(contains(date,calendar:calendar) ? end:start,rule:"daily",after:date,cal:calendar)
    }
    func nextStart(after date:Date,calendar:Calendar)->Date? {
        guard enabled,start != end else{return nil}
        return LocalClock.next(start,rule:"daily",after:date,cal:calendar)
    }
}

extension Settings {
    var quietSchedule:QuietSchedule {QuietSchedule(enabled:quietEnabled != false,start:quietStart ?? "00:00",end:quietEnd ?? "09:00")}
}
