import Foundation

enum CatVisibility:String,CaseIterable,Codable {
    case desktop="桌面常驻",breaks="仅休息时",hidden="隐藏"
}
enum CatCoat:String,Codable,CaseIterable {
    case ginger="橘白",tabby="狸花",black="玄猫",tuxedo="奶牛",rust="橘狸"
    var name:String {
        switch self {
        case .ginger:return "糯米"
        case .tabby:return "松针"
        case .black:return "墨玉"
        case .tuxedo:return "跳豆"
        case .rust:return "栗子"
        }
    }
    var character:String {
        switch self {
        case .ginger:return "温柔黏人"
        case .tabby:return "机灵好奇"
        case .black:return "优雅矜贵"
        case .tuxedo:return "调皮活泼"
        case .rust:return "慵懒贪吃"
        }
    }
    var manner:String {
        switch self {
        case .ginger:return "手靠近时会凑过来。顺着头顶摸，它会眯起眼睛蹭你。"
        case .tabby:return "爱歪头观察，耳朵会追着动静转。吃鱼前还要先闻两下。"
        case .black:return "坐得笔直，尾尖轻摆。击掌时慢慢抬爪，停一会儿再收回。"
        case .tuxedo:return "喜欢追球，伏低身体才扑出去。伸手击掌，它会连拍两下。"
        case .rust:return "平时半眯着眼，抬爪也懒洋洋的。看到鱼却醒得最快。"
        }
    }
    var label:String {name+" · "+character}
    var ballBeat:Double {
        switch self {
        case .ginger:return 0.84
        case .tabby:return 0.72
        case .black:return 1.23
        case .tuxedo:return 0.54
        case .rust:return 1.48
        }
    }
}
struct CatPreferences:Codable,Equatable {
    var visibility=CatVisibility.desktop
    var coat=CatCoat.ginger
    var scale=1.0
    var x:Double?
    var y:Double?
    private var sleeping:[CatCoat]=[]
    var asleep:Bool {
        get{sleeping.contains(coat)}
        set{
            if newValue && !asleep {sleeping.append(coat)}
            else if !newValue {sleeping.removeAll{$0==coat}}
        }
    }
    var showTools=false
    var sounds:Bool?
    var volume:Double?
    var soundLevel:Double {max(0,min(1,volume ?? 0.32))}
    init(visibility:CatVisibility = .desktop,coat:CatCoat = .ginger,scale:Double=1,
         x:Double?=nil,y:Double?=nil,asleep:Bool=false,showTools:Bool=false){
        self.visibility=visibility;self.coat=coat;self.scale=scale
        self.x=x;self.y=y;self.showTools=showTools;self.asleep=asleep
    }
    func visible(blocked:Bool,resting:Bool)->Bool {
        !blocked && (visibility == .desktop || (visibility == .breaks && resting))
    }
}

/// Ambient gestures use their own clock. They never start a sound or mutate a
/// cat's explicit sleep state, and new pointer input always takes priority.
enum ContextCatCue {
    case none,settle,curious,stretch,reach,celebrate,night,nap
    var restLid:Double {
        switch self {
        case .night:return 0.61
        case .nap:return 1
        case .settle:return 0.46
        default:return 0
        }
    }
}

enum CatAction:String,CaseIterable {
    case meow="叫一声"
    case idle="陪伴",stroke="摸摸头",treat="喂小鱼",paw="击掌",yarn="玩毛线球",breathe="一起呼吸",sleep="打盹"
    static let tools:[Self]=[.stroke,.treat,.paw,.yarn,.breathe,.sleep]
    var duration:Double {
        switch self {
        case .idle,.sleep:return .infinity
        case .meow:return 1.85
        case .stroke:return 2.7
        case .treat:return 5.0
        case .paw:return 2.8
        case .yarn:return 5.2
        case .breathe:return 30
        }
    }
    var symbol:String {
        switch self {
        case .idle:return "sun.max"
        case .meow:return "speaker.wave.2"
        case .stroke:return "hand.raised"
        case .treat:return "fish"
        case .paw:return "pawprint"
        case .yarn:return "circle.hexagongrid"
        case .breathe:return "wind"
        case .sleep:return "moon"
        }
    }
}

