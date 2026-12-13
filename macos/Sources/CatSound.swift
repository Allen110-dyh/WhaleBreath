import AVFoundation
import Foundation

/// The drawing and the audio use the same short, local samples. No speech
/// credentials, network requests or changes to the Mac output volume.
struct CatEnvelope:Codable,Sendable {
    let seconds:Double
    let levels:[Double]
    static let all:[String:Self]={
        guard let url=WhaleResources.url(forResource:"levels",withExtension:"json",subdirectory:"CatSounds"),
              let bytes=try? Data(contentsOf:url) else{return [:]}
        return (try? JSONDecoder().decode([String:Self].self,from:bytes)) ?? [:]
    }()
    func level(at time:Double)->Double {
        guard time>=0,time<seconds,levels.count>1 else{return 0}
        let pos=(time/seconds)*Double(levels.count-1)
        let i=min(levels.count-2,Int(pos)),weight=pos-Double(i)
        return levels[i]*(1-weight)+levels[i+1]*weight
    }
}

extension CatCoat {
    var soundName:String {
        switch self {
        case .ginger:return "ginger"
        case .tabby:return "tabby"
        case .black:return "black"
        case .tuxedo:return "tuxedo"
        case .rust:return "rust"
        }
    }
}

struct CatSoundGate {
    private var lastCall:Double?
    private var lastPurr:Double?
    mutating func accept(_ action:CatAction,at now:Double,length:Double,calendar:Calendar,allowed:Bool)->Bool {
        guard allowed,action == .meow || action == .stroke,
              !QuietHours.contains(now,calendar:calendar),
              !QuietHours.contains(now+length+0.35,calendar:calendar) else{return false}
        if action == .stroke {
            guard lastPurr.map({now-$0>=12}) ?? true else{return false}
            lastPurr=now
        } else {
            guard lastCall.map({now-$0>=1.5}) ?? true else{return false}
            lastCall=now
        }
        return true
    }
}

@MainActor final class CatSounds {
    private var player:AVAudioPlayer?
    private var gate=CatSoundGate()
    private var finish:Task<Void,Never>?
    private var id=UUID()
    private var playingCall=false
    var callPosition:Double? {
        guard playingCall,let player,player.isPlaying else{return nil}
        return player.currentTime
    }
    var playing:Bool {player?.isPlaying==true}
    func stop(){
        finish?.cancel();finish=nil;id=UUID()
        player?.stop();player=nil;playingCall=false
    }
    func play(_ action:CatAction,coat:CatCoat,level:Double,calendar:Calendar,allowed:Bool) {
        if action != .meow && action != .stroke {stop();return}
        let key=action == .meow ? coat.soundName:"purr"
        guard let scale=CatEnvelope.all[key],level.isFinite,level>0,
              gate.accept(action,at:Date().timeIntervalSince1970,length:scale.seconds,calendar:calendar,allowed:allowed),
              let url=WhaleResources.url(forResource:key,withExtension:"wav",subdirectory:"CatSounds") else{return}
        stop()
        guard let sound=try? AVAudioPlayer(contentsOf:url),sound.duration>0,sound.duration<3,
              !QuietHours.contains(Date().timeIntervalSince1970+sound.duration+0.25,calendar:calendar) else{return}
        sound.volume=Float(min(1,level))*(action == .meow ? 0.8:0.55)
        guard sound.prepareToPlay(),sound.play() else{return}
        player=sound;playingCall=action == .meow
        let token=id,delay=sound.duration+0.08
        finish=Task { [weak self] in
            try? await Task.sleep(for:.seconds(delay))
            guard !Task.isCancelled,self?.id==token else{return}
            self?.stop()
        }
    }
}
