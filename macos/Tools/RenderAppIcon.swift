// Native, resolution-independent app and menu marks. Run from build.sh.
import CoreGraphics
import ImageIO
import Foundation

let space=CGColorSpace(name:CGColorSpace.sRGB)!
func color(_ rgb:Int,_ a:CGFloat=1)->CGColor {
    CGColor(colorSpace:space,components:[CGFloat(rgb>>16)/255,CGFloat(rgb>>8&255)/255,CGFloat(rgb&255)/255,a])!
}
func render(_ side:Int,menu:Bool=false)->CGImage {
    let g=CGContext(data:nil,width:side,height:side,bitsPerComponent:8,bytesPerRow:0,space:space,
                    bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale=CGFloat(side)/(menu ? 810:1024)
    g.translateBy(x:0,y:CGFloat(side));g.scaleBy(x:scale,y:-scale)
    if menu {g.translateBy(x:-107,y:-128)}
    g.setLineCap(.round);g.setLineJoin(.round);g.setShouldAntialias(true)
    let small=menu || side<=48, cream=0xfff3d9, ink=0x2d2334, deep=0x112849
    func m(_ x:CGFloat,_ y:CGFloat){g.move(to:.init(x:x,y:y))}
    func l(_ x:CGFloat,_ y:CGFloat){g.addLine(to:.init(x:x,y:y))}
    func c(_ u:CGFloat,_ v:CGFloat,_ w:CGFloat,_ z:CGFloat,_ x:CGFloat,_ y:CGFloat){
        g.addCurve(to:.init(x:x,y:y),control1:.init(x:u,y:v),control2:.init(x:w,y:z))
    }
    func fill(_ rgb:Int,_ a:CGFloat=1){g.setFillColor(color(menu ? 0:rgb,a));g.fillPath()}
    func line(_ rgb:Int,_ width:CGFloat){g.setStrokeColor(color(rgb));g.setLineWidth(width);g.strokePath()}
    func dot(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ rgb:Int,_ a:CGFloat=1){
        g.addEllipse(in:.init(x:x-r,y:y-r,width:r*2,height:r*2));fill(rgb,a)
    }
    func wash(_ colors:[Int],_ x:CGFloat,_ y:CGFloat,_ u:CGFloat,_ v:CGFloat){
        if menu {fill(0);return}
        g.saveGState();g.clip()
        let ramp=CGGradient(colorsSpace:space,colors:colors.map{color($0)} as CFArray,locations:nil)!
        g.drawLinearGradient(ramp,start:.init(x:x,y:y),end:.init(x:u,y:v),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        g.restoreGState()
    }
    func star(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat){
        g.saveGState();g.translateBy(x:x,y:y);g.scaleBy(x:r,y:r)
        m(0,-1);c(0.13,-0.22,0.22,-0.13,0.85,0);c(0.22,0.13,0.13,0.22,0,1)
        c(-0.13,0.22,-0.22,0.13,-0.85,0);c(-0.22,-0.13,-0.13,-0.22,0,-1);fill(0xffe290)
        g.restoreGState()
    }
    if !menu {
        let tile=CGMutablePath()
        tile.move(to:.init(x:512,y:100))
        for i in 0..<4 {
            let transform=CGAffineTransform(translationX:512,y:512).rotated(by:CGFloat(i)*(.pi/2))
            func p(_ x:CGFloat,_ y:CGFloat)->CGPoint {CGPoint(x:x,y:y).applying(transform)}
            tile.addLine(to:p(113,-412));tile.addCurve(to:p(412,-113),control1:p(337,-412),control2:p(412,-337))
            tile.addLine(to:p(412,0))
        }
        tile.closeSubpath()
        g.saveGState();g.setShadow(offset:.init(width:0,height:-8*scale),blur:17*scale,color:color(deep,0.3))
        g.addPath(tile);fill(deep);g.restoreGState()
        g.addPath(tile);g.clip();g.addPath(tile);wash([0x152346,0x244d72,0x228388],340,120,680,924)
        dot(362,863,495,0x77c8db,0.09)
        dot(786,834,391,0xc1ffed,0.07)
        star(748,263,small ? 65:50)
        if !small {star(806,322,18);star(182,406,22);dot(380,191,8,cream);dot(666,384,6,cream)}
        g.addPath(tile);g.setStrokeColor(color(0xd2fcff,0.27));g.setLineWidth(8);g.strokePath()
    }
    // Resting cat, with both ears part of the silhouette.
    g.saveGState();g.translateBy(x:423,y:418);g.rotate(by:-0.108);g.translateBy(x:-423,y:-418)
    func head(){
        m(232,367);c(222,333,214,211,239,210);c(267,206,322,249,352,275)
        c(397,260,453,259,500,275);c(528,246,591,204,611,208)
        c(636,212,630,325,621,368);c(681,446,663,557,552,592)
        c(470,625,342,610,274,578);c(186,535,178,435,232,367)
    }
    head();wash([0xffcc70,0xff9940],435,235,430,521)
    if !menu {
        m(256,340);c(248,313,242,238,254,243);c(283,254,306,275,321,290);c(293,299,273,316,256,340)
        m(534,290);c(561,261,590,243,598,242);c(605,246,607,309,596,341);c(580,317,561,302,534,290)
        fill(0xcd6143)
        head();g.saveGState();g.clip()
        m(167,454);c(267,386,331,486,395,375);c(410,346,445,348,461,375)
        c(524,478,580,394,686,459);l(677,633);l(158,633);fill(cream)
        m(394,238);c(411,355,445,353,457,238)
        if !small {m(332,250);c(362,339,386,339,379,247);m(477,250);c(464,341,492,330,516,250)}
        fill(0xd7622c);g.restoreGState()
        if !small {
            m(256,457);c(262,450,285,447,297,448);m(558,448);c(570,447,592,449,599,455);line(0xf3997c,11)
            m(184,439);l(229,454);m(184,481);l(231,480);m(622,454);l(675,438);m(623,479);l(672,485);line(cream,7)
        }
    }
    if menu {g.setBlendMode(.clear)}
    m(293,396);c(309,419,343,424,360,401);m(494,401);c(508,421,544,420,561,396)
    line(ink,small ? 31:18)
    m(406,417);c(409,407,444,407,449,417);c(450,428,436,443,427,443);c(417,443,404,427,406,417)
    fill(ink)
    if !small {m(427,436);c(424,463,405,462,397,453);m(427,436);c(431,462,450,464,459,453);line(ink,8)}
    g.restoreGState()
    // The whale's flukes lead back into its silhouette, including at 16 pt.
    func whale(){
        m(158,648);c(160,529,315,480,467,503);c(603,521,668,593,745,552)
        c(688,533,669,474,674,419);c(725,425,766,443,782,489)
        c(793,432,837,400,888,394);c(891,472,863,540,801,563)
        c(746,765,536,880,335,823);c(221,793,153,733,158,648)
    }
    if menu {g.setBlendMode(.clear);whale();line(0,60);g.setBlendMode(.normal)}
    whale();wash([0x9effde,0x4cdad7,0x23b6ce,0x3786c7],422,427,498,814)
    if !menu {
        g.saveGState();whale();g.clip()
        m(114,672);c(250,800,512,815,785,629);l(799,907);l(119,897);fill(0xc4f7ee)
        m(184,591);c(226,519,305,508,334,508);line(0xaaffea,12)
        m(481,645);c(522,666,567,663,610,650);c(594,712,515,737,477,687);fill(0x168caa,0.6)
        m(454,627);c(501,648,554,655,606,642);c(589,697,510,730,459,679)
        wash([0x4ad4d2,0x1588b6],513,612,528,713)
        g.restoreGState()
    }
    if menu {g.setBlendMode(.clear)}
    dot(289,649,small ? 37:26,deep)
    if !small {dot(296,642,7,0xffffff);m(169,674);c(188,693,215,695,237,675);line(deep,11)}
    if menu {g.setBlendMode(.normal)}
    if !small {
        for x:CGFloat in [339,516] {
            g.saveGState();g.translateBy(x:x,y:x<400 ? 514:529);g.rotate(by:x<400 ? -0.16:0.20)
            m(-40,0);c(-34,-51,32,-49,38,-2);c(45,61,-41,60,-40,0)
            g.setShadow(offset:.init(width:0,height:-6*scale),blur:9*scale,color:color(deep,0.20));fill(cream)
            g.setShadow(offset:.zero,blur:0,color:nil);m(-15,37);l(-15,26);m(11,38);l(11,27);line(0xcf9768,5)
            g.restoreGState()
        }
    }
    return g.makeImage()!
}
let output=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let icons=output.appendingPathComponent("WhaleCompanion.iconset")
try FileManager.default.createDirectory(at:icons,withIntermediateDirectories:true)
func write(_ image:CGImage,_ file:URL){
    let dst=CGImageDestinationCreateWithURL(file as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(dst,image,nil);precondition(CGImageDestinationFinalize(dst))
}
for pts in [16,32,128,256,512] {
    for factor in 1...2 {
        let suffix=factor==2 ? "@2x":""
        write(render(pts*factor),icons.appendingPathComponent("icon_\(pts)x\(pts)\(suffix).png"))
    }
}
write(render(72,menu:true),output.appendingPathComponent("CompanionTemplate.png"))
