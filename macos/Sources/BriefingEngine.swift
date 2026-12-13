import Foundation

struct BriefSource: Codable, Equatable, Identifiable, Hashable {
    var id: String { url }
    var title: String
    var url: String

    static func endpoint(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil,
              url.user == nil, url.password == nil else { return nil }
        return url
    }
}

struct BriefChannel: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var title: String
    var keywords: [String] = []
    var sources: [BriefSource] = []
    var count = 2

    // Add publisher feeds to unmodified presets, including archives saved before
    // they existed. A user's own feed list stays authoritative.
    var newsSources: [BriefSource] {
        guard let preset = Self.presets.first(where: { $0.id == id }),
              preset.sources == sources else { return sources }
        let publishers: [BriefSource]
        switch id {
        case "ai":
            publishers = [BriefSource(title:"OpenAI",url:"https://openai.com/news/rss.xml"),
                          BriefSource(title:"Google AI",url:"https://blog.google/innovation-and-ai/technology/ai/rss/")]
        case "technology":
            publishers = [BriefSource(title:"Apple 新闻稿",url:"https://www.apple.com.cn/newsroom/rss-feed.rss")]
        case "finance":
            publishers = [BriefSource(title:"美联储",url:"https://www.federalreserve.gov/feeds/press_all.xml")]
        default: publishers = []
        }
        return publishers + sources
    }

    static let presets: [BriefChannel] = {
        let tech = BriefSource(title: "IT之家", url: "https://www.ithome.com/rss/")
        let solid = BriefSource(title: "Solidot", url: "https://www.solidot.org/index.rss")
        let cn = BriefSource(title: "中国新闻网", url: "https://www.chinanews.com.cn/rss/scroll-news.xml")
        let bbc = BriefSource(title: "BBC 中文", url: "https://feeds.bbci.co.uk/zhongwen/simp/rss.xml")
        let dw = BriefSource(title: "德国之声中文", url: "https://rss.dw.com/xml/rss-chi-all")
        let nature = BriefSource(title: "Nature", url: "https://www.nature.com/nature.rss")
        return [
            BriefChannel(id: "ai", title: "AI 与大模型", keywords: ["人工智能","大模型","机器学习","OpenAI","Claude","DeepSeek","Qwen","GPT","智能体"], sources: [tech,solid]),
            BriefChannel(id: "technology", title: "数码与互联网", sources: [tech,solid]),
            BriefChannel(id: "science", title: "科研与学术", sources: [nature,BriefSource(title:"arXiv 应用物理",url:"https://rss.arxiv.org/rss/physics.app-ph")]),
            BriefChannel(id: "finance", title: "财经与市场", sources: [BriefSource(title:"中新网财经",url:"https://www.chinanews.com.cn/rss/finance.xml")]),
            BriefChannel(id: "business", title: "商业与创业", keywords: ["融资","创业","公司","品牌","并购","投资"], sources: [cn,tech]),
            BriefChannel(id: "world", title: "国际与时政", sources: [bbc,dw,BriefSource(title:"中新网国际",url:"https://www.chinanews.com.cn/rss/world.xml")]),
            BriefChannel(id: "travel", title: "出行与天气", keywords: ["天气","出行","铁路","航班","降雨","交通","气象"], sources: [cn,bbc]),
            BriefChannel(id: "health", title: "健康与科学生活", keywords: ["健康","睡眠","医学","运动","营养","饮食","health","sleep"], sources: [cn,nature]),
            BriefChannel(id: "tools", title: "效率与设计工具", keywords: ["工具","办公","设计","效率","开源","软件"], sources: [tech,solid]),
            BriefChannel(id: "sports", title: "体育赛事", sources: [BriefSource(title:"中新网体育",url:"https://www.chinanews.com.cn/rss/sports.xml")]),
            BriefChannel(id: "culture", title: "影视与文娱", sources: [BriefSource(title:"中新网文娱",url:"https://www.chinanews.com.cn/rss/entertainment.xml")]),
            BriefChannel(id: "curiosity", title: "历史与每日一词", keywords: ["历史","今天","古代","博物馆","语言","考古"], sources: [cn,bbc,solid])
        ]
    }()
}

enum BriefLength: String, Codable, CaseIterable {
    case short, deep
    var title: String { self == .short ? "精简" : "展开" }
    var limit: Int { self == .short ? 6 : 12 }
}

