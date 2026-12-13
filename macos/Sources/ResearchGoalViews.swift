import SwiftUI

struct ResearchGoalTimeline:View {
    @ObservedObject private var localization=AppLanguageState.shared
    let rows:[ResearchGoalLine]
    var compact=false
    var body:some View {
        if !rows.isEmpty {
            VStack(alignment:.leading,spacing:0) {
                if !compact {
                    HStack {
                        Label(L("研究目标"),systemImage:"target").font(.headline)
                        Text(L("\(rows.count) 项")).font(.callout).foregroundStyle(.secondary)
                        Spacer()
                    }.padding(.bottom,5)
                }
                ForEach(Array(rows.enumerated()),id:\.element.id){index,row in
                    if index>0 {Divider().padding(.leading,33)}
                    HStack(alignment:.top,spacing:10) {
                        Text(String(index+1)).font(.system(size:13,weight:.semibold).monospacedDigit())
                            .frame(minWidth:23,minHeight:23)
                            .background(Color.accentColor.opacity(0.14),in:Capsule())
                        if row.timing.isEmpty {detail(row)}
                        else {
                            ViewThatFits(in:.horizontal) {
                                HStack(alignment:.firstTextBaseline,spacing:12) {
                                    timing(row).frame(width:177,alignment:.leading)
                                    detail(row).frame(minWidth:176,alignment:.leading)
                                }
                                VStack(alignment:.leading,spacing:4){timing(row);detail(row)}
                            }
                        }
                    }
                    .fixedSize(horizontal:false,vertical:true)
                    .padding(.vertical,8)
                    .accessibilityElement(children:.combine)
                    .accessibilityIdentifier("research.goal.\(index)")
                }
            }
        }
    }
    private func timing(_ row:ResearchGoalLine)->some View {
        Text(row.timing).font(.system(size:14,weight:.semibold).monospacedDigit())
            .foregroundStyle(.primary).lineSpacing(2).textSelection(.enabled)
    }
    private func detail(_ row:ResearchGoalLine)->some View {
        Text(row.body).font(.system(size:15)).lineSpacing(3).textSelection(.enabled)
            .frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct ResearchGoalEditor:View {
    @ObservedObject private var localization=AppLanguageState.shared
    @Binding var draft:ResearchGoalDraft
    @FocusState private var focus:UUID?
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Label(L("研究目标"),systemImage:"target").font(.headline)
                Spacer()
                Button {
                    let row=ResearchGoalDraft.Row(text:"")
                    draft.rows.append(row)
                    focus=row.id
                } label:{Label(L("添加目标"),systemImage:"plus")}.buttonStyle(.link)
            }
            Text(L("每行一项，保存时按时间或阶段排序。也可以不写日期。"))
                .font(.callout).foregroundStyle(.secondary)
            ForEach($draft.rows){$row in
                let rowID=row.id
                HStack(alignment:.firstTextBaseline,spacing:8) {
                    TextField(L("例如 3 月 20 日前完成初稿"),text:$row.text,axis:.vertical)
                        .labelsHidden().textFieldStyle(.roundedBorder).lineLimit(1...6)
                        .focused($focus,equals:row.id)
                        .accessibilityLabel(L("目标时间和内容"))
                    Button {
                        draft.rows.removeAll{$0.id==rowID}
                    } label:{Image(systemName:"minus.circle")}
                    .buttonStyle(.borderless).accessibilityLabel(L("移除这项目标")).help(L("移除这项目标"))
                }
            }
        }.padding(.vertical,4)
    }
}
