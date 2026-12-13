import AVFoundation
import Speech
import SwiftUI

// Device negotiation and tap removal may wait on Core Audio. Serialize them
// off the main thread so closing a recording is always responsive.
private final class MicrophoneInput: @unchecked Sendable {
    private let queue = DispatchQueue(label:"local.whalebreath.microphone",qos:.userInitiated)
    private var engine: AVAudioEngine?

    // Enqueue before giving up the main actor. Otherwise a quick cancellation
    // could enqueue stop before the old start has even reached the audio queue.
    @MainActor func start(processVoice: Bool, receive: @escaping @Sendable (AVAudioPCMBuffer) -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void,Error>) in
            queue.async {
                do {
                    let audio = AVAudioEngine()
                    let node = audio.inputNode
                    if processVoice { try? node.setVoiceProcessingEnabled(true) }
                    let format = node.outputFormat(forBus:0)
                    guard format.sampleRate > 0,format.channelCount > 0 else {throw DeskError("没有找到可用的麦克风。")}
                    #if compiler(>=6.4)
                    if #available(macOS 27, *) {
                        try node.installAudioTap(onBus:0,bufferSize:1024,format:format) { buffer,_ in
                            receive(AVAudioPCMBuffer(copying:buffer))
                        }
                    } else { Self.legacyTap(node,format:format,receive:receive) }
                    #else
                    Self.legacyTap(node,format:format,receive:receive)
                    #endif
                    self.engine=audio
                    try audio.start()
                    continuation.resume()
                } catch {
                    self.releaseInput()
                    continuation.resume(throwing:error)
                }
            }
        }
    }

    @available(macOS, introduced:14, deprecated:27, message:"Use the read-only audio tap")
    private static func legacyTap(_ node: AVAudioInputNode, format: AVAudioFormat,
                                  receive: @escaping @Sendable (AVAudioPCMBuffer) -> Void) {
        node.installTap(onBus:0,bufferSize:1024,format:format) {buffer,_ in receive(buffer)}
    }

    func stop() { queue.async {self.releaseInput()} }

    private func releaseInput() {
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus:0)
            self.engine=nil
        }
    }
}

/// One recognition segment can close before the user has finished speaking.
/// A fresh feed per microphone session prevents a late callback reaching a new turn.
private final class RecognitionFeed:@unchecked Sendable {
    private let lock=NSLock()
    private var current:SFSpeechAudioBufferRecognitionRequest?
    func use(_ value:SFSpeechAudioBufferRecognitionRequest?){lock.withLock{current=value}}
    func append(_ buffer:AVAudioPCMBuffer){lock.withLock{current?.append(buffer)}}
}

@MainActor final class VoiceInput: ObservableObject {
    enum Phase {case idle, permission, listening, finishing}
    @Published private(set) var phase = Phase.idle
    @Published private(set) var words = ""
    private(set) var level = 0.0
    private(set) var elapsed = 0.0
    @Published private(set) var unsent=""
    private(set) var manual=false
    private var pendingPrefix=""
    private var nativePrefix=""
    private var endedSegment=""
    private var segmentID=UUID()
    private var feed=RecognitionFeed()
    private var timedOut=false
    private var autoEnded=false
    private var extended=false
    private var pauseLimit:Double {endpoint.pause+(extended ? TurnTiming.continuation:0)}
    var silenceProgress:Double {held || interrupting || manual ? 0:min(1,endpoint.quiet/pauseLimit)}
    var remaining:Double? {
        guard phase == .listening,!manual,!held,!interrupting,endpoint.quiet>=0.35 else{return nil}
        return max(0,pauseLimit-endpoint.quiet)
    }
    @Published private(set) var status = ""
    var onText: ((String)->Void)?
    var onInterrupt: ((String)->Void)?
    var onEndWithoutText: (() -> Void)?

    private let microphone = MicrophoneInput()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var timeout: Task<Void,Never>?
    private var noSpeech: Task<Void,Never>?
    private var transcription: Task<Void,Never>?
    private var partial:Task<Void,Never>?
    private var nextPartialAt=2.0
    private var generation=UUID()
    private var lastMeter=Date.distantPast
    private var endpoint = SpeechEndpoint(pause:TurnTiming.standard)
    private var samples = Data()
    private var sampleRate = 0
    private var local = false
    private(set) var held = false
    private(set) var interrupting = false
    var active:Bool { phase != .idle }

