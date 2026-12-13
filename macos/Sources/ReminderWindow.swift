import Foundation
import CoreGraphics

/// Save relative distances inside the usable screen area so a monitor change stays on screen.
struct PanelPlacement: Codable, Equatable {
    var x: Double, y: Double, width: Double, height: Double
    var display: String?

    init(frame: CGRect, within area: CGRect, display: String? = nil) {
        self.display=display
        width=frame.width; height=frame.height
        x=max(0,min(1,(frame.minX-area.minX)/max(1,area.width-frame.width)))
        y=max(0,min(1,(frame.minY-area.minY)/max(1,area.height-frame.height)))
    }
    func frame(in area: CGRect,minimumHeight:Double=172) -> CGRect {
        let w=min(area.width,max(300,min(width,760)))
        let h=min(area.height,max(minimumHeight,min(height,600)))
        return CGRect(x:area.minX+max(0,min(1,x))*(area.width-w),
                      y:area.minY+max(0,min(1,y))*(area.height-h),width:w,height:h)
    }
}

struct ReminderVisibility {
    private(set) var tucked: String?
    mutating func tuck(_ token: String?) { tucked=token }
    mutating func restore() { tucked=nil }
    func hides(_ token: String?) -> Bool { token != nil && token == tucked }

    static func token(type: String, stage: Int, origin: Double?, alarm: String?, notices: [String]) -> String? {
        switch type {
        case "due": return "due/\(origin ?? 0)/\(stage)/\(alarm ?? "")"
        case "notice": return "notice/"+(alarm ?? "")+"/"+notices.sorted().joined(separator:",")
        case "videoRest","videoReturn": return "\(type)/\(origin ?? 0)/\(alarm ?? "")"
        default: return nil      // A formal rest or return can never be suppressed by a compact window.
        }
    }
}
