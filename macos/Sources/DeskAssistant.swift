import Foundation
import Combine

struct DeskMessage: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    let role: String, source: String
    var text: String
    var items: [String] = []
    var operationID: String?
    var reversed = false
    var cards: [PlannedItem]?
    var references: [AgentReference]?
    var proposalID: UUID?
    var matches:[WorkspaceHit]?
    var milestonePrompt: MilestonePrompt?
    var outlineDay:String?
    var sentAt:Date?
    var previewOnly:Bool?
    var agendaTicket:AgendaTicket?
    var projectGoalQuestion:ProjectGoalQuestion?

    func spokenReply(now:Date,calendar:Calendar) -> String {
        let generic = ["已安排。","已记下。","时间已更新。","已更新计划。","已记进未排期清单。"]
        if generic.contains(text), let rows=cards,!rows.isEmpty {
            let lines=rows.map { item in
                if let start=item.startAt {
                    return ReminderTiming.relativeTime(start,now:now,calendar:calendar)+"，"+item.title+"。"
                }
                return "已记下"+item.title+"，时间待定。"
            }
            return lines.joined(separator:"\n")
        }
        return ([text]+items).joined(separator:"\n")
    }
}

@MainActor final class DeskAssistant: ObservableObject {
    struct AccessRecovery {
        let messageID:String
        let endpoint:ModelEndpoint
        let revision:Int
    }
    private struct LockedProvider:Error {let endpoint:ModelEndpoint}
    @Published private(set) var recovery:AccessRecovery?
    let engine: HabitEngine
    let store: PlanStore
    let language: DeskLanguage
    let vaultFor: (ModelEndpoint) -> AssistantSecrets
    let planner: ModelPlanner
    let agent: LifePlanAgent
    let tracker: ActivityWatchClient
    let now: () -> Double
    private let context:()->PlannerContext
    var research:(@MainActor (String,PlannerContext,PlanState) async throws ->ResearchAnswer)?
    var calendarRead:(@MainActor (DateInterval) async ->[CalendarItem]?)?
    var preferenceWriter:((ButlerPatch)throws->Void)?
    private var settingUndos:[UUID:(patch:ButlerPatch,plan:Bool)]=[:]
    var onChange: (() -> Void)?
    @Published private(set) var messages: [DeskMessage] = []
    @Published private(set) var busy = false
    @Published private(set) var processing = ""
    @Published private(set) var aw: WatchSummary?
    @Published private(set) var awStatus = "可连接 ActivityWatch 读取本机活跃时长。"
    @Published private(set) var connectionMessage = ""
    private(set) var openAIKeyGeneration=0
    private var catalogCache:[String:[CatalogModel]]=[:]
    private var conversationID: String
    private var task: Task<Void, Never>?
    private var watchTask: Task<Void, Never>?
    private var lastWatchAttempt: Double?
    private var generation = UUID()
    private var requests: [String] = []
    private var drafts: [String:String] = [:]
    var draft: String {
        get { drafts[conversationID] ?? "" }
        set { drafts[conversationID] = newValue.isEmpty ? nil : newValue }
    }

    private struct Proposal {
        let id: UUID
        let revision: Int
        let result: AgentOutcome
    }
    private var proposal: Proposal?

