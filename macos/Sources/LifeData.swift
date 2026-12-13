import Foundation
import EventKit
import CoreLocation

extension WeatherReading {
    var conditions: String {
        Self.description(code)
    }
    static func description(_ code:Int)->String {
        switch code {
        case 0: return "晴"
        case 1...3: return "多云"
        case 45,48: return "有雾"
        case 51...67,80...82: return "有雨"
        case 71...77,85...86: return "有雪"
        case 95...99: return "可能有雷雨"
        default: return "天气变化中"
        }
    }
    var symbol:String {
        switch code {
        case 0: return "sun.max"
        case 45,48: return "cloud.fog"
        case 51...67,80...82: return "cloud.rain"
        case 71...77,85...86: return "cloud.snow"
        case 95...99: return "cloud.bolt.rain"
        default:return "cloud.sun"
        }
    }
    var bannerText:String {
        var hints:[String]=[]
        if apparent < 12 {hints.append("加件外套")}
        if apparent > 30 {hints.append("多喝水")}
        if (rain ?? 0)>=40 || symbol == "cloud.rain" || symbol == "cloud.bolt.rain" {hints.append("带伞")}
        let detail="\(conditions) \(Int(temperature.rounded()))°，体感 \(Int(apparent.rounded()))°"
        return ([city,detail,hints.joined(separator:"、")].filter{!$0.isEmpty}).joined(separator:" · ")
    }
    var advice: String {
        let coat = apparent < 12 ? "出门可以加件外套。" : apparent > 30 ? "出门记得补水。" : ""
        return coat + ((rain ?? 0) >= 40 ? "出门可以带把伞。" : "")
    }
}

enum WeatherService {
    private struct Places: Decodable {
        struct Row: Decodable { let name: String;let latitude,longitude: Double;let country: String? }
        let results: [Row]?
    }
    private struct Forecast: Decodable {
        struct Current: Decodable { let temperature_2m,apparent_temperature: Double;let weather_code: Int;let uv_index:Double? }
        struct Daily: Decodable {
            let precipitation_probability_max: [Int?]
            let temperature_2m_min,temperature_2m_max: [Double?]?
            let weather_code: [Int?]?
        }
        let current: Current
        let daily: Daily
    }
    private static func get<T:Decodable>(_ type: T.Type, _ base:String, _ values:[String:String],
                                         send: WhaleTransport?) async throws -> T {
        var components=URLComponents(string:base)!
        components.queryItems=values.sorted{$0.key<$1.key}.map{URLQueryItem(name:$0.key,value:$0.value)}
        guard let endpoint=components.url else{throw DeskError("天气查询地址无效。")}
        let request=URLRequest(url:endpoint,timeoutInterval:8)
        let data:Data,code:Int
        if let send {(data,code)=try await send(request,300_000)}
        else {
            let (result,response)=try await URLSession.shared.data(for:request)
            data=result;code=(response as? HTTPURLResponse)?.statusCode ?? 0
        }
        guard code==200,data.count<=300_000 else{throw DeskError("暂时取不到天气信息。")}
        return try JSONDecoder().decode(type,from:data)
    }
    static func search(_ city:String,send:WhaleTransport?=nil) async throws -> [WeatherCity] {
        let response=try await get(Places.self,"https://geocoding-api.open-meteo.com/v1/search",
                                   ["name":city,"language":"zh","count":"8"],send:send)
        return (response.results ?? []).map{WeatherCity(name:$0.name,latitude:$0.latitude,longitude:$0.longitude,country:$0.country)}
    }
    static func read(_ city:WeatherCity,now:Date=Date(),send:WhaleTransport?=nil) async throws -> WeatherReading {
        let response=try await get(Forecast.self,"https://api.open-meteo.com/v1/forecast",
                                   ["latitude":String(city.latitude),"longitude":String(city.longitude),"timezone":"auto",
                                    "current":"temperature_2m,apparent_temperature,weather_code,uv_index",
                                    "daily":"precipitation_probability_max,temperature_2m_min,temperature_2m_max,weather_code","forecast_days":"2"],send:send)
        let rain=response.daily.precipitation_probability_max
        return WeatherReading(city:city.name,temperature:response.current.temperature_2m,apparent:response.current.apparent_temperature,
                              code:response.current.weather_code,rain:rain.first ?? nil,tomorrowRain:rain.dropFirst().first ?? nil,
                              at:now.timeIntervalSince1970,tomorrowLow:response.daily.temperature_2m_min?.dropFirst().first ?? nil,
                              tomorrowHigh:response.daily.temperature_2m_max?.dropFirst().first ?? nil,
                              tomorrowCode:response.daily.weather_code?.dropFirst().first ?? nil,uvIndex:response.current.uv_index)
    }
}

