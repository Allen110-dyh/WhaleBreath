import Foundation

enum PublicLookup {
    static func search(_ query:String,source:String)async throws->[AgentReference] {
        guard !AssistantPrivacy.containsSecret(query),!query.isEmpty,query.count<=500 else{throw DeskError("请给出可公开检索的关键词。")}
        let kind:ResearchSource.Kind
        var term=query
        switch source {
        case "arxiv":kind = .arxiv
        case "crossref":kind = .crossref
        case "github":kind = .github
        default:
            kind = .journal
            var c=URLComponents(string:"https://news.google.com/rss/search")!
            c.queryItems=[URLQueryItem(name:"q",value:query),URLQueryItem(name:"hl",value:"zh-CN"),URLQueryItem(name:"gl",value:"CN"),URLQueryItem(name:"ceid",value:"CN:zh-Hans")]
            term=c.url!.absoluteString
        }
        let selection=ResearchSource(project:UUID(),kind:kind,term:term)
        return try await ResearchProvider.fetch(selection).prefix(12).map {row in
            AgentReference(url:row.url,title:row.title,summary:row.abstract)
        }
    }
    static func read(_ raw:String)async throws->[AgentReference] {
        guard let url=AgentReference.safeURL(raw) else{throw DeskError("请输入公开原文的 HTTPS 地址。")}
        var request=URLRequest(url:url);request.timeoutInterval=25
        let (data,status)=try await AssistantHTTP.shared.briefSearchRequest(request,2*1024*1024)
        guard status==200,let html=String(data:data,encoding:.utf8) else{throw DeskError("原文暂时无法读取，可以保留链接稍后阅读。")}
        let pattern=try NSRegularExpression(pattern:"(?is)<title[^>]*>(.*?)</title>")
        let ns=html as NSString
        let title=pattern.firstMatch(in:html,range:NSRange(location:0,length:ns.length)).map{ns.substring(with:$0.range(at:1))} ?? url.host ?? "原文"
        var body=html.replacingOccurrences(of:"(?is)<(?:script|style|nav|footer|aside)[^>]*>.*?</(?:script|style|nav|footer|aside)>",with:" ",options:.regularExpression)
        let article=try NSRegularExpression(pattern:"(?is)<(?:article|main)[^>]*>(.*?)</(?:article|main)>")
        let text=body as NSString
        if let match=article.firstMatch(in:body,range:NSRange(location:0,length:text.length)){body=text.substring(with:match.range(at:1))}
        return [AgentReference(url:url,title:BriefingEngine.clean(title),summary:String(BriefingEngine.clean(body).prefix(6000)))]
    }
}
