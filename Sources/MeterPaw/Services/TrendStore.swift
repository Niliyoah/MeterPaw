import Foundation
import SQLite3

// Each hardware row is the mean of the valid readings in a minute.
// Each quota row is the final observation for one minute, window and reset.
struct TrendRow: Sendable, Equatable {
    let time: Date
    let period: Int
    let reset: Double
    let values: [Double?]

    init(time: Date, period: Int = 0, reset: Double = 0, values: [Double?]) {
        self.time = time
        self.period = period
        self.reset = reset
        self.values = values
    }

    var minute: Int { Int(time.timeIntervalSince1970 / 60) }
    static func quota(_ quota: Quota) -> [Self] {
        quota.windows.compactMap { window in
            guard quota.observed < window.reset else { return nil }
            return Self(time:quota.observed, period:window.minutes,
                        reset:window.reset.timeIntervalSince1970, values:[window.remaining])
        }
    }
}

struct MinuteMean {
    private var sums = Array(repeating:0.0,count:5)
    private var counts = Array(repeating:0,count:5)
    private var last: Date?
    var row: TrendRow? {
        guard let last else { return nil }
        return TrendRow(time:last,values:sums.indices.map { counts[$0] == 0 ? nil : sums[$0]/Double(counts[$0]) })
    }
    mutating func add(_ sample: Sample) -> TrendRow? {
        var finished: TrendRow?
        if let last, sample.time < last || floor(sample.time.timeIntervalSince1970/60) != floor(last.timeIntervalSince1970/60) {
            if last <= sample.time { finished = row }
            self = Self()
        }
        let values = [sample.cpuMean,sample.gpuMean,sample.cpuLoad,sample.gpuLoad,sample.memoryPercent]
        for (i,value) in values.enumerated() {
            if let value, value.isFinite { sums[i] += value; counts[i] += 1 }
        }
        last = sample.time
        return finished
    }
}

// All SQLite operations go through one utility queue. No account ID, session
// content, IP address or process information is written to the database.
final class TrendStore: @unchecked Sendable {
    static let week: TimeInterval = 7*86400
    private let queue = DispatchQueue(label:"local.meterpaw.history",qos:.utility)
    private var db: OpaquePointer?
    private var failed = false
    private let path: String

    init(path: String) { self.path = path }
    // Keep an existing database and its SQLite journals together across upgrades.
    static func historyURL(in support: URL) -> URL {
        let current = support.appendingPathComponent("MeterPaw/history.sqlite")
        let legacy = support.appendingPathComponent("ThermoBar/history.sqlite")
        let files = FileManager.default
        if files.fileExists(atPath: current.path) { return current }
        return files.fileExists(atPath: legacy.path) ? legacy : current
    }

