import Foundation

@main struct Check {
    @MainActor static func main() async throws {
        let temporary=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:temporary)}
        let host=await LifeHost.loaded(store:DiskStore(directory:temporary),simulatedActivity:{ _ in ActivitySample(idle:300) })
        precondition(!host.settings.cloudEnabled && !host.settings.assistantKeySaved)
        precondition(!host.settings.shareAssistantSummary && !host.settings.useActivityWatch)
        precondition(!host.briefPrefs.collectsNews && !host.foregroundPrefs.enabled)
        let state=host.planStore.state
        precondition(state.projects.isEmpty && state.memory.entries.isEmpty && (state.milestones ?? []).isEmpty)
        precondition(host.life.notes.isEmpty && host.life.weatherCity==nil)
        precondition(state.items.allSatisfy{$0.purpose != nil})
        try await host.planStore.apply("测试") {
            $0.projects.append(LifeProject(title:"示例",domain:.research,colorHex:"228855",goal:"4月交稿；3月校验"))
        }
        let reopened=await LifeHost.loaded(store:DiskStore(directory:temporary),simulatedActivity:{ _ in ActivitySample(idle:300) })
        precondition(ResearchGoalLine.lines(reopened.planStore.state.projects.first?.goal).map(\.body)==["校验","交稿"])
        precondition(reopened.planStore.state.items==state.items)
        print("PASS public defaults, isolated project persistence, timeline order and unchanged tasks")
        try await checkWireAdapters()
    }
}

private actor WireProbe {
    let wire:ModelWire
    var count=0
    init(_ wire:ModelWire){self.wire=wire}
    func reply(_ req:URLRequest)throws->(Data,Int){
        count+=1
        let body=try JSONSerialization.jsonObject(with:req.httpBody!) as! [String:Any]
        let first=count==1
        var result:[String:Any]
        switch wire {
        case .responses:
            precondition(req.url!.path.hasSuffix("/responses"))
            precondition(req.value(forHTTPHeaderField:"Authorization")=="Bearer fixture-token")
            if first {result=["output":[["type":"function_call","name":"get_app_status","call_id":"c1","arguments":"{}"]]]}
            else {result=["output":[["type":"message","role":"assistant","content":[["type":"output_text","text":"已核对"]]]]]}
        case .chat:
            precondition(req.url!.path.hasSuffix("/chat/completions"))
            var message:[String:Any]=["role":"assistant","content":"已核对"]
            if first {message["content"]=NSNull();message["tool_calls"]=[["id":"c1","type":"function","function":["name":"get_app_status","arguments":"{}"]]]}
            else {
                let rows=body["messages"] as! [[String:Any]]
                precondition(rows.last?["role"] as? String=="tool")
                precondition(rows.last?["tool_call_id"] as? String=="c1")
            }
            result=["choices":[["message":message,"finish_reason":first ? "tool_calls":"stop"]]]
        case .anthropic:
            precondition(req.url!.path.hasSuffix("/messages"))
            precondition(req.value(forHTTPHeaderField:"x-api-key")=="fixture-token")
            let parts:[[String:Any]]=first ? [["type":"tool_use","id":"c1","name":"get_app_status","input":[:]]]:[["type":"text","text":"已核对"]]
            if !first{
                let rows=body["messages"] as! [[String:Any]]
                let content=rows.last!["content"] as! [[String:Any]]
                precondition(content.first?["type"] as? String=="tool_result")
            }
            result=["content":parts,"stop_reason":first ? "tool_use":"end_turn"]
        case .gemini:
            precondition(req.url!.path.hasSuffix(":generateContent"))
            precondition(req.value(forHTTPHeaderField:"x-goog-api-key")=="fixture-token")
            let json=first ? "{\"calls\":[{\"name\":\"get_app_status\",\"arguments\":{}}]}":"{\"reply\":\"已核对\"}"
            result=["candidates":[["finishReason":"STOP","content":["role":"model","parts":[["text":json]]]]]]
        default:preconditionFailure()
        }
        if wire == .responses {result["status"]="completed"}
        return (try JSONSerialization.data(withJSONObject:result),200)
    }
}
@MainActor private func checkWireAdapters()async throws {
    for wire in [ModelWire.responses,.chat,.anthropic,.gemini]{
        let endpoint=try ModelEndpoint(.custom,custom:"https://provider.example/v1",wire:wire)
        let probe=WireProbe(wire)
        let send:WhaleTransport={request,_ in try await probe.reply(request)}
        let client=ResponsesClient(transport:send)
        let tool=AgentTools.functions.first{$0["name"] as? String=="get_app_status"}!
        let access=ModelAccess(model:"fixture-model",key:"fixture-token",endpoint:endpoint)
        var input:[[String:Any]]=[["role":"user","content":"现在什么状态"]]
        let first=try await client.turn(access:access,instructions:"使用工具查询，返回结果后答复。",input:input,tools:[tool])
        guard let call=first.outputs.first(where:{$0["type"] as? String=="function_call"}),let id=call["call_id"] as? String else{preconditionFailure("missing function call")}
        input += first.outputs
        input.append(["type":"function_call_output","call_id":id,"output":"{\"mode\":\"工作中\"}"])
        let final=try await client.turn(access:access,instructions:"使用工具查询，返回结果后答复。",input:input,tools:[tool])
        precondition(final.text=="已核对")
    }
    for path in ["chat/completions","responses","messages"] {
        let endpoint=try ModelEndpoint(.custom,custom:"https://provider.example/v1/"+path)
        precondition(endpoint.base.absoluteString=="https://provider.example/v1")
    }
    let configured=try ModelEndpoint(.custom,custom:"https://provider.example/v1",options:["auth":"api-key","models":"catalog","version":"2026-11-01"])
    var request=URLRequest(url:configured.url("models"));configured.authorize(&request,key:"fixture-token")
    precondition(request.value(forHTTPHeaderField:"api-key")=="fixture-token")
    precondition(request.value(forHTTPHeaderField:"Authorization")==nil)
    precondition(configured.url("models").absoluteString=="https://provider.example/v1/catalog?api-version=2026-11-01")
    for raw in [#"["fixture-a","fixture-b"]"#,#"{"data":[{"id":"fixture-a"},{"id":"fixture-b"}]}"#,#"{"models":[{"name":"models/fixture-a"},{"model":"fixture-b"}]}"#] {
        let imported=try ModelCatalog.snapshot(Data(raw.utf8));precondition(imported.count==2)
    }
    print("PASS four API protocols, authenticated tool calls, follow-up results, catalog import and full endpoint URLs")
}
