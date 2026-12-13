import AppKit
import PDFKit
import Combine
import CryptoKit

struct ResearchSource:Identifiable,Equatable,Codable {
    enum Kind:String,CaseIterable,Codable {
        case folder="本地目录",zotero="Zotero",arxiv="arXiv",crossref="Crossref",journal="期刊 RSS",github="GitHub"
        var external:Bool {self != .folder && self != .zotero}
        var hint:String {
            switch self {
            case .folder:return "仅索引选定目录内的论文与文本"
            case .zotero:return "本地关键词（可留空）"
            case .arxiv,.crossref:return "公开检索词，例如 acoustic metamaterials"
            case .journal:return "期刊 RSS 或 Atom 的 HTTPS 链接"
            case .github:return "仓库，例如 scipy/scipy"
            }
        }
    }
    var id=UUID()
    let project:UUID
    let kind:Kind
    let term:String
    var label:String {
        let value=kind == .folder ? URL(fileURLWithPath:term).lastPathComponent:kind == .journal ? URL(string:term)?.host ?? term:term
        return kind.rawValue+(value.isEmpty ? "":" · "+value)
    }
    func endpoint()throws->URL {
        guard term.count<=500,!AssistantPrivacy.containsSecret(term),kind == .zotero || !term.isEmpty else{throw DeskError("请检查来源。请勿输入密钥或令牌。")}
        var base:String,params:[URLQueryItem]=[]
        switch kind {
        case .folder:throw DeskError("目录仅在本机读取。")
        case .journal:
            let protected=["key","apikey","api_key","token","access_token","password","signature","secret","auth","authorization"]
            let query=URLComponents(string:term)?.queryItems ?? []
            guard let url=AgentReference.safeURL(term),url.port==nil || url.port==443,
                  !query.contains(where:{protected.contains($0.name.lowercased())}) else{throw DeskError("请填写期刊公开的 HTTPS 订阅地址，不要包含凭证。")}
            return url
        case .github:
            guard term.range(of:#"^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_.-]{1,100}$"#,options:.regularExpression) != nil,
                  !term.hasSuffix("/."),!term.hasSuffix("/..") else{throw DeskError("仓库请填写为 组织名/仓库名。")}
            base="https://api.github.com/repos/"+term+"/releases"
            params=[.init(name:"per_page",value:"12")]
        case .arxiv:
            base="https://export.arxiv.org/api/query"
            let keywords=term.replacingOccurrences(of:"\"",with:" ").split(whereSeparator:\.isWhitespace)
            guard !keywords.isEmpty else{throw DeskError("请输入检索词。")}
            params=[.init(name:"search_query",value:keywords.prefix(10).map{"all:\""+$0+"\""}.joined(separator:" AND ")),
                    .init(name:"sortBy",value:"submittedDate"),.init(name:"sortOrder",value:"descending"),.init(name:"max_results",value:"16")]
        case .crossref:
            base="https://api.crossref.org/works"
            params=[.init(name:"query.bibliographic",value:term),.init(name:"sort",value:"published"),
                    .init(name:"order",value:"desc"),.init(name:"rows",value:"24"),
                    .init(name:"select",value:"DOI,title,abstract,published")]
        case .zotero:
            base="http://127.0.0.1:23119/api/users/0/items/top"
            params=[.init(name:"limit",value:"50"),.init(name:"sort",value:"dateModified"),.init(name:"direction",value:"desc")]
            if !term.isEmpty {params.append(.init(name:"q",value:term))}
        }
        var c=URLComponents(string:base)
        c?.queryItems=params
        if let query=c?.percentEncodedQuery {c?.percentEncodedQuery=query.replacingOccurrences(of:"+",with:"%2B")}
        guard let url=c?.url else{throw DeskError("来源格式有误。")}
        return url
    }
}

struct ResearchPaper:Identifiable,Equatable,Sendable {
    let source:UUID
    let url:URL
    let title:String
    let abstract:String
    let date:Date?
    let doi:String?
    let id:String
    let compactTitle:String
    init(source:UUID,url:URL,title:String,abstract:String,date:Date?,doi:String?) {
        self.source=source;self.url=url;self.title=title;self.abstract=abstract;self.date=date;self.doi=doi
        var identity=ReferenceShelf.identity(url)
        if url.host=="arxiv.org" {identity=identity.replacingOccurrences(of:#"v\d+$"#,with:"",options:.regularExpression)}
        id=Self.key(doi?.lowercased() ?? identity)
        compactTitle=title.lowercased().filter{$0.isLetter || $0.isNumber}
    }
    static func key(_ value:String)->String {
        SHA256.hash(data:Data(value.utf8)).map{String(format:"%02x",$0)}.joined()
    }
    static func rank(_ raw:[Self],query:String,topic:String)->[Self] {
        let words=Set(query.split(whereSeparator:\.isWhitespace).map(String.init))
        let interests=Set(topic.split{!$0.isLetter && !$0.isNumber}.map(String.init).filter{$0.count>=2}.prefix(12))
        var weighted=[(Self,Int)]()
        for r in raw {
            let body=r.title+" "+r.abstract
            guard words.allSatisfy({body.localizedCaseInsensitiveContains($0)}) else{continue}
            var score=0
            for term in words.union(interests) {
                if r.title.localizedCaseInsensitiveContains(term) {score+=4}
                else if r.abstract.localizedCaseInsensitiveContains(term) {score+=1}
            }
            weighted.append((r,score))
        }
        let sorted=weighted.sorted{
            if $0.1 != $1.1 {return $0.1>$1.1}
            if $0.0.date != $1.0.date {return ($0.0.date ?? .distantPast)>($1.0.date ?? .distantPast)}
            return $0.0.title<$1.0.title
        }
        var titles=Set<String>(),links=Set<String>()
        return sorted.compactMap{entry in
            let row=entry.0,name=row.compactTitle
            let sameLink = !links.insert(row.id).inserted
            let sameTitle = name.count>8 && !titles.insert(name).inserted
            return sameLink || sameTitle ? nil:row
        }
    }
}

private final class ResearchRedirect:NSObject,URLSessionTaskDelegate,@unchecked Sendable {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void){completionHandler(nil)}
}

enum ResearchProvider {
    static func fetch(_ source:ResearchSource)async throws->[ResearchPaper] {
        try Task.checkCancellation()
        if source.kind == .folder {return try scan(source)}
        let url=try source.endpoint()
        var request=URLRequest(url:url,timeoutInterval:10)
        request.httpMethod="GET"
        request.setValue("WhaleBreath-Mac/2",forHTTPHeaderField:"User-Agent")
        let config=URLSessionConfiguration.ephemeral
        config.httpCookieStorage=nil;config.httpShouldSetCookies=false;config.urlCredentialStorage=nil;config.urlCache=nil
        config.timeoutIntervalForResource=18
        if source.kind == .zotero {config.connectionProxyDictionary=[:];request.setValue("3",forHTTPHeaderField:"Zotero-API-Version")}
        let session=URLSession(configuration:config,delegate:ResearchRedirect(),delegateQueue:nil)
        defer{session.invalidateAndCancel()}
        let (stream,reply)=try await session.bytes(for:request)
        guard let response=reply as? HTTPURLResponse,response.statusCode==200 else{throw DeskError("来源未返回可读数据。")}
        var bytes=Data()
        for try await b in stream {
            if bytes.count%4096==0 {try Task.checkCancellation()}
            guard bytes.count<3_000_000 else{throw DeskError("返回内容过大，请缩小检索范围。")}
            bytes.append(b)
        }
        try Task.checkCancellation()
        return try parse(bytes,source:source)
    }
    static func parse(_ bytes:Data,source:ResearchSource)throws->[ResearchPaper] {
        func make(_ title:String,_ abstract:String,_ url:URL?,_ date:Date?,doi:String?=nil)->ResearchPaper? {
            let heading=String(BriefingEngine.clean(title).prefix(180))
            guard let url,!heading.isEmpty,!AssistantPrivacy.containsSecret(heading) else{return nil}
            var snippet=BriefingEngine.clean(String(abstract.prefix(6000)))
            if let hit=snippet.range(of:#"(?i)(?:we (?:show|present|propose|demonstrate)|our results|本文提出|结果表明)"#,options:.regularExpression) {
                snippet=String(snippet[hit.lowerBound...])
            }
            return ResearchPaper(source:source.id,url:url,title:heading,abstract:String(snippet.prefix(340)),date:date,doi:doi)
        }
        func DOI(_ value:String?)->String? {
            guard let value,value.hasPrefix("10."),value.contains("/"),value.count<350,!value.contains(where:\.isWhitespace) else{return nil}
            return value
        }
        func link(_ raw:String)->URL? {
            if raw.hasPrefix("http://arxiv.org/") {return AgentReference.safeURL("https://"+raw.dropFirst(7))}
            return AgentReference.safeURL(raw)
        }
        if source.kind == .journal || source.kind == .arxiv {
            let feed=BriefSource(title:source.kind.rawValue,url:try source.endpoint().absoluteString)
            guard let stories=BriefingEngine.parse(bytes,source:feed) else{throw DeskError("无法解析订阅。")}
            return stories.compactMap{row in
                guard let url=row.link else{return nil}
                var address=url.absoluteString
                if source.kind == .arxiv {
                    guard url.host=="arxiv.org" else{return nil}
                    if url.path.hasPrefix("/pdf/") {address=address.replacingOccurrences(of:"/pdf/",with:"/abs/")}
                }
                return make(row.title,row.summary,link(address),row.date)
            }
        }
        let json=try JSONSerialization.jsonObject(with:bytes)
        if source.kind == .crossref {
            guard let root=json as? [String:Any],let body=root["message"] as? [String:Any],
                  let works=body["items"] as? [[String:Any]] else{throw DeskError("返回格式异常。")}
            let words=source.term.split(whereSeparator:\.isWhitespace).map(String.init).filter{$0.count>=2}
            return works.compactMap{work in
                guard let title=(work["title"] as? [String])?.first,
                      let doi=DOI(work["DOI"] as? String) else{return nil}
                let abstract=work["abstract"] as? String ?? ""
                guard words.isEmpty || words.contains(where:{(title+" "+abstract).localizedCaseInsensitiveContains($0)}) else{return nil}
                let pub=work["published"] as? [String:Any]
                let parts=(pub?["date-parts"] as? [[Int]])?.first ?? []
                var date:Date?
                if parts.count>=3 {date=Calendar(identifier:.gregorian).date(from:DateComponents(year:parts[0],month:parts[1],day:parts[2]))}
                return make(title,abstract,link("https://doi.org/"+doi),date,doi:doi)
            }
        }
        guard let list=json as? [[String:Any]] else{throw DeskError("来源格式异常。")}
        if source.kind == .github {
            return list.compactMap{entry in
                guard let version=entry["tag_name"] as? String,let ref=entry["html_url"] as? String,let url=link(ref),url.host=="github.com" else{return nil}
                let date=(entry["published_at"] as? String).flatMap(BriefingEngine.date)
                return make(source.term+" · "+version,entry["body"] as? String ?? "",url,date)
            }
        }
        return list.compactMap{entry in
            guard let data=entry["data"] as? [String:Any],let title=data["title"] as? String,
                  let key=entry["key"] as? String,key.range(of:"^[A-Z0-9]{8}$",options:.regularExpression) != nil else{return nil}
            let date=(data["dateModified"] as? String).flatMap(BriefingEngine.date)
            return make(title,data["abstractNote"] as? String ?? "",URL(string:"zotero://select/library/items/"+key),date,doi:DOI(data["DOI"] as? String))
        }
    }

