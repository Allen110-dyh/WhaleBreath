import Foundation

/// Provider adapters keep the application tools and transaction loop unchanged.
private actor WireCapabilities {
    static let shared=WireCapabilities()
    private var jsonModels=Set<String>()
    func prefersJSON(_ key:String)->Bool {jsonModels.contains(key)}
    func remember(_ key:String){jsonModels.insert(key)}
}
struct WireAgent {
    let transport:WhaleTransport?
    static func messages(_ input:[[String:Any]])->[[String:Any]] {
        var result=[[String:Any]](),seen=Set<String>()
        for value in input {
            let type=value["type"] as? String
            if type=="wire_message",let message=value["message"] as? [String:Any] {
                result.append(message)
                for row in message["tool_calls"] as? [[String:Any]] ?? [] {if let id=row["id"] as? String {seen.insert(id)}}
                for row in message["content"] as? [[String:Any]] ?? [] where row["type"] as? String=="tool_use" {
                    if let id=row["id"] as? String {seen.insert(id)}
                }
            } else if type=="function_call_output" {
                result.append(["role":"tool","tool_call_id":value["call_id"] ?? "","content":value["output"] ?? ""])
            } else if type=="function_call",let id=value["call_id"] as? String,!seen.contains(id) {
                let call:[String:Any]=["id":id,"type":"function","function":["name":value["name"] ?? "","arguments":value["arguments"] ?? "{}"]]
                if result.last?["role"] as? String=="assistant" {
                    var last=result.removeLast();var calls=last["tool_calls"] as? [[String:Any]] ?? [];calls.append(call);last["tool_calls"]=calls;result.append(last)
                } else {result.append(["role":"assistant","content":"","tool_calls":[call]])}
                seen.insert(id)
            } else if let role=value["role"] as? String {
                let text=value["content"] as? String ?? (value["content"] as? [[String:Any]] ?? []).compactMap{$0["text"] as? String}.joined()
                result.append(["role":role,"content":text])
            }
        }
        return result
    }