    init(engine: HabitEngine, store: PlanStore, context:@escaping ()->PlannerContext = {PlannerContext()}, language: DeskLanguage = DeskLanguage(),
         vaultFor: @escaping (ModelEndpoint) -> AssistantSecrets = { WhaleKeychain(service: "org.whalebreath.desktop." + $0.scope, label: $0.title) },
         planner: ModelPlanner = ModelPlanner(), transport: WhaleTransport? = nil,
         tracker: ActivityWatchClient = ActivityWatchClient(),
         now: @escaping () -> Double = { Date().timeIntervalSince1970 }) {
        self.engine = engine; self.store = store; self.context=context;self.language = language; self.vaultFor = vaultFor
        self.planner = planner; self.tracker = tracker; self.now = now
        agent = LifePlanAgent(client: ResponsesClient(transport: transport), language: language)
        let selected = engine.data.conversations?.first { $0.id == engine.data.activeConversationID }
        conversationID = selected?.id ?? UUID().uuidString
        messages = selected?.messages ?? []
    }
    var service: ModelService { ModelService(rawValue: engine.p.assistantProvider) ?? .openai }
    func savedModel(_ endpoint:ModelEndpoint)->String? {
        if let selected=engine.p.assistantProfiles[endpoint.scope] {return selected}
        guard (try? activeEndpoint()) == endpoint,hasKey(endpoint) || endpoint.service.optionalKey else{return nil}
        return engine.p.assistantModel
    }
    func modelChoices(_ endpoint:ModelEndpoint)->[CatalogModel] {
        var rows=catalogCache[endpoint.catalogID] ?? []
        if let saved=savedModel(endpoint),!rows.contains(where:{$0.id==saved}) {
            rows.insert(CatalogModel(id:saved,name:saved),at:0)
        }
        return rows
    }
    func loadModels(_ endpoint:ModelEndpoint,entered:String="",refresh:Bool=false) async throws->[CatalogModel] {
        if !refresh,entered.isEmpty,let cached=catalogCache[endpoint.catalogID] {return cached}
        let secret:String
        do {secret=try await key(for:endpoint,entered:entered,publicList:true,allowInteraction:refresh)}
        catch is LockedProvider {throw DeskError("已存密钥需要授权。点「刷新列表」授权本次读取。")}
        try Task.checkCancellation()
        let rows=try await planner.catalog.models(endpoint,key:secret)
        try Task.checkCancellation()
        if entered.isEmpty {catalogCache[endpoint.catalogID]=rows}
        return rows
    }
    func activeEndpoint() throws -> ModelEndpoint { try ModelEndpoint(service, custom: engine.p.assistantBaseURL,wire:engine.p.assistantProtocol.flatMap(ModelWire.init(rawValue:)) ?? .automatic,options:engine.p.assistantOptions ?? [:]) }
    func hasKey(_ endpoint: ModelEndpoint) -> Bool {
        engine.p.assistantKeyScopes.contains(endpoint.scope) ||
        (endpoint.service == .openai && service == .openai && engine.p.assistantKeySaved)
    }
    var configured: Bool { hasKey(.openAI) || ((try? activeEndpoint()).map { hasKey($0) || $0.service.optionalKey } ?? false) }
    func key(for endpoint: ModelEndpoint, entered: String = "", publicList: Bool = false,
             allowInteraction:Bool = true) async throws -> String {
        if !entered.isEmpty { return try endpoint.credential(entered) }
        if endpoint.service == .ollama || (publicList && endpoint.service == .openrouter) { return "" }
        if hasKey(endpoint) {
            do {
                if let key=try await vaultFor(endpoint).read(allowInteraction:allowInteraction) {
                    return try endpoint.credential(key)
                }
            } catch let error as DeskError where error.needsKeychainAccess && !allowInteraction {
                throw LockedProvider(endpoint:endpoint)
            }
        }
        if endpoint.service.optionalKey { return "" }
        throw DeskError("请在安全输入框填写该服务的密钥。")
    }
    func access(allowInteraction:Bool = true,for requested:ModelEndpoint?=nil) async throws -> ModelAccess? {
        let endpoint=try requested ?? activeEndpoint()
        guard engine.p.cloudEnabled, hasKey(endpoint) || endpoint.service.optionalKey else { return nil }
        let selected=engine.p.assistantProfiles[endpoint.scope] ?? (endpoint.service==service ? engine.p.assistantModel:"gpt-5.4-mini")
        return ModelAccess(model:selected,key:try await key(for:endpoint,allowInteraction:allowInteraction),endpoint:endpoint)
    }
    static let testPrompt = "请回复「连接正常」。"