enum BriefBlock: String, Codable, CaseIterable {
    case weather, calendar, tasks, headlines, review, windDown
    static let morning: [Self] = [.calendar,.tasks,.weather,.headlines]
    static let evening: [Self] = [.review,.tasks,.calendar,.weather,.windDown]
    var title:String {
        switch self {
        case .weather:return "天气"
        case .calendar:return "日历"
        case .tasks:return "重点待办"
        case .headlines:return "资讯"
        case .review:return "完成回顾"
        case .windDown:return "睡前放松"
        }
    }
}

struct BriefPreferences: Codable, Equatable {
    var channels = BriefChannel.presets
    var selection = ["ai","finance","technology"]
    var length: BriefLength = .short
    var polish = true
    var read: [String: Double] = [:]
    var cache: [StoredStory] = []
    var cachedAt: Double?
    var morningLayout: [BriefBlock]?
    var eveningLayout: [BriefBlock]?
    var polished: [String:String]?
    var searchProvider: BriefSearchProvider?
    var dailyAgentBrief: DailyBriefSnapshot?
    var eventHistory: [String:Double]?
    // Missing in v2.9.1 archives. An explicit false must survive restarts.
    var newsEnabled: Bool?
    var manualReads:[String:Double]?
    var newsPersonalization:Bool?
    var newsSignals:[BriefInterestSignal]?

    var collectsNews: Bool { newsEnabled ?? false }
    var provider: BriefSearchProvider { searchProvider ?? .openAI }
    var selectedChannels: [BriefChannel] {
        selection.compactMap { id in channels.first { $0.id == id } }
    }
    var newsKey: String { AgentBriefings.key(selectedChannels, provider:provider) }
    func shouldCollect(at now:Date, calendar:Calendar, force:Bool = false) -> Bool {
        guard collectsNews, !selectedChannels.isEmpty else { return false }
        guard !force, let last=dailyAgentBrief else { return true }
        return last.day != LocalClock.day(now,calendar) || last.key != newsKey
    }

    static func collectionCommand(_ input:String) -> Bool? {
        let text=input.filter{!$0.isWhitespace && !"。！!，,".contains($0)}
        let topic="(?:每日新闻|每日资讯|新闻|资讯)"
        let action="(?:自动)?(?:采集|抓取|爬取|检索|更新)"
        let target="(?:每日新闻|每日资讯|"+topic+action+"|"+action+topic+")"
        for (verbs,enable) in [("关闭|暂停|停止|取消|停掉",false),("开启|打开|恢复|启用",true)] {
            let pattern="^(?:请)?(?:帮我)?(?:把"+target+"(?:"+verbs+")|(?:"+verbs+")"+target+")$"
            if text.range(of:pattern,options:.regularExpression) != nil {return enable}
        }
        return nil
    }

    func layout(_ kind: RoutineKind) -> [BriefBlock] {
        kind == .evening ? eveningLayout ?? BriefBlock.evening : morningLayout ?? BriefBlock.morning
    }
}

struct StoredStory: Codable, Equatable, Identifiable {
    var id: String {
        guard let link,var components=URLComponents(url:link,resolvingAgainstBaseURL:false) else{return BriefingEngine.titleKey(title)}
        components.fragment=nil
        if let items=components.queryItems {
            let specific=items.filter{!$0.name.lowercased().hasPrefix("utm_") && !["fbclid","gclid"].contains($0.name)}
            components.queryItems=specific.isEmpty ? nil:specific
        }
        return components.string ?? link.absoluteString
    }
    var title: String
    var summary: String
    var source: String
    var sourceID: String
    var date: Date?
    var link: URL?
    var channelIDs: [String]?
    var spoken: String?
    var eventKey: String?
    var verifiedPublication:Bool?
    var provider: BriefSearchProvider?
    var updatedOnly: Bool?

    var publisher: String? {
        guard let name=link?.host?.lowercased() else {return nil}
        for (domain, title) in Self.publishers where name==domain || name.hasSuffix("."+domain) {
            return title
        }
        return nil
    }
    private static let publishers = [
        ("openai.com","OpenAI"), ("anthropic.com","Anthropic"), ("deepseek.com","DeepSeek"),
        ("blog.google","Google"), ("deepmind.google","Google DeepMind"), ("apple.com.cn","Apple"),
        ("apple.com","Apple"), ("federalreserve.gov","美联储"), ("sec.gov","美国证监会"),
        ("pbc.gov.cn","中国人民银行"), ("stats.gov.cn","国家统计局"),
        ("ecb.europa.eu","欧洲央行")
    ]

