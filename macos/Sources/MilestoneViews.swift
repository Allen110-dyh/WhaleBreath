import SwiftUI

struct MilestoneCard: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host: LifeHost
    let items: [Milestone]
    let today: MilestoneDate
    @ViewState private var expanded=false

    static func visibleCount(_ total:Int,expanded:Bool)->Int {expanded ? total:min(3,total)}

    var body: some View {
        let rows=Milestone.ordered(items,on:today)
        let count=Self.visibleCount(rows.count,expanded:expanded)
        return VStack(alignment:.leading,spacing:10) {
            CardHeading(title:"倒数日",symbol:"calendar.badge.clock") {
                if rows.count>3 {
                    Button{expanded.toggle()}label:{
                        Text(L(expanded ? "收起":"展开其余 \(rows.count-3) 项"))
                            .frame(minWidth:90,minHeight:24).contentShape(Rectangle())
                    }
                        .buttonStyle(.link).accessibilityIdentifier("today.dates")
                }
                Button{host.modal = .milestone(nil)}label:{
                    Label(L(rows.isEmpty ? "添加重要日子":"添加"),systemImage:"plus")
                }.accessibilityIdentifier("milestone.add")
            }
            ForEach(Array(stride(from:0,to:count,by:3)),id:\.self){offset in
                CardRow(minimum:116,gap:10,slots:min(count,3)) {
                    ForEach(rows[offset..<min(offset+3,count)],id:\.item.id){row in
                            button(row.item,row.count)
                    }
                }
            }
        }.lifeCard(compact:true)
    }
    private func button(_ item:Milestone,_ count:Milestone.Count)->some View {
        let label=[item.title,count.text,item.label].joined(separator:"，")
        return Button{host.modal = .milestone(item)}label:{
            MilestoneRow(item:item,count:count)
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
            .accessibilityIdentifier("milestone.row."+item.id.uuidString)
    }
}

