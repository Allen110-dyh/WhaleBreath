import AVFoundation
import Foundation

enum SpeechMode: String, Codable, CaseIterable {
    case offline, automatic, local, cloud, system
    var title: String {
        switch self {
        case .automatic: return "自动选择自然语音"
        case .offline: return "离线普通话 · Kokoro"
        case .local: return "本机 Qwen"
        case .cloud: return "在线自然语音"
        case .system: return "Mac 系统语音"
        }
    }
}

enum SpeechProvider: String, Codable, CaseIterable {
    case azure, openai, silicon, fish, minimax, compatible, edge
    var title: String {
        switch self {
        case .azure: return "微软 Azure 神经语音"
        case .openai: return "OpenAI"
        case .silicon: return "硅基流动"
        case .fish: return "Fish Audio"
        case .minimax: return "MiniMax"
        case .compatible: return "其他语音服务"
        case .edge: return "微软 Edge · 免费普通话"
        }
    }
    var defaults: (String,String) {
        switch self {
        case .azure: return ("https://southeastasia.tts.speech.microsoft.com/cognitiveservices/v1","")
        case .openai: return ("https://api.openai.com/v1/audio/speech","gpt-4o-mini-tts")
        case .silicon: return ("https://api.siliconflow.cn/v1/audio/speech","FunAudioLLM/CosyVoice2-0.5B")
        case .fish: return ("https://api.fish.audio/v1/tts","s1")
        case .minimax: return ("https://api.minimax.io/v1/t2a_v2","speech-2.6-hd")
        case .compatible, .edge: return ("","")
        }
    }
}

enum VoicePersona: String, Codable, CaseIterable {
    case serena, vivian, sohee, uncleFu, dylan, eric
    var title: String {
        switch self {
        case .serena: return "Serena · 轻柔女声"
        case .vivian: return "清亮女声"
        case .sohee: return "Sohee · 舒缓女声"
        case .uncleFu: return "Uncle Fu · 沉稳男声"
        case .dylan: return "青年男声"
        case .eric: return "低沉男声"
        }
    }
    var openAI: String {
        switch self {
        case .serena: return "shimmer"
        case .vivian: return "nova"
        case .sohee: return "coral"
        case .uncleFu: return "onyx"
        case .dylan: return "ash"
        case .eric: return "echo"
        }
    }
    var instructions: String {
        if AppStrings.code=="en" {return "Read in a calm, natural adult "+(male ? "male":"female")+" voice, using clear English. Keep one consistent voice, rate and volume. No exaggerated acting."}
        let tone: String
        switch self {
        case .serena: tone="轻柔、清楚的成年女声。"
        case .vivian: tone="清亮、平和的成年女声。"
        case .sohee: tone="舒缓、平稳的成年女声。"
        case .uncleFu: tone="沉稳、清晰的成年男声。"
        case .dylan: tone="自然、放松的成年男声。"
        case .eric: tone="温和、清楚的成年男声。"
        }
        return tone+"用标准普通话平静地读出原文，像平时和一位同事说话。全程保持同一声线、正常音高和音量，按意思短暂停顿，句尾自然落下。"
    }
    var mandarinNeural: String {
        if AppStrings.code=="en" {return englishNeural}
        switch self {
        case .serena: return "zh-CN-XiaoxiaoNeural"
        case .vivian: return "zh-CN-XiaoyiNeural"
        case .sohee: return "zh-CN-XiaohanNeural"
        case .uncleFu: return "zh-CN-YunyangNeural"
        case .dylan: return "zh-CN-YunxiNeural"
        case .eric: return "zh-CN-YunjianNeural"
        }
    }
    var englishNeural:String {
        switch self {
        case .serena:return "en-US-JennyNeural"
        case .vivian:return "en-US-AriaNeural"
        case .sohee:return "en-US-MichelleNeural"
        case .uncleFu:return "en-US-GuyNeural"
        case .dylan:return "en-US-DavisNeural"
        case .eric:return "en-US-JasonNeural"
        }
    }
    var male: Bool { self == .uncleFu || self == .dylan || self == .eric }
}

