import AppKit
import SwiftUI

/// The Mac UI is the visual reference. Windows consumes these point/DIP values.
enum AppTypography {
    static let body:CGFloat=13
    static let control:CGFloat=12
    static let sidebar:CGFloat=13
    static let brand:CGFloat=17
    static let pageTitle:CGFloat=21
    static let cardTitle:CGFloat=16
    static let heroTitle:CGFloat=36
    static let taskTitle:CGFloat=14
    static let caption:CGFloat=11
    static let secondary:CGFloat=12
    static let themeLabel:CGFloat=13

    static let exported:[String:Double]=[
        "body":Double(body),"bodyLine":18,"control":Double(control),"controlLine":16,"sidebar":Double(sidebar),
        "brand":Double(brand),"pageTitle":Double(pageTitle),"pageLine":27,"cardTitle":Double(cardTitle),"cardLine":22,
        "heroTitle":Double(heroTitle),"heroLine":44,"taskTitle":Double(taskTitle),"taskLine":20,
        "caption":Double(caption),"captionLine":15,"secondary":Double(secondary),"secondaryLine":17,
        "themeLabel":Double(themeLabel),"chat":13,"chatLine":20,
        "controlHeight":27,"fieldHeight":26,"rowHeight":34,"sidebarRow":38
    ]
}
