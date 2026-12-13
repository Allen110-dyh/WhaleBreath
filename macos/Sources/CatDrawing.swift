import AppKit

/// A stable paper grain follows the painted surfaces instead of flickering on every frame.
private enum PaperGrain {
    static let image:CGImage = {
        let n=512
        var pixels=[UInt8](repeating:0,count:n*n*4)
        var seed:UInt64=0xF0C4
        func next()->UInt8 {
            seed=seed &* 6364136223846793005 &+ 1442695040888963407
            return UInt8(truncatingIfNeeded:seed >> 52)
        }
        for i in stride(from:0,to:pixels.count,by:4) {
            let light=next()>126
            let k=next()
            let alpha=k>251 ? 80+next()%64:k>235 ? 34+next()%30:next()%32
            pixels[i]=light ? alpha:alpha/10
            pixels[i+1]=light ? alpha-alpha/16:alpha/12
            pixels[i+2]=light ? alpha-alpha/6:alpha/12
            pixels[i+3]=alpha
        }
        let provider=CGDataProvider(data:Data(pixels) as CFData)!
        return CGImage(width:n,height:n,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:4*n,
                       space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)!
    }()
}

/// Original ink contours and matte colour fields attached to the tabby's articulated joints.
struct CatDrawing {
    let g:CGContext
    var coat:CatCoat = .ginger
    private static func rgb(_ c:Int)->CGColor {
        CGColor(srgbRed:CGFloat((c>>16)&255)/255,green:CGFloat((c>>8)&255)/255,blue:CGFloat(c&255)/255,alpha:1)
    }
    private static let ink=rgb(0x141a1b),dark=rgb(0x1b2021),stripe=rgb(0x615342),warm=rgb(0xa3744e)
    private static let paper=rgb(0xf8edd9),white=rgb(0xfff6df),shadow=rgb(0xd3bfa0)
    private static let pink=rgb(0xee9683),blush=rgb(0xffc2a2),green=rgb(0x80ae94)
    private static let beige=rgb(0xecdcc0),blue=rgb(0x427678),ice=rgb(0x9fc6b7)
    private static let yellow=rgb(0xf6ba55),black=rgb(0x141c1d),grey=rgb(0x736d60)
    private var noir:Bool {coat == .black}
    private var masked:Bool {coat == .tuxedo}
    private var tabby:Bool {coat == .tabby || coat == .rust}
    private var fur:CGColor {
        switch coat {
        case .ginger:return Self.rgb(0xd29a57)
        case .tabby:return Self.rgb(0x9c9482)
        case .rust:return Self.rgb(0xc55a34)
        case .tuxedo:return Self.rgb(0x222729)
        case .black:return Self.black
        }
    }
    private var pale:CGColor {noir ? Self.rgb(0x232b2c):Self.paper}
    private var bars:CGColor {
        switch coat {
        case .rust:return Self.rgb(0x843519)
        case .ginger:return Self.rgb(0xb67839)
        case .tabby:return Self.rgb(0x433f38)
        default:return Self.black
        }
    }
    private var iris:CGColor {
        switch coat {
        case .ginger:return Self.rgb(0x86ae80)
        case .tabby:return Self.rgb(0x91bdbe)
        case .tuxedo:return Self.rgb(0xe49d4b)
        case .rust:return Self.rgb(0x9fb889)
        case .black:return Self.yellow
        }
    }
    private var hair:CGColor {noir ? Self.rgb(0xbcb199):Self.ink}
    private func grain(_ path:CGPath,_ x:Double=0,_ y:Double=0) {
        save {
            g.addPath(path);g.clip()
            g.setAlpha(0.81);g.interpolationQuality = .low
            g.draw(PaperGrain.image,in:CGRect(x:x,y:y,width:252,height:252))
        }
    }
    private func save(_ f:()->Void){g.saveGState();f();g.restoreGState()}
    private func m(_ x:Double,_ y:Double){g.move(to:CGPoint(x:x,y:y))}
    private func l(_ x:Double,_ y:Double){g.addLine(to:CGPoint(x:x,y:y))}
    private func c(_ a:Double,_ b:Double,_ d:Double,_ e:Double,_ x:Double,_ y:Double){
        g.addCurve(to:CGPoint(x:x,y:y),control1:CGPoint(x:a,y:b),control2:CGPoint(x:d,y:e))
    }
    private func q(_ x:Double,_ y:Double,_ a:Double,_ b:Double){
        g.addQuadCurve(to:CGPoint(x:a,y:b),control:CGPoint(x:x,y:y))
    }
    private func paint(_ fill:CGColor?=nil,_ weight:Double=1.55,_ ink:CGColor=Self.ink){
        if let fill {g.setFillColor(fill)}
        if weight>0 {g.setStrokeColor(ink);g.setLineWidth(weight)}
        g.drawPath(using:fill==nil ? .stroke:weight>0 ? .fillStroke:.fill)
    }
    private func oval(_ x:Double,_ y:Double,_ a:Double,_ b:Double,_ color:CGColor,_ w:Double=0){
        g.addEllipse(in:CGRect(x:x-a,y:y-b,width:a*2,height:b*2));paint(color,w)
    }
    private func stroke(_ x:Double,_ y:Double,_ a:Double,_ b:Double,_ d:Double,_ e:Double,_ w:Double=0.8,_ color:CGColor=Self.ink) {
        m(x,y);q(a,b,d,e);paint(nil,w,color)
    }
    /// Narrow the tip of a tabby stripe to an ink nib.
    private func mark(_ x:Double,_ y:Double,_ a:Double,_ b:Double,_ u:Double,_ v:Double,_ w:Double,_ color:CGColor=Self.stripe){
        let dx=v-y,dy=x-u,factor=w/max(0.001,hypot(dx,dy))/2
        let nx=dx*factor,ny=dy*factor
        m(x-nx,y-ny);q(a-nx,b-ny,u,v);q(a+nx,b+ny,x+nx,y+ny);q(x-0.5*dy*factor,y+0.5*dx*factor,x-nx,y-ny)
        paint(color,0)
    }
    /// A small printed swatch used by the coat picker. The desktop stays transparent.
    func portrait(_ p:CatMotion,index:Int){
        save {
            g.setLineCap(.round);g.setLineJoin(.round)
            let palette:[(Int,Int)]=[(0x79a787,0x528565),(0xe6ae45,0xf5cc6c),(0x498171,0x32685d),(0xd47148,0xc25a3f),(0x77aead,0x54948f)]
            let colors=palette[index]
            let rect=CGRect(x:0,y:0,width:116,height:86)
            g.clip(to:rect);g.setFillColor(Self.rgb(colors.0));g.fill(rect)
            for n in 0..<10 {
                let a=Double(n)*0.34
                m(60,99);l(60+147*cos(a),99-147*sin(a));l(60+147*cos(a+0.16),99-147*sin(a+0.16))
                paint(Self.rgb(colors.1),0)
            }
            grain(CGPath(rect:rect,transform:nil))
            for i in 0...1 {
                save {
                    let dir=index.isMultiple(of:2) ? 1.0:-1.0
                    g.translateBy(x:58+(i==0 ? 46:-45)*dir,y:i==0 ? 17:31)
                    let r:Double=i==0 ? 5:3
                    m(0,-r);l(1,-1);l(r,0);l(1,1);l(0,r);l(-1,1);l(-r,0);l(-1,-1)
                    paint(Self.white,0)
                }
            }
            g.translateBy(x:58,y:57+Double(index%3)*3);g.rotate(by:[-0.08,0.16,-0.03,0.12,-0.11][index])
            g.scaleBy(x:1.10,y:1.10)
            g.translateBy(x:-p.head.x,y:-p.head.y)
            body(p);head(p)
        }
    }
    enum RestLayer {case tail,body,face,half,blink}
    static func renderIdle(_ pose:CatMotion,part:RestLayer,scale:Double)->CGImage? {
        let size=CatMotion.canvas
        let w=Int(size.width*scale),h=Int(size.height*scale)
        guard let context=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
                                    space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return nil}
        context.translateBy(x:0,y:CGFloat(h));context.scaleBy(x:scale,y:-scale)
        context.setShouldAntialias(true);context.setLineJoin(.round);context.setLineCap(.round)
        let ink=Self(g:context,coat:pose.coat)
        let frame=pose.restingFrame(blink:part == .blink ? 1:part == .half ? 0.55:0)
        switch part {
        case .tail:ink.tail(frame)
        case .body:
            ink.oval(104,180,78+6*frame.fold,4.8,Self.ink.copy(alpha:0.13)!)
            ink.oval(99,179,61,2.5,Self.ink.copy(alpha:0.11)!)
            ink.farLeg(frame);ink.body(frame);ink.foreleg(frame)
        case .face,.half,.blink:ink.head(frame)
        }
        return context.makeImage()
    }
    func draw(_ p:CatMotion){
        save {
            g.setShouldAntialias(true);g.setLineJoin(.round);g.setLineCap(.round)
            if p.action == .breathe {
                let fade=CatMotion.ease(p.elapsed/0.6)*CatMotion.ease((30-p.elapsed)/0.7)
                let r=71+3*p.stretch
                for i in 0..<2 {
                    let rr=r+Double(i)*7
                    g.addEllipse(in:CGRect(x:104-rr,y:105-rr,width:rr*2,height:rr*2))
                    paint(i==0 ? Self.green.copy(alpha:0.09*fade):nil,1.5,Self.green.copy(alpha:fade*(i==0 ? 0.85:0.5))!)
                }
            }
            oval(104,180,78+6*p.fold,4.8,Self.ink.copy(alpha:0.13)!)
            oval(99,179,61,2.5,Self.ink.copy(alpha:0.11)!)
            save {
                g.translateBy(x:145.6,y:165.6)
                g.rotate(by:p.trailingRotation)
                g.translateBy(x:-145.6,y:-165.6)
                tail(p)
            }
            farLeg(p)
            body(p)
            foreleg(p)
            head(p)
            if p.transition<1 {props(p.lastAction,p.oldElapsed,1-CatMotion.ease(p.transition))}
            props(p.action,p.elapsed,CatMotion.ease(p.transition))
        }
    }
    private func tail(_ p:CatMotion) {
        let d=p.tail,f=p.fold
        let a=CGPoint(x:140+9*f,y:161),b=CGPoint(x:181,y:184)
        let j=CGPoint(x:187+d*0.53,y:139+15*f+d*0.26)
        let c1=CGPoint(x:j.x-5,y:j.y+23)
        let e=CGPoint(x:199+d*0.71,y:91+40*f+d*0.72)
        let c2=CGPoint(x:j.x+5,y:j.y-19),c3=CGPoint(x:e.x-22,y:e.y+7)
        func shaft(){
            m(a.x,a.y);c(b.x,b.y,c1.x,c1.y,j.x,j.y)
            c(c2.x,c2.y,c3.x,c3.y,e.x,e.y)
        }
        for (tone,width) in [(Self.ink,17.0),(fur,13.3)] {shaft();paint(nil,width,tone)}
        func band(_ a:CGPoint,_ b:CGPoint,_ c:CGPoint,_ d:CGPoint,_ t:Double,_ width:Double) {
            let u=1-t
            let x=a.x*u*u*u+3*b.x*u*u*t+3*c.x*u*t*t+d.x*t*t*t
            let y=a.y*u*u*u+3*b.y*u*u*t+3*c.y*u*t*t+d.y*t*t*t
            let dx=(b.x-a.x)*u*u+2*(c.x-b.x)*u*t+(d.x-c.x)*t*t
            let dy=(b.y-a.y)*u*u+2*(c.y-b.y)*u*t+(d.y-c.y)*t*t
            save{
                g.translateBy(x:x,y:y);g.rotate(by:atan2(dy,dx))
                m(-width,-6.8);q(-width+2.4,0,-width,6.8);l(width,6.8);q(width+3,0,width,-6.8);paint(bars,0)
            }
        }
        for v in [0.39,0.62,0.88] {band(a,b,c1,j,v,3.2)}
        for v in [0.16,0.41,0.68] {band(j,c2,c3,e,v,3.5)}
        m(e.x-5,e.y+2);l(e.x,e.y);paint(nil,13.0,tabby ? bars:pale)
        shaft();g.setLineWidth(13);g.replacePathWithStrokedPath()
        if let path=g.path {g.beginPath();grain(path)}
    }

    private func body(_ p:CatMotion){
        let f=p.fold,s=p.stretch
        let neck=p.head,hip=149+14*f
        let sy=89+43*f-s,spineY=102+25*f-s*0.6
        let lft=neck.x-21,bk=neck.x+24
        m(lft,neck.y+6)
        c(lft+2,neck.y+20,49-10*f,sy+2,54-6*f,sy+14)
        l(51-6*f,sy+11);q(52-6*f,sy+17,56-6*f,sy+20);l(53-6*f,sy+18)
        c(58,122+36*f,74,134+29*f,86,148+19*f)
        c(94,163,95,173,113,174);q(hip-7,179,hip+3,172)
        c(hip+20,164,hip+17,125+21*f,hip+1,spineY+11)
        c(hip-13,spineY-2,126-14*f,92+24*f-s,114-14*f,86+33*f-s)
        c(106-19*f,78+44*f-s,bk+7*f,neck.y+15-27*f,bk,neck.y)
        g.closePath()
        let profile=g.path!
        paint(fur,1.9)
        save {
            g.addPath(profile);g.clip()
            m(lft-20,neck.y);l(bk-8,neck.y)
            c(94-12*f,neck.y+37,85,sy+8,77,sy+22)
            l(80,sy+18);l(76,sy+28);q(72,125+25*f,99,155+15*f)
            l(76,186);l(23,170);g.closePath();paint(pale,0)
            if coat == .ginger || masked {
                m(135,89);c(116,118,134,139,99,149);q(92,169,115,181);l(81,183);l(68,128);l(88,94)
                q(107,103,101,77);paint(pale,0)
                m(119,131);q(138,128,144,149);q(134,139,116,150);paint(fur,0)
            }
            if tabby {
                for i in 0..<6 {
                    let n=Double(i),x=109-12*f+n*(9+f*2),y=82+f*34+n*(6-4*f)-s*0.7
                    mark(x,y,x+7,y+11,x-9+n*1.4,y+32-2*f,7-n*0.2,bars)
                    mark(x+2,y,x+7,y+9,x+3,y+16,1.9,bars)
                }
            }
            for i in 0..<8 {
                let j=Double(i)
                stroke(59+j*2-5*f,sy+15+j*2,60+j*2,sy+18+j*2,63+j*2,sy+20+j*2,0.6,Self.stripe)
            }
        }
        let knee=113+f*12
        m(knee+10,118+f*2);c(knee-12,120+f*4,knee-14,151,knee+7,166)
        c(knee-4,165,102,166,99,173);q(97,179,109,179)
        c(139,178,hip+1,183,hip+9,163)
        paint(fur,1.7)
        if tabby {
            for i in 0..<4 {
                let n=Double(i)
                mark(hip+10,132+n*9,hip-8,121+n*12,hip-31+n*2,136+n*9,5.2-n*0.4,bars)
            }
        }
        m(99,173);q(102,165,119,167);l(115,178);l(106,178);q(97,179,99,173);paint(pale,0)
        stroke(105,178,103,174,107,171);stroke(110,178,109,173,112,172)
        stroke(knee+8,166,knee+15,164,knee+21,166,1.0,hair)
        for n in 0..<4 {
            let v=Double(n)
            stroke(hip+11-v*1.9,159+v*3,hip+10-v*2.1,163+v*3,hip+9-v*2.2,164+v*3,0.83)
        }
        grain(profile)
        for i in 0..<6 {
            let n=Double(i)
            stroke(114+6*n,86+34*f+n*(4.9-2*f)-s,115+6*n,86+34*f+n*(4.9-2*f)-s,115+6*n,89+34*f+n*(4.9-2*f)-s,0.72,Self.dark)
        }
    }
    private func farLeg(_ p:CatMotion){
        let f=p.fold
        let x=60-21*f
        m(54-10*f,93+38*f);c(51,116+22*f,x+1,148,x-1,166)
        c(x-2,170,x-11,170,x-11,176);q(x-11,180,x-3,180);l(x+6,180)
        q(x+11,179,x+10,172);c(x+8,162,86,130+30*f,84,104+31*f)
        paint(noir ? Self.dark:Self.shadow,1.8)
        m(x,151);q(x+4,153,x+12,151);l(x+10,173);q(x+11,179,x+6,180);l(x-5,180)
        q(x-14,179,x-10,174);q(x-8,171,x-1,167);paint(pale,0)
        stroke(x-6,179,x-7,175,x-4,173)
        stroke(x-1,179,x-2,175,x+1,173)
    }
    private func foreleg(_ p:CatMotion) {
        let f=p.fold,w=p.wrist,s=p.stretch
        let a=CGPoint(x:91-12*f,y:97+40*f-s)
        let reach=min(1,max(0,-p.paw.y/74))
        let elbow=CGPoint(x:90+7*f+p.paw.x*0.21-6*reach,y:127+32*f+p.paw.y*0.24+6*sin(.pi*reach))
        let mid=CGPoint(x:0.5*(elbow.x+w.x)-3.6*reach,y:0.5*(elbow.y+w.y)-4.2*reach)
        let angle=atan2(w.y-elbow.y,w.x-elbow.x)-Double.pi/2
        func path(){
            m(a.x,a.y)
            c(a.x+5,a.y+16,elbow.x,elbow.y-4,elbow.x,elbow.y)
            q(mid.x,mid.y,w.x,w.y-1)
        }
        for (color,width) in [(Self.ink,18.7),(fur,15.7)] {path();paint(nil,width,color)}
        oval(a.x,a.y,9.6,10.0,fur)
        path();g.setLineWidth(15.5);g.replacePathWithStrokedPath()
        if let painted=g.path {g.beginPath();grain(painted)}
        stroke(a.x-9,a.y,a.x-8,a.y-9,a.x-2,a.y-12,0.94,Self.stripe)
        if tabby {
            mark(a.x+7,a.y-2,a.x,a.y+2,a.x-7,a.y+1,3.8,bars)
            save {
                g.setAlpha(1-CatMotion.ease((f-0.25)/0.55))
                mark(a.x+9,a.y+6,a.x+4,a.y+11,a.x-6,a.y+10,3.5,bars)
                stroke(a.x-9,a.y+2,a.x-7,a.y+12,elbow.x-9,elbow.y,1.0,Self.dark)
            }
            save{
                g.translateBy(x:elbow.x,y:elbow.y);g.rotate(by:angle)
                let d=hypot(elbow.x-w.x,elbow.y-w.y)
                for i in 0...2 {
                    let n=Double(i),v=n*d*0.17
                    mark(7.9,v,0,v+4,-7.7,v+0.5,4.2-n*0.6,bars)
                    stroke(7.7,v+4,0,v+6,-5,v+4,0.65,Self.warm)
                }
                m(-7.8,d*0.64);q(0,d*0.73,7.8,d*0.60);l(7.8,d);l(-7.8,d);g.closePath();paint(pale,0)
            }
        }
        save {
            g.translateBy(x:w.x,y:w.y)
            g.rotate(by:-0.45*p.pad+0.06*p.pad*sin(5*p.clock))
            m(-7.7,-4);c(-10,-3,-14,-1,-14,4);q(-14,8,-6,8)
            l(4,8);c(11,8,10,1,7.7,-4);paint(pale,1.45)
            stroke(-9,7,-10,3,-7,1,0.9,Self.dark)
            stroke(-3,8,-5,3,-2,1.5,0.8,Self.dark)
            if p.pad>0 {
                g.setAlpha(p.pad)
                oval(-2,1,11,8,pale,1.1)
                oval(-1,-1,4,3.1,Self.pink)
                for n in [-1.0,0,1.0] {oval(-2+n*5,4-abs(n),1.6,1.5,Self.pink)}
            }
        }
    }
    private func head(_ p:CatMotion) {
        save {
            g.translateBy(x:p.head.x,y:p.head.y)
            g.rotate(by:p.tilt-0.04)
            let left = -37.5+12*p.ears,right=37+12*p.ears+4*p.sleep
            m(-34,-11)
            c(-36,-16,left-4,-37,left,-41)
            c(left+3,-45,-25,-34,-17,-26)
            l(-18,-28);l(-14,-26);l(-15,-28);q(-10,-30,-5,-29)
            l(-8,-31);l(-2,-29);q(8,-31,15,-27);l(18,-29);l(17,-26)
            c(25,-33,right-4,-44,right,-42)
            c(right+4,-40,38,-20,34,-12)
            l(36,-15);l(35,-8);l(37,-10)
            c(39,-6,41,5,38,11);l(41,9);l(37,15);l(39,15);l(35,19)
            c(31,25,17,30,6,31);q(1,33,-8,31)
            c(-22,29,-33,23,-36,16);l(-39,14);l(-37,13);l(-40,9);l(-38,10)
            c(-42,2,-40,-4,-36,-10);l(-37,-14);g.closePath()
            let face=g.path!
            paint(fur,2.15)
            save {
                g.addPath(face);g.clip()
                if !noir {
                    if masked {
                        m(-9,-28);q(-14,-12,-22,-7);c(-30,-5,-29,8,-35,12)
                        l(-32,10);l(-42,15);l(-41,31);l(20,38);l(43,10)
                        q(24,14,12,9);l(14,7);q(5,5,3,-23);l(1,-19);l(-3,-28);paint(pale,0)
                    } else {
                        m(-20,36);q(-24,13,-9,11);l(-10,12);q(-3,9,-1,5);l(2,9)
                        c(7,11,18,7,20,19);q(24,25,35,26);l(19,35);g.closePath();paint(pale,0)
                        if tabby {
                            for x in [-10.0,0,9.0] {
                                mark(x,-30,x-2,-22,x+1,x==0 ? -13:-16,4.4,bars)
                                stroke(x-3,-27,x-4,-23,x-2,-19,0.75,bars)
                            }
                            for side in [-1.0,1.0] {
                                mark(side*40,-6,side*34,-3,side*30,1,3.9,bars)
                                mark(side*40,2,side*34,5,side*26,7,3.7,bars)
                                mark(side*39,10,side*33,11,side*28,12,3.0,bars)
                            }
                        }else {
                            mark(-9,-30,-6,-26,-7,-23,1.7,bars)
                            mark(-6,-30,-5,-28,-4,-23,1.3,bars)
                            mark(3,-30,4,-28,6,-26,1.5,bars)
                            mark(6,27,11,29,11,32,3.2,fur)
                        }
                    }
                }
                for side in [-1.0,1.0] {
                    let tip=side<0 ? -left:right
                    save {
                        g.scaleBy(x:side,y:1)
                        m(20,-23);q(tip-2,-40,tip-1.5,-38.5);q(tip+1.4,-33,33,-15)
                        l(30,-18);l(29,-16);q(26,-21,20,-23)
                        paint(noir || masked ? Self.rgb(0x443331):Self.pink,1.0,Self.dark)
                        stroke(21,-25,tip-8,-33,tip-2,-38,0.72,noir ? Self.stripe:Self.warm)
                        for i in 0..<3 {
                            let n=Double(i)
                            stroke(23+n*3.6,-20+n*2,25+3*n,-25,30+2.2*n,-29-n,1.42,Self.ink)
                            stroke(23+n*3.6,-19+n*2,25+3*n,-24,30+2.2*n,-28-n,0.68,Self.white)
                        }
                        for i in 0..<5 {
                            let n=Double(i)
                            stroke(17+3*n,-24+1.55*n,20+3*n,-23+1.57*n,21+3*n,-21+1.64*n,0.8,Self.dark)
                        }
                    }
                }
            }
            g.addPath(face);paint(nil,1.65)
            g.saveGState()
            // A softened upper lid and an arced blink follow the moving gaze.
            g.translateBy(x:p.look.x*2.7,y:p.look.y*1.4)
            for side in [-1.0,1.0] {
                save {
                    g.translateBy(x:side<0 ? -16.3:16.1,y:side<0 ? -1.25:-1.65)
                    g.rotate(by:-0.055*side)
                    let open=1-p.closed
                    let bend=0.85*p.closed-1.25*p.pad
                    let up=bend-7.15*open,down=bend+8.55*open
                    m(-8,0)
                    c(-7.0,up,-1.4,up-0.85*open,1.9,up+0.65*open)
                    q(7.5,up+0.95*open,8,0)
                    c(6.2,down,-6.5,down,-8,0);g.closePath()
                    let lens=g.path!
                    paint(iris,1.65,Self.ink)
                    save {
                        g.addPath(lens);g.clip()
                        let x=p.look.x*1.95-0.32*side,y=p.look.y*1.4
                        let radius=noir ? 3.45:masked ? 3.93:4.94
                        oval(x,y,radius,5.6,Self.black)
                        oval(x-1.35,y-2.58,0.91,0.98,Self.white)
                    }
                    m(-8.1,0.1);c(-6.8,up,5.7,up-0.8*open,8,0.1);paint(nil,1.45,Self.ink)
                    if p.closed>0.1 {
                        g.setAlpha(p.closed)
                        stroke(-8,0,0,bend*1.55,8,0,1.56,noir ? Self.shadow:Self.ink)
                    }
                }
            }
            let dx=p.look.x*1.2
            g.translateBy(x:dx-1.2,y:10.5+p.look.y*0.6)

            m(-3.5,-1.2);q(-1,-3,0,-2.1);q(4.1,-3.3,3.4,-0.5)
            q(1.9,0.2,0,2.3);q(-3.5,0,-3.5,-1.2)
            paint(noir ? Self.warm:Self.pink,1.25)
            let jaw=p.jaw,grin=(p.action == .stroke ? p.closed:0.18*p.pad)
            let sides=5.75-grin*1.35,lower=6.6+8.5*jaw
            if jaw>0.015 {
                let w=3.1+2.7*jaw
                m(-w,5.8);q(0,4.4,w,5.8)
                c(w*0.85,lower+1,-0.72*w,lower+1,-w,5.8);g.closePath()
                let mouth=g.path!
                paint(Self.rgb(0x562d32),1.02,Self.ink)
                save {
                    g.addPath(mouth);g.clip()
                    oval(0.2,lower+0.48,w*0.87,jaw*4.6,Self.pink)
                }
                stroke(-2.7,lower+1.5,0,lower+2.5,2.7,lower+1.5,0.8,Self.warm)
            }
            m(0,2);l(0,4.92)
            m(-6.5,sides);q(-3.5,7.7-0.5*jaw,0,4.92);q(3.5,7.58-0.5*jaw,6.42,sides-0.35)
            paint(nil,1.38,hair)
            if p.tongue>0.03 {
                save {
                    g.setAlpha(min(1,p.tongue*3))
                    m(-0.2,5.35);q(-5,4-p.tongue*10,-5.8,5.8)
                    q(-2.9,9.9,-0.2,5.35);paint(Self.pink,0.8)
                }
            }
            for side in [-1.0,1.0] {
                save {
                    g.scaleBy(x:side,y:1)
                    for (x,y) in [(7.1,0.7),(11.5,0.2),(9.0,3.3),(14.1,2.9)] {
                        oval(x,y,0.7,0.63,hair)
                    }
                    for i in 0..<3 {
                        let n=Double(i),length=58+4*sin(n+side)
                        let bend=sin(p.clock*1.3+side)*1.1+side*p.jaw*1.6
                        stroke(16.3+n,0.3+n*3,41,-5+n*4+bend,length,-7.5+n*8+bend,1.18,hair)
                    }
                    stroke(23,-24,26,-29,29,-37,0.87,hair)
                    stroke(26,-23,30,-28,34,-31,0.78,hair)
                }
            }
            g.restoreGState();grain(face,-124,-118)
        }
    }
    private func props(_ action:CatAction,_ t:Double,_ alpha:Double) {
        guard action == .treat || action == .yarn else{return}
        let end=CatMotion.ease((action.duration-t)/0.48)
        save {
            g.setAlpha(alpha*end)
            if action == .treat {
                let u=CatMotion.ease(t/1.13),fall=1-u
                let x=43.0
                oval(x,182,25,2.4,Self.ink.copy(alpha:0.18)!)
                m(x-24,169);q(x-20,180,x-14,182);l(x+14,182);q(x+20,180,x+24,169)
                paint(Self.ice,1.35)
                oval(x,169,24,4,Self.blue,1.25)
                stroke(x-20,174,x,180,x+20,174,1,Self.blue)
                let factor=1-CatMotion.ease((t-1.9)/1.22)
                if factor>0.025 {
                    g.translateBy(x:x-23*fall,y:167-53*(1-u*u))
                    g.rotate(by:0.45*fall);g.scaleBy(x:factor,y:factor)
                    m(-12,0);l(-19,-5);q(-16,-1,-19,5);l(-12,1)
                    q(1,11,14,0);q(4,-9,-12,0);paint(Self.beige,1.16)
                    mark(12,-1.4,5,-6,-12,-0.15,2.6,Self.blue)
                    oval(9,-0.8,1.0,0.97,Self.ink);stroke(5,-3,3,0,5,3,0.6,Self.stripe)
                }
            }else{
                let ball=CatMotion.ball(t,coat:coat)
                m(76,188);c(46,180,15,196,7,183);q(0,171,ball.x,ball.y);paint(nil,1.4,Self.blue)
                g.translateBy(x:ball.x,y:ball.y);g.rotate(by:ball.x/9)
                oval(0,0,10.6,10.6,Self.green,1.35)
                for n in [-5.0,-2.0,1.0,4.0] {stroke(-8,n,0,n-4,9,n+3,1.1,Self.blue)}
                for n in [-5.0,-2,1]{stroke(n,-9,n+8,0,n,10,1.05,Self.ice)}
            }
        }
    }
}

