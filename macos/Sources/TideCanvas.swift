import AppKit

/// Evaluate flukes and fins at the same display time as the rising water.
@MainActor final class TideCanvas:NSView {
    private let water=CAGradientLayer(),crest=CAShapeLayer(),foam=CAShapeLayer()
    private let whale=CALayer(),calf=CALayer()
    private var bubbles=[CALayer](),fish=[CAShapeLayer]()
    private static func tint(_ rgb:Int,_ alpha:Double=1)->CGColor {
        CGColor(srgbRed:Double(rgb>>16)/255,green:Double(rgb>>8 & 255)/255,blue:Double(rgb&255)/255,alpha:alpha)
    }
    private static func whaleImage(_ phase:Double)->CGImage {
        let g=CGContext(data:nil,width:600,height:288,bitsPerComponent:8,bytesPerRow:0,
                        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.translateBy(x:0,y:288);g.scaleBy(x:1.5,y:-1.5)
        g.setLineCap(.round);g.setLineJoin(.round)
        func m(_ x:Double,_ y:Double){g.move(to:CGPoint(x:x,y:y))}
        func l(_ x:Double,_ y:Double){g.addLine(to:CGPoint(x:x,y:y))}
        func c(_ a:Double,_ b:Double,_ d:Double,_ e:Double,_ x:Double,_ y:Double){
            g.addCurve(to:CGPoint(x:x,y:y),control1:CGPoint(x:a,y:b),control2:CGPoint(x:d,y:e))
        }
        func line(_ rgb:Int,_ width:Double,_ alpha:Double=1){
            g.setStrokeColor(tint(rgb,alpha));g.setLineWidth(width);g.strokePath()
        }
        func dot(_ x:Double,_ y:Double,_ r:Double,_ rgb:Int,_ alpha:Double=1){
            g.setFillColor(tint(rgb,alpha));g.fillEllipse(in:CGRect(x:x-r,y:y-r,width:r*2,height:r*2))
        }
        func fill(_ colors:[Int],_ a:CGPoint,_ b:CGPoint){
            g.closePath();let p=g.path!
            g.saveGState();g.clip()
            let gradient=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors.map{tint($0)} as CFArray,locations:nil)!
            g.drawLinearGradient(gradient,start:a,end:b,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
            g.restoreGState()
            g.addPath(p);line(0xc8fcff,1.1,0.9)
        }
        let wave=sin(phase),tail=85+33*wave,mid=86+13*sin(phase+0.7)
        // Far flipper.
        m(293,106);c(246,147,201,151+10*wave,176,156+10*wave)
        c(198,134,253,101,279,89)
        fill([0x153066,0x6cd9f0],CGPoint(x:250,y:100),CGPoint(x:188,y:154))
        // The flukes flex a fraction of a beat behind the peduncle.
        g.saveGState();g.translateBy(x:74,y:tail);g.rotate(by:0.34*cos(phase))
        m(4,0);c(-16,-30,-47,-14,-62,-42);c(-66,-18,-42,8,-18,9)
        c(-38,15,-40,33,-69,34);c(-34,55,-7,28,8,4)
        fill([0x70f5f4,0x3c59c0,0x133078,0x95efff],CGPoint(x:0,y:-40),CGPoint(x:0,y:40))
        g.restoreGState()
        // Silhouette, stars along the back, pale ridged throat.
        m(70,tail-4)
        c(100,mid,123,mid-10,144,71)
        c(154,65,159,59,146,50)
        c(168,49,173,57,182,57)
        c(241,34,317,40,366,69)
        c(384,81,391,92,378,103)
        c(343,142,272,144,217,124)
        c(159,106,112,mid+7,70,tail+6)
        fill([0x90f7ff,0x3667c4,0x15367e,0x3c8dd1],CGPoint(x:240,y:40),CGPoint(x:220,y:140))
        m(156,99+5*wave);c(240,119,304,129,381,95)
        c(354,136,286,151,215,124);c(192,116,177,106,156,99+5*wave)
        fill([0xa0eafa,0xe4fcff,0x76c4ed],CGPoint(x:315,y:101),CGPoint(x:318,y:139))
        for i in 0..<6 {
            let k=Double(i)
            m(263+7*k,118);c(285+9*k,132,337+6*k,122,374+k,102)
            line(0x3b96c4,0.82,0.52)
        }
        let points=[(157.0,81.0),(195,69),(214,76),(234,60),(267,69),(283,58),(310,70)]
        for (i,p) in points.enumerated(){
            if i==0{m(p.0,p.1)}else{l(p.0,p.1)}
        }
        line(0xb7f9ff,0.75,0.64)
        for (i,p) in points.enumerated(){
            let glow=0.5+0.38*sin(phase+Double(i))
            dot(p.0,p.1,4.2,0x89ffff,glow*0.33);dot(p.0,p.1,1.65,0xfff9bf)
        }
        for i in 0..<43{
            let x=161+Double(i*53%177)
            dot(x,78+Double(i*31%20),Double(5+i%7)/12,0xbaf9ff,0.86)
        }
        dot(319,100,4.6,0x102758);dot(320.5,99,1.5,0xffffff)
        m(332,101);c(343,106,371,102,382,92);line(0x102a60,1.4)
        let fin=162+16*sin(phase-0.8)
        m(268,106);c(227,104,202,fin-18,129,fin)
        c(178,fin+14,230,fin-6,273,115)
        fill([0x1e417e,0x449cdc,0xacffff],CGPoint(x:212,y:110),CGPoint(x:222,y:fin+4))
        m(158,fin);c(187,fin-1,213,fin-12,245,125);line(0xd0fbff,1.2,0.62)
        return g.makeImage()!
    }
    init(size:CGSize){
        super.init(frame:CGRect(origin:.zero,size:size))
        wantsLayer=true
        let w=size.width,h=size.height
        water.frame=CGRect(x:0,y:0,width:w,height:h+36)
        water.colors=[Self.tint(0x081341,0.95),Self.tint(0x084883,0.88),Self.tint(0x22b2cd,0.72)]
        water.startPoint=CGPoint(x:0.5,y:0);water.endPoint=CGPoint(x:0.5,y:1)
        water.mask=crest;layer?.addSublayer(water)
        foam.strokeColor=Self.tint(0xc8ffff,0.95);foam.lineWidth=2.5;foam.fillColor=nil
        layer?.addSublayer(foam)
        let shape=CGMutablePath()
        shape.move(to:CGPoint(x:0,y:0))
        shape.addCurve(to:CGPoint(x:23,y:0),control1:CGPoint(x:10,y:7),control2:CGPoint(x:18,y:4))
        shape.addCurve(to:CGPoint(x:0,y:0),control1:CGPoint(x:18,y:-5),control2:CGPoint(x:6,y:-5))
        shape.addLine(to:CGPoint(x:-7,y:5));shape.addLine(to:CGPoint(x:-7,y:-5));shape.closeSubpath()
        for i in 0..<25{
            let f=CAShapeLayer();f.path=shape;f.fillColor=Self.tint(i%4==0 ? 0xffd699:0xb6fcff,0.86)
            layer?.addSublayer(f);fish.append(f)
        }
        for sprite in [calf,whale] {
            sprite.shadowColor=Self.tint(0x71e0ff);sprite.shadowRadius=11;sprite.shadowOpacity=0.55
            layer?.addSublayer(sprite)
        }
        for i in 0..<48{
            let b=CALayer(),r=CGFloat(2+i*13%16)
            b.bounds=CGRect(x:0,y:0,width:r,height:r);b.cornerRadius=r/2
            b.backgroundColor=Self.tint(0xd3ffff,r<7 ? 0.8:0.11)
            b.borderWidth=1;b.borderColor=Self.tint(0xedffff,0.68)
            layer?.addSublayer(b);bubbles.append(b)
        }
    }
    required init?(coder:NSCoder){nil}
    func render(time:Double,progress:Double,still:Bool){
        CATransaction.begin();CATransaction.setDisableActions(true)
        defer{CATransaction.commit()}
        let w=bounds.width,h=bounds.height,t=still ? 2:time
        let level=0.16*h+(0.84*h+26)*progress
        let path=CGMutablePath()
        for i in 0...96{
            let u=Double(i)/96
            let y=level+10*sin(12*u+1.5*t)+6*sin(19*u-1.9*t)+2*cos(35*u+t)
            let p=CGPoint(x:u*w,y:y)
            if i==0{path.move(to:p)}else{path.addLine(to:p)}
        }
        foam.path=path.copy();path.addLine(to:CGPoint(x:w,y:0));path.addLine(to:.zero);path.closeSubpath()
        crest.path=path
        water.endPoint=CGPoint(x:0.5,y:level/(h+36))
        for (i,b) in bubbles.enumerated(){
            let n=Double(i),u=(n*0.618+t*(0.045+0.013*Double(i%8))).truncatingRemainder(dividingBy:1)
            b.position=CGPoint(x:(Double(i*67%101)/100)*w+15*sin(t+n),y:u*level)
            b.opacity=Float(min(1,sin(u*Double.pi)*1.3))
        }
        for (i,f) in fish.enumerated() {
            let n=Double(i),u=(t*0.106+1.3-Double(i%8)*0.033-Double(i/8)*0.05).truncatingRemainder(dividingBy:1)
            f.position=CGPoint(x:w*1.36*u-w*0.18,y:level*(0.51+0.26*sin(u*6))+n*1.1+15*sin(t*2+n))
            f.setAffineTransform(CGAffineTransform(rotationAngle:0.19*cos(t+n)).scaledBy(x:1+0.12*sin(n+t*4),y:1))
        }
        for (i,sprite) in [whale,calf].enumerated(){
            let child=i==1
            let width=min(w*0.43,h*0.83)*(child ? 0.51:1)*(0.72+progress*0.4)
            let pass=(t+2.4)/17.0
            let left=Int(pass)%2==1
            let u=pass-floor(pass)
            let lane = -0.35+1.70*(u+0.052*sin(u*2*Double.pi))
            let x=w*(left ? 1-lane:lane)+(child ? (left ? 1.15:-1.15)*width:0)
            let y=level*(child ? 0.25:0.62)+0.064*h*sin(t*1.7+Double(i))
            sprite.bounds=CGRect(x:0,y:0,width:width,height:width*0.48)
            sprite.position=CGPoint(x:x,y:y)
            if (!child || progress>0.27) && (!still || sprite.contents==nil) {
                sprite.contents=Self.whaleImage((t*11+Double(i)*7)*Double.pi/12)
            }
            sprite.opacity=child ? Float(min(1,max(0,(progress-0.27)*4))):1
            sprite.setAffineTransform(CGAffineTransform(rotationAngle:0.14*cos(t*1.7+Double(i))).scaledBy(x:left ? -1:1,y:1))
        }
    }
}