struct SpeechPreferences: Codable, Equatable {
    var mode: SpeechMode = .automatic
    var modePicked: Bool?
    var conversationVoice: VoicePersona = .serena
    var briefingVoice: VoicePersona = .serena
    var separateBriefing: Bool?
    var provider: SpeechProvider = .azure
    var azureRegion: String?
    var endpoint = ""
    var model = ""
    var customVoice = ""
    var rate = 1.0
    var volume = 0.55
    var silence = TurnTiming.standard
    var timingConfigured:Bool?
    var manualVoiceSend:Bool?
    mutating func migrateTurnTiming() {
        guard timingConfigured != true else{return}
        if abs(silence-1.2)<0.0001 {silence=TurnTiming.standard}
        timingConfigured=true
    }
    var terms = ["COMSOL": "康索尔", "LaTeX": "拉泰赫", "Zotero": "佐泰罗", "API": "A P I"]
    var bargeIn = true

    var preferredMode:SpeechMode {
        mode == .local && modePicked != true ? .automatic : mode
    }

    func persona(briefing:Bool) -> VoicePersona {
        briefing && separateBriefing == true ? briefingVoice : conversationVoice
    }

    // Legacy local profiles silently followed cloud credentials. Upgrade once,
    // leaving explicit engine choices and any later customization intact.
    mutating func stabilize(verifiedLocal:Bool) {
        guard separateBriefing == nil else {return}
        if mode == .local, modePicked != true, verifiedLocal {
            modePicked = true
            if !conversationVoice.male {conversationVoice = .serena}
        }
        separateBriefing = false
        briefingVoice = conversationVoice
    }

    func routed(openAIConfigured:Bool,localAvailable:Bool,azureConfigured:Bool=false) -> SpeechPreferences {
        var resolved=self
        resolved.mode=preferredMode
        if resolved.mode == .automatic {
            if azureConfigured || openAIConfigured {
                resolved.mode = .cloud
                resolved.provider = azureConfigured ? .azure : .openai
                resolved.model = ""
                resolved.customVoice = ""
            } else { resolved.mode = localAvailable ? .local : .system }
        }
        return resolved
    }

    func pronouncing(_ text: String) -> String {
        terms.keys.sorted { $0.count > $1.count }.reduce(text) { value, term in
            guard let word = terms[term], !term.isEmpty else { return value }
            if AppStrings.code=="en",["COMSOL":"康索尔","LaTeX":"拉泰赫","Zotero":"佐泰罗"][term]==word {return value}
            return value.replacingOccurrences(of: term, with: word, options: .caseInsensitive)
        }
    }
}

enum SpeechPayload {
    case audio(Data, openAIModel:String? = nil)
    case azureAudio(Data, synthesizedRate:Double)
    case edgeAudio(EdgeSpeech.Recording, synthesizedRate:Double)
    case system(String, VoicePersona)
}

protocol SpeechEngine {
    func render(_ text: String, voice: VoicePersona, preferences: SpeechPreferences) async throws -> SpeechPayload
}

struct SystemEnhancedTTSDriver: SpeechEngine {
    func render(_ text: String, voice: VoicePersona, preferences: SpeechPreferences) async throws -> SpeechPayload {
        .system(text, voice)
    }

    static func voice(for persona: VoicePersona) -> AVSpeechSynthesisVoice? {
        let locale = AppStrings.code=="en" ? ["en-US","en-GB"]:["zh-CN","cmn-CN"]
        let choices = AVSpeechSynthesisVoice.speechVoices().filter { locale.contains($0.language) }
        let gender: AVSpeechSynthesisVoiceGender = persona.male ? .male : .female
        let matching = choices.filter { $0.gender == gender }
        let ordered = matching.sorted {
            if $0.quality != $1.quality { return $0.quality.rawValue > $1.quality.rawValue }
            let a=locale.firstIndex(of:$0.language) ?? 3, b=locale.firstIndex(of:$1.language) ?? 3
            return a == b ? $0.identifier < $1.identifier : a < b
        }
        return ordered.first
    }
}

struct CloudTTSDriver: SpeechEngine {
    let storedKey: @MainActor (SpeechProvider) async throws -> String
    var transport: WhaleTransport? = nil
    var localRuntime = LocalNeuralTTSDriver.defaultRuntime