    func start(pause:Double=TurnTiming.standard,hold:Bool=false,interrupt:Bool=false,maxListen:Double?=nil,
               manual:Bool=false,prefix:String="") {
        stop()
        pendingPrefix=prefix
        phase = .permission
        status = "正在准备麦克风…"
        held=hold
        interrupting=interrupt
        let id=generation
        Task { [self] in
            let mic=await AVCaptureDevice.requestAccess(for:.audio)
            guard generation==id else{return}
            guard mic else{fail("麦克风未授权。请在系统设置的「隐私与安全性」中开启。");return}
            let available = await LocalRecognition.available()
            guard generation==id else{return}
            var auth = SFSpeechRecognizer.authorizationStatus()
            if !available && auth == .notDetermined {
                auth=await withCheckedContinuation { continuation in
                    SFSpeechRecognizer.requestAuthorization{continuation.resume(returning:$0)}
                }
            }
            guard generation==id else{return}
            let native = auth == .authorized ? SFSpeechRecognizer(locale:Locale(identifier:AppStrings.recognitionLocale)) : nil
            if let native,native.isAvailable,(!available || native.supportsOnDeviceRecognition) {
                self.recognizer=native
                let request=SFSpeechAudioBufferRecognitionRequest()
                request.shouldReportPartialResults=true
                request.requiresOnDeviceRecognition=native.supportsOnDeviceRecognition
                self.request=request
                feed.use(request)
            }
            guard available || request != nil else {fail("语音识别不可用，请检查系统语音识别权限。");return}
            let input=request
            let stream=feed
            do {
                try await microphone.start(processVoice:interrupt) { [weak self] buffer in
                    stream.append(buffer)
                    let length=Int(buffer.frameLength)
                    guard length>0, let channel=buffer.floatChannelData?.pointee else{return}
                    let rate=Int(buffer.format.sampleRate.rounded())
                    let data=Data(bytes:channel,count:MemoryLayout<Float>.stride*length)
                    Task { @MainActor [weak self] in self?.consume(data,rate:rate,session:id) }
                }
            } catch {
                if generation==id {fail("麦克风启动失败，请检查系统输入设备。")}
                return
            }
            guard generation==id else{return}
            beginTurn(pause:pause,hold:hold,interrupt:interrupt,local:available,maxListen:maxListen,manual:manual,prefix:prefix)
            if let input {recognize(input,session:id)}
        }
    }

    private func recognize(_ input:SFSpeechAudioBufferRecognitionRequest,session:UUID) {
        let part=UUID();segmentID=part
        recognition=recognizer?.recognitionTask(with:input) { [weak self] result,error in
            let value=result?.bestTranscription.formattedString ?? ""
            let final=result?.isFinal == true,failed=error != nil
            Task { @MainActor [weak self] in
                guard let self,self.segmentID==part else{return}
                self.receiveTranscript(value,final:final,failed:failed,session:session)
            }
        }
    }

    /// Both microphone capture and prerecorded input share this turn boundary.
    @discardableResult func beginTurn(pause:Double,hold:Bool,interrupt:Bool=false,local:Bool=true,
                                      maxListen:Double?=nil,manual:Bool=false,prefix:String="") -> UUID {
        precondition(phase == .permission || phase == .idle)
        self.local=local
        held=hold
        interrupting=interrupt
        self.manual=manual && !interrupt && !hold
        pendingPrefix=prefix;unsent="";words=prefix
        endpoint=SpeechEndpoint(pause:interrupt ? 1.2:max(1,min(10,pause)))
        phase = .listening
        status=interrupt ? "可以说「暂停播报」或「下一条」" : hold ? "松手发送" : self.manual ? "点说完了发送":"正在听"
        let session=generation
        if !hold {
            noSpeech=later(interrupt ? 7:12) { [weak self] in
                guard let self,generation==session,phase == .listening,!endpoint.detected,words==pendingPrefix else{return}
                if interrupting {stop()} else {fail("没有听到声音。请检查麦克风后再试。")}
            }
        }
        timeout=later(maxListen ?? (interrupt ? 10:TurnTiming.recordingLimit)) { [weak self] in
            guard let self,generation==session,phase == .listening else{return}
            timedOut = !interrupt && !(hold && maxListen==60)
            finishTurn()
        }
        return session
    }