// Reuse the theme cat in every pose, including its head, bib, socks, tail and whiskers.
extension CatDrawing {
    // Cat sprites are sampled only for the Windows atlas. On Mac the exact
    // articulated pose is drawn at the display timestamp.
    static let runFrames=32,batFrames=56
    static let spriteCount=runFrames+batFrames+8
    static func poseImage(_ pose:Pounce,coat:CatCoat,scale:Double=1.5)->CGImage {
        let width=Int(240*scale),height=Int(200*scale)
        let g=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.translateBy(x:120*scale,y:CGFloat(height));g.scaleBy(x:scale,y:-scale)
        g.setLineJoin(.round);g.setLineCap(.round)
        Self(g:g,coat:coat).pounce(pose)
        return g.makeImage()!
    }
    static func toyImage(_ index:Int,coat:CatCoat,scale:Double=1.5)->CGImage {
        if index>=8 {
            let n=index-8
            let bat=n>=runFrames
            let phase=bat ? Double(n-runFrames)/Double(batFrames):Double(n)/Double(runFrames)
            return poseImage(Pounce(phase:phase,bat:bat),coat:coat,scale:scale)
        }
        let width=Int(128*scale)
        let g=CGContext(data:nil,width:width,height:width,bitsPerComponent:8,bytesPerRow:0,
                        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.translateBy(x:0,y:CGFloat(width));g.scaleBy(x:scale,y:-scale)
        g.setLineJoin(.round);g.setLineCap(.round)
        Self(g:g,coat:coat).toy(index)
        return g.makeImage()!
    }

    private func pounce(_ p:Pounce){
        let a=p.hip,b=p.shoulder,h=p.face
        let t=p.phase*2*Double.pi
        let flex=sin(t)*p.arc
        let color=coat == .tuxedo ? Self.dark:fur
        let root=CGPoint(x:a.x-16,y:a.y-4)
        let sweep=p.bat ? p.arc*0.32:p.window(0.17,0.59,0.98)
        let tip=CGPoint(x:-95-14*sweep+4*flex,y:46+9*sweep+9*flex)
        func tailCurve(){
            m(root.x,root.y)
            c(root.x-47,root.y+8,tip.x+28-24*sweep,tip.y-13+7*flex,tip.x,tip.y)
        }
        tailCurve();paint(nil,16.6);tailCurve();paint(nil,13.1,fur)
        save{
            tailCurve();g.setLineWidth(13);g.replacePathWithStrokedPath()
            let clip=g.path!;g.clip()
            for i in 1...5{
                let y=tip.y+(root.y-tip.y)*Double(i)/6
                stroke(-123,y-4,-89,y+2,-54,y-4,5.3,bars)
            }
            oval(tip.x,tip.y,12,10,tabby ? bars:pale)
            grain(clip,-124,0)
        }

        // Two bent segments with a rounded heel, a tapered forearm and a
        // separate sock. Front and rear joints bend in opposite directions.
        func limb(front:Bool,far:Bool) {
            let foot=p.foot(front:front,far:far)
            var joint=front ? b:a
            joint.x += far ? (front ? 6:-4):0
            let dx=foot.x-joint.x,dy=foot.y-joint.y
            let length=max(1,hypot(dx,dy))
            let bend=(front ? -1.0:1.0)*(8+14/(1+exp((length-52)/8)))
            let x=joint.x+0.45*dx+bend*dy/length
            let y=joint.y+0.45*dy-bend*dx/length
            let ankle=CGPoint(x:foot.x-5,y:foot.y-6)
            func path(){
                m(joint.x,joint.y)
                c(joint.x+0.52*(x-joint.x),joint.y+6,x,y-4,x,y)
                c(x,y+4,ankle.x-2,ankle.y-6,ankle.x,ankle.y)
                q(ankle.x+2,foot.y,foot.x+3,foot.y)
            }
            let tone=far ? (noir ? Self.black:tabby ? bars:Self.shadow):color
            let weight=front ? 13.4:15.8
            path();paint(nil,weight+3.1)
            path();paint(nil,weight,tone)
            if !far {
                oval(joint.x,joint.y,weight*0.61,weight*0.62,tone)
                if !front {
                    m(joint.x+3,joint.y-12)
                    c(joint.x+24,joint.y-7,x+14,y-6,x+6,y+6)
                    q(x-4,y+10,joint.x-8,joint.y+11);paint(tone,0)
                    stroke(joint.x+7,joint.y-10,joint.x+24,joint.y-5,x+6,y+5,1.3,Self.ink)
                }
                if tabby {
                    for k in [0.12,0.29,0.46] {
                        let sx=joint.x+(x-joint.x)*k,sy=joint.y+(y-joint.y)*k
                        mark(sx-7,sy,sx,sy+3,sx+7,sy-2,3.7,bars)
                    }
                }
            }
            if !noir{
                stroke(ankle.x,ankle.y,ankle.x+2,foot.y,foot.x+3,foot.y,weight-0.6,far ? Self.beige:pale)
            }
            stroke(foot.x+4,foot.y+3,foot.x+5,foot.y+4,foot.x+5,foot.y+7,0.9,hair)
        }
        limb(front:false,far:true);limb(front:true,far:true)
        m(a.x-19,a.y+8)
        c(a.x-35,a.y-20,a.x-9,a.y-39,a.x+14,a.y-30)
        c(a.x+39,a.y-19,b.x-9,b.y-36,h.x,h.y-9)
        c(h.x+19,h.y+9,b.x+28,b.y+18,b.x+7,b.y+23)
        c(b.x-13,b.y+30,a.x+23,a.y+12,a.x+7,a.y+24)
        q(a.x-15,a.y+30,a.x-19,a.y+8)
        let body=g.path!;paint(fur,1.9)
        save{
            g.addPath(body);g.clip()
            m(h.x+22,h.y);l(h.x-17,h.y)
            c(b.x-7,b.y-15,b.x+3,b.y+4,b.x-27,b.y+15)
            l(b.x-18,b.y+13);q(-8,b.y+23,a.x-6,a.y+20)
            l(-20,185);l(85,185);l(89,h.y);paint(pale,0)
            if coat == .ginger || masked {
                m(a.x+13,a.y+23);q(a.x+27,a.y+5,a.x+37,a.y+9)
                l(a.x+33,a.y+8);q(4,b.y-12,18,b.y-34)
                l(33,b.y-22);l(14,180);l(-25,176);paint(pale,0)
            }
            if tabby {
                for k in 0..<6{
                    let u=Double(k)/6,x=a.x-12+u*(b.x-a.x+12),y=a.y+(b.y-a.y)*u
                    mark(x,y-35,x+2,y-22,x-7,y,7,bars)
                    mark(x+3,y-32,x+7,y-20,x+4,y-13,2,bars)
                }
            }
            grain(body,-120,0)
        }
        limb(front:false,far:false);limb(front:true,far:false)
        let face=CatMotion.chase(coat:coat,phase:p.phase,bat:p.bat)
        save {
            g.translateBy(x:h.x,y:h.y)
            g.scaleBy(x:-0.94,y:0.94)
            g.translateBy(x:-face.head.x,y:-face.head.y)
            head(face)
        }
    }
    private func toy(_ index:Int){
        let palette=[(0xec806b,0xa33e38,0xffd1ab),(0x60b5a3,0x255f65,0xb6ebcc),
                     (0xf1b647,0xab6426,0xffe4a2),(0xa593d3,0x605080,0xe5caf5),
                     (0x649fc6,0x315278,0xbbe2ec),(0xd486a5,0x964862,0xffd7cf)]
        let colors=palette[index%palette.count],a=Self.rgb(colors.0),b=Self.rgb(colors.1),light=Self.rgb(colors.2)
        if index==6 {
            m(13,63);c(35,30,63,34,87,56);l(114,39);q(105,64,115,87);l(86,73)
            c(62,94,30,90,13,63);g.closePath()
            let fish=g.path!;paint(a,2.5);grain(fish)
            oval(32,59,4,4,Self.ink)
            stroke(47,44,59,60,47,83,2,b)
            for i in 0..<3{let x=60+Double(i)*8;stroke(x,53,x+8,61,x,72,2,light)}
            return
        }
        if index==7 {
            for i in 0..<10 {
                let angle=Double(i)*Double.pi/5-Double.pi/2
                let r:Double=i.isMultiple(of:2) ? 47:25
                let x=64+cos(angle)*r,y=65+sin(angle)*r
                if i==0{m(x,y)}else{l(x,y)}
            }
            g.closePath();let star=g.path!;paint(Self.yellow,2.6);grain(star)
            oval(57,61,2.4,3,Self.ink);oval(71,61,2.4,3,Self.ink);stroke(59,69,64,74,69,69,2)
            return
        }
        func thread(){
            m(87,90);c(83,114,124,119,119,90)
            c(115,70,88,109,56,111);c(24,113,29,98,6,112)
        }
        thread();paint(nil,5,b);thread();paint(nil,2.4,a)
        let ball=CGPath(ellipseIn:CGRect(x:13,y:9,width:92,height:92),transform:nil)
        g.addPath(ball);paint(a,2.7)
        save{
            g.addPath(ball);g.clip()
            for i in -6...6 {
                let k=Double(i)*8
                m(8,52+k);c(36,57+k,71,49+k,103,16+k);paint(nil,2.2,b)
                m(8,54+k);c(36,59+k,71,51+k,103,18+k);paint(nil,1.6,light)
            }
            for i in 0...6 {
                let x=Double(i)*7+5
                m(x,3);q(x+6,53,x+96,82);paint(nil,8,b)
                m(x,3);q(x+6,53,x+96,82);paint(nil,5.8,a)
                m(x,3);q(x+8,51,x+96,80);paint(nil,1.3,light)
            }
            for i in 0...5 {
                let x=Double(i)*8+27
                m(x,108);q(x-7,60,x+54,5);paint(nil,9,b)
                m(x,108);q(x-7,60,x+54,5);paint(nil,6.5,a)
                m(x,108);q(x-9,59,x+52,5);paint(nil,1.6,light)
            }
        }
        grain(ball);g.addPath(ball);paint(nil,2.4)
    }
}