    func render(_ text: String, voice: VoicePersona, preferences prefs: SpeechPreferences) async throws -> SpeechPayload {
        if prefs.provider == .edge {
            let data=try await EdgeSpeech(runtime:localRuntime).synthesize([text],persona:voice,rate:prefs.rate)
            return .edgeAudio(data,synthesizedRate:prefs.rate)
        }
        if prefs.provider == .azure {
            let region=try AzureSpeech.region(prefs.azureRegion ?? AzureSpeech.defaultRegion)
            let key=try await storedKey(.azure)
            try Task.checkCancellation()
            let send=transport ?? {try await AssistantHTTP.shared.speechRequest($0,ceiling:$1)}
            let request=try AzureSpeech.request(text:text,voice:voice,key:key,region:region,rate:prefs.rate)
            var answer=try await send(request,12_000_000)
            if answer.1==400 && voice == .eric {
                try Task.checkCancellation()
                let relaxed=try AzureSpeech.request(text:text,voice:voice,key:key,region:region,rate:prefs.rate,relaxedYunjian:true)
                answer=try await send(relaxed,12_000_000)
            }
            switch answer.1 {
            case 200 where !answer.0.isEmpty: return .azureAudio(answer.0,synthesizedRate:min(1.7,max(0.65,prefs.rate)))
            case 401,403: throw DeskError("请检查 Azure Speech 密钥和资源所在的 Region。")
            case 429: throw DeskError("Azure 语音暂时达到用量限制。")
            default: throw DeskError("Azure 语音暂时不可用（HTTP \(answer.1)）。")
            }
        }
        let configuration=prefs.provider.defaults
        let address=prefs.provider == .compatible ? prefs.endpoint : configuration.0
        guard let url = URL(string: address),url.scheme == "https",url.host != nil,url.user == nil,url.password == nil
        else { throw DeskError("请输入语音服务的 HTTPS 地址。") }
        let key = try await storedKey(prefs.provider)
        try Task.checkCancellation()
        guard !key.isEmpty else { throw DeskError("请为这个语音服务填写密钥。") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let model = prefs.model.isEmpty ? configuration.1 : prefs.model
        let custom = prefs.customVoice
        let send = transport ?? {try await AssistantHTTP.shared.speechRequest($0,ceiling:$1)}
        if prefs.provider == .openai {
            let stableModel = Self.openAIModels.contains(model) ? model : configuration.1
            return try await openAISpeech(request, text:text, voice:voice, model:stableModel, send:send)
        }
        let payload: [String: Any]
        switch prefs.provider {
        case .fish:
            request.setValue(model, forHTTPHeaderField: "model")
            var body: [String: Any] = ["text": text,"format":"mp3"]
            if !custom.isEmpty { body["reference_id"]=custom }
            payload=body
        case .minimax:
            payload=["model":model,"text":text,"stream":false,"audio_setting":["format":"mp3"],
                     "voice_setting":["voice_id":custom.isEmpty ? (voice.male ? "male-qn-qingse" : "female-shaonv") : custom]]
        case .silicon:
            payload=["model":model,"input":text,"voice":custom.isEmpty ? "\(model):\(voice.male ? "alex":"anna")":custom,"response_format":"mp3"]
        default:
            payload=["model":model,"input":text,"voice":custom.isEmpty ? voice.openAI:custom,"response_format":"mp3"]
        }
        request.httpBody=try JSONSerialization.data(withJSONObject:payload)
        let response = try await send(request, 12_000_000)
        guard response.1 == 200 else{throw DeskError("语音服务返回 HTTP \(response.1)。")}
        if prefs.provider == .minimax {
            let json=try JSONSerialization.jsonObject(with:response.0) as? [String:Any]
            guard let audio=(json?["data"] as? [String:Any])?["audio"] as? String,audio.count.isMultiple(of:2) else{
                throw DeskError("语音服务没有返回可播报的音频。")
            }
            let bytes=Array(audio.utf8)
            var decoded=Data()
            for i in stride(from:0,to:bytes.count,by:2) {
                guard let part=UInt8(String(decoding:bytes[i...i+1],as:UTF8.self),radix:16) else {throw DeskError("返回的音频格式有误。")}
                decoded.append(part)
            }
            return .audio(decoded)
        }
        return .audio(response.0)
    }

    static let openAIModels = ["gpt-4o-mini-tts", "tts-1", "tts-1-hd"]

    private func openAISpeech(_ request:URLRequest,text:String,voice:VoicePersona,model:String,
                              send:WhaleTransport) async throws -> SpeechPayload {
        var request=request
        let first=Self.openAIPayload(text:text,voice:voice,model:model)
        request.httpBody=try JSONSerialization.data(withJSONObject:first)
        let response=try await send(request,12_000_000)
        if model == "gpt-4o-mini-tts", Self.modelUnavailable(status:response.1,body:response.0) {
            throw DeskError("所选语音模型暂不可用，可在声音设置中选择其他模型。")
        }
        switch response.1 {
        case 200 where !response.0.isEmpty:return .audio(response.0,openAIModel:model)
        case 401,403:throw DeskError("OpenAI 未接受这个语音密钥或项目权限。")
        case 429:throw DeskError("OpenAI 语音暂时达到用量限制。")
        default:throw DeskError("OpenAI 语音服务暂时不可用（HTTP \(response.1)）。")
        }
    }

    private static func openAIPayload(text:String,voice:VoicePersona,model:String) -> [String:Any] {
        var body:[String:Any]=["model":model,"input":text,"voice":voice.openAI,"response_format":"mp3"]
        if model == "gpt-4o-mini-tts" {body["instructions"]=voice.instructions}
        return body
    }

    private static func modelUnavailable(status:Int,body:Data) -> Bool {
        guard status == 400 || status == 404,
              let json = (try? JSONSerialization.jsonObject(with:body)) as? [String:Any],
              let error = json["error"] as? [String:Any] else {return false}
        return ["model_not_found","unsupported_model","invalid_model"].contains(error["code"] as? String ?? "") ||
            error["param"] as? String == "model"
    }


}

final class LocalNeuralTTSDriver: SpeechEngine, @unchecked Sendable {
    static let defaultRuntime=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("WhaleBreath/SpeechRuntime",isDirectory:true)
    let runtime: URL
    private let queue=DispatchQueue(label:"local.whalebreath.synthesis",qos:.utility)
    private var process: Process?, input: FileHandle?, output: FileHandle?
    private var idle: DispatchWorkItem?
    private let cache=NSCache<NSString,NSData>()