/// A motion clock in seconds, independent of the current display refresh rate.
/// Joint targets are filtered so that interrupting a gesture never teleports a limb.
struct CatMotion {
    static let canvas=CGSize(width:224,height:230)
    var coat:CatCoat = .ginger
    private(set) var action=CatAction.idle
    private(set) var elapsed=0.0
    private(set) var clock=0.0
    private(set) var look=CGPoint.zero
    private(set) var headOffset=CGPoint.zero
    private(set) var tilt=0.0
    private(set) var closed=0.0
    private(set) var chew=0.0
    private(set) var jaw=0.0
    private(set) var tongue=0.0
    private var jawVelocity=0.0
    private var pawVelocity=CGPoint.zero
    private var headVelocity=CGPoint.zero
    private var rubbingSince=0.0
    private var audioPosition:Double?
    private(set) var stretch=0.0
    private(set) var tail=0.0
    private(set) var trailingRotation=0.0
    private(set) var paw=CGPoint.zero
    private(set) var pad=0.0
    private(set) var sleep=0.0
    private(set) var fold=0.0
    private var foldVelocity=0.0
    private(set) var ears=0.0
    private(set) var toolAlpha=0.0
    private(set) var lastAction=CatAction.idle
    private(set) var oldElapsed=0.0
    private(set) var transition=1.0
    private(set) var rubDirection=0.0
    private var lastRub = -10.0
    private(set) var cue=ContextCatCue.none
    private var cueBegan=0.0
    var animatingCue:Bool {cue != .none && clock-cueBegan<3}
    @discardableResult mutating func suggest(_ value:ContextCatCue)->Bool {
        guard action == .idle,value != cue else{return false}
        cue=value;cueBegan=clock
        return true
    }
    mutating func switchTo(_ next:CatCoat) {
        // Preserve joint positions and velocities when changing appearance.
        // The new personality eases into the current pose on subsequent frames.
        coat=next
        perform(.idle)
    }
    func restingFrame(blink:Double=0)->Self {
        var frame=self
        // A blink sampled during the handoff must not become the idle face.
        let calm=max(cue.restLid,coat == .rust ? 0.32:coat == .black ? 0.16:0.09)
        frame.closed=action == .sleep ? 1:calm+(1-calm)*blink
        frame.jaw=0;frame.tongue=0
        return frame
    }
    mutating func resumePose(rotation:Double,blink:Double,faceOffset:Double,bodyScale:Double=1) {
        trailingRotation=max(-0.14,min(0.14,rotation))
        closed=max(closed,min(1,blink))
        headOffset.y+=max(-2,min(2,faceOffset))
        stretch+=max(-1,min(2,(bodyScale-1)*80))
    }
    // Use the same face as the resting pet. Movement of the whiskers, eyelids
    // and ears is evaluated at the exact instant the body is drawn.
    static func chase(coat:CatCoat,phase:Double,bat:Bool)->Self {
        var p=Self()
        p.coat=coat
        let pose=Pounce(phase:phase,bat:bat)
        let t=phase*2*Double.pi
        let pulse=sin(t)*pose.arc
        p.clock=phase*2*Double.pi/1.3
        p.closed=coat == .rust ? 0.29:coat == .black ? 0.16:0.09
        p.look=CGPoint(x:-0.85,y:0.66-0.44*pose.lift)
        if bat {
            p.tilt = -0.12*pose.arc-0.16*pulse
            p.ears=0.22*pose.raise
            p.closed+=0.60*pose.blink
            p.look.y-=0.45*pose.window(0.50,0.70,0.98)
        }else{
            p.tilt = -0.15*pulse
            p.ears=0.38*pose.lift
            p.closed+=0.12*pose.arc
        }
        return p
    }
    var head:CGPoint {CGPoint(x:82+headOffset.x-26*fold,y:57+headOffset.y+83*fold)}
    var wrist:CGPoint {CGPoint(x:85+paw.x-17*fold,y:175+paw.y)}
    var breathPhase:Double {elapsed.truncatingRemainder(dividingBy:10)}
    var prompt:String {
        switch action {
        case .breathe:
            let count=Int(elapsed/10)+1
            return (breathPhase<4 ? "吸气":"呼气")+"  ·  \(min(count,3)) / 3"
        case .sleep:return "轻触唤醒"
        case .idle:return "摸头 · 拖动身体"
        default:return action.rawValue
        }
    }
    static func ease(_ x:Double)->Double {
        let v=min(1,max(0,x));return v*v*v*(v*(v*6-15)+10)
    }
    func blended(with other:Self,amount:Double)->Self {
        var p=self
        let t=Self.ease(amount),mix={ (a:Double,b:Double) in a+(b-a)*t }
        p.look=CGPoint(x:mix(look.x,other.look.x),y:mix(look.y,other.look.y))
        p.headOffset=CGPoint(x:mix(headOffset.x,other.headOffset.x),y:mix(headOffset.y,other.headOffset.y))
        p.paw=CGPoint(x:mix(paw.x,other.paw.x),y:mix(paw.y,other.paw.y))
        p.tilt=mix(tilt,other.tilt);p.closed=mix(closed,other.closed)
        p.chew=mix(chew,other.chew);p.jaw=mix(jaw,other.jaw);p.tongue=mix(tongue,other.tongue)
        p.stretch=mix(stretch,other.stretch);p.tail=mix(tail,other.tail)
        p.trailingRotation=mix(trailingRotation,other.trailingRotation)
        p.pad=mix(pad,other.pad);p.sleep=mix(sleep,other.sleep);p.fold=mix(fold,other.fold)
        p.ears=mix(ears,other.ears);p.toolAlpha=mix(toolAlpha,other.toolAlpha)
        return p
    }
    static func ball(_ t:Double,coat:CatCoat)->CGPoint {
        let segment=coat.ballBeat
        let u=(t/segment).truncatingRemainder(dividingBy:1)
        let bounce=Int(t/segment)
        let x=bounce.isMultiple(of:2) ? 14+28*u:42-28*u
        let height=coat == .tuxedo ? 39.0:coat == .rust ? 7:coat == .black ? 15:25
        let rise=4*u*(1-u)*max(1,height-Double(bounce)*3.4)
        return CGPoint(x:x,y:174-rise)
    }
    mutating func perform(_ next:CatAction){
        cue = .none
        if action==next && next == .stroke {lastRub=clock;return}
        if action==next && next == .meow && elapsed<1.5 {return}
        if action==next && (next == .idle || next == .sleep) {return}
        lastAction=action;oldElapsed=elapsed;transition=0
        action=next;elapsed=0
        if next == .stroke {rubbingSince=clock;lastRub=clock}
    }
    mutating func rub(_ delta:Double) {
        rubDirection=max(-1,min(1,delta*0.24))
        if clock-lastRub>0.20 || action != .stroke {perform(.stroke);lastRub=clock}
    }
    private static func smooth(_ a:Double,_ b:Double,_ f:Double)->Double {a+(b-a)*f}
    mutating func advance(_ seconds:Double,target:CGPoint?=nil,tools:Bool=false,reduced:Bool=false,callPosition:Double?=nil) {
        guard seconds.isFinite,seconds>0 else{return}
        audioPosition=callPosition
        // Stable motion under short frame drops, with bounded catch-up after sleep.
        let dt=min(seconds,0.16)
        let steps=max(1,Int(ceil(dt*90)))
        for _ in 0..<steps {step(dt/Double(steps),target:target,tools:tools,reduced:reduced)}
    }
    private mutating func step(_ dt:Double,target:CGPoint?,tools:Bool,reduced:Bool) {
        elapsed+=dt;clock+=dt;oldElapsed+=dt;transition=min(1,transition+dt*4)
        if (action == .stroke ? clock-lastRub:elapsed)>=action.duration {perform(.idle)}
        let t=action == .stroke ? clock-rubbingSince:elapsed
        let k=1-exp(-dt*12),slow=1-exp(-dt*7.5),s=Self.smooth
        let end=Self.ease((action.duration-(action == .stroke ? clock-lastRub:t))/0.62)
        let motion=reduced ? 0.23:1.0
        let sleepy=action == .sleep,pet=action == .stroke,breathing=action == .breathe
        var eyes=0.0,meal=0.0,lift=0.0,wave=0.0,crouch=0.0
        var hand=CGPoint.zero
        var gaze=target ?? CGPoint(x:-0.25+sin(0.58*clock)*0.25,y:0.08)
        var twist=0.0,nod=0.0,side=0.0
        let blink=clock.truncatingRemainder(dividingBy:8.6)
        let blinkTime=min(abs(blink-2.72),abs(blink-7.25))
        let slowBlink=Self.ease(1-blinkTime/0.25)
        var voice=0.0,lick=0.0
        let cycle=breathPhase
        var inhale=0.5-0.5*cos(clock*(sleepy ? 1.52:2.09))
        if breathing {inhale=cycle<4 ? Self.ease(cycle/4):1-Self.ease((cycle-4)/6)}
        switch action {
        case .idle:break
        case .meow:
            let time=audioPosition ?? t
            voice=CatEnvelope.all[coat.soundName]?.level(at:time) ?? Self.ease(time/0.18)*Self.ease((0.9-time)/0.38)
            nod = -3.7*voice
            twist = -0.07*sin(t*2.5)*end
            eyes=0.23*voice
            gaze=CGPoint(x:0,y:-0.2)
        case .sleep:
            eyes=1;crouch=1;twist = -0.13;nod=2;gaze = .zero
        case .stroke:
            eyes=max(eyes,end)
            twist=(0.17*sin(3.2*t)+rubDirection*0.13)*end
            side=(3*sin(3.2*t)+rubDirection*3)*end;nod=(-5+1.8*cos(4*t))*end;gaze = .zero
        case .treat:
            let bite=Self.ease((t-0.43)/1.05)*(1-Self.ease((t-3.43)/1.05))
            meal=(0.5-0.5*cos(13*t))*bite
            lick=pow(max(0,sin((t-3.92)*7)),2)*Self.ease((t-3.94)/0.14)*end
            crouch=0.96*bite;nod=(3+3*cos(t*5))*bite;side = -3*bite
            eyes=max(eyes,0.78*bite);twist = -0.17*bite;gaze=CGPoint(x:-0.35,y:1)
        case .paw:
            lift=Self.ease(t/0.58)*(1-Self.ease((t-1.77)/0.65))
            hand=CGPoint(x:-46-2*sin(5*t),y:-76+3*cos(6*t))
            twist = -0.12*lift;wave=lift;gaze=CGPoint(x:-0.9,y:0.55)
        case .yarn:
            let ball=Self.ball(t,coat:coat)
            let hit=exp(-pow((ball.x-42)/11,2))*end
            gaze=CGPoint(x:(ball.x-64)/40,y:0.9)
            crouch=0.23*end;lift=hit;hand=CGPoint(x:-30,y:-8-0.92*(174-ball.y))
            side = -5*hit;twist = -0.11*end;nod=2+4*hit
        case .breathe:
            gaze = .zero;eyes=max(eyes,0.96*end);nod=1-3*inhale
        }
        // These are separate physical gestures. All five still follow the same
        // breathing guide and use the same continuous transitions between poses.
        var tailSwing=sin(clock*1.61)*9+sin(clock*2.93+0.8)*3
        var twitch=0.16*pow(max(0,cos(clock*1.47)),24)
        if !sleepy && !breathing {
            func arc(_ a:Double,_ b:Double,_ c:Double,_ d:Double)->Double {
                Self.ease((t-a)/(b-a))*(1-Self.ease((t-c)/(d-c)))
            }
            let rest=action == .idle
            let facing=max(-1,min(1,gaze.x))
            switch coat {
            case .ginger:
                if rest,let target {
                    let close=Self.ease(1.2-hypot(target.x,target.y)*0.63)
                    side=7*facing*close;nod = -4*close;twist=0.14*facing*close
                    eyes=max(eyes,close*(0.48+0.46*cos(2.8*clock)))
                }
                if pet {
                    let lean=sin(t*3.25)
                    side=(lean*6+rubDirection*4)*end;twist=(lean*0.25+rubDirection*0.11)*end
                    nod=(-6+2.8*cos(t*5))*end
                }
                if action == .paw {
                    lift=arc(0.46,1.17,1.65,2.51)
                    hand=CGPoint(x:-37,y:-56)
                    side = -6*arc(0,0.35,1.68,2.4)
                    twist = -0.17*arc(0,0.62,1.55,2.4)
                    eyes=max(eyes,arc(0.2,0.48,0.64,1))
                    wave=lift
                }
            case .tabby:
                twitch=0.25*pow(max(0,cos(2.3*clock)),12)+0.06*facing
                if rest {
                    let attention=target==nil ? pow(max(0,sin(clock*0.97)),4):1
                    twist=attention*(0.17*sin(2.1*clock)+facing*0.08);nod = -2*attention
                    if target==nil {gaze=CGPoint(x:0.75*sin(clock*1.08),y:-0.42)}
                }
                if action == .paw {
                    twist=0.25*arc(0.02,0.38,0.65,1.12)
                    lift=arc(0.52,0.94,1.56,2.27);wave=lift
                    hand=CGPoint(x:-40,y:-71+sin(t*7)*6)
                }
                if action == .treat {
                    let sniff=arc(0.15,0.55,1.46,1.96)
                    crouch=0.51*sniff+0.96*arc(1.40,1.93,3.55,4.68)
                    nod+=sniff*(5+4*cos(12*t));twist+=0.08*sniff
                    meal*=Self.ease((t-1.8)/0.2);eyes*=Self.ease((t-1.83)/0.26)
                }
                if action == .yarn {
                    let v=Self.ball(t,coat:coat)
                    twist=(v.x-28)*0.014;side=(v.x-28)*0.33;crouch+=0.09*lift
                }
            case .black:
                tailSwing=4.8*sin(clock*0.92)+1.5*sin(clock*1.84)
                twitch*=0.35
                if rest || action == .paw {nod = -4;side=0;twist=0.075}
                if rest {eyes=max(eyes,pow(max(0,sin(clock*0.86)),34));gaze.y-=0.13}
                if pet {twist=0.11*end;side = -2.5*end;nod = -5*end;eyes=0.91*end}
                if action == .paw {
                    lift=arc(0.14,1.06,1.87,2.77);wave=lift
                    hand=CGPoint(x:-33-8*lift,y:-68)
                    twist-=lift*0.13
                }
                if action == .treat {crouch=0.95*arc(0.74,1.91,3.07,4.8);meal*=0.48;nod*=0.6}
                if action == .yarn {crouch*=0.54;twist*=0.38;side*=0.5}
            case .tuxedo:
                tailSwing=8*sin(clock*2.9)+4*sin(clock*4.9)
                if rest {twist=0.08*sin(clock*1.6);nod=2*sin(clock*2.1)}
                if pet {twist=0.23*end*sin(t*6.8);nod+=end*sin(10*t)*2.4}
                if action == .paw {
                    lift=arc(0.03,0.35,0.58,1.02)+arc(1.10,1.43,1.88,2.4)
                    hand=CGPoint(x:-47-4*cos(8*t),y:-70-5*sin(6*t));wave=lift
                    side = -5*lift;nod = -4*lift;twist=0.12*sin(6*t)
                }
                if action == .yarn {
                    let windup=1-lift
                    crouch=(0.14+0.28*windup)*end;side = -9*lift;hand.x = -33
                    tailSwing+=4*sin(t*10)
                }
            case .rust:
                tailSwing=4*sin(clock*1.04)
                if rest {
                    eyes=max(eyes,0.28+0.46*pow(max(0,sin(clock*0.84)),4))
                    crouch=0.105+0.05*sin(clock*0.8);twist=0.08
                }
                if pet {crouch=0.5*arc(0.25,1.45,1.94,2.7);twist=0.08}
                if action == .treat {
                    crouch=0.98*arc(0.12,1.15,3.59,4.46)
                    nod+=2.0*sin(9*t)*crouch;meal=max(0,sin(t*15))*crouch
                    eyes=max(0,0.85*crouch-0.34*sin(4*t))
                }
                if action == .paw {
                    lift=arc(0.42,1.24,1.63,2.7);wave=lift
                    hand=CGPoint(x:-35,y:-38);crouch=0.12;eyes=max(eyes,0.32)
                }
                if action == .yarn {eyes=max(eyes,0.23);crouch=0.58*end;hand.x = -23}
            }
        }
        if action == .idle,cue != .none,!reduced {
            let age=clock-cueBegan
            let amount=Self.ease(age/0.72)
            let pulse=amount*Self.ease((2.6-age)/0.9)
            let accent=coat == .black ? 0.68:coat == .tuxedo ? 1.1:coat == .rust ? 0.8:1
            eyes=max(eyes,cue.restLid*amount)
            switch cue {
            case .none:break
            case .nap,.night,.settle:
                let lowered=cue == .nap ? 1:cue == .night ? 0.53:0.35
                crouch=max(crouch,amount*lowered)
                tailSwing*=1-amount*0.78
                gaze = .zero;twist = -0.1*amount
                if cue == .night {
                    voice=0.68*pulse
                    nod = -3.4*pulse
                    eyes=max(eyes,pulse)
                }
            case .curious:
                gaze=CGPoint(x:-0.55,y:-0.35)
                twist=(coat == .tabby ? 0.25:0.14)*amount
                nod = -3.2*pulse;twitch+=0.26*pulse
            case .stretch:
                let stretch=pulse*accent
                hand=CGPoint(x:-35,y:-5);lift=stretch
                nod = -5*stretch;side = -8*stretch
                crouch=0.31*stretch;tailSwing-=11*stretch;eyes=max(eyes,0.73*pulse)
            case .reach:
                hand=CGPoint(x:-31,y:-38)
                lift=accent*pulse;wave=lift;side = -6*lift;twist=0.15*lift
            case .celebrate:
                let nuzzle=sin(age*(coat == .tuxedo ? 5.2:3.8))*accent*pulse
                side=6*nuzzle;twist=0.17*nuzzle;nod = -4*accent*pulse
                eyes=max(eyes,0.99*pulse);tailSwing+=7*nuzzle;wave=0.6*pulse
            }
        }
        let gazeLimit:Double=action == .idle && reduced ? 0:1
        let calm=coat == .black ? 0.15:0.085
        eyes=min(1,max(calm,eyes,slowBlink))
        let jawTarget=min(1,voice+0.53*meal+0.31*lick)
        jawVelocity+=(880*(jawTarget-jaw)-47*jawVelocity)*dt
        jaw=max(0,min(1,jaw+jawVelocity*dt))
        tongue=s(tongue,lick,1-exp(-dt*24))
        look.x=s(look.x,max(-1,min(1,gaze.x))*gazeLimit,k)
        look.y=s(look.y,max(-1,min(1,gaze.y))*gazeLimit,k)
        sleep=s(sleep,sleepy ? 1:0,slow)
        let spring=sleepy ? 7.8:11.0
        foldVelocity+=(spring*spring*(crouch-fold)-2*spring*foldVelocity)*dt
        fold=max(0,min(1,fold+foldVelocity*dt))
        stretch=s(stretch,inhale*(breathing ? 5.8:1.5)*motion,k)
        let lean=lift*end
        let targetX=(side+look.x*2.9-2.1*lean)*motion
        let targetY=nod+look.y*1.85*motion-stretch+lean*1.2
        headVelocity.x+=(224*(targetX-headOffset.x)-26*headVelocity.x)*dt
        headVelocity.y+=(224*(targetY-headOffset.y)-26*headVelocity.y)*dt
        headOffset.x+=headVelocity.x*dt
        headOffset.y+=headVelocity.y*dt
        tilt=s(tilt,(0.77*twist+look.x*0.038)*motion,slow)
        closed=s(closed,eyes,1-exp(-dt*23));chew=s(chew,meal,1-exp(-dt*18));pad=s(pad,wave,k)
        let freq=action == .yarn ? 27.0:coat == .tuxedo ? 21:16
        let arc=sin(lift*Double.pi)
        let px=hand.x*lift-arc*5.8,py=hand.y*lift+arc*2.5
        pawVelocity.x+=(freq*freq*(px-paw.x)-1.82*freq*pawVelocity.x)*dt
        pawVelocity.y+=(freq*freq*(py-paw.y)-1.85*freq*pawVelocity.y)*dt
        paw.x+=pawVelocity.x*dt;paw.y+=pawVelocity.y*dt
        tail=s(tail,(tailSwing*(sleepy ? 0.1:1)+(pet ? 4*sin(4*t)*end:0))*motion,slow)
        trailingRotation*=exp(-dt*8)
        ears=s(ears,((pet ? 0.07*sin(8*t):0)+twitch)*motion,k)
        rubDirection*=exp(-dt*3)
        toolAlpha=s(toolAlpha,tools ? 1:0,k)
    }
}


