import Foundation
import SwiftUI

enum AppStrings {
    private static let lock=NSLock()
    private static var selected="zh"
    static var code:String {lock.lock();defer{lock.unlock()};return selected}
    static let english:[String:String] = {
        guard let url=WhaleResources.url(forResource:"en",withExtension:"json",subdirectory:"Localization"),
              let bytes=try? Data(contentsOf:url),let result=try? JSONDecoder().decode([String:String].self,from:bytes) else{return [:]}
        return result
    }()
    private struct Pattern {
        let literals:[String]
        let regex:NSRegularExpression
        let target:String
        let numbers:[Int]
    }
    private static let token=try! NSRegularExpression(pattern:#"\{([0-9]+)\}"#)
    private static let patterns:[Pattern] = english.keys.sorted{$0.count>$1.count}.compactMap{source in
        let ns=source as NSString,matches=token.matches(in:source,range:NSRange(location:0,length:ns.length))
        guard !matches.isEmpty else{return nil}
        var cursor=0,regex="^",literals=[String](),numbers=[Int]()
        for match in matches {
            let literal=ns.substring(with:NSRange(location:cursor,length:match.range.location-cursor))
            regex+=NSRegularExpression.escapedPattern(for:literal)+"([\\s\\S]*?)"
            if !literal.isEmpty {literals.append(literal)}
            numbers.append(Int(ns.substring(with:match.range(at:1)))!)
            cursor=NSMaxRange(match.range)
        }
        let suffix=ns.substring(from:cursor);if !suffix.isEmpty {literals.append(suffix)}
        guard literals.contains(where:{$0.count>=2}) else{return nil}
        regex+=NSRegularExpression.escapedPattern(for:suffix)+"$"
        guard let compiled=try? NSRegularExpression(pattern:regex) else{return nil}
        return Pattern(literals:literals,regex:compiled,target:english[source]!,numbers:numbers)
    }
    @MainActor static func configure(_ value:String?) {
        let next=value=="en" ? "en":"zh"
        lock.lock();selected=next;lock.unlock()
        AppLanguageState.shared.code=next
    }
    static var locale:Locale {Locale(identifier:code=="en" ? "en_US":"zh_Hans")}
    static var recognitionLocale:String {code=="en" ? "en-US":"zh-CN"}
    static var replyInstruction:String {code=="en" ? "Respond in clear, concise English by default. Follow an explicit request for another language. Preserve user-provided names and quoted text. Interpret dates in the user's local timezone.":"默认用简洁的中文回复；用户明确要求其他语言时按要求回复，保留用户原有的名称。"}
    static func translate(_ source:String,language:String?=nil)->String {
        guard (language ?? code)=="en",!source.isEmpty else{return source}
        if let direct=english[source]{return direct}
        guard source.unicodeScalars.contains(where:{(0x3400...0x9fff).contains(Int($0.value))}) else{return source}
        let core=source.trimmingCharacters(in:.whitespacesAndNewlines)
        if !core.isEmpty,let direct=english[core] {return source.replacingOccurrences(of:core,with:direct)}
        guard source.count<2500 else{return source}
        let ns=source as NSString
        for p in patterns where p.literals.allSatisfy({source.contains($0)}) {
            guard let m=p.regex.firstMatch(in:source,range:NSRange(location:0,length:ns.length)) else{continue}
            var values=[Int:String]()
            for (i,n) in p.numbers.enumerated(){values[n]=ns.substring(with:m.range(at:i+1))}
            let target=p.target as NSString
            var output="",cursor=0
            for part in token.matches(in:p.target,range:NSRange(location:0,length:target.length)){
                output+=target.substring(with:NSRange(location:cursor,length:part.range.location-cursor))
                output+=values[Int(target.substring(with:part.range(at:1)))!] ?? target.substring(with:part.range)
                cursor=NSMaxRange(part.range)
            }
            return output+target.substring(from:cursor)
        }
        return source
    }
}
func L(_ source:String)->String {AppStrings.translate(source)}

@MainActor final class AppLanguageState:ObservableObject {
    static let shared=AppLanguageState()
    @Published var code="zh"
    var locale:Locale {Locale(identifier:code=="en" ? "en_US":"zh_Hans")}
}
