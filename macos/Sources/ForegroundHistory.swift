import Foundation
import SQLite3
import Combine

enum CalendarLayer:String,Codable,CaseIterable,Identifiable {
    case plans="仅计划", overlay="叠加显示", usage="仅实际"
    var id:Self {self}
}

struct ForegroundPreferences:Codable,Equatable {
    var enabled=false
    var layer=CalendarLayer.overlay
    var excluded=[String:String]()
    var keepDays=90
    var dailySummary=true
    var categoryOverrides=[String:AppKind]()
}

enum AppKind:String,Codable,CaseIterable {
    case document="文稿", literature="文献", simulation="仿真", coding="编程", ai="AI 助手"
    case communication="沟通", browser="浏览器", meeting="会议", video="影音", game="游戏"
    case course="课程", other="其他", idle="可能离席", waiting="等待操作"
    case research="科研",work="工作",study="学习",leisure="娱乐",rest="休息",daily="日常",mixed="多项切换"
    var absent:Bool {self == .idle || self == .waiting || self == .rest}
    var researchTool:Bool {[.document,.literature,.coding,.simulation,.ai,.research].contains(self)}

    static func classify(_ input:ActivitySample,presence:String)->Self {
        if presence=="course" {return .course}
        if presence=="meeting" || input.app=="meeting" {return .meeting}
        if input.videoActivity || input.app=="player" {return .video}
        let id=input.bundle.lowercased()
        if ["zotero","acrobat","pdfexpert","apple.preview","skim-app","mendeley","papersapp","marginnote"].contains(where:id.contains) {return .literature}
        if ["mathworks","matlab","comsol","ansys","abaqus","originlab"].contains(where:id.contains) {return .simulation}
        switch input.app {
        case "document","research":return .document
        case "development":return .coding
        case "ai":return .ai
        case "communication":return .communication
        case "browser":return .browser
        case "game":return .game
        default:return .other
        }
    }
}

/// No window title, URLs, key codes or content cross this boundary.
struct FrontApp:Hashable {
    var bundle:String
    var name:String
    var kind:AppKind
    static func current(_ input:ActivitySample,presence:String,phase:IdleMonitor.Phase,
                        enabled:Bool,prefs:ForegroundPreferences)->Self? {
        let bundle=input.bundle.lowercased()
        guard enabled,prefs.enabled,input.externalForeground,!input.unavailable,
              Sensors.external(bundle),prefs.excluded[bundle]==nil,
              !["1password","onepassword","bitwarden","com.apple.passwords","keychainaccess","keepass","securityagent"].contains(where:bundle.contains),
              !["away","off","paper"].contains(presence) else{return nil}
        if phase == .rested || phase == .away || presence=="uncertain" {
            return FrontApp(bundle:"",name:AppKind.idle.rawValue,kind:.idle)
        }
        if phase == .waiting {
            return FrontApp(bundle:"",name:AppKind.waiting.rawValue,kind:.waiting)
        }
        let localized=input.foregroundName?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        let name=localized.isEmpty ? String(bundle.split(separator:".").last ?? "App"):localized
        let kind=prefs.categoryOverrides[bundle] ?? AppKind.classify(input,presence:presence)
        return FrontApp(bundle:bundle,name:String(name.prefix(80)),kind:kind)
    }
}

struct ForegroundSpan:Identifiable,Equatable {
    var start:Date
    var end:Date
    var app:FrontApp
    var id:Date {start}
    var seconds:Double {max(0,end.timeIntervalSince(start))}
    func clipped(_ slice:DateInterval)->Self? {
        let a=max(start,slice.start),b=min(end,slice.end)
        return b>a ? Self(start:a,end:b,app:app):nil
    }
    func subtract(_ slice:DateInterval)->[Self] {
        guard clipped(slice) != nil else{return [self]}
        var result=[Self]()
        if start<slice.start {result.append(Self(start:start,end:slice.start,app:app))}
        if end>slice.end {result.append(Self(start:slice.end,end:end,app:app))}
        return result
    }
}

/// An interval needs two consecutive observations. A gap, pause or restart cannot supply elapsed time.
struct FrontAccumulator {
    private var previous:(Date,FrontApp)?
    private var tail:ForegroundSpan?
    private(set) var pending=[ForegroundSpan]()
    mutating func ingest(_ app:FrontApp?,at now:Date,calendar:Calendar) {
        defer {previous=app.map{(now,$0)}}
        guard let (time,prior)=previous,app != nil,now>time,now.timeIntervalSince(time)<=6 else{tail=nil;return}
        var start=time
        while start<now {
            let end=min(now,calendar.dateInterval(of:.day,for:start)?.end ?? now)
            guard end>start else{break}
            var segment=ForegroundSpan(start:start,end:end,app:prior)
            if let last=tail,last.end==start,last.app==prior,calendar.isDate(last.start,inSameDayAs:start) {
                segment.start=last.start
            }
            if pending.last?.id==segment.id {pending[pending.count-1]=segment}
            else {pending.append(segment)}
            tail=segment;start=end
        }
        if app != prior {tail=nil}
    }
    mutating func written(){pending.removeAll(keepingCapacity:true)}
    mutating func interrupt(){previous=nil;tail=nil}
}

