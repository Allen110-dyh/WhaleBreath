import SwiftUI

struct QuietScheduleEditor:View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    private func clock(_ start:Bool)->Binding<Date> {
        Binding(get:{
            let text=start ? host.settings.quietStart ?? "00:00":host.settings.quietEnd ?? "09:00"
            let m=QuietSchedule.minute(text) ?? (start ? 0:540)
            return host.engine.cal.date(bySettingHour:m/60,minute:m%60,second:0,of:Date()) ?? Date()
        },set:{date in
            let m=LocalClock.minute(date,host.engine.cal),text=String(format:"%02d:%02d",m/60,m%60)
            host.editPrefs{if start {$0.quietStart=text}else{$0.quietEnd=text}}
        })
    }
    var body:some View {
        HStack(spacing:18){
            DatePicker(L("开始"),selection:clock(true),displayedComponents:.hourAndMinute)
            DatePicker(L("结束"),selection:clock(false),displayedComponents:.hourAndMinute)
        }
    }
}