    init(runtime:URL=LocalNeuralTTSDriver.defaultRuntime) {
        self.runtime=runtime
        cache.totalCostLimit=10_000_000
    }
    func isInstalled() async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos:.utility).async { [runtime] in
                let fm = FileManager.default
                let python = runtime.appendingPathComponent("python/bin/python")
                let files = ["config.json", "model.safetensors","speech_tokenizer/model.safetensors",
                             "verification/speakers.npy","verification/tone.onnx","verification/content.onnx",
                             "verification/tokens.txt","verification/packages/sherpa_onnx/__init__.py"]
                let ready = fm.isExecutableFile(atPath:python.path) && files.allSatisfy {
                    fm.isReadableFile(atPath:runtime.appendingPathComponent("model/"+$0).path)
                }
                continuation.resume(returning: ready)
            }
        }
    }
    func render(_ text:String,voice:VoicePersona,preferences:SpeechPreferences) async throws -> SpeechPayload {
        try Task.checkCancellation()
        guard SpeechPreferences.localChoices.contains(voice) else{
            throw DeskError("这个旧音色已停用，请在声音设置里选择普通话音色。")
        }
        let key=(voice.rawValue+"|"+text) as NSString
        if let audio=cache.object(forKey:key) {return .audio(audio as Data)}
        guard await isInstalled() else {throw DeskError("缺少本机普通话资源，请检查语音引擎。")}
        try Task.checkCancellation()
        let lease = VoiceProcessLease()
        let result:Data = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    do { try lease.check() }
                    catch { continuation.resume(throwing:error); return }
                    do {
                        let data = try self.synthesize(text,voice:voice,lease:lease)
                        continuation.resume(returning:data)
                    } catch {
                        if !(error is RejectedSpeech) {self.shutdown()}
                        continuation.resume(throwing:error)
                    }
                }
            }
        } onCancel: {
            lease.cancel()
        }
        try Task.checkCancellation()
        if text.count<=66 {cache.setObject(result as NSData,forKey:key,cost:result.count)}
        return .audio(result)
    }
    private func shutdown() {
        idle?.cancel();idle=nil
        if let process,process.isRunning{process.terminate()}
        process=nil;input=nil;output=nil
    }
    private func synthesize(_ text:String,voice:VoicePersona,lease:VoiceProcessLease) throws -> Data {
        idle?.cancel()
        if process?.isRunning != true {
            let python=runtime.appendingPathComponent("python/bin/python")
            let model=runtime.appendingPathComponent("model")
            guard FileManager.default.isExecutableFile(atPath:python.path),
                  FileManager.default.fileExists(atPath:model.path),
                  let worker=WhaleResources.url(forResource:"LocalSpeech",withExtension:"py")
            else {throw DeskError("本机自然语音尚未安装。")}
            let stdin=Pipe(),stdout=Pipe(),proc=Process()
            proc.executableURL=python;proc.arguments=["-I","-B",worker.path,model.path]
            proc.standardInput=stdin;proc.standardOutput=stdout;proc.standardError=FileHandle.nullDevice
            try proc.run()
            process=proc;input=stdin.fileHandleForWriting;output=stdout.fileHandleForReading
        }
        guard let process,let input,let output else{throw DeskError("本机语音暂时无法启动。")}
        let target=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".wav")
        defer{try? FileManager.default.removeItem(at:target)}
        let expiry=DispatchWorkItem{lease.cancel()}
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+60,execute:expiry)
        defer{expiry.cancel();lease.release()}
        var request=try JSONSerialization.data(withJSONObject:["text":text,"voice":voice.rawValue.lowercased(),"path":target.path])
        request.append(10)
        try input.write(contentsOf:request)
        try lease.attach(process)
        var reply=Data()
        while reply.count<4096,let byte=try output.read(upToCount:1),!byte.isEmpty,byte.first != 10 {reply.append(byte)}
        lease.release()
        try lease.check()
        guard let result = try? JSONSerialization.jsonObject(with:reply) as? [String:Any] else {
            throw DeskError("本机语音启动失败，请检查语音引擎。")
        }
        let stop=DispatchWorkItem{[weak self] in self?.shutdown()}
        idle=stop;queue.asyncAfter(deadline:.now()+15,execute:stop)
        guard result["ok"] as? Bool == true else {throw RejectedSpeech()}
        return try Data(contentsOf:target)
    }
}