    private func append(_ message: DeskMessage) { messages.append(message) }
    private func reply(_ text: String, items: [String] = [], operation: UUID? = nil,
                       cards: [PlannedItem]? = nil, references: [AgentReference]? = nil, proposed: UUID? = nil,
                       matches:[WorkspaceHit]?=nil, milestonePrompt:MilestonePrompt?=nil,outlineDay:String?=nil,localOnly:Bool=false,
                       previewOnly:Bool?=nil,agendaTicket:AgendaTicket?=nil,projectQuestion:ProjectGoalQuestion?=nil) {
        let safe = AssistantPrivacy.containsSecret(text) ? "这条答复含有敏感字段，已保留当前计划状态。" : text
        append(DeskMessage(role:"assistant",source:localOnly ? "localRecord":"",text:safe,items:items,operationID:operation?.uuidString,
                           cards:cards,references:references,proposalID:proposed,matches:matches,milestonePrompt:milestonePrompt,
                           outlineDay:outlineDay,sentAt:Date(timeIntervalSince1970:now()),previewOnly:previewOnly,agendaTicket:agendaTicket,
                           projectGoalQuestion:projectQuestion))
    }
    private func notify() {
        var rows = engine.data.conversations ?? []
        if !messages.isEmpty {
            let title = messages.first(where:{$0.role == "user"}).map { String($0.text.prefix(24)) } ?? "小鲸"
            let before = rows.first(where:{$0.id == conversationID})
            let current = DeskConversation(id:conversationID,title:title,messages:messages,modelHistory:before?.modelHistory ?? [])
            if let index=rows.firstIndex(where:{$0.id == conversationID}) {
                if rows[index] != current { rows[index]=current;engine.data.conversations=rows;engine.dirty=true }
            } else {
                rows.append(current);engine.data.conversations=rows;engine.dirty=true
            }
        }
        if engine.data.activeConversationID != conversationID { engine.data.activeConversationID=conversationID;engine.dirty=true }
        onChange?()
    }
    var conversations: [DeskConversation] { engine.data.conversations ?? [] }
    var selectedConversation: String { conversationID }
    func openConversation(_ id: String) {
        guard let row = conversations.first(where:{$0.id==id}) else { return }
        cancel();proposal=nil;recovery=nil;conversationID=id;messages=row.messages;notify()
    }
    func newConversation() {
        cancel();proposal=nil;recovery=nil;conversationID=UUID().uuidString;messages=[];notify()
    }
    func clearConversation() {
        drafts.removeValue(forKey:conversationID)
        cancel();proposal=nil;recovery=nil;messages=[]
        engine.data.conversations?.removeAll{$0.id==conversationID};engine.dirty=true;notify()
    }
    func showVoiceResult(_ text: String) { reply(text);notify() }
    func showLocalRecord(_ text:String,reference:AgentReference?,forDiscussion:Bool=false) {
        guard !AssistantPrivacy.containsSecret(text) else{return}
        append(DeskMessage(role:"assistant",source:forDiscussion ? "":"localRecord",text:text,references:reference.map{[$0]}))
        notify()
    }
    func showAgendaResult(_ text: String, request: String,localOnly:Bool=false,operation:UUID?=nil) {
        if !AssistantPrivacy.containsSecret(request) { append(DeskMessage(role:"user",source:localOnly ? "localRecord":"",text:String(request.prefix(1600)))) }
        reply(text,operation:operation,localOnly:localOnly);notify()
    }
    func submit(_ raw: String, id: String) {
        let text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty, !busy, !requests.contains(id) else { return }
        guard !AssistantPrivacy.containsSecret(text) else { reply("密钥请放在模型设置的安全输入框。");notify();return }
        guard text.count<=1600 else {reply("可以把这次安排分成几句。");notify();return}
        if let pending=proposal,let last=messages.last,last.proposalID==pending.id {
            let answer=AgendaSpeech(text).text
            if ["保留原计划","先不改","不用了","不改了","算了","算","取消这次调整"].contains(answer) {
                discardProposal();return
            }
            if ["确认调整","确认修改","执行刚才的调整","就按这个改","确认执行"].contains(answer),
               let sent=last.sentAt,(0...1800).contains(now()-sent.timeIntervalSince1970) {
                let thread=conversationID
                Task {if self.conversationID==thread {await self.confirmProposal(pending.id)}}
                return
            }
        }
        if text.agendaHas("撤销|撤回|还原|恢复"),AgendaSpeech.undo(text) {
            requests=Array((requests+[id]).suffix(64))
            let last=messages.last(where:{$0.operationID != nil && !$0.reversed})
            if let id=last?.operationID,canUndo(id) {
                Task { await undo(id) }
            } else {reply("当前对话没有可安全撤销的最近操作，未改动其他日程。");notify()}
            return
        }
        requests=Array((requests+[id]).suffix(64));proposal=nil;recovery=nil
        let history=messages, workspace=context()
        let token=UUID(),revision=store.revision,before=store.state,stamp=Date(timeIntervalSince1970:now()),calendar=engine.cal
        append(DeskMessage(role:"user",source:"",text:text,sentAt:stamp))
        generation=token;busy=true;processing="正在理解你的安排…";notify()
        task=Task { [weak self] in
            guard let self else{return}
            do {
                let result:AgentOutcome
                let recent=AgendaDialogue.current(history,now:stamp)
                let previousKey=recent?.operationID.flatMap(UUID.init(uuidString:)).flatMap{self.settingUndos[$0]?.patch.keys.last}
                if let profile=workspace.controls,let next=try ButlerLanguage.followUp(text,prior:previousKey,profile:profile,state:before) {
                    result=next
                } else if let profile=workspace.controls,ButlerLanguage.shouldRoute(text) {
                    result=try await self.handleButler(text,profile:profile,state:before,workspace:workspace,history:history,now:stamp)
                } else if let local=try await Task.detached(priority:.userInitiated,operation:{
                    try WorkspaceIntents.evaluate(text,state:before,context:workspace,history:history,now:stamp,calendar:calendar)
                }).value {
                    try Task.checkCancellation()
                    if let range=local.calendarWindow,let calendarRead,
                       workspace.calendarRange.map({$0.start<=range.start && $0.end>=range.end}) != true,
                       let rows=await calendarRead(range) {
                        try Task.checkCancellation()
                        var detailed=workspace
                        detailed.calendarItems=rows;detailed.calendarRange=range
                        let loaded=detailed
                        result=try await Task.detached(priority:.userInitiated){
                            try WorkspaceIntents.evaluate(text,state:before,context:loaded,history:history,now:stamp,calendar:calendar)
                        }.value ?? local
                    } else if local.state==before,local.unresolvedSubject==nil,local.agendaTicket?.slot == .choose,
                              (!AgendaSpeech(text).readOnly || PlanCancellation.instruction(text) != nil),
                              engine.p.cloudEnabled,let online=try? await self.access(allowInteraction:false) {
                        result=try await agent.respond(text,state:before,now:stamp,calendar:calendar,access:online,history:history,context:workspace,calendarRead:calendarRead,progress:{[weak self] status in if let self,self.generation==token,!Task.isCancelled {self.processing=status}})
                    } else if let subject=local.unresolvedSubject,let ticket=local.agendaTicket {
                        result=await self.resolveSubject(subject,ticket:ticket,state:before,at:stamp,calendar:calendar)
                    } else {result=local}
                }
                else if let request=ResearchRequest(text) {
                    processing="正在检索资料…"
                    let answer:ResearchAnswer
                    if let research {answer=try await research(request.query,workspace,before)}
                    else {
                        let access=try await self.access(allowInteraction:false,for:.openAI)
                        answer=try await AssistantResearch(client:agent.client).lookup(request.query,provider:.openAI,access:access,local:[])
                    }
                    try Task.checkCancellation()
                    result=try await researchOutcome(request,answer:answer,state:before,at:stamp,calendar:calendar,context:workspace)
                } else {
                    var access:ModelAccess?
                    var connectionError:Error?
                    do {access=try await self.access(allowInteraction:false)}
                    catch {connectionError=error}
                    if let connectionError {
                        try Task.checkCancellation()
                        guard let plan=try await agent.local.parseAsync(text,state:before,now:stamp,calendar:calendar) else {throw connectionError}
                        result=AgentOutcome(state:plan.state,text:plan.text,cards:plan.items,replan:plan.replan)
                    } else {
                        try Task.checkCancellation()
                        result=try await agent.respond(text,state:before,now:stamp,calendar:calendar,access:access,history:history,context:workspace,calendarRead:calendarRead,progress:{[weak self] status in if let self,self.generation==token,!Task.isCancelled {self.processing=status}})
                    }
                }
                guard token==generation,!Task.isCancelled else{return}
                if result.state == before && result.preferencePatch==nil {
                    reply(result.text,cards:result.cards,references:result.references,matches:result.matches,
                          milestonePrompt:result.milestonePrompt,outlineDay:result.outlineDay,localOnly:result.localOnly,
                          agendaTicket:result.agendaTicket,projectQuestion:result.projectGoalQuestion)
                } else {
                    switch before.autonomy.executionMode {
                    case .adviseOnly:
                        let choices=result.cards.map(\.title).joined(separator:"、")
                        let summary=result.preferencePatch?.summary ?? (result.matches.contains(where:{$0.kind == .project}) ? result.matches.map(\.detail).joined(separator:"\n"):"")
                        reply("当前是纯顾问模式，未写入。"+(choices.isEmpty ? "":"建议安排 "+choices+"。")+(summary.isEmpty ? "":"\n"+summary),
                              cards:result.cards,references:result.references,previewOnly:true)
                    case .confirmReplan where result.replan || result.preferencePatch?.review==true,
                         .autoExecute where result.preferencePatch?.review==true:
                        let change=Proposal(id:UUID(),revision:revision,result:result)
                        proposal=change
                        let preview=result.preferencePatch?.summary ?? result.matches.filter{$0.kind == .project}.map(\.detail).joined(separator:"\n")
                        reply("这是拟调整的计划。确认后会一起写入。"+(preview.isEmpty ? "":"\n"+preview),cards:result.cards,references:result.references,proposed:change.id)
                    default:
                        processing="正在保存修改…"
                        let undo=try await commit(result,revision:revision,token:token,caption:"对话安排")
                        for event in result.state.wellbeing.suffix(8) where !before.wellbeing.contains(where:{$0.id==event.id}) {
                            if let key=event.habitKey {_=engine.quickHabit(key,at:event.at.timeIntervalSince1970)}
                        }
                        guard token==generation,!Task.isCancelled else{return}
                        let changed=result.state.projects.filter{p in !before.projects.contains(p) && !p.isArchived}
                        let links=changed.isEmpty ? result.matches:changed.map(\.projectHit)
                        let receipt=changed.isEmpty || result.preferencePatch != nil || (result.localOnly && result.matches.contains(where:{$0.kind == .project})) ? result.text :
                            "已将「" + changed.map(\.title).joined(separator:"」「")+"」写入「计划 → 课题」。"
                        let cards=result.cards.map{card in
                            self.store.state.items.first(where:{$0.id==card.id && $0.repeatRule==nil}) ?? card
                        }
                        reply(receipt,operation:undo,cards:cards,references:result.references,matches:links,localOnly:result.localOnly)
                    }
                }
            } catch let issue as LockedProvider {
                if token==generation && !Task.isCancelled {
                    reply("macOS 需要授权小鲸读取 \(issue.endpoint.title) 的已存密钥。")
                    if let last=messages.last {
                        recovery=AccessRecovery(messageID:last.id,endpoint:issue.endpoint,revision:revision)
                    }
                }
            } catch {
                if token==generation && !Task.isCancelled {reply((error as? DeskError)?.message ?? (error as? ModelAPIError)?.localizedDescription ?? "服务暂未完成请求，请稍后再试。")}
            }
            if token==generation {busy=false;processing="";task=nil;notify()}
        }
    }
    /// Only an explicit user click may prompt the keychain. A retry is allowed
    /// solely for the failed, still-current turn, before any tool could run.
    func authorizeAndRetry(_ messageID:String) {
        guard !busy,let recovery,recovery.messageID==messageID,messages.last?.id==messageID,
              let original=messages.dropLast().last,original.role=="user" else{return}
        guard store.revision==recovery.revision else {
            self.recovery=nil
            reply("计划刚有变化，请重新发出指令。")
            notify();return
        }
        let token=UUID()
        generation=token;busy=true
        task=Task { [weak self] in
            guard let self else{return}
            do {
                _=try await key(for:recovery.endpoint,allowInteraction:true)
                guard generation==token,!Task.isCancelled else{return}
                guard store.revision==recovery.revision,messages.last?.id==messageID,
                      messages.dropLast().last?.id==original.id else {
                    self.recovery=nil;busy=false;task=nil;reply("已授权。计划或对话已更新，请重新发出指令。");notify();return
                }
                messages.removeLast(2)
                busy=false;task=nil
                submit(original.text,id:UUID().uuidString)
            } catch {
                guard generation==token,!Task.isCancelled else{return}
                busy=false;task=nil
                if let i=messages.firstIndex(where:{$0.id==messageID}) {messages[i].text=error.localizedDescription}
                notify()
            }
        }
    }
    private func researchOutcome(_ request:ResearchRequest,answer:ResearchAnswer,state:PlanState,at now:Date,
                                 calendar:Calendar,context:PlannerContext) async throws ->AgentOutcome {
        func readOnly(_ note:String="")->AgentOutcome {
            AgentOutcome(state:state,text:answer.text+(note.isEmpty ? "":"\n"+note),cards:[],references:answer.references)
        }
        guard let action=request.instruction,!answer.references.isEmpty else{return readOnly()}
        let refs=WorkspaceIntents.selectedReferences(answer.references,in:action,defaultFirst:true)
        guard !refs.isEmpty else{return readOnly("请选择结果中已有的来源序号。")}
        let timed=request.readLater && ["明天","后天","今天","本周","下周","点","分钟","小时","空档",":","："].contains(where:action.contains)
        do {
            var result:AgentOutcome
            if timed {
                guard let access=try await self.access(allowInteraction:false) else {
                    return readOnly("已保留原文。带时刻的阅读排期需要连接所选模型。")
                }
                let planned=try await agent.respond(action+"。使用 collect_reference 为给出的来源安排阅读时间。",
                                                    state:state,now:now,calendar:calendar,access:access,context:context,
                                                    references:refs,calendarRead:calendarRead)
                var next=state,items:[PlannedItem]=[]
                for ref in refs {
                    guard let row=planned.cards.first(where:{$0.references?.contains(where:{ReferenceShelf.identity($0.url)==ReferenceShelf.identity(ref.url)})==true}),
                          let start=row.startAt else {return readOnly("已保留原文，阅读时间尚未排定。")}
                    if request.collect {_=try ReferenceShelf.save(ref,summary:ref.summary ?? "",origin:"联网资料",at:now,calendar:calendar,state:&next)}
                    items.append(try ReferenceShelf.reading(ref,summary:ref.summary ?? "",start:start,minutes:Int(row.duration/60),state:&next,calendar:calendar))
                }
                result=AgentOutcome(state:next,text:"阅读安排已列入计划。",cards:items,replan:planned.replan)
            } else {
                result=try WorkspaceIntents.collect(refs,save:request.collect,reading:request.readLater,state:state,now:now,calendar:calendar)
            }
            return AgentOutcome(state:result.state,text:answer.text+"\n"+result.text,cards:result.cards,references:answer.references,replan:result.replan)
        } catch is CancellationError {throw CancellationError()}
        catch { return readOnly("已保留原文。"+((error as? DeskError)?.message ?? "本次排期尚未完成。")) }
    }

