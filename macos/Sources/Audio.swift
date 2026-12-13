import AppKit
import AVFoundation

@MainActor final class CuePlayer {
    private var current: NSSound?
    private var load:Task<Void,Never>?
    private(set) var auditions = 0
    func stop() { load?.cancel();load=nil;current?.stop();current=nil }
    func play(_ tone: String, volume: Int, mutedTest: Bool, endingBefore deadline: Date?,
              allowed:@escaping ()->Bool = {true}) {
        let selected=["tide":"water","whale":"bowl","stars":"ceramic"][tone] ?? tone
        guard ["wood","water","ceramic","harp","bowl"].contains(selected) else {return}
        stop()
        load=Task { [weak self] in
            let data=await Task.detached(priority:.utility) {
                WhaleResources.url(forResource:selected,withExtension:"wav",subdirectory:"sounds")
                    .flatMap {try? Data(contentsOf:$0)}
            }.value
            guard let self,!Task.isCancelled,allowed(),let data,let clip=NSSound(data:data),
                  deadline.map({$0.timeIntervalSinceNow>clip.duration}) ?? true else{return}
            current=clip
            clip.volume=Float(min(100,max(0,volume))) / 100 * 0.55
            auditions+=1
            if !mutedTest {clip.play()}
        }
    }
}

final class AVAudioPlayerBox {
    private var player: AVAudioPlayer?
    init() {
        let rate:UInt32=8000,count=16000
        var bytes=Data()
        func word<T:FixedWidthInteger>(_ val:T) { var x=val.littleEndian;withUnsafeBytes(of:&x){bytes.append(contentsOf:$0)} }
        bytes.append(contentsOf:"RIFF".utf8);word(UInt32(36+count*2));bytes.append(contentsOf:"WAVEfmt ".utf8)
        word(UInt32(16));word(UInt16(1));word(UInt16(1));word(rate);word(rate*2);word(UInt16(2));word(UInt16(16))
        bytes.append(contentsOf:"data".utf8);word(UInt32(count*2))
        var current=0.0
        for _ in 0..<count{current=current*0.91+Double.random(in:-0.09...0.09);word(Int16(current*18000))}
        player=try? AVAudioPlayer(data:bytes)
        player?.numberOfLoops = -1;player?.volume=0.25;player?.play()
    }
    func stop(){player?.stop();player=nil}
}

/// A track started by the app stays identifiable for quiet hours, even after a manual play request.
@MainActor final class MusicController {
    nonisolated static let transitionLead: Double = 6
    typealias Runner = (_ command: String, _ track: String, _ reply: @escaping @MainActor @Sendable (String)->Void)->Void
    private let run: Runner
    private var jobs: [String] = []
    private var running: String?
    private var owned: String?
    private var ownsRestPlayback=false, resting=false, quiet=false
    private var onDrained: (()->Void)?
    var onChange: (()->Void)?
    private(set) var message = "可继续播放「音乐」中已选的曲目。"
    var busy: Bool { running != nil }
    var needsCleanup: Bool { owned != nil || running == "auto" || running == "play" }

    init(runner: Runner?=nil) { run=runner ?? Self.appleEvent }
    func setQuiet(_ active: Bool) {
        guard quiet != active else{return}
        quiet=active
        if quiet {
            resting=false
            jobs.removeAll{["play","auto","end"].contains($0)}
            jobs.insert("silence",at:0)
            drain()
        }
    }
    func rest(_ active: Bool) {
        let active=active && !quiet
        guard resting != active else{return}
        resting=active
        enqueue(active ? "auto" : "end")
    }
    func manual(_ command: String) {
        guard ["play","pause","status"].contains(command) else{return}
        guard command != "play" || !quiet else{return}
        enqueue(command)
    }
    func finish(_ done: @escaping ()->Void) {
        onDrained=done; resting=false
        enqueue("finish")
    }
    private func enqueue(_ job: String) {
        if jobs.last != job {jobs.append(job)}
        drain()
    }
    private func drain() {
        guard running==nil else{return}
        while !jobs.isEmpty {
            let job=jobs.removeFirst()
            if job=="auto" && (quiet || !resting || ownsRestPlayback) {continue}
            if job=="play" && quiet {continue}
            if job=="end" && (resting || !ownsRestPlayback) {continue}
            let stopOwned=["end","silence","finish"].contains(job)
            if stopOwned && owned==nil {continue}
            let track=owned ?? ""
            if stopOwned || job=="pause" {owned=nil}
            if stopOwned || job=="play" || job=="pause" {ownsRestPlayback=false}
            running=job;onChange?()
            run(stopOwned ? "end" : job,track){ [weak self] result in
                guard let self else{return}
                self.running=nil
                if result.hasPrefix("started|"),job=="auto" || job=="play" {
                    self.owned=String(result.dropFirst(8))
                    self.ownsRestPlayback=job=="auto" && !self.quiet
                    self.message=job=="auto" ? "小鲸已为这次休息开始播放。" : "已发送播放并确认播放器正在播放。"
                } else {
                    self.message=[
                        "already":"音乐原本就在播放。","playing":"已发送播放并确认播放器正在播放。",
                        "paused":"音乐已暂停。","idle":"Apple 音乐当前没有播放。","closed":"Apple 音乐尚未打开。","active":"Apple 音乐正在播放。",
                        "untouched":"播放曲目已改变，交由你控制。",
                        "select":"请在 Apple 音乐中先选择一首可以播放的曲目。",
                        "denied":"未获控制权限。可在系统设置的「隐私与安全性 → 自动化」中允许小鲸控制音乐。",
                        "timeout":"音乐暂未响应，可以稍后再试。","quiet":"本次播放因静音时段已跳过。"
                    ][result] ?? "未能控制音乐，可以打开播放器手动操作。"
                }
                self.onChange?();self.drain()
            }
            return
        }
        let done=onDrained;onDrained=nil;done?()
    }
    static func appleEvent(_ command: String, _ track: String, _ reply: @escaping @MainActor @Sendable (String)->Void) {
        guard let script=WhaleResources.url(forResource:"MusicControl",withExtension:"applescript") else {reply("error");return}
        DispatchQueue.global(qos:.utility).async {
            let proc=Process(), pipe=Pipe()
            proc.executableURL=URL(fileURLWithPath:"/usr/bin/osascript")
            let policy=QuietHours.schedule
            proc.arguments=[script.path,command,track,String(policy.endMinute*60),String(Int(transitionLead)),String(policy.startMinute*60),policy.enabled ? "true":"false"]
            proc.standardOutput=pipe;proc.standardError=FileHandle.nullDevice
            var result="error"
            do {
                try proc.run()
                DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+30) {
                    if proc.isRunning {proc.terminate()}
                }
                proc.waitUntilExit()
                let data=pipe.fileHandleForReading.readDataToEndOfFile()
                if proc.terminationStatus==0 {result=String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)}
            } catch {}
            let response=result
            DispatchQueue.main.async {reply(response)}
        }
    }
}
