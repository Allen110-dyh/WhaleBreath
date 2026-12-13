import Foundation
import CryptoKit

/// Deliberate actions only. Playback, downloads, and scrolling are not interest.
enum BriefInterestAction:Int {
    case open=1, read=2, discuss=3, save=4, reading=5
}

/// One strongest action per event. No story body, original URL, file path or
/// project term is stored in the preference history or sent to a provider.
struct BriefInterestSignal:Codable,Equatable {
    let event:String
    let topic:String
    let weight:Int
    let at:Double

    static func topicKey(_ id:String)->String {
        Data(SHA256.hash(data:Data(id.utf8)).prefix(16)).base64EncodedString()
    }
    func retained(at now:Date)->Bool {
        (0..<28*86400).contains(now.timeIntervalSince1970-at)
    }
}

extension BriefPreferences {
    mutating func learnNews(_ story:StoredStory,action:BriefInterestAction,adaptive:Bool,at now:Date) {
        guard adaptive,newsPersonalization != false,collectsNews,story.current(at:now),
              let topic=selection.first(where:{story.channelIDs?.contains($0)==true}) else{return}
        let key=AgentBriefings.fingerprint(story)
        var history=(newsSignals ?? []).filter{$0.retained(at:now)}
        if let index=history.firstIndex(where:{$0.event==key}) {
            guard history[index].weight<action.rawValue else{return}
            history.remove(at:index)
        }
        history.append(.init(event:key,topic:BriefInterestSignal.topicKey(topic),
                             weight:action.rawValue,at:now.timeIntervalSince1970))
        newsSignals=Array(history.suffix(96))
    }

    func topicScores(at now:Date)->[String:Double] {
        guard collectsNews,newsPersonalization != false else{return [:]}
        let recent=(newsSignals ?? []).filter{$0.retained(at:now)}
        let topics=Dictionary(grouping:recent,by:\.topic)
        var result=[String:Double]()
        for id in selection {
            guard let rows=topics[BriefInterestSignal.topicKey(id)],rows.count>=2 else{continue}
            result[id]=rows.reduce(0.0){total,sample in
                let weeks=(now.timeIntervalSince1970-sample.at)/(7*86400)
                return total+Double(sample.weight)*pow(0.5,weeks)
            }
        }
        return result
    }
}

/// Local-only ranking. The user's subscription order breaks ties. Do not change
/// the query, subscription keys, number of API calls or per-topic feed quotas.
struct BriefRelevance {
    private let scores:[String:Double]
    private let terms:Set<String>
    private let read:Set<String>
    private let enabled:Bool

    init(prefs:BriefPreferences,state:PlanState,adaptive:Bool,at now:Date) {
        enabled=adaptive && prefs.collectsNews && prefs.newsPersonalization != false
        scores=enabled ? prefs.topicScores(at:now):[:]
        read=Set(prefs.read.keys)
        let projects=state.projects.lazy.filter{!$0.isArchived && $0.domain == .research}.prefix(16)
        terms=enabled ? Set(projects.flatMap{Self.tokens($0.title)}):[]
    }

    // Avoid common two-character Chinese words and short abbreviations.
    private static func tokens(_ text:String)->Set<String> {
        var result=Set<String>()
        var latin="",chinese=""
        func flush(){
            if latin.count>=4 {result.insert(latin)}
            latin="";chinese=""
        }
        for c in text.prefix(200).lowercased() {
            if c.isASCII && (c.isLetter || c.isNumber) {
                chinese="";latin.append(c)
            } else if let scalar=c.unicodeScalars.first,(0x3400...0x9fff).contains(scalar.value) {
                if !latin.isEmpty {flush()}
                chinese.append(c)
                if chinese.count==3 {
                    if !["的研究","的分析","的设计","的应用","研究进","究进展","的影响","研究项","究项目"].contains(chinese) {
                        result.insert(chinese)
                    }
                    chinese.removeFirst()
                }
            } else {flush()}
        }
        flush()
        return result
    }
    func related(_ story:StoredStory)->Bool {
        guard enabled,!terms.isEmpty else{return false}
        let article=Self.tokens(story.title+" "+story.summary)
        return !terms.isDisjoint(with:article)
    }
    func ranked(_ sections:[BriefSection])->[BriefSection] {
        guard enabled, !scores.isEmpty || !terms.isEmpty else{return sections}
        struct Bucket {
            let group:BriefSection
            let relevant:Bool
            let score:Double
            let order:Int
        }
        var buckets=[Bucket]()
        for (i,group) in sections.enumerated() {
            let relatedIDs=Set(group.stories.filter{!read.contains($0.id) && related($0)}.map(\.id))
            let items=group.stories.enumerated().sorted{a,b in
                // Relevance never demotes a primary source below a secondary one.
                if (a.element.publisher != nil) != (b.element.publisher != nil) {return a.element.publisher != nil}
                let first=relatedIDs.contains(a.element.id),second=relatedIDs.contains(b.element.id)
                return first != second ? first:a.offset<b.offset
            }.map(\.element)
            let section=BriefSection(channel:group.channel,stories:items)
            buckets.append(Bucket(group:section,relevant:!relatedIDs.isEmpty,score:scores[group.id] ?? 0,order:i))
        }
        return buckets.sorted{a,b in
            if a.relevant != b.relevant {return a.relevant}
            if a.score != b.score {return a.score>b.score}
            return a.order<b.order
        }.map(\.group)
    }
}

extension LifeHost {
    var newsLearningEnabled:Bool {briefPrefs.newsPersonalization != false}
    func setNewsLearning(_ enabled:Bool) {
        editBrief{$0.newsPersonalization=enabled}
    }
    func forgetNewsLearning() {
        editBrief{$0.newsSignals=nil}
    }
    var learnedNewsSummary:String {
        guard settings.learningMode == .adaptive,newsLearningEnabled else{return "兴趣排序已暂停，保留原订阅顺序。"}
        let prefs=briefPrefs
        guard prefs.collectsNews else{return "新闻采集已关闭，兴趣学习暂停。"}
        let scores=prefs.topicScores(at:Date())
        let labels=prefs.selectedChannels.filter{scores[$0.id] != nil}
            .sorted{(scores[$0.id] ?? 0)>(scores[$1.id] ?? 0)}
            .prefix(2).map(\.title)
        if labels.isEmpty {return "同一主题有两篇主动阅读或收藏后，才会调整排序。"}
        return "近 28 天更常阅读或收藏"+labels.joined(separator:"、")+"。仅在本机调整顺序。"
    }
    func noteNewsAction(_ id:String,action:BriefInterestAction) {
        guard settings.learningMode == .adaptive,newsLearningEnabled,briefPrefs.collectsNews else{return}
        editBrief{ [weak self] prefs in
            guard let self,let story=prefs.dailyAgentBrief?.stories.first(where:{$0.id==id}) else{return}
            prefs.learnNews(story,action:action,adaptive:self.settings.learningMode == .adaptive,at:Date())
        }
    }
}
