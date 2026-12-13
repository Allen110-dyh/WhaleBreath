import AppKit
import ImageIO
@main struct Companions {
 static func make(_ name:String,_ w:Int,_ h:Int,_ block:(CGContext)->Void) {
  let g=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
  block(g)
  let dst=CGImageDestinationCreateWithURL(URL(fileURLWithPath:"desktop/art/\(name).png") as CFURL,"public.png" as CFString,1,nil)!
  CGImageDestinationAddImage(dst,g.makeImage()!,nil);precondition(CGImageDestinationFinalize(dst))
 }
 static func draw(_ g:CGContext,_ p:CatMotion,_ x:Int,_ y:Int,_ k:CGFloat){
  g.saveGState();g.translateBy(x:CGFloat(x),y:CGFloat(y));g.scaleBy(x:k,y:-k);CatDrawing(g:g,coat:p.coat).draw(p);g.restoreGState()
 }
 @MainActor static func main(){
  make("faces",1100,206){g in
   for(i,c) in CatCoat.allCases.enumerated(){var p=CatMotion();p.coat=c;draw(g,p.restingFrame(),220*i,202,1.06)}
  }
  make("whale",510,245){$0.draw(TideCanvas.whaleImage(0.66),in:CGRect(x:0,y:0,width:510,height:245))}
  for r in 0..<3{
   make("ocean\(r)",1200,432){g in for i in 0..<9{
    let phase=Double(i+r*9)*2*Double.pi/27
    g.draw(TideCanvas.whaleImage(phase),in:CGRect(x:i%3*400,y:432-(i/3+1)*144,width:300,height:144))
   }}
  }
  for(i,c) in CatCoat.allCases.enumerated(){
   for(row,act) in [CatAction.idle,.stroke,.treat,.paw,.meow,.sleep].enumerated(){
    make("pet\(i)_\(row)",1408,1280){g in
     var p=CatMotion();p.coat=c
     if row>0{p.perform(act)}
     if row==5{p.advance(3)}
     for frame in 0..<64{
      let total=[6.4,1.28,2.24,1.6,0.76,6.4][row]
      p.advance(total/64)
      draw(g,p,frame%8*176+2,1280-(frame/8)*160,0.8)
     }
    }
   }
   if i==0{continue}
   make("run\(i)",1536,1760){g in
    for frame in 0..<88{
     let sprite=CatDrawing.toyImage(frame+8,coat:c,scale:0.8)
     g.draw(sprite,in:CGRect(x:frame%8*192,y:1760-(frame/8+1)*160,width:192,height:160))
    }
   }
  }
 }
}