/// Pose coordinates in points, relative to the moving root. All stride
/// phases begin and end at the same four-paw support pose.
struct Pounce:Equatable {
    static let distance=184.0
    static let contact=0.50
    let phase:Double,bat:Bool
    init(phase:Double,bat:Bool){self.phase=max(0,min(1,phase));self.bat=bat}
    static func smooth(_ x:Double)->Double{
        let t=min(1,max(0,x))
        return t*t*t*(10+t*(6*t-15))
    }
    func window(_ a:Double,_ peak:Double,_ end:Double)->Double{
        if phase<peak{return Self.smooth((phase-a)/(peak-a))}
        return 1-Self.smooth((phase-peak)/(end-peak))
    }
    var arc:Double {pow(sin(.pi*phase),2)}
    var reach:Double {bat ? window(0.28,Self.contact,0.84):0}
    var raise:Double {bat ? window(0.08,0.32,0.55)+0.36*window(0.55,0.68,0.93):0}
    var blink:Double {bat ? window(0.62,0.70,0.8):0}
    var lift:Double {bat ? 0:window(0.12,0.49,0.89)}
    var shoulder:CGPoint {
        let pitch=sin(2*Double.pi*phase)*arc
        return CGPoint(x:26+7*lift+7*reach,y:122-33*lift-9*pitch+7*reach-6*raise)
    }
    var hip:CGPoint {
        let back=bat ? 0:window(0.16,0.56,0.94)
        return CGPoint(x:-33-9*lift,y:120-38*back+sin(2*Double.pi*phase)*arc*5)
    }
    var face:CGPoint{
        CGPoint(x:shoulder.x+18+5*lift,y:shoulder.y-34+13*lift+6*reach)
    }
    // During stance subtract precisely the distance travelled by the root.
    // The next footprint is acquired during the swing, with zero end velocity.
    func foot(front:Bool,far:Bool)->CGPoint{
        let anchor:Double=front ? (far ? 44:27):(far ? -40:-23)
        let ground=far ? 169.0:175.0
        if bat {
            if front && !far{return CGPoint(x:anchor+54*reach-8*raise,y:ground-34*raise-12*reach)}
            return CGPoint(x:anchor,y:ground)
        }
        let start:Double=front ? (far ? 0.04:0.09):(far ? 0.18:0.13)
        let end:Double=front ? (far ? 0.82:0.87):(far ? 0.94:0.9)
        let u=max(0,min(1,(phase-start)/(end-start)))
        let swing=pow(sin(Double.pi*u),2)
        let travel=Self.distance*(Self.smooth(u)-phase)
        let curl=(front ? 1.0:-1.0)*sin(2*Double.pi*u)*swing
        return CGPoint(x:anchor+travel+7*curl,y:ground-39*swing-12*curl)
    }
}
