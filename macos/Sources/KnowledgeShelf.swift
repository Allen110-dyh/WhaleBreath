import SwiftUI

struct KnowledgeShelf: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host:LifeHost
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            let rows=host.planStore.state.capsules.filter(\.saved).reversed()
            if rows.isEmpty {
                Text(L("收藏的新闻原文和对话资料会保存在这里。")).font(.callout).foregroundStyle(.secondary)
            }
            ForEach(rows){card in
                VStack(alignment:.leading,spacing:7){
                    Text(card.collectedFrom ?? card.topic).font(.caption).foregroundStyle(.secondary)
                    Text(card.title).font(.headline)
                    Text(card.text).font(.callout)
                    HStack {
                        if let url=card.source {
                            Link(L("原文"),destination:url)
                            Button(L("加入阅读待办")){Task{await host.captureReference(AgentReference(url:url,title:card.title,summary:card.text),reading:true,origin:card.topic)}}
                        }
                        Button(L(host.silent() ? "精读":"精听")){host.listenCapsule(card)}
                        Button(L("取消收藏")){host.toggleCapsule(card.id)}
                        Button(L("继续追问")){
                            host.drawer=true
                            let ref=card.source.map{AgentReference(url:$0,title:card.title,summary:card.text)}
                            host.assistant.showLocalRecord(card.title+"\n"+card.text,reference:ref,forDiscussion:true)
                            host.submit("根据刚才这条资料解释一个最重要的概念，给一个能用上的例子。")
                        }
                    }.buttonStyle(.borderless).font(.caption)
                }.padding(9).background(.thinMaterial,in:RoundedRectangle(cornerRadius:8))
            }
        }
    }
}