    // Only local files with safe extensions. Never walk packages, hidden folders or symlinks.
    static func scan(_ source:ResearchSource)throws->[ResearchPaper] {
        let root=URL(fileURLWithPath:source.term,isDirectory:true).standardizedFileURL
        guard root.path != "/",root.resolvingSymlinksInPath().path==root.path,
              FileManager.default.isReadableFile(atPath:root.path) else{throw DeskError("无法读取目录，请重新选择。")}
        let keys:Set<URLResourceKey>=[.contentModificationDateKey,.isRegularFileKey,.isDirectoryKey,.isSymbolicLinkKey,.fileSizeKey,.isUbiquitousItemKey,.ubiquitousItemDownloadingStatusKey]
        guard let list=FileManager.default.enumerator(at:root,includingPropertiesForKeys:Array(keys),options:[.skipsPackageDescendants,.skipsHiddenFiles]) else{
            throw DeskError("无法访问目录。")
        }
        var rows=[(URL,Date?,Int)]()
        var visited=0
        while visited<1500,let url=list.nextObject() as? URL {
            visited+=1
            try Task.checkCancellation()
            guard let info=try? url.resourceValues(forKeys:keys) else{continue}
            if info.isSymbolicLink==true || list.level>5 {
                if info.isDirectory==true {list.skipDescendants()}
                continue
            }
            if info.isUbiquitousItem==true && info.ubiquitousItemDownloadingStatus == .notDownloaded {continue}
            guard info.isRegularFile==true,["pdf","md","txt","tex","rst"].contains(url.pathExtension.lowercased()),
                  !AssistantPrivacy.containsSecret(url.lastPathComponent) else{continue}
            rows.append((url,info.contentModificationDate,info.fileSize ?? 0))
        }
        let sorted=rows.sorted{($0.1 ?? .distantPast)>($1.1 ?? .distantPast)}
        var result=[ResearchPaper]()
        for (file,stamp,bytes) in sorted.prefix(60) {
            try Task.checkCancellation()
            guard file.resolvingSymlinksInPath().path.hasPrefix(root.path+"/") else{continue}
            let row=autoreleasepool { ()->ResearchPaper in
                var title=file.deletingPathExtension().lastPathComponent,snippet=""
                if file.pathExtension.lowercased()=="pdf" {
                    if bytes<12_000_000,let pdf=PDFDocument(url:file),!pdf.isLocked,pdf.pageCount>0 {
                        if let heading=pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String,!heading.isEmpty,!AssistantPrivacy.containsSecret(heading) {
                            title=heading
                        }
                        snippet=String((pdf.page(at:0)?.string ?? "").prefix(1400))
                    }
                } else if let handle=try? FileHandle(forReadingFrom:file) {
                    defer{try? handle.close()}
                    if let data=try? handle.read(upToCount:4096) {snippet=String(decoding:data,as:UTF8.self)}
                }
                let preview=AssistantPrivacy.containsSecret(snippet) ? "":String(BriefingEngine.clean(snippet).prefix(340))
                return ResearchPaper(source:source.id,url:file,title:String(title.prefix(180)),abstract:preview,date:stamp,doi:nil)
            }
            result.append(row)
        }
        return result
    }
}
