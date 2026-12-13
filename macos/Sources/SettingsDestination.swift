import SwiftUI

/// Routes are shared by the home search field and the system-wide command palette.
enum SettingsDestination:String,CaseIterable,Identifiable {
    case appearance="通用与外观",speech="声音与播报",news="主题与来源",health="健康与作息"
    case assistant="智能管家与自由度",connection="连接设置"
    case models="选择对话模型",weekly="本周进展",notes="日记与练习",inbox="待办清单"
    var id:Self {self}
    static let tabs:[Self]=[.appearance,.speech,.news,.health,.assistant,.connection]
    static func label(_ value:String)->String {
        switch Self(rawValue:value) {
        case .news:return "早晚报"
        case .health:return "作息提醒"
        case .assistant:return "智能管家"
        default:return value
        }
    }
    private var keywords:[String] {
        switch self {
        case .appearance:return ["主题","鲸娘","糯米","松针","墨玉","跳豆","栗子","外观","深色","头像","天气","城市","启动","日历","桌面小猫","桌面宠物","宠物精灵","养猫","喂鱼","喂猫","换只猫","小猫声音","猫叫","呼噜"]
        case .speech:return ["声音","语音","音量","普通话","离线","音色","语速","Kokoro","微软","静音","提示音","麦克风","停顿时间","说完了","自动发送","语音输入","一键录音","录音快捷键","指令条快捷键","快捷键冲突","全局快捷键"]
        case .news:return ["新闻","早报","晚报","订阅","播报时间","资讯","早晚报"]
        case .health:return ["久坐","起身","提醒","起床","入睡","睡眠","喝水","护眼","专注时长","休息","作息","护肤","前台","应用记录","活动时间线","活动时段","自动归类","使用历史","App 使用","排除应用","合并提醒","语音提醒","健康语音","提醒时机"]
        case .assistant:return ["管家","自主","记忆","自动执行","撤销","免打扰"]
        case .connection:return ["ActivityWatch","隐私","共享","连接"]
        case .models:return ["模型","密钥","DeepSeek","OpenAI","Gemini","API","Ollama"]
        case .weekly:return ["周目标","进度","每周","本周","复盘"]
        case .notes:return ["日记","拉伸","微笑","呼吸","随手记","练习"]
        case .inbox:return ["待办","代办","未排期","清单"]
        }
    }
    static func matches(_ raw:String)->[Self] {
        let query=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard (2...18).contains(query.count) else{return []}
        let clean=query.replacingOccurrences(of:"设置",with:"")
        guard !clean.isEmpty else{return []}
        return Array(allCases.filter{item in
            ([item.rawValue]+item.keywords).contains{$0.localizedCaseInsensitiveContains(clean)}
        }.prefix(2))
    }
    @MainActor func show(_ host:LifeHost) {
        host.closeCommand()
        switch self {
        case .models:host.open();host.modal = .models
        case .weekly,.notes:host.healthPanel=self == .weekly ? .week:.journal;host.open(.health)
        case .inbox:host.requestedPlanMode = .list;host.open(.plan)
        default:host.settingsGroup=rawValue;host.open(.settings)
        }
    }
}

struct DestinationRow:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    let target:SettingsDestination
    var body:some View {
        Button{target.show(host)}label:{
            HStack(spacing:9){
                Image(systemName:"arrow.turn.down.right").foregroundStyle(.tint)
                Text(L(SettingsDestination.tabs.contains(target) ? "设置 · "+SettingsDestination.label(target.rawValue):target.rawValue))
                Spacer()
                Image(systemName:"chevron.right").font(.caption)
            }.frame(minHeight:26).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(L("打开"+target.rawValue))
    }
}
