import Foundation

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

