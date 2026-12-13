import Foundation

/// Local operations that do not need a network round trip or a model credential.
enum AppCommand:Equatable {
    case calendar(PlanCalendarMode)
    case folding(Bool)
    case fold(CalendarFold.Period,append:Bool)
    case voice(VoicePersona)
    case offline(VoicePersona?)
    case speed(Double)
    case voicePause(Double?)
    case cat(CatVisibility)
    case chooseCat(CatCoat)
    case chooseTheme(WhaleTheme)
    case careVoice(Bool)
    case careTiming(CareTiming)
    case careStatus
    case inspect
    case models
    case settings(String)
    case page(LifeSection)
    case health(HealthPanel)
    case read(RoutineKind)

    static func parse(_ raw:String)->Self? {
        var text=raw.filter{!$0.isWhitespace && !"，。！!".contains($0)}
        guard text.count<=100 else{return nil}
        for prefix in ["麻烦你","请","帮我","给我"] where text.hasPrefix(prefix) {text.removeFirst(prefix.count)}
        for theme in WhaleTheme.allCases {
            let names=[theme.character,theme.scene,theme.character+theme.scene]+(theme == .tide ? ["二次元鲸娘"]:[])
            for name in names where ["切换到","换成","切换成","使用"].contains(where:{text==$0+name+"主题" || text=="主题"+$0+name}) {
                return .chooseTheme(theme)
            }
        }
        if let cat=CatCoat.allCases.first(where:{cat in
            ["让"+cat.name+"来陪我","叫"+cat.name+"出来","小猫换成"+cat.name,"换成"+cat.name+"陪我"].contains(text)
        }) {return .chooseCat(cat)}
        if text.trimmingCharacters(in:.punctuationCharacters).agendaHas(#"^(?:(?:查看|检查|查一下|看看)?(?:健康|休息|日常|喝水|护眼|久坐)?提醒状态|下(?:一)?次(?:提醒|喝水|护眼|休息)(?:是)?(?:什么时候|几点)|(?:为什么|为啥|怎么).{0,9}(?:不提醒|没提醒|还不提醒).{0,18})$"#) {return .careStatus}
        switch text {
        case "显示小猫","叫小猫出来","打开桌面小猫","显示桌面宠物":return .cat(.desktop)
        case "隐藏小猫","关闭桌面小猫","隐藏桌面宠物":return .cat(.hidden)
        case "小猫只在休息时出现","休息时再叫小猫":return .cat(.breaks)
        case "打开休息语音提醒","开启健康语音提醒","打开喝水护眼语音提醒":return .careVoice(true)
        case "关闭休息语音提醒","关闭健康语音提醒","关闭喝水护眼语音提醒":return .careVoice(false)
        case "只在休息时提醒","喝水护眼只在休息时提醒":return .careTiming(.rest)
        case "恢复日常提醒","开启智能提醒","切换到智能提醒","开启智能合并提醒","开启喝水护眼拉伸提醒":return .careTiming(.smart)
        case "休息或空闲时提醒","休息或空闲时再提醒":return .careTiming(.restOrIdle)
        case "关闭日常提醒":return .careTiming(.off)
        case "现在用的什么模型","现在什么声音","现在是哪款模型","我在用哪个模型":return .inspect
        case "选择模型","打开模型选择","换模型","切换模型","更换对话模型","更换模型","模型设置","打开模型设置":return .models
        case "用本地语音","开启本地语音","用离线语音","切换到离线普通话","切换到本地语音","用本地模型播报":return .offline(nil)
        case "现在用的是什么模型","当前模型","当前音色","我的播报设置","小鲸当前设置","查看当前设置","现在用的什么音色","当前语速":return .inspect
        case "看周计划","打开周计划","打开周视图","查看周视图","切换到周视图":return .calendar(.week)
        case "打开待办","打开待办清单","打开代办","打开清单":return .calendar(.list)
        case "打开三日视图","查看三日视图","打开三天计划","切换到三日视图":return .calendar(.three)
        case "打开月视图","查看月历","打开月历":return .calendar(.month)
        case "打开课题","打开课题视图":return .calendar(.projects)
        case "打开计划","查看计划":return .page(.plan)
        case "打开今日","回到首页":return .page(.today)
        case "打开健康与成长","查看健康记录","查看习惯":return .health(.today)
        case "打开周目标","查看周目标","打开本周进展","查看本周进展":return .health(.week)
        case "打开日记","打开随手记","打开练习","打开日记与练习":return .health(.journal)
        case "打开声音设置","打开语音设置","设置声音":return .settings("声音与播报")
        case "打开订阅设置","打开新闻设置":return .settings("主题与来源")
        case "打开外观设置","打开主题设置":return .settings("通用与外观")
        case "打开早报","查看早报":return .read(.morning)
        case "打开晚报","查看晚报":return .read(.evening)
        case "展开全天","展开全部时段","取消时段折叠","关闭时段折叠","取消夜间折叠","展开夜间时段":return .folding(false)
        case "恢复时段折叠","开启时段折叠","折叠夜间时段","开启夜间折叠":return .folding(true)
        case "正常语速","恢复正常语速","语速恢复正常":return .speed(1)
        case "手动发送语音","语音改成手动发送","关闭语音自动发送","等我说完再发":return .voicePause(nil)
        case "恢复语音停顿","恢复语音自动发送","恢复默认停顿":return .voicePause(TurnTiming.standard)
        default: break
        }
        if let match=captures(#"^(?:把|将)?(?:语音|说话|对话)?(?:输入)?(?:停顿|等待)(?:时间)?(?:设为|设置为|改为|改成|调成|调到|等)?([一二三四五六七八九十]|\d+(?:\.[0-9])?)秒(半)?(?:再发|再发送|后发送)?$"#,text) {
            let zh:[String:Double]=["一":1,"二":2,"三":3,"四":4,"五":5,"六":6,"七":7,"八":8,"九":9,"十":10]
            if let base=Double(match[0]) ?? zh[match[0]] {
                let delay=base+(text.contains("秒半") ? 0.5:0)
                if TurnTiming.limits.contains(delay) {return .voicePause(delay)}
            }
        }
        if let match=captures(#"^(?:把)?(?:播报)?语速(?:设为|调成|调整为|调到|改为|改成)?(\d(?:\.\d{1,2})?)倍?$"#,text),
           let value=Double(match[0]),(0.65...1.70).contains(value) {return .speed(value)}
        if let match=captures(#"^(?:把)?(?:微软|播报|语音|声音|音色|男声|女声|说话的声音)*(?:换成|切换到|改成|换到|选用|使用|用)(?:微软)?(云扬|云希|云健|晓晓慢读|晓晓|晓伊)(?:播报|朗读|的声音|音色)?$"#,text) {
            let lookup:[String:VoicePersona]=["云扬":.uncleFu,"云希":.dylan,"云健":.eric,"晓晓慢读":.sohee,"晓晓":.serena,"晓伊":.vivian]
            if let persona=lookup[match[0]] {return .voice(persona)}
        }
        if let m=captures(#"^(?:把)?(?:声音|音色|语音)?(?:换成|切换到|改成|用)(?:本地|离线)(男声|女声)([一二三123]?)(?:朗读|播报)?$"#,text) {
            let options:[VoicePersona]=m[0]=="男声" ? [.uncleFu,.dylan,.eric]:[.serena,.vivian,.sohee]
            return .offline(options[(DeskLanguage.number(m[1]) ?? 1)-1])
        }
        if text.hasSuffix("？") || text.hasSuffix("?") {return parseQuery(String(text.dropLast()))}
        let pattern=#"^(?:把|将)?(?:计划里|日历里|每天|三日和周视图|三日视图|周视图)*(再折叠|添加折叠时段|折叠|收起|隐藏|折叠时段设为)?(.+?)(?:到|至|–|—|-|~|～)(.+?)(?:的?空闲时段|的?时间段|的?时段|的?时间)?(折叠起来|折叠|收起|隐藏)?$"#
        if let fields=captures(pattern,text),(!fields[0].isEmpty || !fields[3].isEmpty),
           let start=minute(fields[1]),let end=minute(fields[2]),start != end {
            return .fold(.init(start:start,end:end),append:["再折叠","添加折叠时段"].contains(fields[0]))
        }
        return nil
    }

    private static func parseQuery(_ input:String)->Self? {
        if ["现在用的是什么模型","当前模型","当前音色","当前语速","现在用的什么音色","现在用的什么模型"].contains(input) {return .inspect}
        return nil
    }
    private static func minute(_ raw:String)->Int? {
        let pattern=#"^(?:次日|第二天)?(凌晨|午夜|早上|早晨|上午|中午|下午|晚上|夜里)?([0-9零〇一二两三四五六七八九十]{1,3})(?:[:：点时])([0-9零〇一二两三四五六七八九十半]{0,3})分?$"#
        guard let fields=captures(pattern,raw),var h=DeskLanguage.number(fields[1]),
              let m=fields[2].isEmpty ? 0:fields[2]=="半" ? 30:DeskLanguage.number(fields[2]),
              h<=24,m<60,h != 24 || m==0 else{return nil}
        if ["下午","晚上","夜里"].contains(fields[0]),h<12 {h+=12}
        else if ["晚上","凌晨","午夜","夜里"].contains(fields[0]),h==12 {h=0}
        else if fields[0]=="中午",h<6 {h+=12}
        return (h%24)*60+m
    }
    private static func captures(_ pattern:String,_ text:String)->[String]? {
        guard let expression=try? NSRegularExpression(pattern:pattern),
              let m=expression.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) else{return nil}
        return (1..<m.numberOfRanges).map{ i in
            guard let range=Range(m.range(at:i),in:text) else{return ""}
            return String(text[range])
        }
    }
}

extension LifeHost {
    func applyButlerPatch(_ patch:ButlerPatch)throws {
        guard ButlerProfile(life,settings)==patch.before else{throw DeskError("设置已变化，未覆盖你刚做的修改。")}
        var next=life,prefs=settings
        patch.after.write(life:&next,prefs:&prefs)
        if next.desktopCat != life.desktopCat {catSounds.stop()}
        engine.data.settings=prefs
        editLife{$0=next}
        if patch.keys.contains(.speechVolume) {speech.setVolume(patch.after.voiceSettings.volume)}
        if let cat=next.desktopCat {
            companion.applyCoat(cat)
            if cat.visibility == .hidden {companion.hide()}
        }
        guard ButlerProfile(life,settings)==patch.after else{throw DeskError("没有读回预期设置，请检查当前选项。")}
        requestTick(urgent:true)
    }
    var assistantStatus:[String:String] {
        let prefs=life.speech ?? SpeechPreferences()
        let fold=life.calendarFold ?? CalendarFold()
        let times=fold.periods.filter{$0.start != $0.end}.map{CalendarFold.label($0.start)+"–"+CalendarFold.label($0.end)}
        return ["声音":prefs.name(for:prefs.conversationVoice),"早晚报声音":prefs.name(for:prefs.persona(briefing:true)),
                "语速":String(format:"%.2f",prefs.rate),"静音":silent() ? "是":"否",
                "时间轴折叠":fold.enabled && !times.isEmpty ? times.joined(separator:"、"):"已关闭",
                "新闻采集":briefPrefs.collectsNews ? "开启":"暂停","页面":section.rawValue,
                "自动排程":canPlanAutomatically ? "开启":"仅建议或暂停",
                "弹性排程":smartPrefs.autoAdjust ? "开启":"关闭",
                "科研档案":"计划 → 课题","运动导入":"健康与成长 → 今日习惯",
                "模型":settings.cloudEnabled ? settings.assistantModel:"本地模式"]
    }