    static func local() -> TrendStore {
        #if CHECK
        return TrendStore(path:":memory:")
        #else
        let support = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support",isDirectory:true)
        return TrendStore(path:historyURL(in:support).path)
        #endif
    }
    deinit { sqlite3_close(db) }
    private func open() -> Bool {
        if db != nil { return true }
        if path != ":memory:" {
            let dir = URL(fileURLWithPath:path).deletingLastPathComponent()
            do {
                try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,
                                                        attributes:[.posixPermissions:0o700])
            } catch { return false }
        }
        guard sqlite3_open_v2(path,&db,SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW,nil) == SQLITE_OK,
              sqlite3_exec(db,"CREATE TABLE IF NOT EXISTS readings (bucket INTEGER, period INTEGER, reset REAL, stamp REAL, a REAL, b REAL, c REAL, d REAL, e REAL, PRIMARY KEY(bucket,period,reset)) WITHOUT ROWID",nil,nil,nil) == SQLITE_OK
        else {
            sqlite3_close(db); db = nil; return false
        }
        return true
    }
    func save(_ rows:[TrendRow], now:Date = Date()) {
        queue.async { [self] in
            guard open(), sqlite3_exec(db,"BEGIN IMMEDIATE",nil,nil,nil) == SQLITE_OK else { failed = true; return }
            var ok = false
            defer {
                if !ok {
                    sqlite3_exec(db,"ROLLBACK",nil,nil,nil)
                }
                failed = !ok
            }
            let end = now.timeIntervalSince1970, start = end - Self.week
            var cleanup: OpaquePointer?
            guard sqlite3_prepare_v2(db,"DELETE FROM readings WHERE (bucket <= ? AND stamp < ?) OR bucket > ?",-1,&cleanup,nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(cleanup) }
            sqlite3_bind_int64(cleanup,1,Int64(start/60))
            sqlite3_bind_double(cleanup,2,start)
            sqlite3_bind_int64(cleanup,3,Int64(end/60))
            guard sqlite3_step(cleanup) == SQLITE_DONE else { return }
            if !rows.isEmpty {
                var stmt: OpaquePointer?
                let query = """
                INSERT INTO readings VALUES (?,?,?,?,?,?,?,?,?)
                ON CONFLICT(bucket,period,reset) DO UPDATE SET
                stamp=excluded.stamp,a=excluded.a,b=excluded.b,c=excluded.c,d=excluded.d,e=excluded.e
                WHERE excluded.stamp > readings.stamp
                """
                guard sqlite3_prepare_v2(db,query,-1,&stmt,nil) == SQLITE_OK else { return }
                defer { sqlite3_finalize(stmt) }
                for row in rows where (start...end).contains(row.time.timeIntervalSince1970) {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    sqlite3_bind_int64(stmt,1,Int64(row.minute))
                    sqlite3_bind_int64(stmt,2,Int64(row.period))
                    sqlite3_bind_double(stmt,3,row.reset)
                    sqlite3_bind_double(stmt,4,row.time.timeIntervalSince1970)
                    for (i,v) in row.values.prefix(5).enumerated() {
                        if let v, v.isFinite { sqlite3_bind_double(stmt,Int32(5+i),v) }
                    }
                    guard sqlite3_step(stmt) == SQLITE_DONE else { return }
                }
            }
            ok = sqlite3_exec(db,"COMMIT",nil,nil,nil) == SQLITE_OK
        }
    }

    struct Result: Sendable {
        var rows = [TrendRow]()
        var error = false
    }
    // Call on queue only.
    private func query(now: Date, quota: Bool, probe:Int? = nil) -> Result {
        var stmt: OpaquePointer?
        let predicate = probe != nil ? "= ?" : (quota ? "> 0" : "= 0")
        let sql = "SELECT * FROM readings WHERE bucket >= ? AND period " + predicate + " ORDER BY bucket,stamp"
        guard open(), sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK else { return Result(error:true) }
        defer { sqlite3_finalize(stmt) }
        let cutoff = now.addingTimeInterval(-Self.week)
        sqlite3_bind_int64(stmt,1,Int64(cutoff.timeIntervalSince1970/60))
        if let probe { sqlite3_bind_int64(stmt,2,Int64(probe)) }
        var result = Result(error:failed)
        var code = sqlite3_step(stmt)
        while code == SQLITE_ROW {
            let time = Date(timeIntervalSince1970:sqlite3_column_double(stmt,3))
            if (cutoff...now).contains(time) {
                let values: [Double?] = (4..<(quota ? 5 : 9)).map {
                    sqlite3_column_type(stmt,Int32($0)) == SQLITE_NULL ? nil : sqlite3_column_double(stmt,Int32($0))
                }
                result.rows.append(TrendRow(time:time,period:Int(sqlite3_column_int64(stmt,1)),
                                           reset:sqlite3_column_double(stmt,2),values:values))
            }
            code = sqlite3_step(stmt)
        }
        if code != SQLITE_DONE { result.error = true }
        return result
    }
    func read(now:Date, quota:Bool) async -> Result {
        await withCheckedContinuation { continuation in
            queue.async { [self] in continuation.resume(returning:query(now:now,quota:quota)) }
        }
    }
    func readProbe(_ key:String,now:Date) async -> Result {
        guard ProbeKey.allowed.contains(key) else { return Result(error:true) }
        return await withCheckedContinuation { continuation in
            queue.async { [self] in continuation.resume(returning:query(now:now,quota:false,probe:ProbeKey.period(key))) }
        }
    }
    func erase() -> Bool {
        queue.sync {
            guard open(), sqlite3_exec(db,"DELETE FROM readings",nil,nil,nil) == SQLITE_OK else { return false }
            failed = false
            return true
        }
    }
    func flush() { queue.sync {} }
}
