import AppKit
import SwiftUI

extension LifeHost {
    func applyRuntimePreferences(){
        let previous=preferencesState.settings
        if previous.language != settings.language {
            stopSpeech();AppStrings.configure(settings.language);updateLanguage();objectWillChange.send()
        }
        if previous.quietSchedule != settings.quietSchedule {
            QuietHours.configure(settings.quietSchedule)
            refreshQuietPolicy()
        }
    }
    func updateLanguage(){
        let menu=NSApp.mainMenu?.items.first?.submenu
        menu?.title=L("鲸鲸有条")
        for item in menu?.items ?? [] {
            if item.keyEquivalent=="h" {item.title=L("隐藏鲸鲸有条")}
            if item.keyEquivalent=="q" {item.title=L("退出鲸鲸有条")}
        }
        NSApp.windows.filter{$0.title=="鲸鲸有条" || $0.title=="WhaleFlow"}.forEach{$0.title=L("鲸鲸有条")}
    }
}
struct AppLanguagePicker:View {
    @ObservedObject var host:LifeHost
    @ObservedObject private var localization=AppLanguageState.shared
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Picker(L("界面语言"),selection:Binding(get:{host.settings.language ?? "zh"},set:{value in host.editPrefs{$0.language=value}})){
                Text("中文").tag("zh")
                Text("English").tag("en")
            }
            Text(L("更改语言不会翻译或改写你的计划、笔记和对话。")).font(.caption).foregroundStyle(.secondary)
        }
    }
}
