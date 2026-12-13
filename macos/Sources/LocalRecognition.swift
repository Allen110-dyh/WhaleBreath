import Foundation
import Darwin

/// Associates cancellation with exactly one request. The TTS worker is reused,
/// so a late stop must never terminate the following request.
final class VoiceProcessLease: @unchecked Sendable {
    private let lock = NSLock()
    private var running: Process?
    private var cancelled = false

    func check() throws {
        if lock.withLock({ cancelled }) { throw CancellationError() }
    }

    func attach(_ process: Process) throws {
        try lock.withLock {
            guard !cancelled else { throw CancellationError() }
            running = process
        }
    }

    func release() { lock.withLock { running = nil } }

    func cancel() {
        lock.withLock {
            cancelled = true
            if let running, running.isRunning { running.terminate() }
            running = nil
        }
    }
}

/// The speech runtime already includes the Mandarin recognizer used to check TTS.
/// Float32 samples go only through a pipe. Raw microphone audio is never persisted.
enum LocalRecognition {
    static func available() async -> Bool {
        await Task.detached(priority: .utility) {
            let runtime = LocalNeuralTTSDriver.defaultRuntime
            let files = ["python/bin/python", "model/verification/content.onnx",
                         "model/verification/tokens.txt", "model/verification/packages/sherpa_onnx/__init__.py"]
            return files.allSatisfy { FileManager.default.isReadableFile(atPath: runtime.appendingPathComponent($0).path) }
                && WhaleResources.url(forResource:"RecognizeSpeech",withExtension:"py") != nil
        }.value
    }

    static func transcribe(_ samples: Data, rate: Int) async throws -> String {
        guard (8000...192000).contains(rate),!samples.isEmpty else{throw DeskError("没有收到声音，请检查输入设备。")}
        let ranges=await Task.detached(priority:.userInitiated){segments(samples,rate:rate)}.value
        var parts=[String]()
        for range in ranges {
            try Task.checkCancellation()
            let part=try await decode(ranges.count==1 ? samples:samples.subdata(in:range),rate:rate)
            if !part.isEmpty {parts.append(part)}
        }
        return parts.joined(separator:AppStrings.code=="en" ? " ":"，")
    }

    /// SenseVoice accepts at most 62 seconds per invocation. Split a long turn
    /// at the quietest short window, preserving every sample in order.
    static func segments(_ data:Data,rate:Int)->[Range<Int>] {
        let stride=MemoryLayout<Float>.stride
        let size=data.count/stride
        guard rate>0,size>rate*59 else{return [0..<data.count]}
        return data.withUnsafeBytes { bytes -> [Range<Int>] in
            let frames=bytes.bindMemory(to:Float.self)
            var result=[Range<Int>](),start=0
            while size-start>rate*59 {
                let width=max(1,rate/8)
                var best=Double.infinity,cut=start+rate*50
                for i in Swift.stride(from:start+rate*40,through:start+rate*54,by:width) {
                    var energy=0.0
                    for j in Swift.stride(from:i,to:i+width,by:8) {let v=Double(frames[j]);energy+=v*v}
                    if energy<best {best=energy;cut=i+width/2}
                }
                result.append(start*stride..<cut*stride);start=cut
            }
            result.append(start*stride..<data.count)
            return result
        }
    }

    private static func decode(_ samples: Data, rate: Int) async throws -> String {
        let runtime = LocalNeuralTTSDriver.defaultRuntime
        let lease = VoiceProcessLease()
        let task = Task.detached(priority:.userInitiated) { () throws -> String in
            guard !samples.isEmpty, (8000...192000).contains(rate),
                  let script=WhaleResources.url(forResource:"RecognizeSpeech",withExtension:"py") else {
                throw DeskError("没有收到声音，请检查输入设备。")
            }
            let cmd=Process(), input=Pipe(), output=Pipe()
            cmd.executableURL=runtime.appendingPathComponent("python/bin/python")
            cmd.arguments=["-I","-B",script.path,runtime.appendingPathComponent("model/verification").path,String(rate),AppStrings.code=="en" ? "en":"zh"]
            cmd.standardInput=input
            cmd.standardOutput=output
            cmd.standardError=FileHandle.nullDevice
            try Task.checkCancellation()
            try cmd.run()
            let limit=DispatchWorkItem {if cmd.isRunning {cmd.terminate()}}
            DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+10,execute:limit)
            defer {
                lease.release()
                limit.cancel()
                if cmd.isRunning {cmd.terminate()}
            }
            // A long write to a full pipe can block until the recognizer
            // consumes the audio. Make the worker cancellable during that write.
            let writer=input.fileHandleForWriting
            guard fcntl(writer.fileDescriptor,F_SETNOSIGPIPE,1) != -1 else {
                throw DeskError("无法连接本机语音识别，请重试。")
            }
            try lease.attach(cmd)
            try writer.write(contentsOf:samples)
            try writer.close()
            let data=try output.fileHandleForReading.readToEnd() ?? Data()
            cmd.waitUntilExit()
            try Task.checkCancellation()
            guard cmd.terminationStatus==0 else {throw DeskError("本机语音识别暂时不可用，请重试。")}
            return String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        }
        return try await withTaskCancellationHandler(operation:{try await task.value}, onCancel:{
            task.cancel()
            lease.cancel()
        })
    }
}

