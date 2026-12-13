import Foundation
import SQLite3

struct LifeSettings: Codable, Equatable {
    var appearance = "system"
    var themeName: String?
    var theme: WhaleTheme {themeName.flatMap(WhaleTheme.init(rawValue:)) ?? .tide}
    var avatar = "anime"
    var avatarPicked: Bool?
    var hideDockIcon: Bool?
    var hydrateGoal = 8
    var focusMinutes = 25
    var focusRestMinutes = 5
    var forceBreaks = false
    var yarnBreaks:Bool?
    var restBackdrop: String?
    var focusAudio = "none"
    var focusOnShortcut: String?
    var focusOffShortcut: String?
    var quietUntil: Double?
    var habitMarks: [String: [String: Int]] = [:]
    var focusTimeByDay: [String:Int]?
    var notes: [LifeNote] = []
    var weatherCity: WeatherCity?
    var cachedWeather: WeatherReading?
    var briefs: BriefPreferences?
    var speech: SpeechPreferences?
    var calendarFold: CalendarFold?
    var foregroundPreferences: ForegroundPreferences?
    var recordingShortcut:RecordingShortcut?
    var paletteShortcut:AppShortcut?
    var careTiming:CareTiming?
    var careVoice:Bool?
    var desktopCat:CatPreferences?
    var suggestDayPlan:Bool?
    var research:ResearchPreferences?
    var smartPreferences:SmartPreferences?
    var workoutFile:WorkoutFile?
    var displayAvatar:String {
        if avatar=="none" {return "none"}
        if avatar=="whale",avatarPicked==true {return "whale"}
        return "theme"
    }
    mutating func applyTheme(_ theme:WhaleTheme) {
        themeName=theme.rawValue
        if let coat=theme.coat {
            var prefs=desktopCat ?? CatPreferences()
            prefs.coat=coat
            desktopCat=prefs
        }
    }
}

struct LifeNote: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var text: String
    var at: Double
}

struct WeatherCity: Codable, Equatable, Identifiable {
    var id: String { "\(latitude),\(longitude)" }
    let name: String
    let latitude: Double
    let longitude: Double
    var country: String?
}

struct WeatherReading: Codable, Equatable {
    let city: String
    let temperature: Double
    let apparent: Double
    let code: Int
    let rain: Int?
    let tomorrowRain: Int?
    let at: Double
    var tomorrowLow:Double?
    var tomorrowHigh:Double?
    var tomorrowCode:Int?
    var uvIndex:Double?
}

struct DeskConversation: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var title = "新对话"
    var messages: [DeskMessage] = []
    var modelHistory: [OnlineTurn] = []
}

private final class LifeDatabase {
    private let db: OpaquePointer
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(_ url: URL, readOnly: Bool = false) throws {
        if !readOnly { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true) }
        var connection: OpaquePointer?
        let mode = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        let result = sqlite3_open_v2(url.path, &connection, mode | SQLITE_OPEN_FULLMUTEX, nil)
        guard result == SQLITE_OK, let connection else {
            sqlite3_close(connection)
            throw CocoaError(.fileReadCorruptFile)
        }
        db = connection
        if !readOnly {
            try run("PRAGMA journal_mode = WAL")
            try run("PRAGMA synchronous = FULL")
            try run("CREATE TABLE IF NOT EXISTS sections (key TEXT PRIMARY KEY, value BLOB NOT NULL)")
        }
    }

    deinit { sqlite3_close(db) }

    private func run(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
    }

    func sections() throws -> [String: Data] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT key, value FROM sections", -1, &statement, nil) == SQLITE_OK
        else { throw CocoaError(.fileReadCorruptFile) }
        defer { sqlite3_finalize(statement) }
        var sections: [String: Data] = [:]
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW {
            guard let key = sqlite3_column_text(statement, 0), let bytes = sqlite3_column_blob(statement, 1)
            else { throw CocoaError(.fileReadCorruptFile) }
            sections[String(cString: key)] = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 1)))
            status = sqlite3_step(statement)
        }
        guard status == SQLITE_DONE else { throw CocoaError(.fileReadCorruptFile) }
        return sections
    }

    func load() throws -> Archive? {
        let sections = try sections()
        guard let core = sections["habits"] else { return nil }
        var archive = try Archive.read(core)
        let decoder = JSONDecoder()
        if let rows = sections["life"] { archive.life = try decoder.decode(LifeSettings?.self, from: rows) }
        if let rows = sections["chat"] { archive.conversations = try decoder.decode([DeskConversation]?.self, from: rows) }
        return archive
    }

    func save(_ archive: Archive) throws {
        var core = archive
        core.life = nil
        core.conversations = nil
        let encoder = JSONEncoder()
        let sections = [
            "habits": try encoder.encode(core),
            "life": try encoder.encode(archive.life),
            "chat": try encoder.encode(archive.conversations)
        ]
        try run("BEGIN IMMEDIATE")
        do {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO sections VALUES (?, ?)", -1, &statement, nil) == SQLITE_OK
            else { throw CocoaError(.fileWriteUnknown) }
            defer { sqlite3_finalize(statement) }
            for (key, bytes) in sections {
                sqlite3_reset(statement)
                sqlite3_bind_text(statement, 1, key, -1, transient)
                bytes.withUnsafeBytes { buffer in
                    _ = sqlite3_bind_blob(statement, 2, buffer.baseAddress, Int32(buffer.count), transient)
                }
                guard sqlite3_step(statement) == SQLITE_DONE else { throw CocoaError(.fileWriteUnknown) }
            }
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }
}