@MainActor final class WeatherLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    private lazy var location=CLLocationManager()
    private var callback: ((WeatherCity?)->Void)?
    func locate(_ completion:@escaping (WeatherCity?)->Void) {
        callback=completion
        location.delegate=self
        location.desiredAccuracy=kCLLocationAccuracyKilometer
        location.requestWhenInUseAuthorization()
        if location.authorizationStatus == .authorizedAlways {
            location.requestLocation()
        }
    }
    func locationManagerDidChangeAuthorization(_ manager:CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways: if callback != nil {manager.requestLocation()}
        case .denied,.restricted: deliver(nil)
        default: break
        }
    }
    func locationManager(_ manager:CLLocationManager,didUpdateLocations locations:[CLLocation]) {
        guard let coordinates=locations.last?.coordinate else{deliver(nil);return}
        deliver(WeatherCity(name:"当前位置",latitude:(coordinates.latitude*100).rounded()/100,
                            longitude:(coordinates.longitude*100).rounded()/100,country:nil))
    }
    func locationManager(_ manager:CLLocationManager,didFailWithError error:Error) {deliver(nil)}
    private func deliver(_ city:WeatherCity?) { let finish=callback;callback=nil;finish?(city) }
}

struct CalendarItem: Identifiable, Equatable, Sendable {
    let id:String
    let title:String
    let start:Date?
    let allDay:Bool
    let kind:String
    var end:Date? = nil

    func overlaps(_ lower: Date, _ upper: Date) -> Bool {
        guard let start, start < upper else { return false }
        return start >= lower || (end ?? start) > lower
    }
}

private final class CalendarEventReader: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.whalebreath.calendar", qos: .utility)
    private lazy var store = EKEventStore()

    func add(_ row:PlannedItem,calendar:Calendar) async throws ->String {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with:Result {
                    guard let start=row.startAt,let target=self.store.defaultCalendarForNewEvents else{throw DeskError("请选择日期和可写日历。")}
                    let marker=URL(string:"whalebreath://plan/"+row.id.uuidString)!
                    let day=calendar.startOfDay(for:start)
                    let tomorrow=calendar.date(byAdding:.day,value:1,to:day) ?? day.addingTimeInterval(86400)
                    if EKEventStore.authorizationStatus(for:.event) == .fullAccess {
                        let query=self.store.predicateForEvents(withStart:day,end:tomorrow,calendars:nil)
                        if let existing=self.store.events(matching:query).first(where:{$0.url==marker}),let id=existing.eventIdentifier {return id}
                    }
                    let event=EKEvent(eventStore:self.store)
                    event.calendar=target;event.title=row.title;event.notes=row.notes;event.url=marker;event.isAllDay=row.isAllDay
                    event.startDate=row.isAllDay ? day:start
                    event.endDate=row.endAt ?? (row.isAllDay ? tomorrow:start.addingTimeInterval(1800))
                    try self.store.save(event,span:.thisEvent,commit:true)
                    guard let id=event.eventIdentifier else{throw DeskError("日历没有返回事件编号。")}
                    return id
                })
            }
        }
    }

    func events(from start: Date, to end: Date) async -> [CalendarItem] {
        await withCheckedContinuation { continuation in
            queue.async {
                guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
                    continuation.resume(returning: [])
                    return
                }
                let request = self.store.predicateForEvents(withStart: start, end: end, calendars: nil)
                let rows = self.store.events(matching: request).sorted { $0.startDate < $1.startDate }.map {
                    CalendarItem(id: $0.eventIdentifier, title: $0.title, start: $0.startDate,
                                 allDay: $0.isAllDay, kind: "日历", end: $0.endDate)
                }
                continuation.resume(returning: rows)
            }
        }
    }
}

@MainActor final class LifeCalendar {
    private lazy var store=EKEventStore()
    private let eventReader = CalendarEventReader()
    var calendarEnabled: Bool {
        let status=EKEventStore.authorizationStatus(for:.event)
        return status == .fullAccess
    }
    var remindersEnabled: Bool {
        let status=EKEventStore.authorizationStatus(for:.reminder)
        return status == .fullAccess
    }
    func enableCalendar() async throws -> Bool {try await store.requestFullAccessToEvents()}
    func enableReminders() async throws -> Bool {try await store.requestFullAccessToReminders()}
    func events(from day:Date,to end:Date) async ->[CalendarItem] {
        guard calendarEnabled else{return []}
        return await eventReader.events(from:day,to:end)
    }
    func reminders() async -> [CalendarItem] {
        guard remindersEnabled else{return []}
        let pending=store.predicateForIncompleteReminders(withDueDateStarting:nil,ending:nil,calendars:nil)
        return await withCheckedContinuation { continuation in
            store.fetchReminders(matching:pending){ rows in
                continuation.resume(returning:(rows ?? []).map {
                    CalendarItem(id:$0.calendarItemIdentifier,title:$0.title,start:$0.dueDateComponents?.date,
                                 allDay:$0.dueDateComponents?.hour == nil,kind:"提醒事项")
                })
            }
        }
    }
    func add(_ row:PlannedItem,calendar:Calendar) async throws -> String {
        if !calendarEnabled && EKEventStore.authorizationStatus(for:.event) != .writeOnly {
            guard try await store.requestWriteOnlyAccessToEvents() else {throw DeskError("需要允许小鲸把这项安排写到日历。")}
        }
        return try await eventReader.add(row,calendar:calendar)
    }
}
