import Foundation
import CryptoKit

enum ModelService:String,CaseIterable {
    case openai,deepseek,anthropic,gemini,openrouter,siliconflow,ollama,custom
    var title:String {
        switch self {
        case .openai:return "OpenAI"
        case .deepseek:return "DeepSeek"
        case .anthropic:return "Anthropic · Claude"
        case .gemini:return "Google · Gemini"
        case .openrouter:return "OpenRouter"
        case .siliconflow:return "硅基流动 · 中国站"
        case .ollama:return "Ollama · 本机"
        case .custom:return "自定义模型服务"
        }
    }
    var base:String {
        switch self {
        case .openai:return "https://api.openai.com/v1"
        case .deepseek:return "https://api.deepseek.com"
        case .anthropic:return "https://api.anthropic.com/v1"
        case .gemini:return "https://generativelanguage.googleapis.com/v1beta"
        case .openrouter:return "https://openrouter.ai/api/v1"
        case .siliconflow:return "https://api.siliconflow.cn/v1"
        case .ollama:return "http://127.0.0.1:11434/v1"
        case .custom:return ""
        }
    }
    var common:[String] {
        switch self {
        case .openai:return ["gpt-5.4-mini"]
        case .deepseek:return ["deepseek-flash","deepseek-v4-pro"]
        default:return []
        }
    }
    var optionalKey:Bool {self == .ollama || self == .custom}
}