    func turn(access:ModelAccess,instructions:String,input:[[String:Any]],tools:[[String:any Sendable]])async throws->ResponseTurn {
        let endpoint=access.endpoint
        let capability=endpoint.base.absoluteString+"|"+endpoint.wire.rawValue+"|"+access.model
        let cachedJSON=await WireCapabilities.shared.prefersJSON(capability)
        if endpoint.wire == .gemini || cachedJSON {return try await fallback(access:access,instructions:instructions,input:input,tools:tools)}
        let definitions=tools.filter{$0["type"] as? String=="function"}.map{$0.mapValues{$0 as Any}}
        let messages=Self.messages(input)
        let claude=endpoint.wire == .anthropic
        var body:[String:Any]=["model":access.model,"messages":[["role":"system","content":instructions]]+messages,
            "tools":definitions.map{["type":"function","function":["name":$0["name"] ?? "","description":$0["description"] ?? "","parameters":$0["parameters"] ?? [:]]]},"tool_choice":"auto"]
        if claude {
            var rows=[[String:Any]]()
            for item in messages {
                let role=item["role"] as? String ?? "user"
                if role=="tool" {
                    let part:[String:Any]=["type":"tool_result","tool_use_id":item["tool_call_id"] ?? "","content":item["content"] ?? ""]
                    rows.append(["role":"user","content":[part]])
                } else if item["content"] is [[String:Any]] {rows.append(item)}
                else {
                    var parts=[[String:Any]]()
                    if let text=item["content"] as? String,!text.isEmpty {parts.append(["type":"text","text":text])}
                    for call in item["tool_calls"] as? [[String:Any]] ?? [] {
                        let f=call["function"] as? [String:Any] ?? [:]
                        let raw=f["arguments"] as? String ?? "{}"
                        let args=(try? JSONSerialization.jsonObject(with:Data(raw.utf8))) as? [String:Any] ?? [:]
                        parts.append(["type":"tool_use","id":call["id"] ?? "","name":f["name"] ?? "","input":args])
                    }
                    if !parts.isEmpty {rows.append(["role":role,"content":parts])}
                }
            }
            body=["model":access.model,"system":instructions,"messages":rows,"max_tokens":4096,
                  "tools":definitions.map{["name":$0["name"] ?? "","description":$0["description"] ?? "","input_schema":$0["parameters"] ?? [:]]}]
        }
        var request=URLRequest(url:endpoint.url(claude ? "messages":"chat/completions"))
        request.httpMethod="POST";request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        endpoint.authorize(&request,key:try endpoint.credential(access.key))
        request.httpBody=try JSONSerialization.data(withJSONObject:body)
        let (data,status)=try await ModelCatalog(send:transport).request(request,endpoint:endpoint,limit:8*1024*1024)
        if [400,404,422].contains(status),
           let error=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any],
           String(describing:error["error"] ?? "").lowercased().contains("tool") {
            await WireCapabilities.shared.remember(capability)
            return try await fallback(access:access,instructions:instructions,input:input,tools:tools)
        }
        guard status==200 else{throw ModelAPIError(status,data,endpoint:endpoint)}
        guard let response=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any] else{throw DeskError("模型返回格式无效。")}
        var reply="",outputs=[[String:Any]]()
        if claude {
            let content=response["content"] as? [[String:Any]] ?? []
            outputs.append(["type":"wire_message","message":["role":"assistant","content":content]])
            for part in content {
                if part["type"] as? String=="text" {reply += part["text"] as? String ?? ""}
                if part["type"] as? String=="tool_use" {
                    let bytes=try JSONSerialization.data(withJSONObject:part["input"] ?? [:],options:.sortedKeys)
                    outputs.append(["type":"function_call","name":part["name"] ?? "","call_id":part["id"] ?? "","arguments":String(decoding:bytes,as:UTF8.self)])
                }
            }
        } else {
            let choice=(response["choices"] as? [[String:Any]])?.first ?? [:]
            guard let message=choice["message"] as? [String:Any] else{throw DeskError("没有收到完整的模型消息。")}
            outputs.append(["type":"wire_message","message":message])
            reply=message["content"] as? String ?? (message["content"] as? [[String:Any]] ?? []).filter{$0["type"] as? String != "reasoning"}.compactMap{$0["text"] as? String}.joined()
            for call in message["tool_calls"] as? [[String:Any]] ?? [] {
                let function=call["function"] as? [String:Any] ?? [:]
                let arguments=function["arguments"] as? String ?? ((try? JSONSerialization.data(withJSONObject:function["arguments"] ?? [:])).map{String(decoding:$0,as:UTF8.self)} ?? "{}")
                outputs.append(["type":"function_call","name":function["name"] ?? "","call_id":call["id"] ?? "","arguments":arguments])
            }
        }
        for call in outputs where call["type"] as? String=="function_call" {
            guard let raw=call["arguments"] as? String,((try? JSONSerialization.jsonObject(with:Data(raw.utf8))) as? [String:Any]) != nil else{throw IncompleteToolArguments()}
        }
        guard !reply.isEmpty || outputs.contains(where:{$0["type"] as? String=="function_call"}) else{throw DeskError("模型未返回操作或完整答复。")}
        return ResponseTurn(text:reply,references:[],outputs:outputs)
    }

    private func fallback(access:ModelAccess,instructions:String,input:[[String:Any]],tools:[[String:any Sendable]])async throws->ResponseTurn {
        let spec=String(decoding:try JSONSerialization.data(withJSONObject:tools),as:UTF8.self)
        let policy=instructions+"\n以 JSON 返回 {\"calls\":[{\"name\":\"工具名\",\"arguments\":{}}]} 或 {\"reply\":\"简短答复\"}。工具目录 "+spec
        let messages=Self.messages(input).map { item -> [String:String] in
            let role=item["role"] as? String ?? "user"
            if role=="tool" {return ["role":"user","content":"本机工具结果 "+String(describing:item["content"] ?? "")]}
            let raw=item["content"] as? String ?? ""
            let calls=(item["tool_calls"] as? [[String:Any]]).flatMap{try? JSONSerialization.data(withJSONObject:$0)}.map{String(decoding:$0,as:UTF8.self)}
            return ["role":role,"content":raw.isEmpty ? (calls ?? ""):raw]
        }
        let raw=try await ModelPlanner(send:transport).textCompletion(input:messages,instructions:policy,model:access.model,credential:access.key,endpoint:access.endpoint)
        guard let start=raw.firstIndex(of:"{"),let end=raw.lastIndex(of:"}"),
              let value=(try? JSONSerialization.jsonObject(with:Data(raw[start...end].utf8))) as? [String:Any] else {
            return ResponseTurn(text:raw,references:[],outputs:[])
        }
        let outputs=try (value["calls"] as? [[String:Any]] ?? []).map { call -> [String:Any] in
            let args=try JSONSerialization.data(withJSONObject:call["arguments"] ?? [:])
            return ["type":"function_call","name":call["name"] ?? "","call_id":UUID().uuidString,"arguments":String(decoding:args,as:UTF8.self)]
        }
        return ResponseTurn(text:value["reply"] as? String ?? "",references:[],outputs:outputs)
    }
}
