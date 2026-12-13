import SwiftUI
import UniformTypeIdentifiers

struct LifeSettingsSpace: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    @ObservedObject private var speech:SpeechPlayer
    @ObservedObject private var preferences:LifePreferencesState
    @ObservedObject private var plan:PlanStore
    @ObservedObject private var assistant:DeskAssistant
    @ObservedObject private var rhythmStatus:LifeRhythmState
    @ObservedObject private var speechKeys:SpeechCredentials
    @ViewState private var city=""
    @ViewState private var places:[WeatherCity]=[]
    @ViewState private var credential=""
    @ViewState private var briefKey=""
    @ViewState private var dictionary=""
    @ViewState private var showEngine=false
    @ViewState private var showTones=false
    @ViewState private var showTopics=false
    @ViewState private var showOrder=false
    @ViewState private var showAuto=false
    @ViewState private var filePicker=false
    @ViewState private var savingCity=false
    @ViewState private var editingSpeechKey=false
    @ViewState private var azureRegion=AzureSpeech.defaultRegion
    @ViewState private var azureSecret=""
    @ViewState private var keyBusy=false
    @ViewState private var keyStatus=""
    @ViewState private var keyStatusProvider:SpeechProvider?

    init(host:LifeHost) {
        self.host=host;speech=host.speech;preferences=host.preferencesState
        plan=host.planStore;assistant=host.assistant;rhythmStatus=host.rhythm
        speechKeys=host.speechCredentials
    }

    var body:some View {
        VStack(alignment:.leading,spacing:WorkspaceLayout.gap) {
            LifeSegments(values:SettingsDestination.tabs.map(\.rawValue),
                         selection:$host.settingsGroup,name:{SettingsDestination.label($0)})
            switch host.settingsGroup {
            case "声音与播报": audio
            case "主题与来源": sources
            case "健康与作息": rhythm
            case "智能管家与自由度": AutonomySpace(host:host)
            case "连接设置": connections
            default: general
            }
        }
        .fileImporter(isPresented:$filePicker,allowedContentTypes:[UTType(filenameExtension:"opml") ?? .xml,.xml,.plainText]){ outcome in
            Task {
                do {
                    let url=try outcome.get()
                    let rows=try await Task.detached(priority:.utility) {
                        let granted=url.startAccessingSecurityScopedResource()
                        defer{if granted{url.stopAccessingSecurityScopedResource()}}
                        return try OPMLSources().read(Data(contentsOf:url))
                    }.value
                    let channel=BriefChannel(title:"导入的订阅",sources:rows)
                    host.editBrief{$0.channels.append(channel);$0.selection.append(channel.id)}
                    host.report("已导入 \(rows.count) 个订阅。")
                } catch {host.report(error.localizedDescription)}
            }
        }
    }
    var general:some View {
        VStack(alignment:.leading,spacing:WorkspaceLayout.gap) {
            VStack(alignment:.leading,spacing:12) {
                CardHeading(title:"主题",symbol:"paintpalette") { EmptyView() }
                ThemeSelector(host:host)
                Text(L("选小猫会同步桌面伙伴。鲸娘陪你看今日和休息提醒，桌面保留上一只猫。"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Divider()
                CardRow(minimum:350,rail:206,gap:20) {
                    VStack(alignment:.leading,spacing:8) {
                        HStack(spacing:12) {
                            Text(L("明暗模式")).fixedSize()
                            LifeSegments(values:["system","light","dark"],selection:life(\.appearance),
                                         name:{$0=="system" ? "跟随系统":$0=="light" ? "浅色":"深色"})
                        }
                        HStack(spacing:12) {
                            Text(L("陪伴头像")).fixedSize()
                            LifeSegments(values:["theme","whale","none"],
                                         selection:Binding(get:{host.life.displayAvatar},set:{avatar in
                                host.editLife{$0.avatar=avatar;$0.avatarPicked=true}
                            }),name:{$0=="whale" ? "流体小鲸":$0=="theme" ? "跟随主题":"隐藏"})
                        }
                    }.frame(maxHeight:.infinity,alignment:.center)
                    VStack(alignment:.leading,spacing:8) {
                        Toggle(L("隐藏 Dock 图标"),isOn:Binding(get:{host.life.hideDockIcon==true},set:{hidden in
                            host.editLife{$0.hideDockIcon=hidden}
                        }))
                        Toggle(L("启动时打开主窗口"),isOn:pref(\.startDashboard))
                        Toggle(L("启动时开始陪伴"),isOn:pref(\.autoStart))
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
            }.lifeCard()
            AppLanguagePicker(host:host).lifeCard()
            CatSettings(host:host)
            VStack(alignment:.leading,spacing:12) {
                CardHeading(title:"天气与日程",symbol:"cloud.sun") { EmptyView() }
                HStack {
                    TextField(L("搜索城市"),text:$city).onSubmit(searchCity)
                    Button(L("搜索"),action:searchCity).disabled(savingCity)
                    Button(L("使用当前位置")){host.location.locate { value in
                        if let value {host.chooseWeather(value)}
                        else{host.report("暂时取不到位置，可以选择一个城市。")}
                    }}
                }
                if let selected=host.life.weatherCity {Text(L("当前城市 · "+selected.name)).font(.callout).foregroundStyle(.secondary)}
                ForEach(places){place in
                    Button([place.name,place.country].compactMap{$0}.joined(separator:"，")) {
                        host.chooseWeather(place);places=[]
                    }
                }
                HStack{
                    Button(L("连接日历")){host.enableCalendar()}
                    Button(L("连接提醒事项")){host.enableReminders()}
                    Spacer()
                    Link(L("天气数据 Open-Meteo"),destination:URL(string:"https://open-meteo.com/")!).font(.caption)
                }
            }.lifeCard()
        }
    }
    private var lifeCareVoice:Binding<Bool> {
        Binding(get:{preferences.life.careVoice==true},set:{enabled in
            host.editLife{$0.careVoice=enabled};host.requestTick(urgent:true)
        })
    }
    var audio:some View {
        let config=host.life.speech ?? SpeechPreferences()
        return VStack(alignment:.leading,spacing:WorkspaceLayout.gap){
            VStack(alignment:.leading,spacing:11){
                HStack {
                    Label(L("定时静音"),systemImage:"moon.stars").font(.headline)
                    Spacer()
                    if let until=host.life.quietUntil, until>Date().timeIntervalSince1970 {
                        Button(L("结束临时静音")){host.editLife{$0.quietUntil=nil};host.requestTick(urgent:true)}
                    } else {Button(L("临时静音")){host.quietTonight()}}
                }
                Toggle(L("启用定时静音"),isOn:Binding(get:{host.settings.quietEnabled != false},set:{value in host.editPrefs{$0.quietEnabled=value}}))
                QuietScheduleEditor(host:host)
                Text(L("静音优先于闹钟、语音播报、提示音和小猫叫声；文字提醒保留。")).font(.caption).foregroundStyle(.secondary)
                Text(L("支持跨夜。开始和结束相同表示全天静音；临时静音独立生效。")).font(.caption).foregroundStyle(.secondary)
                Toggle(L("日程语音提醒和定时播报"),isOn:pref(\.spokenReminders))
                Toggle(L("休息时语音提醒喝水、护眼等"),isOn:lifeCareVoice).disabled(host.life.careTiming == .off)
                Toggle(L("连续对话，答完后再听一句"),isOn:Binding(get:{host.settings.continuousVoice},set:{enabled in
                    if !enabled {host.endConversation()}
                    host.editPrefs{$0.continuousVoice=enabled;$0.didChooseContinuousVoice=true}
                }))
                Divider()
                RecordingShortcutSettings(host:host)
                Divider()
                HStack {
                    Text(L("语音输入")).font(.headline)
                    Spacer()
                    Toggle(L("停顿后自动发送"),isOn:Binding(get:{config.manualVoiceSend != true},set:{on in
                        voice(\.manualVoiceSend).wrappedValue = !on
                    })).toggleStyle(.switch)
                }
                if config.manualVoiceSend != true {
                    HStack {
                        Stepper(L("等 \(String(format:"%.1f",config.silence)) 秒"),value:Binding(get:{config.silence},set:{value in
                            host.editLife {
                                var prefs=$0.speech ?? SpeechPreferences()
                                prefs.silence=value;prefs.timingConfigured=true;$0.speech=prefs
                            }
                        }),in:TurnTiming.limits,step:0.5)
                        .fixedSize().accessibilityIdentifier("voice.pause")
                        Spacer()
                        Button(L("恢复默认")){voice(\.silence).wrappedValue=TurnTiming.standard}
                    }
                    Text(L("继续说话会重新计时。听到“然后”“目标是”等未完句时会多等一会儿。"))
                        .font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                } else {
                    Text(L("点麦克风开始，点「说完了」发送。按住说话仍然松手发送。"))
                        .font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
            }.lifeCard(compact:true)
            speakerPanel(config)
            InlineDetails("语音引擎与术语读音",isExpanded:$showEngine) {
                VStack(alignment:.leading,spacing:11){
                Picker(L("语音引擎"),selection:Binding(get:{host.life.speech?.preferredMode ?? .automatic},set:{mode in
                    host.editLife {
                        var config=$0.speech ?? SpeechPreferences()
                        config.selectEngine(mode);$0.speech=config
                    }
                })) {ForEach(SpeechMode.allCases,id:\.self){Text($0.title).tag($0)}}
                if (host.life.speech?.preferredMode ?? .automatic) == .automatic {
                    Text(L(speechKeys.dedicatedAzure == true ? "优先使用微软 Azure 标准普通话。" :
                         speechKeys.configured ? "优先使用已配置的 OpenAI 语音。" : "配置 Azure 可使用微软标准普通话。"))
                        .font(.caption).foregroundStyle(.secondary)
                    azureSettings
                    openAIVoiceKey
                }
                if host.life.speech?.preferredMode == .cloud {
                    Picker(L("语音服务"),selection:voice(\.provider)){ForEach(SpeechProvider.allCases,id:\.self){Text($0.title).tag($0)}}
                    if host.life.speech?.provider == .compatible {TextField(L("HTTPS 合成接口"),text:voice(\.endpoint))}
                    if host.life.speech?.provider == .openai {
                        let model=voice(\.model)
                        Picker(L("语音模型"),selection:Binding(get:{
                            CloudTTSDriver.openAIModels.contains(model.wrappedValue) ? model.wrappedValue : SpeechProvider.openai.defaults.1
                        },set:{model.wrappedValue=$0})) {
                            ForEach(CloudTTSDriver.openAIModels,id:\.self){Text($0).tag($0)}
                        }
                        openAIVoiceKey
                    } else if config.provider == .azure {
                        azureSettings
                    } else if config.provider == .edge {
                        Text(L("使用微软在线朗读，无需密钥。朗读文字会发送给微软。断网时保留文字，不切换音色或付费服务。"))
                            .font(.system(size:13)).fixedSize(horizontal:false,vertical:true)
                    } else {
                        TextField(L("语音模型（可选）"),text:voice(\.model))
                        TextField(L("专属语音 ID（可选）"),text:voice(\.customVoice))
                    }
                    if let provider=host.life.speech?.provider, ![.edge,.openai,.azure].contains(provider) {
                        keyEntry(for:provider)
                    }
                    Text(L("在线引擎使用合成语音，按服务商配置生成。")).font(.caption).foregroundStyle(.secondary)
                }
                Toggle(L("语音对话中允许说「暂停播报」或「下一条」"),isOn:voice(\.bargeIn))
                TextField(L("术语词典，一行一条，例如 COMSOL=康索尔"),text:$dictionary,axis:.vertical).lineLimit(3...)
                Button(L("保存读音")){
                    let pairs=dictionary.split(separator:"\n").compactMap{ row -> (String,String)? in
                        let pair=row.split(separator:"=",maxSplits:1).map{String($0).trimmingCharacters(in:.whitespaces)}
                        return pair.count==2 && !pair[0].isEmpty && !pair[1].isEmpty && pair[0].count<=100 && pair[1].count<=100 ? (pair[0],pair[1]):nil
                    }
                    voice(\.terms).wrappedValue=Dictionary(pairs,uniquingKeysWith:{_,new in new});host.report("已保存术语读音。")
                }
                }.padding(.top,10)
            }.lifeCard(compact:true)
            InlineDetails("提示音与音量",isExpanded:$showTones){
                VStack(alignment:.leading,spacing:10) {
                Toggle(L("事项只显示文字时播放提示音"),isOn:pref(\.alarmSound))
                Toggle(L("休息到点提示音"),isOn:pref(\.sound))
                Toggle(L("日常轻提醒提示音"),isOn:pref(\.gentleSound))
                let tones=[("wood","木质清敲"),("water","清泉水滴"),("ceramic","陶瓷风铃"),("harp","温暖竖琴"),("bowl","空灵颂钵")]
                Picker(L("活动提示音"),selection:tone(\.cueTone)){ForEach(tones,id:\.0){Text($0.1).tag($0.0)}}
                Picker(L("事项提示音"),selection:tone(\.alarmTone)){ForEach(tones,id:\.0){Text($0.1).tag($0.0)}}
                HStack {
                    Text(L("提示音音量"))
                    Slider(value:Binding(get:{Double(host.settings.volume)},set:{value in host.editPrefs{$0.volume=Int(value)}}),in:0...100)
                    Text("\(host.settings.volume)%").monospacedDigit()
                }
                ForEach(tones,id:\.0){ tone in Button(L("试听"+tone.1)){host.playCue(tone.0)}.disabled(host.silent() || speech.current != nil) }
                }.padding(.top,10)
            }.lifeCard(compact:true)
        }
        .onAppear{
            if speech.needsRepair {showEngine=true}
            dictionary=(host.life.speech ?? SpeechPreferences()).terms.sorted{$0.key<$1.key}.map{"\($0.key)=\($0.value)"}.joined(separator:"\n")
            editingSpeechKey=speech.needsRepair
        }
        .task(id:config.continuousReading) {
            guard !config.continuousReading else{return}
            azureRegion=config.azureRegion ?? AzureSpeech.defaultRegion;_=await speechKeys.azureAvailable();await speechKeys.inspect()
        }
        .onChange(of:speech.needsRepair){_,repair in if repair {editingSpeechKey=true;showEngine=true}}
        .onChange(of:host.life.speech?.provider){_,_ in credential="";keyStatus=""}
        .onChange(of:host.life.speech?.preferredMode){_,_ in credential="";keyStatus=""}
    }

    private func voiceOptions(_ config:SpeechPreferences,_ options:[VoicePersona])->some View {
        let selected=config.conversationVoice,separate=config.separateBriefing==true
        return VStack(alignment:.leading,spacing:7) {
            ForEach(options, id:\.self) { persona in
                HStack(spacing: 8) {
                    Button {
                        host.editLife { value in
                            var speech = value.speech ?? SpeechPreferences()
                            speech.conversationVoice = persona
                            speech.separateBriefing = separate
                            if !separate { speech.briefingVoice = persona }
                            value.speech = speech
                        }
                    } label: {
                        HStack(spacing:9) {
                            Image(systemName:selected == persona ? "checkmark.circle.fill":"circle")
                                .foregroundStyle(selected == persona ? Color.accentColor : .secondary)
                            Text(L(config.name(for:persona))).font(.system(size:14,weight:selected == persona ? .semibold:.regular))
                            if (config.usesEdge && persona == .serena) || (config.preferredMode == .offline && persona == .serena) {
                                Text(L("推荐")).font(.system(size:12,weight:.medium)).foregroundStyle(.tint)
                            }
                            Spacer()
                        }.contentShape(Rectangle()).frame(minHeight:25)
                    }.buttonStyle(.plain)
                    let previewing = speech.previewVoice == persona
                    Button { host.previewVoice(persona) } label: {
                        Label(L(previewing ? "停止" : "试听"),systemImage:previewing ? "stop.fill":"play.fill")
                    }.controlSize(.small).disabled(rhythmStatus.quiet)
                }
            }
        }
    }

    private func speakerPanel(_ config: SpeechPreferences) -> some View {
        let separate = config.separateBriefing == true
        return VStack(alignment:.leading, spacing:12) {
            HStack {
                Label(L(separate ? "对话与提醒" : "固定音色"), systemImage:"waveform").font(.headline)
                Spacer()
                if config.continuousReading {
                    LifeSegments(values:["离线普通话","微软 Edge"],
                        selection:Binding(get:{config.usesEdge ? "微软 Edge":"离线普通话"},
                                          set:{if $0=="微软 Edge" {host.useEdgeSpeech()} else {host.useOfflineSpeech()}}),
                        name:{$0}).frame(maxWidth:230)
                } else {
                    Button(L("离线普通话")){host.useOfflineSpeech()}
                    Button(L("切换到微软免费普通话")){host.useEdgeSpeech()}
                }
            }
            if config.usesEdge {
                Label(L("默认在线晓晓，无需 API 密钥。朗读文字会发送到微软，也可以按需选择离线语音。"),systemImage:"network")
                    .font(.system(size:13,weight:.medium)).fixedSize(horizontal:false,vertical:true)
            }
            if config.preferredMode == .offline {
                Label(L("Kokoro 在这台 Mac 上合成语音。朗读文字留在本机，断网也能用。"),systemImage:"desktopcomputer")
                    .font(.system(size:13,weight:.medium)).fixedSize(horizontal:false,vertical:true)
            }
            if !separate {
                Text(L(config.continuousReading ? "对话、提醒和早晚报共用一个声音。音色和语速的更改从下次播报生效。":"对话、提醒和早晚报共用一个声音。合成失败时只显示文字。"))
                    .font(.system(size:13)).foregroundStyle(.primary)
            }
            if config.continuousReading {
                CardRow(minimum:278,gap:20) {
                    voiceOptions(config,config.choices.filter{!$0.male})
                    voiceOptions(config,config.choices.filter(\.male))
                }
            } else {voiceOptions(config,config.choices)}
            Divider()
            Toggle(L("早晚报单独选音色"),isOn:Binding(get:{separate},set:{flag in
                host.editLife { value in
                    var speech = value.speech ?? SpeechPreferences()
                    speech.separateBriefing = flag
                    if !flag {speech.briefingVoice = speech.conversationVoice}
                    value.speech = speech
                }
            }))
            if separate {
                Picker(L("早晚报音色"),selection:voice(\.briefingVoice)){
                    ForEach(config.choices,id:\.self){Text(L(config.name(for:$0))).tag($0)}
                }
            }
            HStack {
                Text(L("语速"))
                Slider(value:voice(\.rate),in:0.65...1.7,step:0.05)
                Text(config.rate.formatted(.number.precision(.fractionLength(2)))+"×").monospacedDigit()
                Button(L("正常语速")){voice(\.rate).wrappedValue=1}.controlSize(.small)
            }
            HStack {
                Text(L("音量"))
                Slider(value:voice(\.volume),in:0...1)
                Text(config.volume.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
            }
        }.lifeCard(compact:true)
    }

    private var azureSettings:some View {
        VStack(alignment:.leading,spacing:7) {
            HStack {
                TextField("Azure Region",text:$azureRegion).frame(maxWidth:160)
                SecureField("Azure Speech Key",text:$azureSecret)
                Button(L("保存 Azure 配置")) {
                    let entered=azureSecret
                    updateKey(for:.azure,message:"Azure 语音配置已保存。") {
                        let region=try AzureSpeech.region(azureRegion)
                        if !entered.isEmpty {try await speechKeys.save(entered,for:.azure)}
                        else if !(await speechKeys.azureAvailable()) {throw DeskError("请填写 Azure Speech Key。")}
                        host.editLife {life in
                            var voice=life.speech ?? SpeechPreferences()
                            voice.azureRegion=region;life.speech=voice
                        }
                        azureRegion=region;azureSecret=""
                    }
                }.disabled(keyBusy)
            }
            HStack {
                Text(L("Azure 免费层 F0 每月含 50 万字符免费额度")).font(.caption).foregroundStyle(.secondary)
                if speechKeys.dedicatedAzure==true {
                    Button(L("移除 Azure 密钥"),role:.destructive) {
                        updateKey(for:.azure,message:"Azure 密钥已移除。"){try await speechKeys.removeAzure()}
                    }.buttonStyle(.link).font(.caption)
                }
            }
            if keyStatusProvider == .azure && !keyStatus.isEmpty {Text(L(keyStatus)).font(.caption).foregroundStyle(.secondary)}
        }
    }

    private var openAIVoiceKey:some View {
        InlineDetails("OpenAI 语音密钥",isExpanded:$editingSpeechKey) {
            VStack(alignment:.leading,spacing:8) {
                keyEntry(for:.openai)
                HStack {
                    if speechKeys.configured {
                        Button(L("授权使用已存密钥")) {
                            updateKey(for:.openai,message:"本次运行已获准读取语音密钥。"){try await speechKeys.authorizeOpenAI()}
                        }
                    }
                    if speechKeys.dedicatedOpenAI == true {
                        Button(L("移除语音专用密钥"),role:.destructive) {
                            updateKey(for:.openai,message:"已移除语音专用密钥。"){try await speechKeys.removeDedicatedOpenAI()}
                        }
                    }
                }.disabled(keyBusy)
                if assistant.hasKey(.openAI) && speechKeys.dedicatedOpenAI != true {
                    Text(L("当前沿用对话中的 OpenAI 密钥。")).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.top,5)
        }
    }

    @ViewBuilder private func keyEntry(for provider:SpeechProvider)->some View {
        HStack {
            SecureField(L(provider == .openai ? "语音专用密钥（可选）":"音频服务密钥"),text:$credential)
            Button(L("保存密钥")){
                let entered=credential
                updateKey(for:provider,message:"已保存到钥匙串。") {
                    try await speechKeys.save(entered,for:provider)
                    if credential==entered {credential=""}
                }
            }.disabled(credential.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || keyBusy)
        }
        if keyStatusProvider == provider && !keyStatus.isEmpty {Text(L(keyStatus)).font(.caption).foregroundStyle(.secondary)}
    }

    private func updateKey(for provider:SpeechProvider,message:String,_ operation:@escaping () async throws ->Void) {
        guard !keyBusy else{return}
        keyBusy=true;keyStatus="";keyStatusProvider=provider
        Task {
            defer {keyBusy=false}
            do {try await operation();keyStatus=message}
            catch {keyStatus=error.localizedDescription}
        }
    }
    var sources:some View {
        VStack(alignment:.leading,spacing:WorkspaceLayout.gap) {
            VStack(alignment:.leading,spacing:10) {
                CardHeading(title:"每日新闻",symbol:"newspaper") {
                    NewsSwitch(host:host)
                }
                Text(L(host.briefPrefs.collectsNews
                     ? "每天 09:00 起自动采集，早晚报共享当天结果。更换订阅或手动刷新可能额外消耗 API 用量。"
                     : "已停止新闻检索和订阅抓取。日程、天气、个人资料库和主动提问仍可使用。"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Picker(L("资讯来源"),selection:Binding(get:{host.briefPrefs.provider},set:{provider in
                    briefKey="";host.editBrief{$0.searchProvider=provider}
                })) {ForEach(BriefSearchProvider.allCases,id:\.self){Text($0.title).tag($0)}}
            }.lifeCard(compact:true)
            VStack(alignment:.leading,spacing:13){
                CardHeading(title:"每日播报",symbol:"clock") {EmptyView()}
                routine(.morningBrief,"早报")
                routine(.eveningBrief,"晚间复盘")
                routine(.middayBrief,"午间简报")
                Picker(L("播报长度"),selection:brief(\.length)){
                    ForEach(BriefLength.allCases,id:\.self){Text($0.title).tag($0)}
                }
                InlineDetails("调整栏目和顺序",isExpanded:$showOrder) {
                    HStack(alignment:.top,spacing:20) {
                        briefLayout(.morning,"早报顺序")
                        briefLayout(.evening,"晚报顺序")
                    }
                }
            }.lifeCard(compact:true)
            VStack(alignment:.leading,spacing:10){
                HStack{Text(L("订阅主题")).font(.headline);Spacer();Button(L("新增主题或订阅")){host.modal = .channel(nil)};Button(L("导入 OPML")){filePicker=true}}
                if let provider=host.briefPrefs.searchProvider,provider == .tavily || provider == .brave {
                    HStack {
                        SecureField(L("搜索服务密钥"),text:$briefKey)
                        Button(L("保存")){
                            let entered=briefKey
                            Task {
                                do {
                                    try await host.briefingVault(provider).save(entered)
                                    if briefKey==entered {briefKey=""};host.report("密钥已保存。")
                                } catch {host.report(error.localizedDescription)}
                            }
                        }.disabled(briefKey.trimmingCharacters(in:.whitespaces).isEmpty)
                    }
                }
                let prefs=host.briefPrefs
                channelRows(prefs.selectedChannels)
                let disabled=prefs.channels.filter{!prefs.selection.contains($0.id)}
                if !disabled.isEmpty {
                    InlineDetails("更多主题 · "+String(disabled.count),isExpanded:$showTopics){
                        if showTopics {channelRows(disabled)}
                    }
                }
            }.lifeCard(compact:true)
        }
    }

    private func channelRows(_ channels:[BriefChannel])->some View {
        ForEach(channels) { channel in
            HStack {
                Toggle(channel.title,isOn:Binding(get:{host.briefPrefs.selection.contains(channel.id)},set:{enabled in
                    host.editBrief { value in
                        if enabled{value.selection.append(channel.id)}else{value.selection.removeAll{$0==channel.id}}
                    }
                })).toggleStyle(.checkbox)
                Spacer()
                Stepper(L("\(channel.count) 条"),value:Binding(get:{channel.count},set:{ count in
                    host.editBrief {value in if let i=value.channels.firstIndex(where:{$0.id==channel.id}){value.channels[i].count=count}}
                }),in:1...5)
                Button{move(channel.id,by:-1)}label:{Image(systemName:"arrow.up")}.accessibilityLabel(L("提前播报位置"))
                Button{move(channel.id,by:1)}label:{Image(systemName:"arrow.down")}.accessibilityLabel(L("推后播报位置"))
                Button{host.modal = .channel(channel)}label:{Image(systemName:"pencil")}.accessibilityLabel(L("编辑订阅"))
                if !BriefChannel.presets.contains(where:{$0.id==channel.id}) {
                    Button(role:.destructive){
                        host.editBrief{$0.channels.removeAll{$0.id==channel.id};$0.selection.removeAll{$0==channel.id}}
                    }label:{Image(systemName:"trash")}.accessibilityLabel(L("删除订阅"))
                }
            }
        }
    }
    private func routine(_ purpose:PlannedPurpose,_ title:String)->some View {
        HStack{
            Toggle(title,isOn:Binding(get:{host.routine(purpose)?.reminder.isEnabled ?? false},set:{value in host.updateRoutine(purpose,enabled:value)}))
                .frame(width:112,alignment:.leading)
            DatePicker(L("时间"),selection:clock(get:{host.routineClock(purpose)},set:{time in host.updateRoutine(purpose,clock:time)}),displayedComponents:.hourAndMinute)
                .labelsHidden().environment(\.locale,Locale(identifier:"en_GB"))
        }
    }
    private func briefLayout(_ kind:RoutineKind,_ title:String)->some View {
        let base=kind == .morning ? BriefBlock.morning:BriefBlock.evening
        let order=host.briefPrefs.layout(kind)
        return VStack(alignment:.leading,spacing:7) {
            Text(L(title)).font(.callout.weight(.semibold))
            ForEach(order+base.filter{!order.contains($0)},id:\.self) { block in
                HStack {
                    Toggle(block.title,isOn:Binding(get:{order.contains(block)},set:{enabled in
                        editLayout(kind) { rows in
                            if enabled && !rows.contains(block){rows.append(block)}
                            if !enabled {rows.removeAll{$0==block}}
                        }
                    })).toggleStyle(.checkbox)
                    Spacer()
                    Button{moveBlock(block,kind,by:-1)}label:{Image(systemName:"arrow.up")}.disabled(!order.contains(block))
                    Button{moveBlock(block,kind,by:1)}label:{Image(systemName:"arrow.down")}.disabled(!order.contains(block))
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func editLayout(_ kind:RoutineKind,_ transform:@escaping (inout [BriefBlock])->Void) {
        host.editBrief{prefs in
            var rows=prefs.layout(kind);transform(&rows)
            if kind == .morning{prefs.morningLayout=rows}else{prefs.eveningLayout=rows}
        }
    }
    private func moveBlock(_ block:BriefBlock,_ kind:RoutineKind,by offset:Int) {
        editLayout(kind){rows in
            if let index=rows.firstIndex(of:block),rows.indices.contains(index+offset){rows.swapAt(index,index+offset)}
        }
    }
    var rhythm:some View {
        VStack(alignment:.leading,spacing:WorkspaceLayout.gap){
            VStack(alignment:.leading,spacing:11){
                CardHeading(title:"作息与专注",symbol:"clock") {EmptyView()}
                CardRow(minimum:252,gap:28) {
                    VStack(alignment:.leading,spacing:10) {
                        DatePicker(L("计划起床"),selection:clock(get:{host.settings.wake},set:{value in host.editPrefs{$0.wake=value}}),displayedComponents:.hourAndMinute)
                        DatePicker(L("开始工作"),selection:clock(get:{host.settings.workStart},set:{value in
                            host.editPrefs{$0.workStart=value;$0.fixedDefaults.insert("workStart")}
                        }),displayedComponents:.hourAndMinute)
                        DatePicker(L("目标入睡"),selection:clock(get:{host.settings.sleep},set:{value in host.editPrefs{$0.sleep=value}}),displayedComponents:.hourAndMinute)
                    }.environment(\.locale,Locale(identifier:"en_GB"))
                    VStack(alignment:.leading,spacing:10) {
                        Stepper(L("久坐 \(host.settings.workMinutes) 分钟后提醒"),value:pref(\.workMinutes),in:5...180)
                        Stepper(L("起身休息 \(host.settings.restMinutes) 分钟"),value:pref(\.restMinutes),in:1...20)
                        Stepper(L("专注 \(host.life.focusMinutes) 分钟"),value:life(\.focusMinutes),in:1...180)
                        Stepper(L("专注间隔 \(host.life.focusRestMinutes) 分钟"),value:life(\.focusRestMinutes),in:1...30)
                    }
                }
                Divider()
                YarnPreferences(host:host,yarn:host.yarn,preferences:preferences)
                InlineDetails("休息方式、背景音与快捷指令") {
                  VStack(alignment:.leading,spacing:10){
                Toggle(L("宽限结束直接进入呼吸休息页"),isOn:Binding(get:{host.life.forceBreaks},set:{value in
                    host.editLife{$0.forceBreaks=value;if value{$0.yarnBreaks=false}}
                }))
                Picker(L("休息页背景"),selection:Binding(get:{host.life.restBackdrop ?? "ocean"},set:{value in host.editLife{$0.restBackdrop=value}})){
                    Text(L("深海")).tag("ocean");Text(L("夜色")).tag("night");Text(L("暮雾")).tag("mist")
                }
                Picker(L("专注背景音"),selection:life(\.focusAudio)){
                    Text(L("安静")).tag("none");Text(L("柔和白噪音")).tag("noise");Text(L("Apple 音乐")).tag("music")
                }
                TextField(L("开始专注快捷指令名称（可选）"),text:Binding(get:{host.life.focusOnShortcut ?? ""},set:{text in host.editLife{$0.focusOnShortcut=text}}))
                TextField(L("结束专注快捷指令名称（可选）"),text:Binding(get:{host.life.focusOffShortcut ?? ""},set:{text in host.editLife{$0.focusOffShortcut=text}}))
                  }.padding(.top,10)
                }
                InlineDetails("习惯学习与提醒间隔") {
                    Picker(L("习惯学习"),selection:Binding(get:{host.settings.learningMode},set:{mode in
                        host.engine.setLearning(mode,at:Date().timeIntervalSince1970);host.changed()
                    })) {
                        Text(L("自适应")).tag(LearningMode.adaptive);Text(L("只观察")).tag(LearningMode.observe);Text(L("关闭")).tag(LearningMode.off)
                    }
                    if host.settings.fixedDefaults.contains("workStart") {
                        Button(L("允许按习惯调整工作开始时间")){host.engine.useDefault("workStart",at:Date().timeIntervalSince1970);host.changed()}
                    }
                    Stepper(L("休息宽限 \(host.settings.graceMinutes) 分钟"),value:pref(\.graceMinutes),in:1...10)
                    Toggle(L("视频继续播放时保留原画面"),isOn:pref(\.keepVideo))
                }
            }.lifeCard(compact:true)
            VStack(alignment:.leading,spacing:10) {
                CardHeading(title:"离席与休息",symbol:"moon.zzz"){EmptyView()}
                Toggle(L("较长时间没有交互时自动重置久坐计时"),isOn:Binding(
                    get:{host.settings.inferIdleBreaks != false},set:{enabled in host.editPrefs{$0.inferIdleBreaks=enabled}}))
                Stepper(L("连续无操作 \(host.settings.awayMinutes) 分钟后判断可能离席"),value:pref(\.awayMinutes),in:2...30)
                Stepper(L("连续播放观察 \(host.settings.passiveMinutes) 分钟"),value:pref(\.passiveMinutes),in:15...180)
                Toggle(L("主动休息到点自动返回"),isOn:pref(\.autoReturn))
                let away=host.settings.awayMinutes,rest=host.settings.restMinutes
                Text(L("无播放、会议或锁屏时，普通窗口默认连续静止 \(max(away,rest)) 分钟后重置。文稿和网页留足 \(away+rest) 分钟。自适应模式会参考你多次修正的结果。"))
                    .font(.system(size:13)).fixedSize(horizontal:false,vertical:true)
            }.lifeCard(compact:true)
            UsagePrivacyEntry(host:host)
            VStack(alignment:.leading,spacing:10){
                CardHeading(title:"日常提醒",symbol:"bell") {EmptyView()}
                CareSettings(host:host)
                Divider()
                LazyVGrid(columns:[GridItem(.adaptive(minimum:132),alignment:.leading)],alignment:.leading,spacing:12){
                    Toggle(L("喝水"),isOn:pref(\.water));Toggle(L("护眼远眺"),isOn:pref(\.eye))
                    Toggle(L("颈肩拉伸"),isOn:pref(\.stretch));Toggle(L("微笑或放松"),isOn:pref(\.smile))
                    Toggle(L("睡前收尾"),isOn:pref(\.bedtime));Toggle(L("午夜后看屏提醒"),isOn:pref(\.night))
                }
                Stepper(L("每天喝水目标 \(host.life.hydrateGoal) 杯"),value:life(\.hydrateGoal),in:1...20)
                Button(L("添加服药或自定义习惯")){host.modal = .habit}
                ForEach(host.habits){ habit in
                    HStack {
                        Toggle(habit.title,isOn:Binding(get:{habit.reminder.isEnabled},set:{ flag in
                            host.changePlan("更新提醒开关"){state in
                                if let index=state.items.firstIndex(where:{$0.id==habit.id}) {state.items[index].reminder.isEnabled=flag}
                            }
                        }))
                        Button(L("编辑")){host.modal = .task(habit)}
                        Button(role:.destructive){host.removeTask(habit)}label:{Image(systemName:"trash")}.accessibilityLabel(L("移除习惯"))
                    }
                }
            }.lifeCard(compact:true)
            InlineDetails("工作状态识别",isExpanded:$showAuto){
                AttentionSettings(host:host).padding(.top,10)
            }.lifeCard(compact:true)
            GrowthSettings(host:host).id("settings.care")
        }
    }
    var connections:some View {
        VStack(alignment:.leading,spacing:12) {
            CardHeading(title:"对话模型",symbol:"cpu") {
                Button(L("模型与密钥")){host.modal = .models}
            }
            if assistant.configured {
                Text(assistant.service.title+" · "+host.settings.assistantModel).font(.system(size:14,weight:.medium))
            }

            Toggle(L("启用已保存的模型"),isOn:Binding(get:{host.settings.cloudEnabled},set:{host.assistant.setCloud($0)})).disabled(!host.assistant.configured)
            Toggle(L("附上简短工作节律汇总"),isOn:Binding(get:{host.settings.shareAssistantSummary},set:{host.assistant.shareSummary($0)}))
            Divider()
            Toggle(L("读取本机 ActivityWatch 活跃时间"),isOn:Binding(get:{host.settings.useActivityWatch},set:{host.assistant.toggleWatch($0)}))
            if host.settings.useActivityWatch {
                HStack {
                    Text(assistant.awStatus).font(.caption).foregroundStyle(.secondary)
                    Button(L("重新读取")){assistant.refreshWatch(at:Date().timeIntervalSince1970,force:true)}.controlSize(.small)
                }
            }
        }.lifeCard()
    }
    private func searchCity() {
        guard city.trimmingCharacters(in:.whitespaces).count>=2 else{return}
        savingCity=true
        Task {
            do {places=try await WeatherService.search(city);if places.isEmpty{host.report("没有找到这个城市。")}}
            catch {host.report(error.localizedDescription)}
            savingCity=false
        }
    }
    private func order(_ id:String)->Int {host.briefPrefs.selection.firstIndex(of:id) ?? 100}
    private func move(_ id:String,by offset:Int) {
        host.editBrief { value in
            if let index=value.selection.firstIndex(of:id),value.selection.indices.contains(index+offset) {value.selection.swapAt(index,index+offset)}
        }
    }
    private func life<T>(_ path:WritableKeyPath<LifeSettings,T>)->Binding<T> {
        Binding(get:{host.life[keyPath:path]},set:{value in host.editLife{$0[keyPath:path]=value}})
    }
    private func pref<T>(_ path:WritableKeyPath<Settings,T>)->Binding<T> {
        Binding(get:{host.settings[keyPath:path]},set:{value in host.editPrefs{$0[keyPath:path]=value}})
    }
    private func tone(_ path:WritableKeyPath<Settings,String>)->Binding<String> {
        Binding(get:{
            let value=host.settings[keyPath:path]
            return ["tide":"water","whale":"bowl","stars":"ceramic"][value] ?? value
        },set:{name in host.editPrefs{$0[keyPath:path]=name}})
    }
    private func voice<T>(_ path:WritableKeyPath<SpeechPreferences,T>)->Binding<T> {
        Binding(get:{(host.life.speech ?? SpeechPreferences())[keyPath:path]},set:{value in host.editLife{
            var prefs=$0.speech ?? SpeechPreferences();prefs[keyPath:path]=value;$0.speech=prefs
        }})
    }
    private func brief<T>(_ path:WritableKeyPath<BriefPreferences,T>)->Binding<T>{
        Binding(get:{host.briefPrefs[keyPath:path]},set:{value in host.editBrief{$0[keyPath:path]=value}})
    }
    private func clock(get:@escaping ()->String,set:@escaping (String)->Void)->Binding<Date> {
        Binding(get:{Date(timeIntervalSince1970:AssistantDates.date(host.today+" "+get(),cal:host.engine.cal) ?? Date().timeIntervalSince1970)},set:{date in
            set(String(AssistantDates.stamp(date.timeIntervalSince1970,cal:host.engine.cal).suffix(5)))
        })
    }
}

struct HabitEditor: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    @Environment(\.dismiss) private var dismiss
    @ViewState private var title=""
    @ViewState private var scheduled=true
    @ViewState private var date=Date()
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            Text(L("新习惯")).font(.title2.bold())
            TextField(L("例如：早餐后服药"),text:$title)
            Toggle(L("每天在固定时间提醒"),isOn:$scheduled)
            if scheduled {DatePicker(L("提醒时间"),selection:$date,displayedComponents:.hourAndMinute)}
            HStack {
                Spacer();Button(L("取消")){dismiss()}.keyboardShortcut(.cancelAction)
                Button(L("保存")){
                    let text=title.trimmingCharacters(in:.whitespacesAndNewlines)
                    guard !AssistantPrivacy.containsSecret(text) else{host.report("请将密钥留在安全输入框。");return}
                    let time=scheduled ? String(AssistantDates.stamp(date.timeIntervalSince1970,cal:host.engine.cal).suffix(5)):nil
                    let item=time.flatMap{PlanMigration.routine(title:text,clock:$0,purpose:.wellbeing,enabled:true,after:Date(),calendar:host.engine.cal)}
                        ?? PlannedItem(kind:.routine,title:text,domain:.selfCare,reminder:ReminderPolicy(isEnabled:false),purpose:.wellbeing)
                    Task {if await host.saveItem(item){dismiss()}}
                }.keyboardShortcut(.defaultAction).disabled(title.trimmingCharacters(in:.whitespaces).isEmpty)
            }
        }.padding(23).frame(width:430)
    }
}

struct ChannelEditor: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    let editing:BriefChannel?
    @Environment(\.dismiss) private var dismiss
    @ViewState private var name=""
    @ViewState private var terms=""
    @ViewState private var urls=""
    @ViewState private var busy=false
    @ViewState private var status=""
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Text(L(editing==nil ? "新增订阅":"编辑订阅")).font(.title2.bold())
            TextField(L("主题名"),text:$name)
            TextField(L("关键词，以逗号分隔"),text:$terms)
            TextField(L("RSS 或 Atom 地址，可一行一个"),text:$urls,axis:.vertical).lineLimit(3...)
            if !status.isEmpty {Text(L(status)).font(.callout).foregroundStyle(.secondary)}
            HStack {
                Spacer();Button(L("取消")){dismiss()}.keyboardShortcut(.cancelAction)
                Button(L(editing==nil && host.briefPrefs.collectsNews ? "校验并添加":"保存订阅"),action:save).keyboardShortcut(.defaultAction).disabled(busy || name.trimmingCharacters(in:.whitespaces).isEmpty)
            }
        }.padding(22).frame(width:485)
         .onAppear {
             if let editing {name=editing.title;terms=editing.keywords.joined(separator:"，");urls=editing.sources.map(\.url).joined(separator:"\n")}
         }
    }
    private func save() {
        guard !AssistantPrivacy.containsSecret(name+" "+terms+" "+urls) else{status="请把密钥留在安全输入框。";return}
        let raw=urls.split(whereSeparator:\.isNewline).map(String.init)
        let valid=raw.compactMap{BriefSource.endpoint($0)}
        guard valid.count==raw.count else{status="有一行不是可用的订阅地址。";return}
        let keywords=terms.components(separatedBy:CharacterSet(charactersIn:"，,、")).map{$0.trimmingCharacters(in:.whitespaces)}.filter{!$0.isEmpty}
        guard !keywords.isEmpty || !valid.isEmpty else{status="请输入关键词或 RSS 地址。";return}
        busy=true;status=host.briefPrefs.collectsNews ? "正在检查订阅…":"正在保存订阅…"
        Task {
            do {
                var feeds:[BriefSource]=[]
                for url in valid {
                    let prior=editing?.sources.first(where:{$0.url==url.absoluteString})
                    let source=prior ?? BriefSource(title:url.host ?? name,url:url.absoluteString)
                    if prior==nil && host.briefPrefs.collectsNews {_ = try await BriefingEngine.validate(source)}
                    feeds.append(source)
                }
                let channel=BriefChannel(id:editing?.id ?? UUID().uuidString,title:name,keywords:keywords,sources:feeds,count:editing?.count ?? 2)
                host.editBrief { value in
                    if let index=value.channels.firstIndex(where:{$0.id==channel.id}){value.channels[index]=channel}
                    else{value.channels.append(channel);value.selection.append(channel.id)}
                }
                host.report(host.briefPrefs.collectsNews ? "订阅已保存。":"订阅已保存，新闻采集仍然关闭。");dismiss()
            } catch {status=error.localizedDescription}
            busy=false
        }
    }
}

struct LifeModelSheet: View {
    @ObservedObject private var localization=AppLanguageState.shared
    @ObservedObject var host:LifeHost
    @Environment(\.dismiss) private var dismiss
    @ViewState private var service:ModelService
    @ViewState private var base:String
    @ViewState private var wire:ModelWire
    @ViewState private var auth:String
    @ViewState private var modelPath:String
    @ViewState private var apiVersion:String
    @ViewState private var importCatalog=false
    @ViewState private var key=""
    @ViewState private var query=""
    @ViewState private var models:[CatalogModel]=[]
    @ViewState private var selection=""
    @ViewState private var status=""
    @ViewState private var busy=false
    @ViewState private var loading=false
    @ViewState private var request:Task<Void,Never>?
    @ViewState private var requestID=UUID()

    init(host:LifeHost) {
        self.host=host
        _service=ViewState(initialValue:host.assistant.service)
        _base=ViewState(initialValue:host.settings.assistantBaseURL)
        _wire=ViewState(initialValue:host.settings.assistantProtocol.flatMap(ModelWire.init(rawValue:)) ?? .automatic)
        _auth=ViewState(initialValue:host.settings.assistantOptions?["auth"] ?? "automatic")
        _modelPath=ViewState(initialValue:host.settings.assistantOptions?["models"] ?? "")
        _apiVersion=ViewState(initialValue:host.settings.assistantOptions?["version"] ?? "")
    }
    private var filtered:[CatalogModel] {
        if query.isEmpty{return models}
        return models.filter{$0.id.localizedCaseInsensitiveContains(query)||$0.name.localizedCaseInsensitiveContains(query)}
    }
    var body:some View {
        let rows=filtered
        let canSave = !busy && rows.contains(where:{$0.id==selection})
        return VStack(alignment:.leading,spacing:12) {
            Text(L("选择对话模型")).font(.title2.bold())
            Picker(L("服务商"),selection:$service){ForEach(ModelService.allCases,id:\.self){Text($0.title).tag($0)}}
                .onChange(of:service){_,_ in
                    let saved=host.settings.assistantConnections?[service.rawValue] ?? [:]
                    if service == .custom{base=saved["base"] ?? ""}
                    key="";wire=saved["wire"].flatMap(ModelWire.init(rawValue:)) ?? .automatic
                    auth=saved["auth"] ?? "automatic";modelPath=saved["models"] ?? "";apiVersion=saved["version"] ?? ""
                    reset()
                }.disabled(busy)
            Picker(L("接口协议"),selection:$wire){ForEach(ModelWire.allCases,id:\.self){Text($0.title).tag($0)}}
                .onChange(of:wire){_,_ in reset()}.disabled(busy)
            if service == .custom {
                TextField(L("API 基础地址"),text:$base).disabled(busy)
                    .onChange(of:base){_,_ in key="";reset(auto:false)}
            }
            DisclosureGroup("高级连接选项"){
                Picker(L("鉴权方式"),selection:$auth){
                    Text(L("自动")).tag("automatic");Text("Bearer").tag("bearer");Text("API-Key").tag("api-key")
                    Text("X-API-Key").tag("x-api-key");Text("X-Goog-API-Key").tag("x-goog-api-key");Text(L("无鉴权")).tag("none")
                }
                TextField(L("模型目录地址（可选，同一服务）"),text:$modelPath)
                TextField(L("API 版本参数（可选）"),text:$apiVersion)
            }
            if service != .ollama {
                SecureField(L("API 密钥，留空沿用已保存的密钥"),text:$key)
                    .disabled(busy).onSubmit{catalog(refresh:true)}
                    .onChange(of:key){_,_ in reset(auto:false)}
            }
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField(L("搜索模型名称或 ID"),text:$query).textFieldStyle(.roundedBorder)
                if loading {ProgressView().controlSize(.small)}
                Button(L("刷新列表")){catalog(refresh:true)}.disabled(busy || loading)
                Button(L("导入目录")){importCatalog=true}.disabled(busy)
            }
            ScrollView {
                LazyVStack(spacing:3) {
                    ForEach(rows,id:\.id){model in
                        Button{selection=model.id}label:{
                            HStack(spacing:9) {
                                Image(systemName:selection==model.id ? "checkmark.circle.fill":"circle")
                                    .foregroundStyle(selection==model.id ? Color.accentColor:.secondary)
                                VStack(alignment:.leading,spacing:3) {
                                    Text(model.name).font(.system(size:14,weight:.medium)).lineLimit(1)
                                    if model.id != model.name {Text(model.id).font(.system(size:12)).lineLimit(1)}
                                }
                                Spacer()
                            }.padding(.horizontal,10).padding(.vertical,7).contentShape(Rectangle())
                                .background(Color.accentColor.opacity(selection==model.id ? 0.15:0),in:RoundedRectangle(cornerRadius:8))
                        }.buttonStyle(.plain).help(model.id).disabled(busy)
                            .accessibilityAddTraits(selection==model.id ? .isSelected:[])
                    }
                    if rows.isEmpty && !loading {
                        Text(L(query.isEmpty ? "填写对应服务的密钥后，点「刷新列表」。":"没有匹配的模型。"))
                            .foregroundStyle(.secondary).padding(.top,30)
                    }
                }.padding(5)
            }.frame(height:165).background(.thinMaterial,in:RoundedRectangle(cornerRadius:10))
            Text(L(status.isEmpty ? "共 \(rows.count) 个模型。保存时不会发送测试对话。":status))
                .font(.system(size:13)).foregroundStyle(.secondary).lineLimit(3)
            HStack{
                if let endpoint=try? endpoint(),host.assistant.hasKey(endpoint) {
                    Button(L("移除配置"),role:.destructive){
                        cancelListing();busy=true
                        Task {
                            defer {busy=false}
                            do{try await host.assistant.disconnect(endpoint);key="";reset(auto:false)}
                            catch {status=error.localizedDescription}
                        }
                    }.disabled(busy)
                }
                Spacer()
                Button(L("取消")){cancelListing();dismiss()}.keyboardShortcut(.cancelAction).disabled(busy)
                Button(L("保存并测试")){save(test:true)}.disabled(!canSave)
                Button(L("使用此模型")){save(test:false)}.buttonStyle(WhaleCapsuleButtonStyle(prominent:true))
                    .keyboardShortcut(.defaultAction).disabled(!canSave)
            }
        }.padding(22).frame(width:554)
            .onAppear{reset()}.onDisappear{cancelListing()}
            .fileImporter(isPresented:$importCatalog,allowedContentTypes:[.json]){outcome in
                Task {
                    do {
                        let url=try outcome.get()
                        cancelListing();let token=requestID
                        let rows=try await Task.detached(priority:.utility) {
                            let allowed=url.startAccessingSecurityScopedResource()
                            defer{if allowed{url.stopAccessingSecurityScopedResource()}}
                            let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
                            guard size<=12*1024*1024 else{throw DeskError("模型目录文件过大。")}
                            return try ModelCatalog.snapshot(Data(contentsOf:url,options:.mappedIfSafe))
                        }.value
                        guard token==requestID else{return}
                        models=rows;selection=rows.first?.id ?? "";status="已导入 "+String(rows.count)+" 个模型，可以从列表选择。"
                    }catch{status=error.localizedDescription}
                }
            }
    }
    private func endpoint()throws->ModelEndpoint{try ModelEndpoint(service,custom:base,wire:wire,options:["auth":auth,"models":modelPath,"version":apiVersion])}
    private func cancelListing() {
        requestID=UUID();request?.cancel();request=nil;loading=false
    }
    private func reset(auto:Bool=true) {
        cancelListing();query="";status="";selection="";models=[]
        guard let ep=try? endpoint() else{return}
        if key.isEmpty {
            models=host.assistant.modelChoices(ep)
            selection=host.assistant.savedModel(ep) ?? ""
        }
        if auto && (host.assistant.hasKey(ep) || service == .ollama || service == .openrouter) {
            catalog(refresh:false)
        }
    }
    private func catalog(refresh:Bool) {
        cancelListing()
        let token=requestID,credential=key
        loading=true;status="正在读取可用的对话模型…"
        request=Task {
            defer {if requestID==token {loading=false}}
            do {
                let ep=try endpoint()
                let results=try await host.assistant.loadModels(ep,entered:credential,refresh:refresh)
                guard !Task.isCancelled,requestID==token,(try? self.endpoint())==ep else{return}
                models=results
                if !results.contains(where:{$0.id==selection}) {selection=""}
                status="已读取 \(results.count) 个模型。选中后点「使用此模型」。"
            }catch {
                guard !Task.isCancelled,requestID==token else{return}
                status=error.localizedDescription
            }
        }
    }
    private func save(test:Bool){
        guard let model=models.first(where:{$0.id==selection}) else{return}
        let entered=key
        cancelListing();busy=true
        Task{
            do {
                let ep=try endpoint()
                if test {
                    let secret=try await host.assistant.key(for:ep,entered:entered)
                    _=try await host.assistant.planner.answer(DeskAssistant.testPrompt,history:[],context:[:],model:model.id,key:secret,endpoint:ep,mayAct:false)
                }
                try await host.assistant.saveConfiguration(ep,model:model,entered:entered)
                key="";dismiss()
            }catch{status=error.localizedDescription}
            busy=false
        }
    }
}
