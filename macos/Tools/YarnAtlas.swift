import AppKit
import ImageIO
@main struct YarnAtlas {
    static func main(){
        let g=CGContext(data:nil,width:1536,height:1888,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        for i in 0..<CatDrawing.spriteCount{
            let sprite=CatDrawing.toyImage(i,coat:.ginger,scale:i<8 ? 1:0.8)
            let frame=i-8
            let x=i<8 ? i*128:frame%8*192
            let y=i<8 ? 1760:frame/8*160
            g.draw(sprite,in:CGRect(x:x,y:1888-y-sprite.height,width:sprite.width,height:sprite.height))
        }
        let dest=CGImageDestinationCreateWithURL(URL(fileURLWithPath:CommandLine.arguments[1]) as CFURL,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(dest,g.makeImage()!,nil)
        precondition(CGImageDestinationFinalize(dest))
    }
}
