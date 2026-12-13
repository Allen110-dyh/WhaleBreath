import Foundation

/// A read-only projection of the original project text. Dates are sorting keys
/// only, never calendar events, fabricated deadlines or updates to the archive.
struct ResearchGoalLine:Identifiable,Equatable {
    let id:Int
    let raw:String
    let timing:String
    let body:String
    private let order:Order
    private enum Order:Equatable {
        case date(year:Int?,month:Int,day:Int,minutes:Int)
        case stage(Int),followUp,unscheduled
    }

    var hasDate:Bool {if case .date=order {return true};return false}

    private static let number = #"[0-9一二三四五六七八九十两〇零]"#
    private static let stamp = #"(?:([0-9〇零一二三四五六七八九]{4})\s*(?:年|[./-])\s*)?(\#(number){1,3})\s*(?:月份?(?:\s*(\#(number){1,3})\s*[日号])?|[./-](\d{1,2})(?![\d./-]))(初|中旬|上旬|下旬|底|末)?(?:\s*(上午|下午|中午|晚上|早上|凌晨)?\s*(\d{1,2})[:：](\d{2}))?(?:之前|以前|前|为止|截止)?"#
    private static let stage = #"(?:第?\#(number){1,3}(?:个)?阶段|阶段\#(number){1,3}|第\#(number){1,3}步)"#
    private static let follow = #"(?:后续|随后|接下来|之后|然后|最后再|下一步|(?:[\p{Han}A-Za-z0-9]{0,10}?)(?:完成|结束|通过|收尾|定稿|提交|验收|汇报|答辩|发表|送审|确认|录用|获批)(?:之|以)?后)"#
    private static let prefix = #"(?:截至|截止至?|最迟于?|计划在|在|于)?"#
    private static let split = try! NSRegularExpression(pattern:
        #"[；;\r\n]+|[，,。][ \t]*(?=(?:\#(prefix)\#(stamp)|\#(stage)|\#(follow)))"#)
    private static let datePattern = try! NSRegularExpression(pattern:
        #"(?<![\d./-])\#(prefix)(\#(stamp))"#)
    private static let stagePattern = try! NSRegularExpression(pattern:#"^\#(stage)"#)
    private static let followPattern = try! NSRegularExpression(pattern:#"^\#(follow)"#)
    private static let bullet = try! NSRegularExpression(pattern:#"^(?:[-•·]\s*|[0-9]{1,2}[、)）]\s*|[0-9]{1,2}\.\s+)"#)
    private static let edges=CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:"：:，,。；;"))
    private static func fields(_ pattern:NSRegularExpression,_ text:String)->[String]? {
        guard let hit=pattern.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) else{return nil}
        let s=text as NSString
        return (0..<hit.numberOfRanges).map{hit.range(at:$0).location==NSNotFound ? "":s.substring(with:hit.range(at:$0))}
    }

    private init(_ raw:String,index:Int) {
        id=index;self.raw=raw
        let stripped=Self.bullet.stringByReplacingMatches(in:raw,range:NSRange(raw.startIndex...,in:raw),withTemplate:"")
        let text=stripped.isEmpty ? raw:stripped
        var label="",content=text,rank=Order.unscheduled
        if let m=Self.fields(Self.datePattern,text),let date=Self.dateOrder(m) {
            label=m[0];rank=date
            if text.hasPrefix(label) {
                content=String(text.dropFirst(label.count))
            } else if let range=text.range(of:label,options:.backwards),
                      text[range.upperBound...].trimmingCharacters(in:Self.edges.union(CharacterSet(charactersIn:")）"))).isEmpty {
                content=String(text[..<range.lowerBound]).trimmingCharacters(in:Self.edges.union(CharacterSet(charactersIn:"(（")))
            } else {
                // A date inside a sentence may be part of a range. Keep the original sentence intact.
                label=""
            }
        } else if let part=Self.fields(Self.stagePattern,text)?.first,
                  let n=DeskLanguage.number(part.filter{!"第个阶段步".contains($0)}) {
            label=part;content=String(text.dropFirst(part.count));rank = .stage(n)
        } else if let part=Self.fields(Self.followPattern,text)?.first {
            label=part;content=String(text.dropFirst(part.count));rank = .followUp
        }
        let clean=content.trimmingCharacters(in:Self.edges)
        body=clean.isEmpty ? text:clean
        timing=clean.isEmpty ? "":label
        order=rank
    }

    private static func dateOrder(_ m:[String])->Order? {
        guard !m[2].isEmpty || !m[1].contains(".") else{return nil}
        let year=DeskLanguage.number(m[2])
        guard m[2].isEmpty || (year ?? 0)>0,let month=DeskLanguage.number(m[3]),(1...12).contains(month) else{return nil}
        let digits=m[4]+m[5]
        let day:Int
        if digits.isEmpty {
            switch m[6] {
            case "底","末":day=32
            case "下旬":day=21
            case "中旬":day=11
            default:day=0
            }
        } else {
            let y=year ?? 2000
            let leap=y%4==0 && (y%100 != 0 || y%400==0)
            let last=[31,leap ? 29:28,31,30,31,30,31,31,30,31,30,31][month-1]
            guard let d=DeskLanguage.number(digits),(1...last).contains(d) else{return nil}
            day=d
        }
        var minutes = -1
        if !m[8].isEmpty {
            guard var h=Int(m[8]),(0...23).contains(h),let min=Int(m[9]),(0...59).contains(min) else{return nil}
            if ["下午","晚上","中午"].contains(m[7]) && h<12 {h+=12}
            if m[7]=="凌晨" && h==12 {h=0}
            minutes=h*60+min
        }
        return .date(year:year,month:month,day:day,minutes:minutes)
    }

    static func lines(_ source:String?)->[Self] {
        guard let source,!source.isEmpty else{return []}
        let pieces=split.stringByReplacingMatches(in:source,range:NSRange(source.startIndex...,in:source),withTemplate:"\n")
            .split(separator:"\n").map{$0.trimmingCharacters(in:.whitespaces)}.filter{!$0.isEmpty}
        let rows=pieces.enumerated().map{Self($0.element,index:$0.offset)}
        var years=Set<Int>(),yearsForMonth=[Int:Set<Int>]()
        for row in rows {
            if case let .date(year?,month,_,_)=row.order {
                years.insert(year)
                yearsForMonth[month,default:[]].insert(year)
            }
        }
        // A dependent milestone travels with its predecessor even if a later
        // insertion moves that whole group. Ties retain input order.
        var groups=[(key:(Int,Int,Int),items:[Self])]()
        for row in rows {
            let key:(Int,Int,Int)
            switch row.order {
            case let .date(y,m,d,t):
                let candidates=yearsForMonth[m] ?? years
                let year=y ?? (candidates.count==1 ? candidates.first:nil) ?? 10000
                key=(0,((year*13+m)*33+d)*1441+t,row.id)
            case let .stage(index):key=(1,index,row.id)
            case .followUp where !groups.isEmpty:
                groups[groups.count-1].items.append(row);continue
            case .followUp,.unscheduled:key=(2,0,row.id)
            }
            groups.append((key,[row]))
        }
        return groups.sorted{$0.key<$1.key}.flatMap(\.items)
    }

    static func orderedText(_ text:String)->String {
        let rows=lines(text)
        return rows.count>1 ? rows.map(\.raw).joined(separator:"\n"):text
    }
}

/// Only rewrite the legacy goal string when the user has actually edited a row.
struct ResearchGoalDraft {
    struct Row:Identifiable {
        let id=UUID()
        var text:String
    }
    private let original:String?
    private let initial:[String]
    var rows:[Row]
    init(_ source:String?=nil) {
        original=source
        initial=ResearchGoalLine.lines(source).map(\.raw)
        rows=initial.map{Row(text:$0)}
        if rows.isEmpty {rows=[Row(text:"")]}
    }
    var value:String? {
        let edited=rows.map{$0.text.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty}
        guard edited != initial else{return original}
        return edited.isEmpty ? nil:ResearchGoalLine.orderedText(edited.joined(separator:"\n"))
    }
}
