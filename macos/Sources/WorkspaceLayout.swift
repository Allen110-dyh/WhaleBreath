import SwiftUI

/// All five appearances use the same measurements. Only the palette and scenery change.
enum WorkspaceLayout {
    static let sidebar: CGFloat = 170
    static let divider: CGFloat = 1
    static let drawer: CGFloat = 344
    static let dockedWidth: CGFloat = 1040
    static let maxContent: CGFloat = 1100
    static let margin: CGFloat = 24
    static let gap: CGFloat = 16
    static let inset: CGFloat = 18
    static let radius: CGFloat = 16
    static let compactInset: CGFloat = 12
    static let headingHeight: CGFloat = 28
    static let footerHeight: CGFloat = 30

    // Measure once outside the scroll view. A legacy scroller fits into
    // the trailing gutter without changing the width of any page.
    struct Column {
        let width: CGFloat
        let leading: CGFloat
        let drawerSpace: CGFloat

        init(window: CGFloat, drawerOpen: Bool) {
            drawerSpace = drawerOpen && window >= dockedWidth ? drawer : 0
            let available = max(0, window - sidebar - divider - drawerSpace)
            // A pair of cards must land on whole points even on a 1x display.
            width = 2 * floor(min(maxContent, max(0, available - 2 * margin)) / 2)
            leading = floor((available - width) / 2)
        }
    }
}

extension View {
    func workspaceColumn(_ column: WorkspaceLayout.Column) -> some View {
        frame(width: column.width, alignment: .leading)
            .padding(.leading, column.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Measure cards at their real column widths before choosing the row height.
/// Width, rather than the length of a task or a button label, controls stacking.
struct CardRow: Layout {
    var minimum: CGFloat = 300
    var rail: CGFloat?
    var gap: CGFloat = WorkspaceLayout.gap
    var slots: Int? = nil

    func columnWidths(total width: CGFloat, count:Int) -> [CGFloat] {
        // Keep the last, incomplete row of dates on the same grid.
        let columns=max(count,slots ?? count)
        guard count>0,columns>1 else{return []}
        let available=width-gap*CGFloat(columns-1)
        if let rail,count==2 {
            return available-rail >= minimum ? [available-rail,rail]:[]
        }
        let share=available/CGFloat(columns)
        return share >= minimum ? Array(repeating:share,count:count):[]
    }

    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? max(0,$0):nil } ?? WorkspaceLayout.maxContent
        return CGSize(width:width,height:arrange(width:width,subviews:subviews).height)
    }

    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        let frames=arrange(width:bounds.width,subviews:subviews).frames
        for (subview,frame) in zip(subviews,frames) {
            let point=CGPoint(x:bounds.minX+frame.minX,y:bounds.minY+frame.minY)
            subview.place(at:point,anchor:.topLeading,proposal:ProposedViewSize(frame.size))
        }
    }

    private func arrange(width:CGFloat,subviews:Subviews) -> (frames:[CGRect],height:CGFloat) {
        let columns=columnWidths(total:width,count:subviews.count)
        let sideBySide = !columns.isEmpty
        var frames:[CGRect]=[]
        var height:CGFloat=0
        for (index,subview) in subviews.enumerated() {
            let w=sideBySide ? columns[index]:width
            let h=ceil(subview.sizeThatFits(ProposedViewSize(width:w,height:nil)).height)
            let x=sideBySide && index>0 ? frames[index-1].maxX+gap:0
            let y=sideBySide || index==0 ? 0:height+gap
            frames.append(CGRect(x:x,y:y,width:w,height:h))
            height=max(height,y+h)
        }
        if sideBySide {
            for index in frames.indices {frames[index].size.height=height}
        }
        return (frames,height)
    }
}

/// A single native button across the entire row. Defer building optional
/// content until it is opened, including the advanced voice configuration.
struct InlineDetails<Detail:View>:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let title:String
    private let external:Binding<Bool>?
    @ViewState private var open=false
    @ViewBuilder private let detail:()->Detail

    init(_ title:String,isExpanded:Binding<Bool>?=nil,@ViewBuilder detail:@escaping ()->Detail) {
        self.title=title;external=isExpanded;self.detail=detail
    }
    var body:some View {
        let expanded=external ?? $open
        return VStack(alignment:.leading,spacing:6) {
            Button{expanded.wrappedValue.toggle()} label:{
                HStack(spacing:9){
                    Image(systemName:expanded.wrappedValue ? "chevron.down":"chevron.right")
                        .font(.system(size:11,weight:.semibold)).frame(width:13).foregroundStyle(.secondary)
                    Text(L(title)).font(.system(size:14,weight:.medium))
                    Spacer(minLength:0)
                }.frame(maxWidth:.infinity,minHeight:24).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityValue(expanded.wrappedValue ? "已展开":"已收起")
            if expanded.wrappedValue {detail()}
        }
    }
}

struct CardHeading<Trailing: View>: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let title: String
    let symbol: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing:8) {
            Image(systemName:symbol)
                .font(.system(size:15,weight:.medium)).foregroundStyle(.tint)
                .frame(width:20,height:20)
            Text(L(title)).font(.system(size:AppTypography.cardTitle,weight:.semibold)).accessibilityAddTraits(.isHeader)
            Spacer(minLength:8)
            trailing()
        }.frame(minHeight:WorkspaceLayout.headingHeight)
    }
}