enum ModelWire:String,CaseIterable,Codable {
    case automatic, responses, chat, anthropic, gemini
    var title:String {
        switch self {
        case .automatic:return "自动识别"
        case .responses:return "OpenAI Responses"
        case .chat:return "OpenAI Chat Completions 兼容"
        case .anthropic:return "Anthropic Messages"
        case .gemini:return "Gemini 原生"
        }
    }
}
struct ModelEndpoint:Equatable {
    let service:ModelService,base:URL
    let wire:ModelWire
    let automatic:Bool
    let options:[String:String]
    let catalogBase:URL
    static var openAI:Self {try! Self(.openai)}
    init(_ service:ModelService,custom:String="",wire selected:ModelWire = .automatic,options:[String:String]=[:])throws {
        self.options=options
        automatic=selected == .automatic
        self.service=service
        let raw=(service == .custom ? custom:service.base).trimmingCharacters(in:.whitespacesAndNewlines)
        guard !AssistantPrivacy.containsSecret(raw),var c=URLComponents(string:raw),let host=c.host,!host.isEmpty,c.user==nil,c.password==nil,
              c.query==nil,c.fragment==nil,!raw.contains("\\"),!raw.contains("%"),!raw.contains(".."),
              c.scheme?.lowercased()=="https" || (c.scheme?.lowercased()=="http" && Self.isLoopback(host))
        else{throw DeskError("请填写服务商的 HTTPS API 基础地址，或这台 Mac 的 HTTP 回环地址。")}
        c.scheme=c.scheme?.lowercased();c.host=host.lowercased()
        var path=c.path
        while path.hasSuffix("/"){path.removeLast()}
        var inferred:ModelWire = service == .openai ? .responses:service == .anthropic ? .anthropic:service == .gemini ? .gemini:.chat
        for (suffix,mode) in [("/chat/completions",ModelWire.chat),("/responses",.responses),("/messages",.anthropic),("/models",.automatic)] where path.hasSuffix(suffix) {path=String(path.dropLast(suffix.count));if mode != .automatic{inferred=mode};break}
        self.wire=selected == .automatic ? inferred:selected
        if service == .gemini && self.wire == .chat {path="/v1beta/openai"}
        if service == .custom && path.isEmpty {path=self.wire == .gemini ? "/v1beta":"/v1"}
        guard
              !raw.contains(" "),c.port.map({(1...65535).contains($0)}) ?? true else{throw DeskError("请填写基础地址，例如 https://example.com/v1。")}
        c.path=path
        guard let url=c.url else{throw DeskError("API 基础地址无效。")};base=url
        let modelPath=options["models"]?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        let catalog=modelPath.isEmpty ? url.appendingPathComponent("models"):(modelPath.hasPrefix("http") ? URL(string:modelPath):url.appendingPathComponent(modelPath.trimmingCharacters(in:CharacterSet(charactersIn:"/"))))
        guard !AssistantPrivacy.containsSecret(modelPath),let catalog,catalog.scheme==url.scheme,catalog.host==url.host,catalog.port==url.port,catalog.user==nil,catalog.password==nil,catalog.query==nil,catalog.fragment==nil else{throw DeskError("模型目录需属于同一个服务地址。")}
        catalogBase=catalog
        let version=options["version"] ?? "";guard !AssistantPrivacy.containsSecret(version),version.isEmpty || version.range(of:"^[A-Za-z0-9._-]{1,64}$",options:.regularExpression) != nil else{throw DeskError("API 版本参数格式无效。")}
    }
    static func isLoopback(_ host:String)->Bool {["localhost","127.0.0.1","::1","[::1]"].contains(host.lowercased())}
    var scope:String {
        if service != .custom{return service.rawValue}
        let hash=SHA256.hash(data:Data(base.absoluteString.utf8)).map{String(format:"%02x",$0)}.joined()
        return "custom."+hash
    }
    func using(_ wire:ModelWire)throws->Self {try Self(service,custom:base.absoluteString,wire:wire,options:options)}
    var title:String {service == .custom ? (base.host ?? service.title):service.title}
    var catalogID:String {scope+"|"+wire.rawValue+"|"+options.sorted{$0.key<$1.key}.map{$0.key+"="+$0.value}.joined(separator:"&")}
    func url(_ operation:String)->URL {
        let raw=operation=="models" ? catalogBase:base.appendingPathComponent(operation)
        guard let version=options["version"],!version.isEmpty else{return raw}
        var c=URLComponents(url:raw,resolvingAgainstBaseURL:false)!;c.queryItems=[URLQueryItem(name:"api-version",value:version)];return c.url!
    }
    func allows(_ r:URLRequest)->Bool {
        guard let u=r.url,var c=URLComponents(url:u,resolvingAgainstBaseURL:false) else{return false}
        let query=c.queryItems ?? [];c.query=nil
        let method=r.httpMethod ?? "GET"
        var selected=URLComponents(url:url("models"),resolvingAgainstBaseURL:false)!;selected.query=nil
        if method=="GET",c.url==selected.url {
            return query.allSatisfy{($0.name=="api-version" && $0.value==options["version"]) || ["limit","after_id","after","pageToken","pageSize","output_modalities","sub_type"].contains($0.name)}
        }
        guard method=="POST",query.allSatisfy({$0.name=="api-version" && $0.value==options["version"]}) else{return false}
        if wire == .anthropic {return u==url("messages")}
        if wire == .gemini {
            let leaf=u.lastPathComponent,suffix=":generateContent"
            return leaf.hasSuffix(suffix) && Self.googleID(String(leaf.dropLast(suffix.count))) && u==url("models/"+leaf)
        }
        return u==url("chat/completions") || (wire == .responses && u==url("responses"))
    }
    func authorize(_ request:inout URLRequest,key:String) {
        let auth=options["auth"] ?? "automatic"
        if auth=="none"{return}
        if ["api-key","x-api-key","x-goog-api-key"].contains(auth){if !key.isEmpty{request.setValue(key,forHTTPHeaderField:auth)};return}
        if auth=="bearer"{if !key.isEmpty{request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")};return}
        if wire == .anthropic {
            request.setValue("2023-06-01",forHTTPHeaderField:"anthropic-version")
            if !key.isEmpty{request.setValue(key,forHTTPHeaderField:"x-api-key")}
        }else if wire == .gemini {if !key.isEmpty {request.setValue(key,forHTTPHeaderField:"x-goog-api-key")}}
        else if service != .ollama && !key.isEmpty {request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")}
    }
    static func googleID(_ id:String)->Bool {id.range(of:#"^[A-Za-z0-9][A-Za-z0-9._-]{0,175}$"#,options:.regularExpression) != nil}
    func credential(_ raw:String)throws->String {
        if service == .ollama{return ""}
        var value=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.hasPrefix("\u{60}"),value.hasSuffix("\u{60}"),value.count>2 {value=String(value.dropFirst().dropLast())}
        if value.hasPrefix("sk-"){
            value=value.replacingOccurrences(of:"\\_",with:"_").replacingOccurrences(of:"\\-",with:"-")
        }
        if value.isEmpty && service.optionalKey{return ""}
        guard !value.isEmpty,value.utf8.count<=1024,value.utf8.allSatisfy({(33...126).contains($0)}),
              !value.contains("\\"),!value.contains("\""),!value.contains("\u{60}") else{throw DeskError("密钥格式有误。请从服务商控制台直接复制，只粘贴密钥本身。")}
        let other=(value.hasPrefix("sk-proj-") && service != .openai) || (value.hasPrefix("sk-ant-") && service != .anthropic) || (value.hasPrefix("sk-or-") && service != .openrouter) || (value.hasPrefix("AIza") && service != .gemini)
        if service != .custom && other {throw DeskError("这串密钥的前缀属于另一家服务商。请切换服务商或使用当前服务商签发的密钥。")}
        return value
    }
}

struct CatalogModel:Equatable,Sendable {let id:String,name:String}
struct ModelAPIError:LocalizedError {
    let status:Int,code:String,type:String,param:String,service:String
    let list:Bool
    let suggestedWire:ModelWire?
    private let compatibility:Bool
    init(_ status:Int,_ body:Data,endpoint:ModelEndpoint,list:Bool=false) {
        self.status=status;service=endpoint.title;self.list=list
        let json=(try? JSONSerialization.jsonObject(with:body)) as? [String:Any]
        let e=json?["error"] as? [String:Any] ?? [:]
        let detail=(e["details"] as? [[String:Any]])?.compactMap{$0["reason"] as? String}.first
        code=(e["code"] as? String ?? detail ?? "").lowercased();type=(e["type"] as? String ?? e["status"] as? String ?? "").lowercased()
        param=(e["param"] as? String ?? "").lowercased()
        let message=(e["message"] as? String ?? "").lowercased()
        if [400,404,422].contains(status),message.contains("responses"),message.contains("only") || message.contains("requires"){suggestedWire = .responses}
        else if [400,404,422].contains(status),message.contains("responses"),message.contains("unsupported") || message.contains("not support"){suggestedWire = .chat}
        else{suggestedWire=nil}
        compatibility=(status==400 || status==404 || status==422) &&
            (param.hasPrefix("text.format") || param=="response_format" || ((message.contains("not supported") || message.contains("does not support") || message.contains("unsupported")) && (message.contains("schema") || message.contains("responses") || message.contains("endpoint") || message.contains("response_format"))))
    }
    var retryWithChat:Bool {compatibility}
    var errorDescription:String? {
        let why:String
        switch status {
        case 400 where code=="invalid_api_key" || code=="api_key_invalid":why="密钥无效。请从该服务商控制台复制新密钥。"
        case 401:why="密钥验证失败。请核对服务商并替换已失效的密钥。"
        case 402:why="账户余额不足，请检查该服务商的 API 余额。"
        case 403 where code.contains("region") || code.contains("country"):why="该服务商限制了此地区的访问。"
        case 403:why=list ? "密钥没有读取模型目录的权限。请检查项目与密钥的模型读取权限。":"当前密钥没有调用所选模型的权限。请检查项目权限或换一个模型。"
        case 404:why=list ? "没有找到模型目录，请核对 API 基础地址。":"项目无法访问所选模型，请刷新目录后重选。"
        case 429 where [code,type].contains(where:{$0.contains("quota") || $0.contains("spend_limit") || $0.contains("billing")}):why="API 额度或消费上限已用完，请检查该项目的余额和限额。"
        case 429:why="请求受到限制，请稍后再试，并检查账户的速率与额度。"
        case 400,422:why="服务商未接受这类文本请求，请刷新列表或选择其他对话模型。"
        case 500...599:why="服务商暂时不可用，请稍后重试。"
        default:why="服务商未完成此次请求。"
        }
        return "\(service)（HTTP \(status)）"+why
    }
}

struct ModelCatalog {
    let send:WhaleTransport?
    init(send:WhaleTransport?=nil){self.send=send}
    func request(_ r:URLRequest,endpoint:ModelEndpoint,limit:Int) async throws -> (Data,Int) {
        guard endpoint.allows(r) else{throw DeskError("请求地址与选定的服务商不一致。")}
        if let send{return try await send(r,limit)}
        return try await AssistantHTTP.shared.modelRequest(r,endpoint:endpoint,ceiling:limit)
    }
    static func snapshot(_ bytes:Data)throws->[CatalogModel] {
        guard bytes.count<=12*1024*1024 else{throw DeskError("模型目录文件过大。")}
        let raw=try JSONSerialization.jsonObject(with:bytes)
        let dict=raw as? [String:Any]
        let values=(dict?["data"] ?? dict?["models"] ?? dict?["model_list"] ?? raw) as? [Any] ?? []
        var result=[String:CatalogModel]()
        for value in values {
            let row=value as? [String:Any] ?? [:]
            let original=value as? String ?? row["id"] as? String ?? row["model"] as? String ?? row["name"] as? String ?? ""
            let id=original.hasPrefix("models/") ? String(original.dropFirst(7)):original
            guard validID(id) else{continue}
            let name=row["display_name"] as? String ?? row["displayName"] as? String ?? id
            result[id]=CatalogModel(id:id,name:AssistantPrivacy.containsSecret(name) ? id:String(name.prefix(120)))
        }
        guard !result.isEmpty else{throw DeskError("文件里没有可选择的模型目录。")}
        return result.values.sorted{$0.id.localizedStandardCompare($1.id) == .orderedAscending}
    }
    static func validID(_ id:String)->Bool {
        !AssistantPrivacy.containsSecret(id) && id.range(of:#"^[A-Za-z0-9][A-Za-z0-9._:/+@-]{0,254}$"#,options:.regularExpression) != nil
    }
    private func textModel(_ row:[String:Any],id:String)->Bool {
        let arch=row["architecture"] as? [String:Any]
        if let modes=(arch?["output_modalities"] ?? row["output_modalities"]) as? [String],!modes.isEmpty{return modes.contains("text")}
        let s=id.lowercased()
        return !["embedding","rerank","moderation","transcribe","whisper","tts-","-tts","gpt-image","imagegen","-image-generation","imagen-","dall-e","sora-","veo-","realtime","-audio","deep-research","computer-use-preview"].contains(where:s.contains) && !["babbage-002","davinci-002"].contains(s)
    }
    func models(_ endpoint:ModelEndpoint,key:String) async throws->[CatalogModel] {
        let credential=try (key.isEmpty && endpoint.service == .openrouter ? "":endpoint.credential(key))
        var items:[String:CatalogModel]=[:],cursor:URLQueryItem?,seen=Set<String>()
        for _ in 0..<32 {
            try Task.checkCancellation()
            var c=URLComponents(url:endpoint.url("models"),resolvingAgainstBaseURL:false)!
            var query:[URLQueryItem]=c.queryItems ?? []
            if endpoint.wire == .anthropic {query.append(URLQueryItem(name:"limit",value:"100"))}
            if endpoint.wire == .gemini {query.append(URLQueryItem(name:"pageSize",value:"100"))}
            if endpoint.service == .openrouter {query.append(URLQueryItem(name:"output_modalities",value:"text"))}
            if endpoint.service == .siliconflow {query.append(URLQueryItem(name:"sub_type",value:"chat"))}
            if let cursor {query.append(cursor)};if !query.isEmpty {c.queryItems=query}
            var req=URLRequest(url:c.url!);endpoint.authorize(&req,key:credential)
            let (body,status)=try await request(req,endpoint:endpoint,limit:12*1024*1024)
            guard status==200 else{throw ModelAPIError(status,body,endpoint:endpoint,list:true)}
            guard let result=(try? JSONSerialization.jsonObject(with:body)) as? [String:Any],
                  let rows=result[endpoint.wire == .gemini ? "models":"data"] as? [[String:Any]] else{throw DeskError("目录格式与此接口不匹配，请检查服务地址。")}
            for row in rows {
                let id:String
                if endpoint.wire == .gemini {
                    guard let name=row["name"] as? String,name.hasPrefix("models/"),let methods=row["supportedGenerationMethods"] as? [String],methods.contains("generateContent") else{continue}
                    id=String(name.dropFirst(7));guard ModelEndpoint.googleID(id) else{continue}
                }else{guard let name=row["id"] as? String else{continue};id=name}
                guard Self.validID(id),textModel(row,id:id) else{continue}
                let name=(row["displayName"] ?? row["display_name"] ?? row["name"]) as? String ?? id
                let clean=String(name.filter{!$0.isNewline}.prefix(120))
                items[id]=CatalogModel(id:id,name:clean.isEmpty || AssistantPrivacy.containsSecret(clean) ? id:clean)
            }
            let token=result["nextPageToken"] as? String ?? result["next_page_token"] as? String
            if let token,!token.isEmpty {cursor=URLQueryItem(name:"pageToken",value:token)}
            else if result["has_more"] as? Bool==true,let id=(result["last_id"] as? String ?? rows.last?["id"] as? String) {cursor=URLQueryItem(name:endpoint.wire == .anthropic ? "after_id":"after",value:id)}
            else {
                guard !items.isEmpty else{throw DeskError("目录已连接，当前没有可选的对话模型。请检查项目权限或本机已下载的模型。")}
                return items.values.sorted{$0.id.localizedStandardCompare($1.id) == .orderedAscending}
            }
            guard let value=cursor?.value,seen.insert(value).inserted else{break}
        }
        throw DeskError("模型目录分页未完成，请稍后刷新。")
    }
}