    func consume(_ data:Data,rate:Int,session:UUID) {
        guard generation==session,phase == .listening,rate>0,!data.isEmpty else{return}
        if sampleRate != 0 && sampleRate != rate {fail("输入设备已切换，请重新说一次。",recover:true);return}
        sampleRate=rate
        let count=data.count/MemoryLayout<Float>.stride
        let rms = data.withUnsafeBytes { raw -> Double in
            let frames=raw.bindMemory(to:Float.self)
            return sqrt(Double(frames.reduce(Float(0)){$0 + $1*$1}) / Double(max(1,count)))
        }
        elapsed += Double(count)/Double(rate)
        if local {samples.append(data)}
        if Date().timeIntervalSince(lastMeter)>0.06 {
            lastMeter=Date()
            level=min(1,rms*16)
        }
        _=endpoint.consume(rms:rms,seconds:Double(count)/Double(rate))
        if endpoint.quiet==0 {extended=false;endedSegment=""}
        if !held && !manual && endpoint.detected {
            if !interrupting,!extended,endpoint.quiet>0.25,TurnTiming.unfinished(words) {extended=true}
            if endpoint.quiet>=pauseLimit {autoEnded=true;finishTurn();return}
        }
        if local, !interrupting, recognizer == nil, endpoint.detected, elapsed >= nextPartialAt,
           (held || endpoint.silenceProgress < 0.25), partial == nil, elapsed <= 18 {
            let pcm=samples
            nextPartialAt=elapsed+2.4
            partial=Task { [weak self] in
                let preview=try? await LocalRecognition.transcribe(pcm,rate:rate)
                guard let self,generation==session,phase == .listening,!Task.isCancelled else{return}
                partial=nil
                if let preview,!preview.isEmpty {words=pendingPrefix+preview}
            }
        }
    }

    func receiveTranscript(_ text:String,final:Bool,failed:Bool,session:UUID) {
        guard generation==session,phase == .listening || phase == .finishing else{return}
        // A native result may end one segment, not the turn. Inspect the
        // segment before appending it to the preceding instruction.
        if !local,final,TurnTiming.cancelsTurn(text) {
            stop();onEndWithoutText?();return
        }
        if !text.isEmpty {
            let full=pendingPrefix+nativePrefix+text
            if full != words {
                words=full
                if phase == .listening {endpoint.transcriptChanged()}
            }
        }
        guard final || failed else{return}
        guard !local else{return}
        if phase == .finishing || interrupting {
            if failed && !final && !interrupting {timedOut=true}
            deliver(words);return
        }
        // Never turn an early system final or an error into an assistant action.
        if failed && !final {
            if words.isEmpty {fail("语音识别中断，请再试一次。")}
            else {preserve(words,reason:"识别中断，已保留文字。")}
            return
        }
        endedSegment=words
        nativePrefix=String(words.dropFirst(pendingPrefix.count))
        if let recognizer {
            let next=SFSpeechAudioBufferRecognitionRequest()
            next.shouldReportPartialResults=true
            next.requiresOnDeviceRecognition=recognizer.supportsOnDeviceRecognition
            request=next;feed.use(next);recognize(next,session:session)
        }
    }