struct RejectedSpeech: LocalizedError {
    var errorDescription: String? { "这段语音未通过检查，已保留文字。" }
}

struct SpokenPart: Identifiable {
    var id = UUID().uuidString
    var title: String
    var text: String
    var storyID: String?
    var storyGroup: String?
}

/// A story is read only once every one of its parts has actually finished.
/// Seeking to the last paragraph is not enough, and replay can fill a gap.
struct StoryReadProgress {
    private var remaining:[String:Set<Int>]=[:]
    init(_ parts:[SpokenPart]=[]) {
        for (index,part) in parts.enumerated() {
            if let key=part.storyGroup ?? part.storyID {remaining[key,default:[]].insert(index)}
        }
    }
    mutating func complete(_ part:SpokenPart,at index:Int)->String? {
        guard let key=part.storyGroup ?? part.storyID,remaining[key]?.remove(index) != nil,
              remaining[key]?.isEmpty==true else{return nil}
        remaining.removeValue(forKey:key)
        return key
    }
}

@MainActor final class SpeechPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    static let previewText = "上午九点半有组会，下午整理笔记。"
    @Published private(set) var current: SpokenPart?
    @Published private(set) var playing = false
    @Published private(set) var loading = false
    @Published private(set) var rate = 1.0
    @Published private(set) var status = ""
    @Published private(set) var engineName = ""
    @Published private(set) var needsRepair = false
    @Published private(set) var previewVoice: VoicePersona?
    @Published private(set) var replyID: String?
    @Published private(set) var progress = ""
    private var missed = 0
    private var readProgress=StoryReadProgress()
    private let synth = AVSpeechSynthesizer()
    private let allowed: () -> Bool
    private let preferences: () -> SpeechPreferences
    private let openAIConfigured: () async -> Bool
    private let azureConfigured: () async -> Bool
    private let cloud: CloudTTSDriver
    private let local = LocalNeuralTTSDriver()
    private var index = 0
    private var parts: [SpokenPart] = []
    private var voice = VoicePersona.serena
    private var config = SpeechPreferences()
    private var prefetch: (index: Int, task: Task<SpeechPayload, Error>)?
    private var player: AVAudioPlayer?
    private var utterance: AVSpeechUtterance?
    private var synthesizedRate = 1.0
    private var generation = UUID()
    private var job: Task<Void, Never>?
    private var chapterClock:Task<Void,Never>?
    private var chapterStarts:[Double]=[]
    private var offlineOutput:MandarinOutput?
    private var pausedOffline=false
    private var replyFinished: (() -> Void)?
    var isVoiceReply: Bool { replyFinished != nil }
    var onRead: ((String) -> Void)?
    var onFinish: (() -> Void)?
    var onFailure: (() -> Void)?
    var onBegin: (() -> Void)?

    init(allowed:@escaping ()->Bool, preferences:@escaping ()->SpeechPreferences, openAIConfigured:@escaping () async ->Bool,
         azureConfigured:@escaping () async ->Bool = {false}, cloudTransport:WhaleTransport?=nil,
         cloudKey:@escaping @MainActor (SpeechProvider) async throws ->String) {
        self.allowed=allowed;self.preferences=preferences;self.openAIConfigured=openAIConfigured
        self.azureConfigured=azureConfigured
        cloud=CloudTTSDriver(storedKey:cloudKey,transport:cloudTransport)
        super.init();synth.delegate=self
    }

    func play(_ items: [SpokenPart], briefing: Bool = false, replyFinished: (() -> Void)? = nil) {
        begin(items, briefing: briefing, preview: nil, replyFinished:replyFinished)
    }

    func sample(_ persona: VoicePersona) {
        begin([SpokenPart(title: preferences().name(for:persona), text: AppStrings.code=="en" ? "Take a short break. You can return to your next step when you are ready.":Self.previewText)], briefing: false, preview: persona)
    }

    private func begin(_ items: [SpokenPart], briefing: Bool, preview: VoicePersona?,replyFinished:(()->Void)?=nil) {
        stop()
        guard allowed() else { return }
        config=preferences()
        parts = config.continuousReading ? SpeechCopy.continuous(items) : SpeechCopy.parts(items)
        guard !parts.isEmpty else { return }
        readProgress=StoryReadProgress(parts)
        self.replyFinished = replyFinished
        replyID = replyFinished == nil ? nil : items.first?.id
        onBegin?()
        voice = preview ?? config.persona(briefing: briefing)
        previewVoice = preview
        rate = min(1.7, max(0.65, config.rate))
        config.mode = config.preferredMode
        start()
    }

    private func clearOutput() {
        generation = UUID()
        chapterClock?.cancel()
        chapterClock=nil
        chapterStarts=[]
        job?.cancel()
        job = nil
        offlineOutput?.end()
        offlineOutput=nil
        pausedOffline=false
        player?.stop()
        player = nil
        utterance = nil
        synth.stopSpeaking(at: .immediate)
        playing = false
        loading = false
    }

    func stop() {
        clearOutput()
        replyFinished = nil
        replyID = nil
        prefetch?.task.cancel()
        prefetch = nil
        parts = []
        index = 0
        current = nil
        previewVoice = nil
        progress = ""
        missed=0
        readProgress=StoryReadProgress()
        status = ""
        engineName = ""
        needsRepair = false
    }

    private func fail(_ message: String) {
        // A rejected or corrupt paragraph must not discard later paragraphs.
        if !config.continuousReading,index+1 < parts.count, allowed() {
            missed+=1
            step(finished:false)
            return
        }
        stop()
        status = message
        needsRepair = true
        onFailure?()
    }

    func toggle() {
        guard allowed(), current != nil else { return }
        if let output=offlineOutput {
            pausedOffline.toggle()
            output.setPaused(pausedOffline)
            playing = !pausedOffline && output.buffered
            return
        }
        if playing {
            player?.pause()
            synth.pauseSpeaking(at: .word)
            playing = false
        } else if let player { playing = player.play() }
        else if synth.isPaused { playing = synth.continueSpeaking() }
    }
    func next() {
        guard current != nil else { return }
        if config.continuousReading {
            guard !loading else{return}
            if index+1<parts.count {seek(index+1);return}
        }
        step(finished:false)
    }
    func previous() {
        guard !parts.isEmpty else { return }
        if config.continuousReading {seek(max(0,index-1));return}
        clearOutput()
        prefetch?.task.cancel()
        prefetch = nil
        index = max(0, index - 1)
        start()
    }
    func setVolume(_ new:Double) {
        let value=min(1,max(0,new))
        config.volume=value
        player?.setVolume(Float(value),fadeDuration:0.15)
        offlineOutput?.setVolume(value)
    }
    func setRate(_ new: Double) {
        rate = min(1.7, max(0.65, new))
        player?.rate = Float(rate / synthesizedRate)
        offlineOutput?.setRelativeRate(rate/synthesizedRate)
        if utterance != nil { clearOutput(); start() }
    }

    private func seek(_ target:Int) {
        if let output=offlineOutput,allowed(),parts.indices.contains(target) {
            index=target
            updateChapter()
            output.seek(target)
            loading = !output.buffered
            playing = output.buffered && !pausedOffline
            return
        }
        guard allowed(),let player,chapterStarts.indices.contains(target) else{return}
        player.currentTime=chapterStarts[target]
        index=target
        updateChapter()
    }
    private func updateChapter() {
        current=parts[index]
        progress=parts.count>1 ? "\(index+1) / \(parts.count)":""
    }
    private func finishStory() {
        if let current,let story=readProgress.complete(current,at:index) {
            onRead?(story)
        }
    }
    private func syncChapters(at time:Double) {
        while chapterStarts.indices.contains(index+1),time>=chapterStarts[index+1] {
            finishStory()
            index+=1
            updateChapter()
        }
    }
    private func trackChapters() {
        guard chapterStarts.count>1 else{return}
        let id=generation
        chapterClock=Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for:.milliseconds(100))
                guard let self,!Task.isCancelled,id==generation,let player else{return}
                guard allowed() else{stop();return}
                if playing {syncChapters(at:player.currentTime)}
            }
        }
    }
    private func step(finished: Bool = true) {
        if finished {finishStory()}
        clearOutput()
        index += 1
        if index >= parts.count {
            let notify = previewVoice == nil
            let completion = finished ? replyFinished : nil
            let skipped=missed
            stop()
            if skipped>0 {
                status="有 \(skipped) 段未能朗读，已保留文字。"
                needsRepair=true
                onFailure?()
                return
            }
            if notify { onFinish?() }
            completion?()
            return
        }
        start()
    }

    private func streamMandarin(_ id:UUID) async throws {
        let lines=parts.map{config.pronouncing($0.text)}
        let engine=OfflineMandarin(runtime:local.runtime)
        let name=OfflineVoice.profile(voice).name
        synthesizedRate=min(1.7,max(0.65,config.rate))
        try await engine.render(lines,voice:voice,rate:synthesizedRate) { [weak self] packet in
            guard let self,self.generation==id,self.allowed() else{throw CancellationError()}
            if self.offlineOutput==nil {
                let output=try MandarinOutput(volume:self.config.volume)
                output.setRelativeRate(self.rate/self.synthesizedRate)
                output.onComplete={ [weak self] chapter in
                    guard let self,self.generation==id,self.index==chapter else{return}
                    guard self.allowed() else {self.stop();return}
                    if chapter+1==self.parts.count {self.step();return}
                    self.finishStory()
                    self.index+=1
                    self.updateChapter()
                    let ready=self.offlineOutput?.buffered==true
                    self.loading = !ready
                    self.playing = ready && !self.pausedOffline
                }
                self.offlineOutput=output
                self.engineName="本机 Kokoro · "+name
            }
            try self.offlineOutput?.append(packet)
            if self.offlineOutput?.buffered==true {
                self.loading=false
                self.playing = !self.pausedOffline
            }
        }
    }

    private func start() {
        guard allowed(), parts.indices.contains(index) else { stop(); return }
        updateChapter()
        loading = true
        let id = generation
        job = Task { [weak self] in
            guard let self,id==generation,!Task.isCancelled else { return }
            // Resolve once. A change of credentials or a failed segment must
            // never replace a voice midway through the same playback.
            if config.mode == .automatic {
                let azure = await azureConfigured()
                guard id==generation,!Task.isCancelled else{return}
                let openAI = !azure ? await openAIConfigured() : false
                guard id==generation,!Task.isCancelled else{return}
                let installed = !azure && !openAI ? await local.isInstalled() : false
                guard id == generation, !Task.isCancelled else { return }
                config = config.routed(openAIConfigured: openAI, localAvailable: installed, azureConfigured: azure)
            }
            guard id == generation, !Task.isCancelled else { return }
            guard allowed() else { stop(); return }
            let text = config.pronouncing(parts[index].text)
            let payload: SpeechPayload
            do {
                if config.usesEdge {
                    let lines=parts.map{self.config.pronouncing($0.text)}
                    let recording=try await EdgeSpeech(runtime:cloud.localRuntime).synthesize(lines,persona:voice,rate:config.rate)
                    payload = .edgeAudio(recording,synthesizedRate:config.rate)
                } else if let prepared = prefetch, prepared.index == index {
                    prefetch = nil
                    payload = try await withTaskCancellationHandler {
                        try await prepared.task.value
                    } onCancel: {
                        prepared.task.cancel()
                    }
                } else {
                    switch config.mode {
                    case .offline:
                        try await streamMandarin(id)
                        return
                    case .local:
                        payload = try await local.render(text, voice: voice, preferences: config)
                    case .cloud:
                        payload = try await cloud.render(text, voice: voice, preferences: config)
                    case .system:
                        payload = try await SystemEnhancedTTSDriver().render(text, voice: voice, preferences: config)
                    case .automatic: return
                    }
                }
            } catch {
                guard id == generation, !Task.isCancelled else { return }
                guard allowed() else{stop();return}
                let reason = (error as? LocalizedError)?.errorDescription ?? "这段语音暂时无法生成，已保留文字。"
                fail(reason)
                return
            }
            guard id == generation, !Task.isCancelled else { return }
            guard allowed() else { stop(); return }
            loading = false
            output(payload)
            if id == generation, playing, config.mode == .local, parts.indices.contains(index + 1) {
                let next = config.pronouncing(parts[index + 1].text)
                prefetch = (index + 1, Task { [local, voice, config] in
                    try Task.checkCancellation()
                    return try await local.render(next, voice: voice, preferences: config)
                })
            }
        }
    }

    private func output(_ payload: SpeechPayload) {
        let volume = Float(min(1, max(0, config.volume)))
        switch payload {
        case .audio(let data, let model):
            let provider = config.mode == .local ? "本机 Qwen 1.7B" : config.provider.title
            let identity = model == nil ? voice.title : voice.openAI
            engineName = provider + " · " + identity + (model.map { " · " + $0 } ?? "")
            playAudio(data, volume: volume, base: 1)
        case let .edgeAudio(recording, base):
            engineName="微软 Edge · "+EdgeVoice.profile(voice).name
            chapterStarts=recording.starts
            playAudio(recording.audio, volume:volume, base:base)
            if playing {trackChapters()}
        case let .azureAudio(data, base):
            engineName = "Azure · " + voice.mandarinNeural
            playAudio(data, volume: volume, base: base)
        case .system(let text, let persona):
            guard let system = SystemEnhancedTTSDriver.voice(for: persona) else {
                fail("Mac 缺少对应的普通话声音，请在声音设置中选择其他引擎。")
                return
            }
            engineName = "Mac · " + system.name
            let speech = AVSpeechUtterance(string: text)
            speech.voice = system
            speech.rate = min(AVSpeechUtteranceMaximumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * Float(rate))
            speech.volume = volume
            utterance = speech
            playing = true
            synth.speak(speech)
        }
    }

    private func playAudio(_ data: Data, volume: Float, base: Double) {
        guard let audio = try? AVAudioPlayer(data: data), audio.duration.isFinite, audio.duration > 0 else {
            fail("音频未能解码，已保留文字。")
            return
        }
        synthesizedRate = base
        player = audio
        audio.delegate = self
        audio.volume = volume
        audio.enableRate = true
        audio.rate = Float(rate / base)
        playing = audio.play()
        if !playing { fail("音频播放失败，已保留文字。") }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.player === player else { return }
            if flag {
                self.syncChapters(at:.infinity)
                self.step()
            } else { self.fail("这段音频播放中断。") }
        }
    }
    nonisolated func audioPlayerDecodeErrorDidOccur(_ player:AVAudioPlayer,error:Error?) {
        Task { @MainActor in
            guard self.player === player else{return}
            self.fail("音频解码中断，已保留文字。")
        }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in if self.utterance === utterance { self.step() } }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.utterance === utterance else{return}
            self.stop()
            self.status="系统已中断朗读，已保留文字。"
            self.onFailure?()
        }
    }
}