enum TurnTiming {
    static let standard=3.5
    static let limits:ClosedRange<Double>=1...10
    static let continuation=2.5
    static let recordingLimit=120.0
    static func cancelsTurn(_ text:String)->Bool {
        // Match a standalone end command, including the final clause of a
        // local transcription split at a pause. Keep mentions in a sentence.
        let clean=text.trimmingCharacters(in:.punctuationCharacters.union(.whitespacesAndNewlines))
        let tail=clean.components(separatedBy:CharacterSet(charactersIn:"。！？!?，,；;\n")).last ?? ""
        let command=tail.filter{!$0.isWhitespace}
        return ["结束对话","停止语音","取消录音","关闭麦克风","停止收听","取消发送","这句不发了","取消这句"].contains(command)
    }
    static func normalizeDictation(_ text:String)->String {
        guard ["课题","研究方向","我要研究","我在研究"].contains(where:text.contains) else{return text}
        return text
            .replacingOccurrences(of:#"研究[，,]\s*课题"#,with:"研究课题",options:.regularExpression)
            .replacingOccurrences(of:#"(第[一二三四五六七八九十1-9]个?)[，,]\s*(?=(?:研究)?课题)"#,with:"$1",options:.regularExpression)
    }
    static func unfinished(_ text:String)->Bool {
        let value=text.trimmingCharacters(in:.punctuationCharacters.union(.whitespacesAndNewlines))
        guard !value.isEmpty else{return false}
        if value.agendaHas(#"(?:帮我把|我想把|把那个|把刚才的|还有就是|再加一条|改到|改成|挪到|调整到|移到|安排在|从明天到|等下我想想|说错了|不对不对|我的意思是|应该是|到下午|提醒我|帮我安排|帮我记个|请帮我)(?:那个|嗯|呃)?$"#) {return true}
        return ["然后","然后呢","接下来是","还有一个","以及","我想说","我的意思是","目标是","目标就是","我还没说完","先别发","等一下我想想","还要在","还需要在","课题是","课题叫","第二个是","第三个是","主题是","优先级是","改成","改到","提醒我去","帮我记一下","比如说","也就是说"].contains(where:value.hasSuffix)
    }
}

/// End a turn from the audio signal even when the recognizer stops returning interim text.
struct SpeechEndpoint {
    let pause: Double
    private var elapsed = 0.0
    private var voiced = 0.0
    private var lastSpeech = 0.0
    private var floor = 0.001
    private var peak = 0.0
    var detected: Bool { voiced >= 0.10 }
    var quiet:Double {detected ? max(0,elapsed-lastSpeech):0}
    mutating func transcriptChanged(){
        voiced=max(0.10,voiced)
        lastSpeech=elapsed
    }
    var silenceProgress:Double {
        guard detected else{return 0}
        return min(1,max(0,(elapsed-lastSpeech)/pause))
    }

    mutating func consume(rms:Double, seconds:Double) -> Bool {
        elapsed += seconds
        // Do not let one loud pop silence the rest of a quiet sentence.
        peak *= exp(-seconds/0.6)
        let minimum = max(0.0018,min(0.016,floor * 2.6),min(0.012,peak * 0.12))
        // Track steady background sound more slowly than changes in speech.
        let weight = 1 - exp(-seconds / (rms < floor ? 0.12 : rms>minimum ? 6.0:1.1))
        floor += (rms - floor) * weight
        if rms > minimum {
            voiced += seconds
            lastSpeech = elapsed
            peak = max(peak,rms)
        }
        return detected && elapsed - lastSpeech >= pause
    }
}
