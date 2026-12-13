import SwiftUI

struct NewsSwitch: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host: LifeHost
    var body: some View {
        Toggle(L("自动采集"),isOn:Binding(get:{host.briefPrefs.collectsNews},set:{host.setNewsEnabled($0)}))
            .toggleStyle(.switch).controlSize(.small).fixedSize()
            .accessibilityIdentifier("news.collection")
            .help(L("关闭后停止每日新闻的 AI 检索、订阅抓取和手动刷新。已收藏的资料会保留。"))
    }
}

struct DailyNewsPanel: View {
    @ObservedObject private var localization=AppLanguageState.shared
    let host: LifeHost
    let prefs: BriefPreferences
    let sections: [BriefSection]
    let loading: Bool
    @ViewState private var showLibrary=false
    @ViewState private var more=true
    @ViewState private var showRead=false

    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            CardHeading(title:showLibrary ? "个人资料库":"每日新闻",symbol:showLibrary ? "books.vertical":"newspaper") {
                if !showLibrary {
                    if loading {ProgressView().controlSize(.small)}
                    NewsSwitch(host:host)
                    Divider().frame(height:17).padding(.horizontal,4)
                }
                Button(L(showLibrary ? "返回新闻":"个人资料库")){showLibrary.toggle()}
            }
            if showLibrary {
                KnowledgeShelf(host:host)
            } else {
                HStack(spacing:10) {
                    if prefs.collectsNews {
                        Label(route,systemImage:routeIcon).font(.callout.weight(.medium))
                            .foregroundStyle(.tint).lineLimit(1)
                        if let cached=prefs.cachedAt,prefs.dailyAgentBrief?.day==host.today {
                            Text(String(PlanClock.stamp(Date(timeIntervalSince1970:cached),calendar:host.engine.cal).suffix(5))+" 更新")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                        }
                    } else {
                        Text(L("采集已关闭")).foregroundStyle(.secondary).font(.callout)
                    }
                    Spacer(minLength:4)
                    Button(L("订阅设置")){host.settingsGroup="主题与来源";host.section = .settings}
                    if prefs.collectsNews && !prefs.selection.isEmpty {
                        Button{host.loadBrief(refresh:true)} label:{Label(L("刷新"),systemImage:"arrow.clockwise")}
                            .disabled(loading).help(L("重新检索，可能消耗额外的 API 用量"))
                            .accessibilityIdentifier("news.refresh")
                    }
                }
                if !prefs.collectsNews {
                    note("已停止 AI 新闻检索和订阅抓取。计划、天气和个人资料库照常可用。")
                } else if prefs.selection.isEmpty {
                    note("还没有订阅主题。选好主题后，小鲸会每天整理新消息。")
                } else if sections.isEmpty {
                    note(emptyText)
                } else {
                    let rank=BriefRelevance(prefs:prefs,state:host.planStore.state,
                                            adaptive:host.settings.learningMode == .adaptive,at:Date())
                    let news=NewsSelection(sections:rank.ranked(sections),readIDs:Set(prefs.read.keys))
                    articles(news.highlights)
                    if !news.additional.isEmpty {
                        InlineDetails("更多新闻 · \(news.additional.count)",isExpanded:$more) {
                            if more {articles(news.additional)}
                        }.font(.system(size:14,weight:.medium))
                    }
                    if !news.read.isEmpty {
                        InlineDetails("已读 · \(news.read.count)",isExpanded:$showRead) {
                            if showRead {articles(news.read)}
                        }.font(.system(size:14,weight:.medium))
                    }
                }
            }
        }.lifeCard(compact:true)
    }

    private func articles(_ items:[NewsSelection.Item])->some View {
        ForEach(items) {item in
            if let url=item.story.link,let date=item.story.date {
                Divider()
                NewsArticle(host:host,channel:item.channel.title,story:item.story,url:url,date:date,
                            read:prefs.read[item.id] != nil)
            }
        }
    }
    private func note(_ text:String)->some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal:false,vertical:true).padding(.vertical,5)
    }
    private var emptyText:String {
        if loading {return "正在查找发布方原文…"}
        return "暂无附原文和时间的近期新闻。可稍后刷新，或在订阅设置里调整来源。"
    }
    private var route:String {
        let sources=sections.flatMap(\.stories).compactMap(\.provider)
        if !sources.isEmpty && sources.allSatisfy({$0 == .rss}) {
            return prefs.provider == .rss ? "订阅源":"订阅源补充"
        }
        switch prefs.provider {
        case .openAI,.gemini: return sources.contains(.rss) ? "AI 与订阅源":"AI 联网检索"
        case .rss:return "订阅源"
        default:return prefs.provider.title
        }
    }
    private var routeIcon:String {route.hasPrefix("AI") ? "sparkles":"dot.radiowaves.left.and.right"}
}

