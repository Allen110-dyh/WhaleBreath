import Foundation

struct WorkspaceHit:Identifiable,Codable,Equatable {
    enum Kind:String,Codable {case task="事项",project="课题",note="随手记",knowledge="资料",news="资讯",memory="偏好",event="日历",reminder="系统提醒",milestone="倒数日"}
    let kind:Kind
    let target:String
    let title:String
    let detail:String
    var link:URL?
    var date:Date?
    var id:String {kind.rawValue+"|"+target}
}

enum WorkspaceLookup {
    static func localQuery(_ raw:String)->String? {
        let prefixes=["在我的资料里搜索","在我的资料里找","搜索我的资料","查找我的资料","查我的笔记","找我的笔记","搜我的笔记",
                      "查我的待办","找我的课题","搜我的课题","搜我收藏的","找我收藏的",
                      "搜索我的","查找我的","搜我的","找我的","本地检索","本地搜索","搜本地","检索我的"]
        let text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let prefix=prefixes.first(where:text.hasPrefix) else{return nil}
        return String(text.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines.union(.punctuationCharacters))
    }

    static func category(_ request:String)->WorkspaceHit.Kind? {
        if ["搜我收藏的","找我收藏的"].contains(where:request.hasPrefix) {return .knowledge}
        if ["查我的笔记","找我的笔记","搜我的笔记"].contains(where:request.hasPrefix) {return .note}
        if request.hasPrefix("查我的待办") {return .task}
        if ["找我的课题","搜我的课题"].contains(where:request.hasPrefix) {return .project}
        return nil
    }

    static func search(_ query:String,state:PlanState,context:PlannerContext,includePrivate:Bool=true,limit:Int=8,
                       category:WorkspaceHit.Kind?=nil)->[WorkspaceHit] {
        let key=query.folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:nil)
            .trimmingCharacters(in:.whitespacesAndNewlines)
        guard !key.isEmpty, key.count<=200 else{return []}
        var parts=key.split{ $0.isWhitespace || "，、,:：".contains($0) }.map(String.init)
        if parts.count==1, key.count>=3, key.unicodeScalars.contains(where:{$0.value>=0x3400 && $0.value<=0x9fff}) {
            parts=Array(zip(key,key.dropFirst()).map{String($0)+String($1)})
        }
        let words=Set(parts)
        var found:[(Int,WorkspaceHit)]=[]
        func add(_ kind:WorkspaceHit.Kind,_ target:String,_ title:String,_ detail:String,_ extra:String="",
                 link:URL?=nil,date:Date?=nil) {
            guard category==nil || category==kind,!AssistantPrivacy.containsSecret(title+" "+detail+" "+extra) else{return}
            let label=title.folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:nil)
            let body=(detail+" "+extra).folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:nil)
            let score:Int
            if label==key {score=100}
            else if label.contains(key) {score=86}
            else if body.contains(key) {score=61}
            else {
                let hits=words.filter{label.contains($0) || body.contains($0)}
                guard !hits.isEmpty,hits.count*3>=words.count*2 else{return}
                score=20+hits.count*12/max(1,words.count)+words.filter{label.contains($0)}.count
            }
            found.append((score,WorkspaceHit(kind:kind,target:target,title:String(title.prefix(160)),
                                             detail:String(detail.prefix(180)),link:link,date:date)))
        }
        for row in state.items where row.purpose==nil {
            let when=row.isCompleted ? "已完成" : row.startAt == nil ? "未排期" : "已排期"
            add(.task,row.id.uuidString,row.title,row.notes.isEmpty ? when:row.notes,
                (row.tags+row.subtasks.map(\.title)).joined(separator:" "),date:row.startAt)
        }
        for row in state.projects where !row.isArchived {
            add(.project,row.id.uuidString,row.title,row.projectDetail,row.revisionChecklist.map(\.title).joined(separator:" "),date:row.startDate)
        }
        for row in state.capsules where row.saved {
            add(.knowledge,row.id.uuidString,row.title,row.text,row.topic,link:row.source)
        }
        for row in context.stories {add(.news,row.id,row.title,row.summary,row.source,link:row.link,date:row.date)}
        if includePrivate {
            for row in state.milestones ?? [] {add(.milestone,row.id.uuidString,row.title,row.label,"倒数日 纪念日")}
            for row in context.notes {add(.note,row.id,row.text.components(separatedBy:.newlines).first ?? row.text,row.text,date:Date(timeIntervalSince1970:row.at))}
            for row in state.memory.entries {add(.memory,row.id.uuidString,row.content,row.category.title)}
            for row in context.calendarItems {add(.event,row.id,row.title,"系统日历",date:row.start)}
            for row in context.reminders {add(.reminder,row.id,row.title,"系统提醒事项",date:row.start)}
        }
        var seen=Set<String>()
        return found.sorted {
            if $0.0 != $1.0 {return $0.0>$1.0}
            if $0.1.date != $1.1.date {return ($0.1.date ?? .distantPast)>($1.1.date ?? .distantPast)}
            return $0.1.id<$1.1.id
        }.compactMap{seen.insert($0.1.id).inserted ? $0.1:nil}.prefix(max(0,min(limit,20))).map{$0}
    }
}