final class DiskStore: @unchecked Sendable {
    private let io = DispatchQueue(label: "local.whalebreath.life-storage", qos: .utility)
    private var database: LifeDatabase?
    private var file: URL?
    private var legacy: URL?
    private var legacyDatabase: URL?
    private var destination: URL?
    private var error = ""
    private(set) var migrated = false
    var planDirectory: URL? { destination?.deletingLastPathComponent() }

    init(file: URL) { self.file = file }

    init(directory: URL) {
        legacy = directory.appendingPathComponent("habits-v1.json")
        legacyDatabase = directory.appendingPathComponent("life-v2.sqlite3")
        destination = directory.appendingPathComponent("life-v3.sqlite3")
    }

    convenience init(test: Bool) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.init(directory: support.appendingPathComponent("WhaleBreath", isDirectory: true))
        if test { legacy = nil; legacyDatabase = nil; destination = nil }
    }

    func legacyPlanData() throws -> LegacyPlanData {
        if let legacyDatabase, FileManager.default.fileExists(atPath: legacyDatabase.path) {
            let sections = try LifeDatabase(legacyDatabase, readOnly: true).sections()
            return LegacyPlanData(core: sections["habits"], daily: sections["plan"], life:sections["life"])
        }
        let source = legacy ?? file
        if let source, FileManager.default.fileExists(atPath: source.path) {
            return LegacyPlanData(core: try Data(contentsOf: source), daily: nil)
        }
        return LegacyPlanData()
    }

    func load() async -> Archive {
        await withCheckedContinuation { continuation in
            io.async { continuation.resume(returning: self.loadOnQueue()) }
        }
    }

    private func loadOnQueue() -> Archive {
        if let destination {
            do {
                database = try LifeDatabase(destination)
                if let archive = try database?.load() { return archive }
            } catch {
                self.error = "原记录暂时无法读取，正在使用本机恢复存档。"
                database = nil
                let directory = destination.deletingLastPathComponent()
                for index in 0..<100 {
                    let suffix = index == 0 ? "" : "-\(index)"
                    let url = directory.appendingPathComponent("life-v3-recovery\(suffix).sqlite3")
                    do {
                        let recovery = try LifeDatabase(url)
                        let stored = try recovery.load()
                        database = recovery
                        if let stored { return stored }
                        break
                    } catch { continue }
                }
            }
            if let legacyDatabase, FileManager.default.fileExists(atPath: legacyDatabase.path),
               let archive = try? LifeDatabase(legacyDatabase, readOnly: true).load() {
                migrated = true
                _ = saveOnQueue(archive)
                return archive
            }
            if let legacy, let bytes = try? Data(contentsOf: legacy), let archive = try? Archive.read(bytes) {
                migrated = true
                _ = saveOnQueue(archive)
                return archive
            }
        }
        guard let file, let bytes = try? Data(contentsOf: file) else { return Archive() }
        if let archive = try? Archive.read(bytes) { return archive }
        error = "原记录暂时无法读取，正在使用本机恢复存档。"
        for index in 0..<100 {
            let suffix = index == 0 ? "" : "-\(index)"
            let recovery = file.deletingLastPathComponent().appendingPathComponent("habits-recovery\(suffix).json")
            if !FileManager.default.fileExists(atPath: recovery.path) { self.file = recovery; break }
            if let bytes = try? Data(contentsOf: recovery), let archive = try? Archive.read(bytes) {
                self.file = recovery
                return archive
            }
        }
        return Archive()
    }

    func save(_ value: Archive) async -> Bool {
        await withCheckedContinuation { continuation in
            io.async { continuation.resume(returning: self.saveOnQueue(value)) }
        }
    }

    private func saveOnQueue(_ value: Archive) -> Bool {
        do {
            if let database { try database.save(value) }
            else if let file { try JSONEncoder().encode(value).write(to: file, options: .atomic) }
            else if destination != nil { throw CocoaError(.fileWriteUnknown) }
            if error.hasPrefix("记录尚未") { error = "" }
            return true
        } catch {
            self.error = "记录尚未写入磁盘，将自动重试。"
            return false
        }
    }
}
