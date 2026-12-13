import Foundation

enum SpeechCopy {
    static func cleaned(_ raw: String) -> String {
        var text = raw
        for (pattern, replacement) in [
            (#"\[([^\]\n]+)\]\(https?://[^)\n]+\)"#, "$1"),
            (#"https?://[A-Za-z0-9./?%_#=&@+\-~:]+"#, ""),
            (#"(?m)^\s*(?:#{1,6}|[-*•])\s+"#, ""),
            (#"[*_]{2}|[\x{0060}]"#, ""),
            (#"[！!]{1,}"#, "。"),
            (#"([。？?])[。？?，、]*"#, "$1"),
            (#"[。]?\s*\n+"#, "。"),
            (#"[ \t]*[·|][ \t]*"#, "，"),
            (#"([，。])[，。]+"#, "。")
        ] {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        let clock = try! NSRegularExpression(pattern: #"(?<![\d:])([01]?\d|2[0-3]):([0-5]\d)(?![:\d])"#)
        let matches = clock.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches.reversed() {
            let raw = text as NSString
            guard let hour = Int(raw.substring(with: match.range(at: 1))),
                  let minute = Int(raw.substring(with: match.range(at: 2))),
                  let range = Range(match.range, in: text) else { continue }
            let suffix: String
            switch minute {
            case 0: suffix = ""
            case 30: suffix = "半"
            case 1...9: suffix = "零" + String(minute) + "分"
            default: suffix = String(minute) + "分"
            }
            text.replaceSubrange(range, with: String(hour) + "点" + suffix)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Paragraphs are seek points within a continuous recording.
    static func continuous(_ input:[SpokenPart])->[SpokenPart] {
        var result:[SpokenPart]=[]
        for item in input {
            let paragraphs=item.text.components(separatedBy:.newlines).map(cleaned)
                .filter{$0.contains(where:{$0.isLetter || $0.isNumber})}
            for (i,paragraph) in paragraphs.enumerated() {
                var part=item
                if i>0 {part.id=item.id+"-"+String(i)}
                let line=paragraph.trimmingCharacters(in:CharacterSet(charactersIn:"，,:：;； "))
                part.text=line+(line.last.map{"。？?.…".contains($0)} == true ? "":"。")
                part.storyGroup=item.storyID
                if i+1<paragraphs.count {part.storyID=nil}
                result.append(part)
            }
        }
        return result
    }

    // Split long messages at natural boundaries. Isolated pauses stay in the
    // same generation and a story is marked read only after its last segment.
    static func parts(_ input: [SpokenPart]) -> [SpokenPart] {
        var result: [SpokenPart] = []
        for item in input {
            var remaining = cleaned(item.text)
            guard remaining.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            while remaining.count > 66 {
                let head = remaining.prefix(60)
                let sentence = head.dropFirst(18).lastIndex { "。？！?".contains($0) }
                let phrase = head.dropFirst(28).lastIndex { "，；、, ".contains($0) }
                let split = (sentence ?? phrase).map { head.index(after: $0) } ?? head.endIndex
                result.append(SpokenPart(title:item.title,text:String(head[..<split]),storyGroup:item.storyID))
                remaining = String(remaining[split...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            var last = item
            last.storyGroup=item.storyID
            last.text = remaining
            result.append(last)
        }
        return result
    }
}