enum ReferenceShelf {
    static func identity(_ url:URL)->String {
        guard var parts=URLComponents(url:url,resolvingAgainstBaseURL:false) else{return url.absoluteString}
        parts.fragment=nil;parts.host=parts.host?.lowercased()
        if parts.port==443 {parts.port=nil}
        let kept=parts.queryItems?.filter{!$0.name.lowercased().hasPrefix("utm_") && !["fbclid","gclid"].contains($0.name.lowercased())}
        parts.queryItems=kept?.isEmpty == false ? kept:nil
        return parts.string ?? url.absoluteString
    }

    @discardableResult static func save(_ ref:AgentReference,summary:String,origin:String,
                                        at date:Date,calendar:Calendar,state:inout PlanState)throws -> UUID {
        let url=try checked(ref)
        if let index=state.capsules.firstIndex(where:{$0.source.map(identity)==identity(url)}) {
            state.capsules[index].saved=true
            return state.capsules[index].id
        }
        let title=try PlanClock.text(ref.title,limit:180)
        let body=summary.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !AssistantPrivacy.containsSecret(body) else{throw DeskError("资料摘要含有敏感字段。")}
        let card=KnowledgeCapsule(day:LocalClock.day(date,calendar),topic:origin,title:title,
                                  text:String((body.isEmpty ? title:body).prefix(600)),source:url,saved:true,collectedFrom:origin)
        state.capsules.append(card)
        return card.id
    }

    static func reading(_ ref:AgentReference,summary:String,start:Date?=nil,minutes:Int=30,
                        state:inout PlanState,calendar:Calendar)throws -> PlannedItem {
        let url=try checked(ref)
        guard (5...480).contains(minutes),!AssistantPrivacy.containsSecret(summary) else{throw DeskError("请检查阅读时长和摘要。")}
        if let index=state.items.firstIndex(where:{!$0.isCompleted && $0.references?.contains{identity($0.url)==identity(url)}==true}) {
            if let start {
                let old=state.items[index]
                if old.startAt != start || old.duration != Double(minutes*60) {
                    state.items[index].startAt=start;state.items[index].endAt=start.addingTimeInterval(Double(minutes*60))
                    state.items[index].reminder.isEnabled=true;state.items[index].reminder.spokenPrompt=nil
                    state.items[index].snoozedUntil=nil;state.items[index].suppressOccurrence=nil
                }
            }
            return state.items[index]
        }
        let title="阅读「"+String((try PlanClock.text(ref.title,limit:180)).prefix(150))+"」"
        var row=PlannedItem(title:title,notes:String(summary.prefix(600)),domain:.horizon,startAt:start,
                            endAt:start?.addingTimeInterval(Double(minutes*60)),reminder:ReminderPolicy(isEnabled:start != nil),
                            tags:["阅读"],references:[ref])
        if let start {row.reminder.spokenPrompt=row.spoken(at:start,calendar:calendar)}
        state.items.append(row)
        return row
    }

    private static func checked(_ ref:AgentReference)throws->URL {
        guard let url=AgentReference.safeURL(ref.url.absoluteString),!AssistantPrivacy.containsSecret(ref.title+" "+url.absoluteString) else {
            throw DeskError("这条资料缺少可打开的 HTTPS 原文。")
        }
        return url
    }
}