    func current(at now:Date) -> Bool {
        guard verifiedPublication == true, let date, let link,
              AgentReference.safeURL(link.absoluteString) != nil, !link.path.isEmpty,link.path != "/",
              (-300...36*3600).contains(now.timeIntervalSince(date)) else {return false}
        return !AssistantPrivacy.containsSecret(title+" "+summary+" "+link.absoluteString)
    }

    static func newsOrder(_ lhs:StoredStory,_ rhs:StoredStory)->Bool {
        if (lhs.publisher != nil) != (rhs.publisher != nil) {return lhs.publisher != nil}
        if lhs.date != rhs.date {return (lhs.date ?? .distantPast) > (rhs.date ?? .distantPast)}
        return lhs.id < rhs.id
    }
}

struct BriefSection: Identifiable {
    var id: String { channel.id }
    let channel: BriefChannel
    let stories: [StoredStory]
}

private final class BriefFeed: NSObject, XMLParserDelegate {
    let origin: BriefSource
    var rows: [StoredStory] = []
    var current: [String: String] = [:]
    var inItem = false
    var fields: [String] = []
    var sawFeed = false
    init(_ source: BriefSource) { origin = source }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        let key = name.split(separator: ":").last.map(String.init)?.lowercased() ?? name.lowercased()
        if ["rss","feed","rdf"].contains(key) { sawFeed = true }
        if key == "item" || key == "entry" { inItem = true;current = [:];fields = [];return }
        guard inItem else { return }
        fields.append(key)
        if key == "link", let link = attributes["href"], attributes["rel"] != "enclosure" {
            current["link"] = link
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inItem, let field = fields.first else { return }
        current[field, default: ""] += string
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) { self.parser(parser, foundCharacters: String(decoding: data, as: UTF8.self)) }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let key = name.split(separator: ":").last.map(String.init)?.lowercased() ?? name.lowercased()
        if key != "item" && key != "entry" {
            if inItem { _ = fields.popLast() }
            return
        }
        inItem = false
        guard let title = current["title"].map(BriefingEngine.clean), !title.isEmpty else { return }
        let published = current["pubdate"] ?? current["published"] ?? current["date"]
        let stamp = published ?? current["updated"]
        let summary = current["summary"] ?? current["description"] ?? current["content"] ?? ""
        rows.append(StoredStory(title: String(title.prefix(180)), summary: String(BriefingEngine.clean(summary).prefix(400)),
                                source: origin.title, sourceID: origin.id, date: stamp.flatMap(BriefingEngine.date),
                                link: current["link"].flatMap(BriefSource.endpoint),
                                provider:.rss,updatedOnly:published == nil && stamp != nil))
        if rows.count >= 150 { parser.abortParsing() }
    }
}

final class OPMLSources: NSObject, XMLParserDelegate {
    private var rows: [BriefSource] = []

    func read(_ data: Data) throws -> [BriefSource] {
        guard data.count <= 2_000_000 else { throw DeskError("订阅文件超过 2 MB。") }
        rows = []
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), !rows.isEmpty else { throw DeskError("这份文件里没有找到可用的 RSS 或 Atom 订阅。") }
        return rows
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        guard name.lowercased() == "outline", let value = attributes["xmlUrl"] ?? attributes["xmlurl"],
              let url = BriefSource.endpoint(value), !rows.contains(where: { $0.url == url.absoluteString }) else { return }
        rows.append(BriefSource(title: attributes["title"] ?? attributes["text"] ?? url.host ?? "订阅", url: url.absoluteString))
    }
}