private struct MilestoneRow: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let item: Milestone
    let count: Milestone.Count

    var body: some View {
        ViewThatFits(in:.horizontal) {
            horizontal.frame(minWidth:228)
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:5) {
                    Image(systemName:item.icon).foregroundStyle(.tint)
                    Text(item.title).font(.system(size:13,weight:.semibold)).lineLimit(1)
                    if item.pinned {Image(systemName:"pin.fill").font(.caption2)}
                }
                counter
                Text(item.label).font(.system(size:12)).foregroundStyle(.secondary).lineLimit(1)
            }.frame(minWidth:0,maxWidth:.infinity,alignment:.leading)
        }
        .padding(.horizontal,10).padding(.vertical,7)
        .frame(maxWidth:.infinity,minHeight:54,maxHeight:.infinity,alignment:.leading)
        .background(Color.accentColor.opacity(0.075),in:RoundedRectangle(cornerRadius:11))
        .contentShape(Rectangle())
    }

    private var horizontal:some View {
        HStack(spacing: 8) {
            Image(systemName: item.icon)
                .font(.system(size: 16, weight: .medium)).frame(width: 30, height: 32)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(item.title).font(.headline).lineLimit(2)
                    if item.pinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary) }
                }
                Text(item.label).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 2)
            counter.fixedSize()
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder private var counter: some View {
        if count.amount == 0 {
            Text(count.text).font(.headline).foregroundStyle(.tint)
        } else {
            let prefix = (count.amount > 0 ? "还有" : "已过") + (item.target.day == nil ? "约" : "")
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(prefix).font(.caption).foregroundStyle(.secondary)
                Text(String(abs(count.amount))).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(count.unit).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct MilestoneEditor: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host: LifeHost
    let original: Milestone?
    @Environment(\.dismiss) private var dismiss
    @ViewState private var title: String
    @ViewState private var exactDate: Date
    @ViewState private var monthOnly: Bool
    @ViewState private var yearText: String
    @ViewState private var month: Int
    @ViewState private var yearly: Bool
    @ViewState private var pinned: Bool
    @ViewState private var error = ""
    @ViewState private var saving = false

    init(host: LifeHost, original: Milestone?) {
        self.host = host
        self.original = original
        let calendar = MilestoneDate.gregorian(in: host.engine.cal.timeZone)
        let target = original?.target ?? MilestoneDate(Date(), calendar: calendar)
        _title = ViewState(initialValue: original?.title ?? "")
        _exactDate = ViewState(initialValue: target.date(in: calendar) ?? Date())
        _monthOnly = ViewState(initialValue: target.day == nil)
        _yearText = ViewState(initialValue: String(target.year))
        _month = ViewState(initialValue: target.month)
        _yearly = ViewState(initialValue: original?.yearly ?? false)
        _pinned = ViewState(initialValue: original?.pinned ?? false)
    }

    private var calendar: Calendar { MilestoneDate.gregorian(in: host.engine.cal.timeZone) }
    private var target: MilestoneDate? {
        if !monthOnly { return MilestoneDate(exactDate, calendar: calendar) }
        guard let year = Int(yearText.trimmingCharacters(in: .whitespaces)), (1...9999).contains(year) else { return nil }
        return MilestoneDate(year: year, month: month, day: nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L(original == nil ? "添加倒数日" : "编辑倒数日")).font(.title2.bold())
            Form {
                TextField(L("名称"), text: $title, prompt: Text(L("例如：毕业、论文答辩、结婚纪念日")))
                    .accessibilityIdentifier("milestone.name")
                Picker(L("日期精度"), selection: $monthOnly) {
                    Text(L("具体日期")).tag(false)
                    Text(L("只记年月")).tag(true)
                }.pickerStyle(.segmented)
                if monthOnly {
                    HStack {
                        TextField(L("年份"), text: $yearText).frame(maxWidth: 105)
                        Picker(L("月份"), selection: $month) {
                            ForEach(1...12, id: \.self) { Text(L("\($0) 月")).tag($0) }
                        }.frame(maxWidth: 125)
                    }
                } else {
                    DatePicker(L("日期"), selection: $exactDate, displayedComponents: .date)
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, calendar.timeZone)
                }
                Toggle(L("每年重复"), isOn: $yearly)
                if yearly, target?.month == 2, target?.day == 29 {
                    Text(L("平年按 2 月 28 日纪念。")).font(.caption).foregroundStyle(.secondary)
                }
                Toggle(L("置顶到今日"), isOn: $pinned)
            }
            if let target, let count = Milestone(title: title, target: target, yearly: yearly)
                .count(on: MilestoneDate(Date(), calendar: calendar)) {
                Label(count.text, systemImage: "calendar.badge.clock").font(.callout).foregroundStyle(.secondary)
            }
            if !error.isEmpty { Text(L(error)).font(.callout).foregroundStyle(.red) }
            HStack {
                if original != nil {
                    Button(L("移除"), role: .destructive) { save(remove: true) }
                        .buttonStyle(WhaleCapsuleButtonStyle())
                        .accessibilityIdentifier("milestone.remove")
                }
                Spacer()
                Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("保存")) { save(remove: false) }
                    .buttonStyle(WhaleCapsuleButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || target == nil)
                    .accessibilityIdentifier("milestone.save")
            }
        }.padding(24).frame(width: 410).disabled(saving)
            .onChange(of: monthOnly) { _, onlyMonth in
                if onlyMonth {
                    let civil = MilestoneDate(exactDate, calendar: calendar)
                    yearText = String(civil.year)
                    month = civil.month
                } else if let year = Int(yearText) {
                    var civil = MilestoneDate(exactDate, calendar: calendar)
                    civil.year = year
                    civil.month = month
                    if civil.date(in: calendar) == nil { civil.day = 1 }
                    if let restored = civil.date(in: calendar) { exactDate = restored }
                }
            }
    }

    private func save(remove: Bool) {
        var draft: Milestone?
        if !remove {
            guard let target else { return }
            draft = Milestone(id: original?.id ?? UUID(), title: title, target: target, yearly: yearly, pinned: pinned)
        }
        guard !saving else { return }
        saving = true
        Task {
            do {
                try await host.commitMilestone(draft, replacing: original)
                saving = false
                dismiss()
            } catch {
                self.error = error.localizedDescription
                saving = false
            }
        }
    }
}
