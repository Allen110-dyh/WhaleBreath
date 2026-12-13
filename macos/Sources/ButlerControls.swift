import Foundation

/// Only these fields can cross the assistant / settings boundary. No defaults
/// keys, file paths, account settings, system controls or scripts are accepted.
enum ButlerField:String,CaseIterable,Sendable {
    case speechVolume, cueVolume, catVolume, rate, voice, briefingVoice, pause
    case theme, appearance, catDisplay, catSounds, careVoice, careTiming
    case focusMinutes, focusBreak, workMinutes, restMinutes, waterGoal, exerciseGoal
    case wake, workStart, sleep, motion, spokenReminders, autoPlan
    case quietStart,quietEnd,quietEnabled,language

    var title:String {
        switch self {
        case .quietStart:return "静音开始"
        case .quietEnd:return "静音结束"
        case .quietEnabled:return "定时静音"
        case .language:return "界面语言"
        case .speechVolume:return "播报音量"
        case .cueVolume:return "提示音量"
        case .catVolume:return "小猫音量"
        case .rate:return "语速"
        case .voice:return "对话与提醒音色"
        case .briefingVoice:return "早晚报音色"
        case .pause:return "等候停顿"
        case .theme:return "主题"
        case .appearance:return "明暗模式"
        case .catDisplay:return "桌面小猫"
        case .catSounds:return "小猫声音"
        case .careVoice:return "健康语音"
        case .careTiming:return "日常提醒"
        case .focusMinutes:return "专注"
        case .focusBreak:return "专注间歇"
        case .workMinutes:return "连续工作"
        case .restMinutes:return "休息"
        case .waterGoal:return "喝水目标"
        case .exerciseGoal:return "运动目标"
        case .wake:return "起床"
        case .workStart:return "开始工作"
        case .sleep:return "睡觉"
        case .motion:return "动画"
        case .spokenReminders:return "语音提醒"
        case .autoPlan:return "自动预排"
        }
    }
    var bounds:ClosedRange<Double>? {
        switch self {
        case .speechVolume,.cueVolume,.catVolume:return 0...100
        case .rate:return 0.65...1.7
        case .pause:return 1...10
        case .focusMinutes:return 1...180
        case .focusBreak:return 1...30
        case .workMinutes:return 5...180
        case .restMinutes:return 1...20
        case .waterGoal:return 1...20
        case .exerciseGoal:return 5...240
        default:return nil
        }
    }
    var unit:String {
        switch self {
        case .speechVolume,.cueVolume,.catVolume:return "%"
        case .rate:return " 倍"
        case .pause:return " 秒"
        case .waterGoal:return " 杯"
        default:return bounds == nil ? "":" 分钟"
        }
    }
}

struct ButlerAdjustment:Equatable {
    let field:ButlerField
    let mode:String
    let value:String
    init(_ field:ButlerField,_ value:String,mode:String="set"){self.field=field;self.value=value;self.mode=mode}
}

/// A value snapshot for preview, compare-before-write and undo. Only the
/// public catalog below is made visible to a selected model.
struct ButlerProfile:Equatable {
    var speech:SpeechPreferences?
    var themeName:String?
    var appearance:String
    var cat:CatPreferences?
    var careVoice:Bool?
    var careTiming:CareTiming?
    var focus:Int,focusBreak:Int,water:Int,exercise:Int?
    var wake:String,workStart:String,sleep:String
    var cue:Int,work:Int,rest:Int
    var spoken:Bool,motion:Bool,autoPlan:Bool?
    var fixed:Set<String>
    var quietStart:String?,quietEnd:String?,language:String?
    var quietEnabled:Bool?