private final class UsageDatabase {
    let db:OpaquePointer
    private let copy=unsafeBitCast(-1,to:sqlite3_destructor_type.self)
    init(directory:URL?)throws {
        let path=directory?.appendingPathComponent("foreground-v1.sqlite3").path
        if let directory {try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)}
        var con:OpaquePointer?
        let rc=sqlite3_open_v2(path ?? ":memory:",&con,SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,nil)
        guard rc==SQLITE_OK,let con else{sqlite3_close(con);throw CocoaError(.fileWriteUnknown)}
        db=con
        if let path {try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:path)}
        sqlite3_busy_timeout(db,600)
        try execute("PRAGMA secure_delete=ON; CREATE TABLE IF NOT EXISTS spans(a REAL PRIMARY KEY,b REAL NOT NULL,bundle TEXT NOT NULL,name TEXT NOT NULL,kind TEXT NOT NULL); CREATE INDEX IF NOT EXISTS by_end ON spans(b); CREATE TABLE IF NOT EXISTS totals(day TEXT PRIMARY KEY,active REAL NOT NULL,idle REAL NOT NULL);")
    }
    deinit {sqlite3_close(db)}
    func execute(_ sql:String)throws {
        guard sqlite3_exec(db,sql,nil,nil,nil)==SQLITE_OK else{throw CocoaError(.fileWriteUnknown)}
    }
    func transaction(_ action:()throws->Void)throws {
        try execute("BEGIN IMMEDIATE")
        do{try action();try execute("COMMIT")}
        catch{try? execute("ROLLBACK");throw error}
    }
    func statement(_ sql:String,_ body:(OpaquePointer)throws->Void)throws {
        var ptr:OpaquePointer?
        guard sqlite3_prepare_v2(db,sql,-1,&ptr,nil)==SQLITE_OK,let ptr else{throw CocoaError(.fileReadUnknown)}
        defer{sqlite3_finalize(ptr)}
        try body(ptr)
    }
    func bind(_ p:OpaquePointer,_ i:Int32,_ text:String){sqlite3_bind_text(p,i,text,-1,copy)}
    func done(_ p:OpaquePointer)throws {
        guard sqlite3_step(p)==SQLITE_DONE else{throw CocoaError(.fileWriteUnknown)}
    }
    func write(_ spans:[ForegroundSpan])throws {
        guard !spans.isEmpty else{return}
        try statement("INSERT OR REPLACE INTO spans VALUES(?,?,?,?,?)"){p in
            for x in spans where x.end>x.start {
                sqlite3_reset(p)
                sqlite3_bind_double(p,1,x.start.timeIntervalSince1970);sqlite3_bind_double(p,2,x.end.timeIntervalSince1970)
                bind(p,3,x.app.bundle);bind(p,4,x.app.bundle.isEmpty ? "":x.app.name);bind(p,5,x.app.kind.rawValue)
                try done(p)
            }
        }
    }
    func range(_ p:OpaquePointer,_ interval:DateInterval){
        sqlite3_bind_double(p,1,interval.end.timeIntervalSince1970)
        sqlite3_bind_double(p,2,interval.start.timeIntervalSince1970)
    }
    func rows(_ interval:DateInterval)throws->[ForegroundSpan] {
        var list=[ForegroundSpan]()
        try statement("SELECT a,b,bundle,name,kind FROM spans WHERE a<? AND b>? ORDER BY a"){p in
            range(p,interval)
            func string(_ index:Int32)->String{String(cString:sqlite3_column_text(p,index))}
            var result=sqlite3_step(p)
            while result==SQLITE_ROW {
                let kind=AppKind(rawValue:string(4)) ?? .other
                let app=FrontApp(bundle:string(2),name:string(3).isEmpty ? kind.rawValue:string(3),kind:kind)
                list.append(ForegroundSpan(start:Date(timeIntervalSince1970:sqlite3_column_double(p,0)),
                                           end:Date(timeIntervalSince1970:sqlite3_column_double(p,1)),app:app))
                result=sqlite3_step(p)
            }
            guard result==SQLITE_DONE else{throw CocoaError(.fileReadUnknown)}
        }
        return list
    }
    func remove(_ interval:DateInterval)throws {
        let remains=try rows(interval).flatMap{$0.subtract(interval)}
        try statement("DELETE FROM spans WHERE a<? AND b>?"){p in range(p,interval);try done(p)}
        try write(remains)
    }
    func compact(before cutoff:Date,calendar:Calendar)throws {
        let interval=DateInterval(start:.distantPast,end:cutoff)
        let old=try rows(interval).compactMap{$0.clipped(interval)}
        guard !old.isEmpty else{return}
        let groups=Dictionary(grouping:old,by:{LocalClock.day($0.start,calendar)})
        try transaction{
            try statement("INSERT INTO totals VALUES(?,?,?) ON CONFLICT(day) DO UPDATE SET active=active+excluded.active,idle=idle+excluded.idle"){p in
                for (key,list) in groups {
                    sqlite3_reset(p);bind(p,1,key)
                    sqlite3_bind_double(p,2,list.filter{!$0.app.kind.absent}.reduce(0){$0+$1.seconds})
                    sqlite3_bind_double(p,3,list.filter{$0.app.kind.absent}.reduce(0){$0+$1.seconds})
                    try done(p)
                }
            }
            try remove(interval)
        }
    }
}