    private func handleButler(_ text:String,profile:ButlerProfile,state:PlanState,workspace:PlannerContext,history:[DeskMessage],now:Date) async throws ->AgentOutcome {
        let token=generation
        if ButlerLanguage.denied(text),!AgentRequestScope.hasScopedChange(text),text.agendaHas("不要|先别|不改|不执行|不操作|不想换|别动|别改|算了|别调") {
            return AgentOutcome(state:state,text:"保留现有设置和日程。",cards:[],localOnly:true)
        }
        do {
            if let access=try await access(allowInteraction:false) {
                try Task.checkCancellation()
                return try await agent.respond(text,state:state,now:now,calendar:engine.cal,access:access,history:history,
                                               context:workspace,calendarRead:calendarRead,progress:{[weak self] status in if let self,self.generation==token,!Task.isCancelled {self.processing=status}})
            }
        } catch is CancellationError {throw CancellationError()}
        catch let e as LockedProvider {throw e}
        catch let e as DeskError {throw e}
        catch {
            if let local=try ButlerLanguage.local(text,profile:profile,state:state) {return local}
            throw error
        }
        if let local=try ButlerLanguage.local(text,profile:profile,state:state) {return local}
        if !ButlerLanguage.permits(text),let result=try WorkspaceIntents.evaluate(text,state:state,context:workspace,history:history,now:now,calendar:engine.cal) {
            return result
        }
        return AgentOutcome(state:state,text:"本机没能完整识别这组要求，未做修改。可以指定具体选项，或在「随口说」选择可用的对话模型。",cards:[])
    }
    private func commit(_ outcome:AgentOutcome,revision:Int,token:UUID,caption:String)async throws->UUID? {
        let change=outcome.preferencePatch
        if let change {
            guard preferenceWriter != nil,context().controls==change.before else{throw DeskError("设置已经变化，没有覆盖你的新选择。")}
        }
        let undo=try await store.apply(caption,expectedRevision:revision){[weak self] state in
            guard let self,self.generation==token,!Task.isCancelled else{throw CancellationError()}
            if let change,self.context().controls != change.before {throw DeskError("设置已变化，请重新发出指令。")}
            state=outcome.state
        }
        guard let change,change.before != change.after,let preferenceWriter else{return undo}
        do {
            guard token==generation,!Task.isCancelled else{throw CancellationError()}
            try preferenceWriter(change)
        } catch {
            if let undo {try await store.undo(undo)}
            throw error
        }
        let id=undo ?? UUID()
        if settingUndos.count>=24 {settingUndos.removeAll()}
        settingUndos[id]=(change,undo != nil)
        return id
    }
    func canUndo(_ id:String)->Bool {
        guard let token=UUID(uuidString:id) else{return false}
        if let operation=settingUndos[token],!operation.plan {return true}
        return store.latestUndo?.id==token
    }
    func recordLocalSetting(_ field:ButlerField,from old:ButlerProfile,to current:ButlerProfile)->UUID? {
        guard old != current,preferenceWriter != nil else{return nil}
        var patch=ButlerPatch(old);patch.after=current;patch.keys=[field]
        if settingUndos.count>=24 {settingUndos.removeAll()}
        let token=UUID();settingUndos[token]=(patch,false)
        return token
    }
    func confirmProposal(_ id: UUID) async {
        guard let proposal, proposal.id==id else {return}
        self.proposal=nil
        do {
            let mode=store.state.autonomy.executionMode
            guard mode == .confirmReplan || (mode == .autoExecute && proposal.result.preferencePatch?.review==true) else {throw DeskError("执行模式已有变化。")}
            let token=try await commit(proposal.result,revision:proposal.revision,token:generation,caption:"确认重排")
            reply("已更新。"+(proposal.result.preferencePatch?.summary ?? ""),operation:token,cards:proposal.result.cards,matches:proposal.result.matches)
        } catch {reply(error.localizedDescription)}
        notify()
    }
    func discardProposal() {proposal=nil;reply("这次先保留原计划。");notify()}
    func canConfirm(_ id:UUID)->Bool {proposal?.id==id}
    func undo(_ id: String) async {
        guard let token=UUID(uuidString:id) else{return}
        do {
            if let operation=settingUndos[token] {
                guard context().controls==operation.patch.after,let preferenceWriter else{throw DeskError("之后已经改过设置，未覆盖你的新选择。")}
                if operation.plan {try await store.undo(token)}
                try preferenceWriter(operation.patch.reversed())
                settingUndos[token]=nil
            } else {try await store.undo(token)}
            if let index=messages.lastIndex(where:{$0.operationID==id}) {messages[index].reversed=true}
            reply("已撤销刚才的整批安排。")
        } catch { reply(error.localizedDescription) }
        notify()
    }
    func cancel() {
        generation=UUID();task?.cancel();task=nil
        if busy {busy=false;processing="";notify()}
    }
    func saveConfiguration(_ endpoint:ModelEndpoint, model:CatalogModel, entered:String) async throws {
        guard ModelCatalog.validID(model.id) else {throw DeskError("请选一个列表中的模型。")}
        let previousScope=try activeEndpoint().scope
        var saved=hasKey(endpoint)
        if !entered.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            let value=try endpoint.credential(entered)
            if !value.isEmpty {
                try await vaultFor(endpoint).save(value)
                catalogCache[endpoint.catalogID]=nil
                if endpoint.service == .openai {openAIKeyGeneration+=1}
                saved=true
            }
        } else if !saved && !endpoint.service.optionalKey {throw DeskError("请填写所选服务的密钥。")}
        if hasKey(.openAI) {engine.data.settings.assistantKeyScopes.insert("openai")}
        if engine.p.shareAssistantSummary {engine.data.settings.assistantSharingScopes.insert(previousScope)}
        engine.data.settings.shareAssistantSummary=engine.data.settings.assistantSharingScopes.contains(endpoint.scope)
        engine.data.settings.assistantProfiles[endpoint.scope]=model.id
        if saved {engine.data.settings.assistantKeyScopes.insert(endpoint.scope)}
        engine.data.settings.assistantProvider=endpoint.service.rawValue
        engine.data.settings.assistantBaseURL=endpoint.service == .custom ? endpoint.base.absoluteString : ""
        var connections=engine.p.assistantConnections ?? [:]
        connections[endpoint.service.rawValue]=endpoint.options.merging(["base":endpoint.base.absoluteString,"wire":endpoint.automatic ? "automatic":endpoint.wire.rawValue]){$1}
        engine.data.settings.assistantConnections=connections
        engine.data.settings.assistantOptions=endpoint.options
        engine.data.settings.assistantProtocol=endpoint.automatic ? "automatic":endpoint.wire.rawValue
        engine.data.settings.assistantModel=model.id
        engine.data.settings.assistantKeySaved=saved
        engine.data.settings.cloudEnabled=true
        recovery=nil;connectionMessage="设置已保存。"
        engine.dirty=true;notify()
    }
    func disconnect(_ endpoint: ModelEndpoint) async throws {
        if hasKey(endpoint) {try await vaultFor(endpoint).remove()}
        if endpoint.service == .openai {openAIKeyGeneration+=1}
        engine.data.settings.assistantKeyScopes.remove(endpoint.scope)
        engine.data.settings.assistantSharingScopes.remove(endpoint.scope)
        engine.data.settings.assistantProfiles.removeValue(forKey:endpoint.scope)
        catalogCache[endpoint.catalogID]=nil
        if service == endpoint.service {engine.data.settings.assistantKeySaved=false;engine.data.settings.cloudEnabled=false}
        recovery=nil;connectionMessage="已移除连接。";engine.dirty=true;notify()
    }
    func setCloud(_ enabled:Bool) {engine.data.settings.cloudEnabled=enabled && configured;engine.dirty=true;notify()}
    func shareSummary(_ enabled:Bool) {
        guard let scope=try? activeEndpoint().scope else{return}
        if enabled {engine.data.settings.assistantSharingScopes.insert(scope)}
        else {engine.data.settings.assistantSharingScopes.remove(scope)}
        engine.data.settings.shareAssistantSummary=enabled;engine.dirty=true;notify()
    }
    func toggleWatch(_ enabled:Bool) {
        engine.data.settings.useActivityWatch=enabled
        engine.dirty=true
        watchTask?.cancel()
        watchTask=nil
        lastWatchAttempt=nil
        aw=nil
        if enabled {refreshWatch(at:now())}
        else {awStatus="已关闭读取。"}
        onChange?()
    }

    @discardableResult func refreshWatch(at time:Double,force:Bool=false) -> Task<Void,Never>? {
        guard engine.p.useActivityWatch else{return nil}
        if let watchTask {return watchTask}
        if !force,let lastWatchAttempt,(0..<900).contains(time-lastWatchAttempt) {return nil}
        lastWatchAttempt=time
        awStatus="正在读取本机键鼠活跃时长…"
        watchTask=Task { [weak self] in
            guard let self else{return}
            do {
                let summary=try await tracker.today(at:time,calendar:engine.cal)
                guard !Task.isCancelled else{return}
                aw=summary
                awStatus="今日键鼠活跃约 \(Int(summary.activeSeconds/60)) 分钟。"
            }catch {
                guard !Task.isCancelled else{return}
                aw=nil
                awStatus=ActivityWatchClient.connectionMessage(error)
            }
            watchTask=nil
        }
        return watchTask
    }
}