    init(_ life:LifeSettings,_ prefs:Settings) {
        quietStart=prefs.quietStart;quietEnd=prefs.quietEnd;quietEnabled=prefs.quietEnabled;language=prefs.language
        speech=life.speech;themeName=life.themeName;appearance=life.appearance;cat=life.desktopCat
        careVoice=life.careVoice;careTiming=life.careTiming
        focus=life.focusMinutes;focusBreak=life.focusRestMinutes;water=life.hydrateGoal
        exercise=life.smartPreferences?.exerciseGoal
        wake=prefs.wake;workStart=prefs.workStart;sleep=prefs.sleep
        cue=prefs.volume;work=prefs.workMinutes;rest=prefs.restMinutes
        spoken=prefs.spokenReminders;motion=prefs.motion;autoPlan=life.suggestDayPlan;fixed=prefs.fixedDefaults
    }
    var voiceSettings:SpeechPreferences {speech ?? SpeechPreferences()}
    var theme:WhaleTheme {themeName.flatMap(WhaleTheme.init(rawValue:)) ?? .tide}
    var pet:CatPreferences {cat ?? CatPreferences()}
    func numeric(_ field:ButlerField)->Double? {
        switch field {
        case .speechVolume:return (voiceSettings.volume*100).rounded()
        case .cueVolume:return Double(cue)
        case .catVolume:return (pet.soundLevel*100).rounded()
        case .rate:return voiceSettings.rate
        case .pause:return voiceSettings.silence
        case .focusMinutes:return Double(focus)
        case .focusBreak:return Double(focusBreak)
        case .workMinutes:return Double(work)
        case .restMinutes:return Double(rest)
        case .waterGoal:return Double(water)
        case .exerciseGoal:return Double(exercise ?? 30)
        default:return nil
        }
    }
    func display(_ field:ButlerField)->String {
        if let number=numeric(field) {return String(format:"%g",number)+field.unit}
        switch field {
        case .quietStart:return quietStart ?? "00:00"
        case .quietEnd:return quietEnd ?? "09:00"
        case .quietEnabled:return quietEnabled != false ? "开":"关"
        case .language:return language=="en" ? "English":"中文"
        case .theme:return theme.name
        case .appearance:return ["system":"跟随系统","light":"浅色","dark":"深色"][appearance] ?? appearance
        case .voice:return voiceSettings.name(for:voiceSettings.conversationVoice)
        case .briefingVoice:return voiceSettings.name(for:voiceSettings.persona(briefing:true))
        case .catDisplay:return pet.visibility.rawValue
        case .catSounds:return pet.sounds != false ? "开":"关"
        case .careTiming:return (careTiming ?? .smart).rawValue
        case .careVoice:return careVoice==true ? "开":"关"
        case .wake:return wake
        case .workStart:return workStart
        case .sleep:return sleep
        case .spokenReminders:return spoken ? "开":"关"
        case .autoPlan:return autoPlan != false ? "开":"关"
        case .motion:return motion ? "开":"关"
        default:return ""
        }
    }
    func choices(_ field:ButlerField)->[(String,String)] {
        switch field {
        case .theme:return WhaleTheme.allCases.map{($0.rawValue,$0.name)}
        case .voice,.briefingVoice:return voiceSettings.choices.map{($0.rawValue,voiceSettings.name(for:$0))}
        case .appearance:return [("system","跟随系统"),("dark","深色"),("light","浅色")]
        case .catDisplay:return [("desktop","桌面常驻"),("breaks","仅休息时"),("hidden","隐藏")]
        case .careTiming:return [("smart","智能合并"),("restOrIdle","休息或空闲时"),("rest","仅休息时"),("off","关闭")]
        case .language:return [("zh","中文"),("en","English")]
        case .wake,.workStart,.sleep,.quietStart,.quietEnd:return []
        default:return field.bounds==nil ? [("true","开"),("false","关")]:[]
        }
    }
    var catalog:String {
        ButlerField.allCases.map { k in
            let limits:String
            if let r=k.bounds {limits=String(format:"%g...%g",r.lowerBound,r.upperBound)+k.unit}
            else if [.wake,.workStart,.sleep,.quietStart,.quietEnd].contains(k) {limits="HH:mm"}
            else {limits=choices(k).map{$0.0+"="+$0.1}.joined(separator:",")}
            return k.rawValue+"("+k.title+") "+limits+" 当前"+display(k)
        }.joined(separator:"\n")
    }
    mutating func apply(_ change:ButlerAdjustment)throws {
        let key=change.field
        var word=change.value.trimmingCharacters(in:.whitespacesAndNewlines)
        if let range=key.bounds,let current=numeric(key) {
            guard ["set","add"].contains(change.mode),let amount=Double(word),amount.isFinite else{throw DeskError(key.title+"需要有效数字。")}
            let value=change.mode=="add" ? min(range.upperBound,max(range.lowerBound,current+amount)):amount
            guard range.contains(value),[ButlerField.rate,.pause].contains(key) || value.rounded()==value else {
                throw DeskError(key.title+"的有效范围是"+String(format:" %g–%g",range.lowerBound,range.upperBound)+key.unit+"。")
            }
            var speech=voiceSettings
            switch key {
            case .speechVolume:speech.volume=value/100;self.speech=speech
            case .rate:speech.rate=(value*100).rounded()/100;self.speech=speech
            case .pause:speech.manualVoiceSend=false;speech.silence=value;speech.timingConfigured=true;self.speech=speech
            case .cueVolume:cue=Int(value)
            case .catVolume:var pet=self.pet;pet.volume=value/100;cat=pet
            case .waterGoal:water=Int(value)
            case .exerciseGoal:exercise=Int(value)
            case .focusMinutes:focus=Int(value)
            case .focusBreak:focusBreak=Int(value)
            case .workMinutes:work=Int(value);fixed.insert("workMinutes")
            case .restMinutes:rest=Int(value)
            default:throw DeskError("无法更新这个参数。")
            }
            return
        }
        if [.wake,.workStart,.sleep,.quietStart,.quietEnd].contains(key) {
            guard change.mode=="set",word.agendaHas(#"^(?:[01]\d|2[0-3]):[0-5]\d$"#) else{throw DeskError("请使用 24 小时时间。")}
            if key == .quietStart {quietStart=word}
            else if key == .quietEnd {quietEnd=word}
            else if key == .wake {wake=word}
            else if key == .workStart {workStart=word;fixed.insert("workStart")}
            else {sleep=word}
            return
        }
        let options=choices(key)
        guard !options.isEmpty else{throw DeskError("没有可用选项。")}
        if change.mode=="next" {
            guard [.voice,.theme,.briefingVoice,.language].contains(key) else{throw DeskError("这一项不能轮换。")}
            let index=options.firstIndex(where:{$0.1==display(key)}) ?? 0
            word=options[(index+1)%options.count].0
        } else if change.mode != "set" {throw DeskError(key.title+"需要一个具体选项。")}
        guard let chosen=options.first(where:{$0.0==word || $0.1==word}) else{throw DeskError("当前没有这种"+key.title+"，原设置已保留。")}
        let value=chosen.0
        switch key {
        case .theme:
            guard let next=WhaleTheme(rawValue:value) else{throw DeskError("请选择已有主题。")}
            themeName=value
            if let coat=next.coat {var pet=self.pet;pet.coat=coat;cat=pet}
        case .quietEnabled:quietEnabled=value=="true"
        case .language:language=value
        case .appearance:appearance=value
        case .voice,.briefingVoice:
            var speech=voiceSettings
            guard let persona=VoicePersona(rawValue:value),speech.choices.contains(persona) else{throw DeskError("当前引擎不支持这款音色。")}
            if key == .voice {
                speech.conversationVoice=persona
                if speech.separateBriefing != true {speech.briefingVoice=persona}
            } else {speech.briefingVoice=persona;speech.separateBriefing=true}
            self.speech=speech
        case .catDisplay:var pet=self.pet;pet.visibility=value=="desktop" ? .desktop:value=="breaks" ? .breaks:.hidden;cat=pet
        case .catSounds:var pet=self.pet;pet.sounds=value=="true";cat=pet
        case .careVoice:careVoice=value=="true"
        case .careTiming:careTiming=value=="smart" ? .smart:value=="rest" ? .rest:value=="off" ? .off:.restOrIdle
        case .spokenReminders:spoken=value=="true"
        case .motion:motion=value=="true"
        case .autoPlan:autoPlan=value=="true"
        default:throw DeskError("设置项未实现，已保留原配置。")
        }
    }

    func write(life:inout LifeSettings,prefs:inout Settings) {
        life.speech=speech;life.themeName=themeName;life.appearance=appearance;life.desktopCat=cat
        life.careVoice=careVoice;life.careTiming=careTiming;life.focusMinutes=focus;life.focusRestMinutes=focusBreak;life.hydrateGoal=water
        if exercise != life.smartPreferences?.exerciseGoal {
            var smart=life.smartPreferences ?? SmartPreferences();smart.exerciseGoal=exercise;life.smartPreferences=smart
        }
        life.suggestDayPlan=autoPlan
        prefs.quietStart=quietStart;prefs.quietEnd=quietEnd;prefs.quietEnabled=quietEnabled;prefs.language=language
        prefs.volume=cue;prefs.workMinutes=work;prefs.restMinutes=rest;prefs.motion=motion
        prefs.spokenReminders=spoken;prefs.fixedDefaults=fixed
        prefs.wake=wake;prefs.workStart=workStart;prefs.sleep=sleep
    }
}

struct ButlerPatch:Equatable {
    let before:ButlerProfile
    var after:ButlerProfile
    var keys=[ButlerField]()
    var review=false
    init(_ profile:ButlerProfile){before=profile;after=profile}
    mutating func add(_ entry:ButlerAdjustment)throws {
        guard !keys.contains(entry.field) else{throw DeskError("收到重复的"+entry.field.title+"指令，请指定最终值。")}
        try after.apply(entry);keys.append(entry.field)
    }
    var summary:String {
        keys.map{$0.title+" · "+before.display($0)+" → "+after.display($0)}.joined(separator:"\n")
    }
    func reversed()->Self {Self(before:after,after:before,keys:keys)}
    private init(before:ButlerProfile,after:ButlerProfile,keys:[ButlerField]){
        self.before=before;self.after=after;self.keys=keys
    }
}