actor ForegroundStore {
    private let directory:URL?
    private var db:UsageDatabase?
    private var clock=FrontAccumulator()
    private var savedAt=Date.distantPast
    private var maintenanceKey=""
    private var lastEnd:Date?
    init(directory:URL?){self.directory=directory}
    private func connection()throws->UsageDatabase {
        if let db{return db}
        let opened=try UsageDatabase(directory:directory)
        try opened.statement("SELECT MAX(b) FROM spans"){p in
            if sqlite3_step(p)==SQLITE_ROW,sqlite3_column_type(p,0) != SQLITE_NULL {
                lastEnd=Date(timeIntervalSince1970:sqlite3_column_double(p,0))
            }
        }
        db=opened
        return opened
    }
    func maintain(now:Date,days:Int,calendar:Calendar)throws {
        let key=LocalClock.day(now,calendar)+"-\(days)"
        guard key != maintenanceKey else{return}
        let db=try connection()
        if let cutoff=calendar.date(byAdding:.day,value:1-max(1,days),to:calendar.startOfDay(for:now)){
            // After a long sleep a still-buffered span can extend a row already
            // saved on disk. Compact the latest version once, never its prefix
            // followed by an old detail restored on the next flush.
            if let first=clock.pending.first,first.start<cutoff {try flush(interrupt:true)}
            try db.compact(before:cutoff,calendar:calendar)
        }
        maintenanceKey=key
    }
    func capture(_ app:FrontApp?,at now:Date,calendar:Calendar)throws->Bool {
        if db==nil {_=try connection()}
        if let lastEnd,now<lastEnd {clock.interrupt();return false}
        // Privacy boundary for every live writer, including imports from a sensor stub.
        clock.ingest(app?.kind.anonymous,at:now,calendar:calendar)
        lastEnd=now
        guard !clock.pending.isEmpty,(now.timeIntervalSince(savedAt)>=20 || app==nil || clock.pending.count>=48) else{return false}
        try flush()
        savedAt=now
        return true
    }
    func flush(interrupt:Bool=false)throws {
        if interrupt {clock.interrupt()}
        guard !clock.pending.isEmpty else{return}
        let db=try connection(),batch=clock.pending
        try db.transaction{try db.write(batch)}
        clock.written()
    }
    func read(_ interval:DateInterval)throws->[ForegroundSpan] {
        let saved=try connection().rows(interval)
        let changed=Set(clock.pending.map(\.id))
        return (saved.filter{!changed.contains($0.id)}+clock.pending).compactMap{$0.clipped(interval)}
    }
    func erase(_ interval:DateInterval?,calendar:Calendar)throws {
        try flush(interrupt:true)
        let db=try connection()
        try db.transaction {
            if let interval {
                try db.remove(interval)
                try db.statement("DELETE FROM totals WHERE day>=? AND day<=?"){p in
                    db.bind(p,1,LocalClock.day(interval.start,calendar))
                    db.bind(p,2,LocalClock.day(interval.end.addingTimeInterval(-0.001),calendar))
                    try db.done(p)
                }
            } else {try db.execute("DELETE FROM spans;DELETE FROM totals")}
        }
    }
    func total(for key:String)throws->Double? {
        let db=try connection()
        var s:Double?
        try db.statement("SELECT active FROM totals WHERE day=?"){p in
            db.bind(p,1,key)
            if sqlite3_step(p)==SQLITE_ROW {s=sqlite3_column_double(p,0)}
        }
        return s
    }
    func forget(_ bundle:String)throws {
        try flush(interrupt:true)
        let db=try connection()
        try db.statement("DELETE FROM spans WHERE bundle=?"){p in db.bind(p,1,bundle);try db.done(p)}
    }
}