private struct NewsArticle:View {
    @ObservedObject private var localization=AppLanguageState.shared
    @Environment(\.openURL) private var openURL
    let host:LifeHost
    let channel:String
    let story:StoredStory
    let url:URL
    let date:Date
    let read:Bool

    var body:some View {
        let ref=AgentReference(url:url,title:story.title,summary:story.summary)
        let identity=ReferenceShelf.identity(url)
        let saved=host.planStore.state.capsules.contains{$0.saved && $0.source.map(ReferenceShelf.identity)==identity}
        return VStack(alignment:.leading,spacing:5) {
            HStack(spacing:9) {
                Text(channel).fontWeight(.semibold).lineLimit(1)
                    .foregroundStyle(.tint).padding(.horizontal,8).padding(.vertical,3)
                    .background(Color.accentColor.opacity(0.1),in:Capsule())
                Text(sourceName).lineLimit(1).truncationMode(.middle).help(url.absoluteString)
                Text(timestamp).fixedSize().monospacedDigit()
                Spacer(minLength:2)
            }.font(.system(size:13)).foregroundStyle(.secondary).buttonStyle(.plain)
            Button(action:openStory) {
                HStack(alignment:.firstTextBaseline,spacing:6) {
                    Text(story.title).font(.system(size:15,weight:.semibold)).lineLimit(3)
                    Image(systemName:"arrow.up.right").font(.caption).foregroundStyle(.tint)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(L("打开原文 · "+(url.host ?? "")))
            if story.summary != story.title {
                Text(story.summary).font(.system(size:14)).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                    .textSelection(.enabled)
            }
            HStack(spacing:14) {
                Button(L("原文"),action:openStory)
                Button(L(saved ? "已收藏":"收藏")){
                    Task {
                        await host.captureReference(ref,reading:false,origin:"每日新闻 · "+channel)
                        if host.planStore.state.capsules.contains(where:{$0.saved && $0.source.map(ReferenceShelf.identity)==identity}) {
                            host.noteNewsAction(story.id,action:.save)
                        }
                    }
                }.disabled(saved)
                Button(L("加入阅读待办")){
                    Task {
                        await host.captureReference(ref,reading:true,origin:"每日新闻")
                        if host.planStore.state.items.contains(where:{task in
                            !task.isCompleted && task.references?.contains(where:{ReferenceShelf.identity($0.url)==identity})==true
                        }) {host.noteNewsAction(story.id,action:.reading)}
                    }
                }
                Button(L("问小鲸")){
                    host.noteNewsAction(story.id,action:.discuss)
                    host.drawer=true
                    host.assistant.showLocalRecord(story.title+"\n"+story.summary,reference:ref,forDiscussion:true)
                }.help(L("把原文带入对话"))
                Spacer(minLength:0)
                if read {Label(L("已读"),systemImage:"checkmark").foregroundStyle(.secondary)}
                else {
                    Button(L("标为已读")){host.markRead(story.id,explicit:true)}
                        .accessibilityIdentifier("news.markRead")
                        .help(L("主动读完计入阅读学习，每天最多两篇"))
                }
            }.buttonStyle(.link).font(.system(size:13,weight:.medium)).padding(.top,3)
        }
    }
    private func openStory() {
        openURL(url){accepted in
            if accepted {host.noteNewsAction(story.id,action:.open)}
        }
    }
    private var sourceName:String {
        let domain=url.host ?? ""
        let label=story.publisher ?? (story.provider == .rss ? story.source:"")
        return label.isEmpty || label==domain ? domain:label+" · "+domain
    }
    private var timestamp:String {
        let stamp=PlanClock.stamp(date,calendar:host.engine.cal)
        let when=host.engine.cal.isDateInToday(date) ? "今天 "+String(stamp.suffix(5)):String(stamp.suffix(11))
        return when+(story.updatedOnly==true ? " 更新":" 发布")
    }
}
