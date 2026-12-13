import AppKit
import CoreAudio
import IOKit.pwr_mgt
import Darwin

/// Process-level playback hints only. No page URL, title or audio samples.
final class MediaActivity {
    struct Playback {
        var audio=false
        var video=false
    }
    private var cache:[pid_t:(at:Double,result:Playback)]=[:]
    #if WHALE_QA
    private(set) var aggregate=["ownedDisplay":0,"videoReason":0,"audioProcess":0]
    #endif

    func playback(in app: NSRunningApplication, category: String, at t: Double, refresh:Double) -> Playback {
        let pid=app.processIdentifier
        guard pid>0, !app.isTerminated else{return Playback()}
        if let entry=cache[pid],(0..<refresh).contains(t-entry.at) {return entry.result}
        let result=detect(app, category:category)
        cache=cache.filter{(0..<15).contains(t-$0.value.at)}
        cache[pid]=(t,result)
        return result
    }

    private func owns(_ pid:pid_t, app:NSRunningApplication)->Bool {
        var child=pid
        for _ in 0..<8 {
            if child==app.processIdentifier{return true}
            guard child>1 else{return false}
            var info=proc_bsdinfo()
            let size=Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(child,PROC_PIDTBSDINFO,0,&info,size)==size else{return false}
            child=pid_t(info.pbi_ppid)
        }
        return false
    }

    private func detect(_ app:NSRunningApplication, category:String)->Playback {
        precondition(!Thread.isMainThread)
        let output=processHasOutput(app.processIdentifier) || helperHasOutput(app)
        #if WHALE_QA
        aggregate=["ownedDisplay":0,"videoReason":0,"audioProcess":output ? 1:0]
        #endif
        if category=="player" && output {return Playback(audio:true,video:true)}
        if category=="meeting" {return Playback(audio:output)}
        var unmanaged:Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&unmanaged)==kIOReturnSuccess,
              let map=unmanaged?.takeRetainedValue() as NSDictionary? else{return Playback(audio:output)}
        for (key,value) in map {
            guard let owner=key as? NSNumber,let assertions=value as? [[String:Any]] else{continue}
            let pid=owner.int32Value
            let display=assertions.filter{ item in
                guard let kind=item[kIOPMAssertionTypeKey] as? String else{return false}
                return (kind == kIOPMAssertionTypePreventUserIdleDisplaySleep || kind=="NoDisplaySleepAssertion") &&
                    ((item[kIOPMAssertionLevelKey] as? NSNumber)?.intValue ?? 255) != 0
            }
            guard !display.isEmpty,owns(pid,app:app) else{continue}
            #if WHALE_QA
            aggregate["ownedDisplay",default:0]+=display.count
            #endif
            if category=="player" {return Playback(audio:output,video:true)}
            // Chromium names its HTML video assertion "Video Wake Lock". Generic display
            // assertions require supporting audio activity in this application, not system audio.
            let explicit=display.contains {
                let reason=($0[kIOPMAssertionNameKey] as? String ?? "").lowercased()
                return reason.contains("video wake lock") || reason.contains("video playback") || reason.contains("video playing")
            }
            #if WHALE_QA
            aggregate["videoReason"]=explicit ? 1:0
            #endif
            if explicit || output {return Playback(audio:output,video:true)}
        }
        return Playback(audio:output)
    }

    private func helperHasOutput(_ app:NSRunningApplication)->Bool {
        guard #available(macOS 14.2,*) else{return false}
        var key=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyProcessObjectList,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        let system=AudioObjectID(kAudioObjectSystemObject)
        var bytes:UInt32=0
        guard AudioObjectGetPropertyDataSize(system,&key,0,nil,&bytes)==noErr,bytes>=4,bytes<=16384 else{return false}
        var ids=[AudioObjectID](repeating:0,count:Int(bytes)/MemoryLayout<AudioObjectID>.size)
        let ok=ids.withUnsafeMutableBytes { buffer in AudioObjectGetPropertyData(system,&key,0,nil,&bytes,buffer.baseAddress!) }
        guard ok==noErr else{return false}
        for object in ids.prefix(Int(bytes)/MemoryLayout<AudioObjectID>.size) {
            var pid:pid_t=0, size=UInt32(MemoryLayout<pid_t>.size), active:UInt32=0
            key.mSelector=kAudioProcessPropertyIsRunningOutput
            guard AudioObjectGetPropertyData(object,&key,0,nil,&size,&active)==noErr,active != 0 else{continue}
            key.mSelector=kAudioProcessPropertyPID
            if AudioObjectGetPropertyData(object,&key,0,nil,&size,&pid)==noErr,owns(pid,app:app){return true}
        }
        return false
    }

    private func processHasOutput(_ id:pid_t)->Bool {
        guard #available(macOS 14.2,*) else{return false}
        var pid=id, object=AudioObjectID(0), size=UInt32(MemoryLayout<AudioObjectID>.size)
        var address=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyTranslatePIDToProcessObject,
                                              mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&address,UInt32(MemoryLayout<pid_t>.size),&pid,&size,&object)==noErr,object != 0 else{return false}
        var active:UInt32=0
        address.mSelector=kAudioProcessPropertyIsRunningOutput
        return AudioObjectGetPropertyData(object,&address,0,nil,&size,&active)==noErr && active != 0
    }
}
