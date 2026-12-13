import AVFoundation
import Foundation

struct OfflineVoice:Equatable {
    let speaker:Int
    let name:String

    static func profile(_ id:VoicePersona)->Self {
        switch id {
        case .serena:return Self(speaker:6,name:"女声一 · 平和")
        case .vivian:return Self(speaker:16,name:"女声二 · 明亮")
        case .sohee:return Self(speaker:15,name:"女声三 · 舒缓")
        case .uncleFu:return Self(speaker:71,name:"男声一 · 沉稳")
        case .dylan:return Self(speaker:81,name:"男声二 · 清晰")
        case .eric:return Self(speaker:68,name:"男声三 · 低沉")
        }
    }
}

struct SpeechPacket:Sendable {
    let chapter:Int
    let final:Bool
    let samples:Data

    struct Header {
        let chapter:Int
        let final:Bool
        let bytes:Int

        init(_ data:Data,expecting index:Int) throws {
            guard data.count==16,data.starts(with:"XJ01".utf8) else{throw OfflineMandarin.invalid}
            func word(_ offset:Int)->Int {
                data.withUnsafeBytes {Int(UInt32(littleEndian:$0.loadUnaligned(fromByteOffset:offset,as:UInt32.self)))}
            }
            let count=word(12)
            guard word(4)==index,word(8)<=1,(1...2_880_000).contains(count) else{throw OfflineMandarin.invalid}
            chapter=index;final=word(8)==1;bytes=count*MemoryLayout<Float>.size
        }
    }
}

struct OfflineMandarin {
    let runtime:URL
    static var invalid:DeskError {DeskError("本机语音未完整生成，已保留文字。")}
    static let assetFolder="kokoro-zh-v1_1"

    func render(_ lines:[String],voice:VoicePersona,rate:Double,
                receive:@escaping @MainActor @Sendable (SpeechPacket)throws->Void) async throws {
        try Task.checkCancellation()
        guard let script=WhaleResources.url(forResource:"MandarinSpeech",withExtension:"py") else{throw Self.invalid}
        let request=try JSONSerialization.data(withJSONObject:[
            "lines":lines,"speaker":OfflineVoice.profile(voice).speaker,
            "rate":rate.isFinite ? min(1.7,max(0.65,rate)):1])
        let lease=VoiceProcessLease()
        try await withTaskCancellationHandler {
            try await Task.detached(priority:.userInitiated) {
                try lease.check()
                let python=runtime.appendingPathComponent("python/bin/python")
                let model=runtime.appendingPathComponent(Self.assetFolder+"/model.onnx")
                guard FileManager.default.isExecutableFile(atPath:python.path),
                      FileManager.default.isReadableFile(atPath:model.path) else{
                    throw DeskError("离线普通话模型未安装。请在声音设置中选择可用引擎。")
                }
                let worker=Process(),input=Pipe(),output=Pipe()
                worker.executableURL=python
                worker.arguments=["-I","-B",script.path,runtime.path]
                worker.standardInput=input;worker.standardOutput=output;worker.standardError=FileHandle.nullDevice
                try worker.run()
                defer {
                    lease.release()
                    if worker.isRunning {worker.terminate()}
                }
                try lease.attach(worker)
                try input.fileHandleForWriting.write(contentsOf:request)
                try input.fileHandleForWriting.close()
                let reader=output.fileHandleForReading
                func read(_ length:Int)throws->Data {
                    var data=Data()
                    while data.count<length {
                        try lease.check()
                        guard let chunk=try reader.read(upToCount:length-data.count),!chunk.isEmpty else{throw Self.invalid}
                        data.append(chunk)
                    }
                    return data
                }
                var index=0
                while index<lines.count {
                    // Timeout only when an individual packet stalls. Long articles can
                    // take more than a minute in total while earlier audio is playing.
                    let expiry=DispatchWorkItem{lease.cancel()}
                    DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+45,execute:expiry)
                    defer{expiry.cancel()}
                    let header=try SpeechPacket.Header(read(16),expecting:index)
                    let packet=SpeechPacket(chapter:index,final:header.final,samples:try read(header.bytes))
                    try lease.check()
                    try await receive(packet)
                    if header.final {index+=1}
                }
            }.value
        } onCancel:{lease.cancel()}
    }
}

/// One output graph per reading. The synthesizer runs ahead of the playhead.
/// Only seeking reschedules buffers. UI refreshes and later preferences have
/// no effect on the graph or its current speaker.
@MainActor final class MandarinOutput {
    private let engine=AVAudioEngine()
    private let node=AVAudioPlayerNode()
    private let timePitch=AVAudioUnitTimePitch()
    private let format=AVAudioFormat(standardFormatWithSampleRate:24000,channels:1)!
    private struct Clip {
        var buffer:AVAudioPCMBuffer
        var chapter:Int
        var final:Bool
    }
    private var clips:[Clip]=[]
    private var firstChapter=0
    private var session=UUID()
    private var paused=false
    private var pending=0
    var buffered:Bool {pending>0}
    var onComplete:((Int)->Void)?

    init(volume:Double) throws {
        engine.attach(node)
        engine.attach(timePitch)
        engine.connect(node,to:timePitch,format:format)
        engine.connect(timePitch,to:engine.mainMixerNode,format:format)
        timePitch.bypass=true
        node.volume=Float(max(0,min(volume,1)))
        engine.prepare()
        try engine.start()
    }

    func append(_ packet:SpeechPacket)throws {
        let count=AVAudioFrameCount(packet.samples.count/MemoryLayout<Float>.size)
        guard let buffer=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:count),
              let samples=buffer.floatChannelData?[0] else{throw OfflineMandarin.invalid}
        buffer.frameLength=count
        packet.samples.copyBytes(to:UnsafeMutableRawBufferPointer(start:samples,count:packet.samples.count))
        let clip=Clip(buffer:buffer,chapter:packet.chapter,final:packet.final)
        clips.append(clip)
        guard clip.chapter>=firstChapter else{return}
        enqueue(clip)
        if !paused && !node.isPlaying {node.play()}
    }

    private func enqueue(_ clip:Clip) {
        let token=session,index=clip.chapter,last=clip.final
        pending+=1
        node.scheduleBuffer(clip.buffer,completionCallbackType:.dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self,self.session==token else{return}
                self.pending=max(0,self.pending-1)
                if last {self.onComplete?(index)}
            }
        }
    }

    func seek(_ chapter:Int) {
        session=UUID()
        node.stop();pending=0;firstChapter=chapter
        for clip in clips where clip.chapter>=chapter {enqueue(clip)}
        if buffered && !paused {node.play()}
    }
    func setVolume(_ value:Double) {node.volume=Float(min(1,max(0,value)))}
    func setRelativeRate(_ value:Double) {
        timePitch.rate=Float(value)
        timePitch.bypass=abs(value-1)<0.001
    }
    func setPaused(_ value:Bool) {
        paused=value
        if value {node.pause()} else if buffered {node.play()}
    }
    func end() {
        session=UUID()
        onComplete=nil
        node.stop();engine.stop();clips.removeAll()
    }
}
