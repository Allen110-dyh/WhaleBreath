import AppKit
import Foundation
import ImageIO

/// Build with the production CatMotion, CatDrawing, CatEnvelope and WhaleResources.
/// Assets use real action durations plus settling time, with seamless resting loops.
@main struct RenderCatFrames {
    static func main()throws {
        let out=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        try FileManager.default.createDirectory(at:out,withIntermediateDirectories:true)
        let actions:[CatAction]=[.idle,.stroke,.treat,.paw,.meow,.sleep]
        let durations=[8.6,CatAction.stroke.duration+0.65,CatAction.treat.duration+0.65,
                       CatAction.paw.duration+0.65,CatAction.meow.duration+0.65,8.6]
        let columns=12,frames=96,width=176,height=160
        let metadata:[String:Any]=["frames":frames,"columns":columns,"width":width,"height":height,"durations":durations,"loopStarts":[0,0,0,0,0,32]]
        try JSONSerialization.data(withJSONObject:metadata,options:[.sortedKeys,.prettyPrinted])
            .write(to:out.appendingPathComponent("cat-motion.json"))
        for (coatIndex,coat) in CatCoat.allCases.enumerated() {
            for (row,action) in actions.enumerated(){
                let g=CGContext(data:nil,width:columns*width,height:8*height,bitsPerComponent:8,bytesPerRow:0,
                    space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                g.translateBy(x:0,y:Double(8*height));g.scaleBy(x:1,y:-1)
                var pose=CatMotion();pose.coat=coat
                // All gestures start from the same settled posture.
                for _ in 0..<480{pose.advance(1.0/120)}
                if action != .idle {pose.perform(action)}
                let first=pose
                var loopPose=pose
                var previous=0.0
                for index in 0..<frames {
                    let time=Double(index)*durations[row]/Double(frames),step=time-previous
                    if step>0 {pose.advance(step)}
                    previous=time
                    var sampled=pose
                    if row==5 && index==32 {loopPose=pose}
                    if row==0 || row==5 {
                        let weight=(time-(durations[row]-0.8))/0.8
                        if weight>0 {sampled=sampled.blended(with:row==5 ? loopPose:first,amount:weight)}
                    }
                    g.saveGState()
                    g.translateBy(x:Double(index%columns*width),y:Double(index/columns*height))
                    g.clip(to:CGRect(x:0,y:0,width:width,height:height))
                    g.scaleBy(x:Double(width)/224,y:Double(width)/224)
                    CatDrawing(g:g,coat:coat).draw(sampled)
                    g.restoreGState()
                }
                let url=out.appendingPathComponent("pet\(coatIndex)_\(row).png")
                let dest=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
                CGImageDestinationAddImage(dest,g.makeImage()!,nil)
                guard CGImageDestinationFinalize(dest) else{throw CocoaError(.fileWriteUnknown)}
            }
            print("Rendered cat",coatIndex+1,"with shared production motion")
        }
    }
}