    func finishTurn() {
        if phase == .permission {fail("麦克风还未就绪，请再试一次。");return}
        guard phase == .listening else{return}
        phase = .finishing
        status = "正在识别…"
        level=0
        partial?.cancel();partial=nil
        timeout?.cancel()
        noSpeech?.cancel()
        microphone.stop()
        feed.use(nil)
        request?.endAudio()
        let id=generation
        if !local {
            if !endedSegment.isEmpty && endedSegment==words {deliver(words);return}
            timeout=later(1.5){[weak self] in
                guard let self,generation==id else{return}
                if !interrupting {timedOut=true}
                deliver(words)
            }
            return
        }
        guard endpoint.detected || !words.isEmpty else {fail("没有听清，请再说一次。");return}
        let audio=samples,rate=sampleRate
        samples=Data()
        transcription=Task { [weak self] in
            do {
                let result = try await LocalRecognition.transcribe(audio,rate:rate)
                guard let self, generation==id,!Task.isCancelled else {return}
                // A preview can omit the user's final correction. Only the
                // final complete recording is allowed to create an action.
                guard !result.isEmpty else {fail("没有听清，请再说一次。",recover:true);return}
                deliver(pendingPrefix+result)
            } catch {
                guard let self,generation==id,!Task.isCancelled else{return}
                fail((error as? DeskError)?.message ?? "识别没有完成，请重试或用文字输入。",recover:true)
            }
        }
    }

    private func deliver(_ raw:String) {
        let segment=pendingPrefix.isEmpty || !raw.hasPrefix(pendingPrefix) ? raw:String(raw.dropFirst(pendingPrefix.count))
        let intent=segment.trimmingCharacters(in:.punctuationCharacters.union(.whitespacesAndNewlines))
        if TurnTiming.cancelsTurn(intent) {
            stop();onEndWithoutText?();return
        }
        if !pendingPrefix.isEmpty && intent.isEmpty {fail("没有听清，已保留前半句。");return}
        let text=TurnTiming.normalizeDictation(raw.trimmingCharacters(in:.whitespacesAndNewlines))
        let command=text.trimmingCharacters(in:.punctuationCharacters.union(.whitespacesAndNewlines))
        let control=interrupting
        if command.isEmpty {fail("没有听清，请再说一次。");return}
        if control {
            stop()
            if ["暂停播报","停一下","下一条","停止播报"].contains(command) {onInterrupt?(command)}
        } else if timedOut || (autoEnded && TurnTiming.unfinished(text)) {
            preserve(text,reason:timedOut ? "录音已结束，文字暂未发送。":"好像还没说完，文字暂未发送。")
        } else {stop();onText?(text)}
    }

    func preserve(_ text:String,reason:String) {
        if interrupting {stop();return}
        if TurnTiming.cancelsTurn(text) {stop();onEndWithoutText?();return}
        stop(reason);unsent=text
        onEndWithoutText?()
    }

    func sendUnfinished(){
        guard !active,!unsent.isEmpty else{return}
        let text=unsent
        stop();onText?(text)
    }

    private func fail(_ message:String,recover:Bool=false) {
        if recover,!interrupting,!words.isEmpty {
            preserve(words,reason:"识别中断，已保留听到的部分，暂未发送。")
            return
        }
        let control=interrupting
        let prefix=pendingPrefix
        stop(control ? "" : message)
        if !prefix.isEmpty {unsent=prefix}
        if !control {onEndWithoutText?()}
    }

    func stop(_ message:String="") {
        generation=UUID()
        timeout?.cancel();timeout=nil
        noSpeech?.cancel();noSpeech=nil
        transcription?.cancel();transcription=nil
        partial?.cancel();partial=nil
        if phase == .listening || phase == .permission {microphone.stop()}
        feed.use(nil);feed=RecognitionFeed();segmentID=UUID()
        if phase == .listening {request?.endAudio()}
        recognition?.cancel()
        recognition=nil;recognizer=nil;request=nil
        samples=Data();sampleRate=0;elapsed=0;nextPartialAt=2.0
        held=false;interrupting=false;local=false;manual=false
        timedOut=false;autoEnded=false;extended=false
        pendingPrefix="";nativePrefix="";endedSegment="";unsent=""
        phase = .idle;status=message;words="";level=0
    }

    private func later(_ seconds:Double,_ perform:@escaping @MainActor ()->Void)->Task<Void,Never> {
        // Include time spent waiting for the main actor in the recording limit.
        let deadline=ContinuousClock.now.advanced(by:.seconds(seconds))
        return Task {
            do {try await Task.sleep(until:deadline,clock:.continuous)} catch {return}
            if !Task.isCancelled {perform()}
        }
    }
}