enum BriefingEngine {
    static func titleKey(_ title:String)->String {
        title.lowercased().filter{$0.isLetter || $0.isNumber}
    }
    private static func alike(_ lhs:String,_ rhs:String)->Bool {
        if lhs==rhs{return true}
        guard lhs.count>=10,rhs.count>=10,abs(lhs.count-rhs.count)<=8 else{return false}
        func pairs(_ text:String)->Set<String> {
            let letters=Array(text)
            return Set(zip(letters,letters.dropFirst()).map{String([$0,$1])})
        }
        let a=pairs(lhs),b=pairs(rhs)
        return Double(a.intersection(b).count)>=Double(a.union(b).count)*0.73
    }
    static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func date(_ raw: String) -> Date? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: value) { return date }
        iso.formatOptions.insert(.withFractionalSeconds)
        if let date = iso.date(from: value) { return date }
        let rfc = DateFormatter()
        rfc.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss z", "dd MMM yyyy HH:mm:ss Z"] {
            rfc.dateFormat = format
            if let date = rfc.date(from: value) { return date }
        }
        return nil
    }

    static func parse(_ data: Data, source: BriefSource) -> [StoredStory]? {
        let reader = BriefFeed(source), parser = XMLParser(data: data)
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        let ok = parser.parse()
        guard reader.sawFeed, ok || reader.rows.count == 150 else { return nil }
        return reader.rows
    }

    static func validate(_ source: BriefSource, send: WhaleTransport? = nil) async throws -> [StoredStory] {
        try Task.checkCancellation()
        guard let url = BriefSource.endpoint(source.url) else { throw DeskError("请输入完整的 RSS 或 Atom 地址。") }
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.setValue("application/rss+xml, application/atom+xml, application/xml, text/xml", forHTTPHeaderField: "Accept")
        let raw: Data, code: Int
        if let send { (raw, code) = try await send(request, 1_200_000) }
        else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForResource = 12
            let session = URLSession(configuration: configuration)
            defer { session.finishTasksAndInvalidate() }
            let (body, response) = try await session.bytes(for: request)
            guard let status = (response as? HTTPURLResponse)?.statusCode, response.expectedContentLength <= 1_200_000
            else { throw DeskError("订阅返回的内容太大。") }
            var buffer = Data()
            for try await byte in body {
                guard buffer.count < 1_200_000 else { throw DeskError("订阅返回的内容太大。") }
                buffer.append(byte)
            }
            raw = buffer;code = status
        }
        guard code == 200, let rows = parse(raw, source: source) else { throw DeskError("这个地址没有返回可读的 RSS 或 Atom 订阅。") }
        return rows
    }

    static func refresh(_ prefs: BriefPreferences, send: WhaleTransport? = nil) async -> [StoredStory] {
        guard prefs.collectsNews, !Task.isCancelled else {return []}
        let selected = prefs.channels.filter { prefs.selection.contains($0.id) }
        let needed = selected.flatMap { $0.sources.isEmpty ? BriefChannel.presets.flatMap(\.newsSources) : $0.newsSources }
        var seen = Set<String>()
        let sources = needed.filter { seen.insert($0.id).inserted }
        return await withTaskGroup(of: [StoredStory].self) { group in
            for source in sources {
                guard !Task.isCancelled else {break}
                group.addTask { (try? await validate(source, send: send)) ?? [] }
            }
            var all: [StoredStory] = []
            for await rows in group { all += rows }
            return all
        }
    }

    static func select(_ prefs: BriefPreferences, at now: Date, calendar: Calendar = .autoupdatingCurrent,
                       includeRead:Bool=false) -> [BriefSection] {
        guard prefs.collectsNews else { return [] }
        let readTitles = prefs.read.keys.filter{$0.hasPrefix("title|")}.map{String($0.dropFirst(6))}
        let candidates=prefs.dailyAgentBrief?.day==LocalClock.day(now,calendar) ? prefs.dailyAgentBrief?.stories ?? [] : []
        let available = candidates.filter { row in
            guard includeRead || (prefs.read[row.id] == nil &&
                  !readTitles.contains(where:{alike($0,titleKey(row.title))})) else { return false }
            return row.current(at:now)
        }.sorted(by:StoredStory.newsOrder)
        // Speech has its own budget. Keep at least one candidate per selected
        // channel for relevance ranking, and retain the full feed for reading.
        var seen = Set<String>(), titles:[String]=[]
        var result: [BriefSection] = []
        for id in prefs.selection {
            guard let channel = prefs.channels.first(where: { $0.id == id }) else { continue }
            let sources = Set(channel.newsSources.map(\.url))
            let eligible = available.filter { row in
                if let tags=row.channelIDs {return tags.contains(channel.id)}
                return (sources.isEmpty || sources.contains(row.sourceID)) &&
                (channel.keywords.isEmpty || channel.keywords.contains { (row.title + " " + row.summary).localizedCaseInsensitiveContains($0) })
            }
            var rows: [StoredStory] = []
            for row in eligible {
                guard rows.count < min(5, max(1, channel.count)) else { break }
                let title = titleKey(row.title)
                guard !title.isEmpty,!seen.contains(row.id),!titles.contains(where:{alike(title,$0)}) else{continue}
                seen.insert(row.id);titles.append(title);rows.append(row)
            }
            if !rows.isEmpty { result.append(BriefSection(channel: channel, stories: rows)) }
        }
        if includeRead {return result}
        var extra=max(0,prefs.length.limit-result.count)
        return result.map{group in
            let count=min(group.stories.count,1+extra)
            extra-=count-1
            return BriefSection(channel:group.channel,stories:Array(group.stories.prefix(count)))
        }
    }
}