    func handleAppCommand(_ request:String)->Bool {
        guard let command=AppCommand.parse(request) else{return false}
        let original=ButlerProfile(life,settings)
        let response:String
        switch command {
        case .chooseTheme(let theme):
            selectTheme(theme)
            response="已切换到「"+theme.name+"」。"
        case .chooseCat(let cat):
            configureCat(syncTheme:true){$0.coat=cat;$0.visibility = .desktop;$0.asleep=false}
            response="换"+cat.name+"来陪你了。"
        case .cat(let visibility):
            configureCat{$0.visibility=visibility}
            response="桌面小猫已设为「"+visibility.rawValue+"」。"
        case .careVoice(let enabled):
            editLife{$0.careVoice=enabled}
            requestTick(urgent:true)
            response=enabled ? (engine.careTiming == .off ? "语音开关已打开，日常提醒当前已暂停。":"已打开合并休息提醒的语音播报，午夜至早上九点保持静音。"):"休息提醒已关闭语音。"
        case .careTiming(let timing):
            editLife{$0.careTiming=timing}
            requestTick(urgent:true)
            response="已将日常提醒设为「"+timing.rawValue+"」。"
        case .careStatus:
            response=careSummary(at:Date().timeIntervalSince1970)
        case .inspect:
            let status=assistantStatus
            response=["模型","声音","早晚报声音","语速","时间轴折叠","新闻采集"].compactMap{key in
                status[key].map{key+" · "+$0}
            }.joined(separator:"\n")
        case .models:open();modal = .models;return true
        case .page(let value):open(value);return true
        case .health(let page):healthPanel=page;open(.health);return true
        case .read(let kind):showBrief(kind);return true
        case .settings(let group):settingsGroup=group;open(.settings);return true
        case .calendar(let mode):
            requestedPlanMode=mode
            open(.plan)
            return true
        case .folding(let enabled):
            var fold=life.calendarFold ?? CalendarFold()
            if enabled && fold.periods.isEmpty {fold=CalendarFold()}
            fold.enabled=enabled
            response=enabled ? "已折叠空闲时段，有安排的时间会保留。":"三日和周视图已展开全天。"
            changeAppSetting(response,calendar:fold)
        case .fold(let period,let append):
            var fold=life.calendarFold ?? CalendarFold()
            fold.enabled=true
            if !append {fold.periods=[]}
            if !fold.periods.contains(period){fold.periods.append(period)}
            response="已折叠 "+CalendarFold.label(period.start)+" 至 "+CalendarFold.label(period.end)+" 的空闲时间。"
            changeAppSetting(response,calendar:fold)
        case .offline(let persona):
            var prefs=life.speech ?? SpeechPreferences()
            prefs.selectEngine(.offline)
            if let persona {prefs.conversationVoice=persona;prefs.briefingVoice=persona;prefs.separateBriefing=false}
            response="已切换到离线普通话，当前使用"+prefs.name(for:prefs.conversationVoice)+"。"
            changeAppSetting(response,speech:prefs)
        case .voice(let persona):
            var prefs=life.speech ?? SpeechPreferences()
            prefs.useEdge();prefs.conversationVoice=persona;prefs.briefingVoice=persona;prefs.separateBriefing=false
            response="对话、提醒和早晚报已统一使用微软"+String(EdgeVoice.profile(persona).name.prefix(2))+"。"
            changeAppSetting(response,speech:prefs)
        case .speed(let value):
            var prefs=life.speech ?? SpeechPreferences()
            prefs.rate=value
            response="播报语速已设为"+String(format:"%.2f",value)+"倍。"
            changeAppSetting(response,speech:prefs)
        case .voicePause(let seconds):
            var prefs=life.speech ?? SpeechPreferences()
            prefs.manualVoiceSend=seconds==nil;prefs.timingConfigured=true
            if let seconds {prefs.silence=seconds;response="下次语音输入将等 "+String(format:"%.1f",seconds)+" 秒再发送。"}
            else {response="语音输入已改为点「说完了」发送。"}
            changeAppSetting(response,speech:prefs)
        }
        let key:ButlerField?
        switch command {
        case .chooseCat,.chooseTheme:key = .theme
        case .voice,.offline:key = .voice
        case .speed:key = .rate
        case .voicePause:key = .pause
        case .cat:key = .catDisplay
        case .careVoice:key = .careVoice
        case .careTiming:key = .careTiming
        default:key=nil
        }
        let undo=key.flatMap{assistant.recordLocalSetting($0,from:original,to:ButlerProfile(life,settings))}
        assistant.showAgendaResult(response,request:request,localOnly:undo != nil,operation:undo)
        return true
    }
}
