import Foundation
import AVFoundation

/// Only the published zh-CN adult voices available through Edge. The existing
/// persona keys remain stable so a saved selection survives the change of engine.
struct EdgeVoice: Equatable {
    let name:String
    let id:String
    let pace:Double
    static func profile(_ persona:VoicePersona)->Self {
        if AppStrings.code=="en" {return Self(name:persona.englishNeural,id:persona.englishNeural,pace:1)}
        switch persona {
        case .serena:return Self(name:"晓晓 · 日常女声",id:"zh-CN-XiaoxiaoNeural",pace:1)
        case .vivian:return Self(name:"晓伊 · 清亮女声",id:"zh-CN-XiaoyiNeural",pace:0.96)
        case .sohee:return Self(name:"晓晓 · 慢读版",id:"zh-CN-XiaoxiaoNeural",pace:0.90)
        case .uncleFu:return Self(name:"云扬 · 平稳男声",id:"zh-CN-YunyangNeural",pace:0.96)
        case .dylan:return Self(name:"云希 · 青年男声",id:"zh-CN-YunxiNeural",pace:0.98)
        case .eric:return Self(name:"云健 · 低沉男声",id:"zh-CN-YunjianNeural",pace:1)
        }
    }
    func arguments(rate:Double)->[String] {
        let speed=min(1.7,max(0.65,rate.isFinite ? rate:1))
        let percent=Int(((speed*pace-1)*100).rounded())
        let value=(percent>=0 ? "+":"")+String(percent)+"%"
        return ["-B","-c",EdgeSpeech.script,id,value]
    }
}

extension SpeechPreferences {
    var usesEdge:Bool {preferredMode == .cloud && provider == .edge}
    var continuousReading:Bool {usesEdge || preferredMode == .offline}
    static let localChoices:[VoicePersona]=[.serena,.sohee,.uncleFu]
    var choices:[VoicePersona] {
        preferredMode == .local ? Self.localChoices:VoicePersona.allCases
    }
    func name(for voice:VoicePersona)->String {
        if preferredMode == .offline {return OfflineVoice.profile(voice).name}
        if usesEdge {return EdgeVoice.profile(voice).name}
        if preferredMode == .cloud && provider == .azure {return voice.mandarinNeural}
        if preferredMode == .cloud && provider == .openai {return voice.openAI}
        return voice.title
    }
    mutating func useEdge() {
        mode = .cloud
        modePicked=true
        provider = .edge
        if separateBriefing != true {briefingVoice=conversationVoice}
    }
    mutating func selectEngine(_ value:SpeechMode) {
        mode=value;modePicked=true
        if !choices.contains(conversationVoice) {conversationVoice=conversationVoice.male ? .uncleFu:.serena}
        if !choices.contains(briefingVoice) {briefingVoice=briefingVoice.male ? .uncleFu:.serena}
    }
}

struct EdgeSpeech {
    let runtime:URL

    // Only the fixed script, speaker and pace appear as arguments. Personal text
    // travels over stdin. A single stream carries both audio and sentence timing.
    static let script = #"""
import asyncio, edge_tts, html, json, sys
def letters(text):
    return ''.join(c for c in html.unescape(text) if c.isalnum()).lower()
async def render():
    parts = json.loads(sys.stdin.buffer.read())
    text = '\n'.join(parts)
    data = bytearray()
    markers = []
    spoken = []
    offset = 0
    end = 0
    stream = edge_tts.Communicate(text, sys.argv[1], rate=sys.argv[2], boundary='SentenceBoundary')
    async for packet in stream.stream():
        if packet['type'] == 'audio':
            data.extend(packet['data'])
        elif packet['type'] == 'SentenceBoundary':
            letters_in_sentence = letters(packet['text'])
            if not letters_in_sentence:
                continue
            markers.append((offset, packet['offset'] / 10000000))
            end = (packet['offset'] + packet['duration']) / 10000000
            offset += len(letters_in_sentence)
            spoken.append(letters_in_sentence)
    if not data or not markers or ''.join(spoken) != letters(text):
        raise ValueError('Incomplete narration')
    first = 0
    starts = []
    for part in parts:
        time = min(markers, key=lambda m:abs(m[0]-first))[1]
        starts.append(time if starts else 0)
        first += len(letters(part))
    sys.stdout.buffer.write(json.dumps({'starts':starts, 'end':end}).encode()+b'\n'+data)
asyncio.run(render())
"""#

    struct Markers:Codable {
        let starts:[Double]
        let end:Double
        func valid(count:Int,duration:Double)->Bool {
            starts.count==count && starts.first==0 && end>0 && end<=duration+0.25 &&
            starts.allSatisfy{$0>=0 && $0<duration && $0<end} &&
            zip(starts,starts.dropFirst()).allSatisfy{$0<$1}
        }
    }

    struct Recording {
        let audio:Data
        let starts:[Double]
    }

    func synthesize(_ parts:[String],persona:VoicePersona,rate:Double) async throws->Recording {
        let voice=EdgeVoice.profile(persona)
        let python=runtime.appendingPathComponent("python/bin/python")
        guard FileManager.default.isExecutableFile(atPath:python.path) else {
            throw DeskError("缺少微软 Edge 语音运行环境。请在声音设置中检查引擎。")
        }
        let input=try JSONEncoder().encode(parts)
        guard !parts.isEmpty else{throw DeskError("没有需要朗读的文字。")}
        let lease=VoiceProcessLease()
        // Retry before playback starts, never replace a speaker mid-reading.
        for attempt in 0...1 {
            try Task.checkCancellation()
            if attempt>0 {try await Task.sleep(for:.milliseconds(250))}
            let data:Data=try await withTaskCancellationHandler {
                try await Task.detached(priority:.userInitiated) {
                    try lease.check()
                    let process=Process(),source=Pipe(),output=Pipe()
                    process.executableURL=python
                    process.arguments=voice.arguments(rate:rate)
                    process.standardInput=source
                    process.standardOutput=output
                    process.standardError=FileHandle.nullDevice
                    try process.run()
                    do {try lease.attach(process)}
                    catch {if process.isRunning {process.terminate()};throw error}
                    defer{lease.release()}
                    let timeout=DispatchWorkItem { [weak process] in
                        if let process,process.isRunning {process.terminate()}
                    }
                    let seconds=min(90,18+input.count/300)
                    DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+Double(seconds),execute:timeout)
                    defer{timeout.cancel()}
                    try? source.fileHandleForWriting.write(contentsOf:input)
                    try? source.fileHandleForWriting.close()
                    let bytes=output.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    try lease.check()
                    return process.terminationStatus==0 ? bytes:Data()
                }.value
            } onCancel:{lease.cancel()}
            try Task.checkCancellation()
            guard let split=data.firstIndex(of:10),
                  let marks=try? JSONDecoder().decode(Markers.self,from:data.prefix(upTo:split)) else{continue}
            let bytes=Data(data.dropFirst(split+1))
            guard let decoder=try? AVAudioPlayer(data:bytes),decoder.duration.isFinite,
                  marks.valid(count:parts.count,duration:decoder.duration) else{continue}
            return Recording(audio:bytes,starts:marks.starts)
        }
        throw DeskError("微软没有返回完整语音，文字已保留。请稍后重试。")
    }
}
