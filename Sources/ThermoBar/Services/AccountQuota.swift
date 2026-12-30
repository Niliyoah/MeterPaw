import Foundation
import Darwin

enum QuotaSource: String {
    case account = "账户同步"
    case local = "本机记录"
    case saved = "上次结果"
}
enum SyncIssue: String, Error {
    case missing = "未找到 Codex 命令行"
    case timeout = "账户查询超时"
    case unavailable = "账户查询失败，请检查网络和登录状态"
    case empty = "账户没有返回有效的额度窗口"
}

struct Snapshot {
    var quota: Quota?
    var source: QuotaSource
    var lastSuccess: Date?
    var issue: SyncIssue?

    static func fallback(_ local:Quota?, previous:Snapshot, issue:SyncIssue) -> Snapshot {
        let useLocal = (local?.observed ?? .distantPast) >= (previous.quota?.observed ?? .distantPast)
        return Snapshot(quota: useLocal ? local : previous.quota,
                        source: useLocal ? .local : .saved,
                        lastSuccess: previous.lastSuccess, issue:issue)
    }
    func nextCheck(now: Date, minutes: Int) -> Date {
        var next = now.addingTimeInterval(minutes == 0 ? 30 : Double(minutes)*60)
        if minutes > 0, issue != nil { next = min(next, now.addingTimeInterval(60)) }
        for w in quota?.windows ?? [] {
            let boundary = w.reset > now ? w.reset.addingTimeInterval(0.5) : now.addingTimeInterval(60)
            next = min(next,boundary)
        }
        return next
    }
}

// Uses only the installed app server's stdio protocol. No shell, token files,
// public listening sockets, model turns or credit operations.
enum AccountQuota {
    static func decode(_ message: [String:Any], now:Date) throws -> Quota {
        guard let payload = message["result"] as? [String:Any] else { throw SyncIssue.unavailable }
        let map = payload["rateLimitsByLimitId"] as? [String:Any]
        guard let limit = (map?["codex"] ?? payload["rateLimits"]) as? [String:Any],
              (limit["limitId"] as? String ?? "codex") == "codex" else { throw SyncIssue.empty }
        var windows = [QuotaWindow]()
        for field in ["primary","secondary"] {
            guard let w = limit[field] as? [String:Any],
                  let used = w["usedPercent"] as? NSNumber,
                  let minutes = w["windowDurationMins"] as? NSNumber,
                  let reset = w["resetsAt"] as? NSNumber,
                  ![used,minutes,reset].contains(where:{ CFGetTypeID($0) == CFBooleanGetTypeID() }),
                  minutes.doubleValue.rounded() == minutes.doubleValue,
                  let window = QuotaWindow(used:used.doubleValue,minutes:minutes.intValue,resetSeconds:reset.doubleValue)
            else { continue }
            windows.append(window)
        }
        guard windows.contains(where:{ $0.reset > now }) else { throw SyncIssue.empty }
        return Quota(observed:now, windows:windows.sorted { $0.minutes < $1.minutes })
    }
    static func read(paths:[String] = ["/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
                     "/Applications/Codex.app/Contents/Resources/codex",
                     "/opt/homebrew/bin/codex","/usr/local/bin/codex"]) throws -> Quota {
        guard let path = paths.first(where:FileManager.default.isExecutableFile(atPath:)) else { throw SyncIssue.missing }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath:path)
        proc.arguments = ["app-server","--stdio"]
        proc.currentDirectoryURL = URL(fileURLWithPath:"/")
        var env = ProcessInfo.processInfo.environment.filter { ["HOME","TMPDIR","USER","LANG","LOGNAME"].contains($0.key) }
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
        proc.environment = env
        let input = Pipe(), output = Pipe()
        proc.standardInput = input; proc.standardOutput = output
        proc.standardError = FileHandle.nullDevice
        try Task.checkCancellation()
        try proc.run()
        let writer = input.fileHandleForWriting
        let reader = output.fileHandleForReading
        defer {
            try? writer.close()
            try? reader.close()
            for _ in 0..<10 where proc.isRunning { usleep(20000) }
            if proc.isRunning { proc.terminate() }
        }
        func send(_ line:String) throws {
            guard proc.isRunning else { throw SyncIssue.unavailable }
            try writer.write(contentsOf:Data((line+"\n").utf8))
        }
        let version = Bundle.main.object(forInfoDictionaryKey:"ThermoBarVersion") as? String ?? "Dev"
        try send(#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"thermobar","title":"ThermoBar","version":"\#(version)"}}}"#)
        let end = ProcessInfo.processInfo.systemUptime + 12
        var buffer = Data(), block = [UInt8](repeating:0,count:16384)
        var fd = pollfd(fd:reader.fileDescriptor,events:Int16(POLLIN),revents:0)
        var initialized = false
        while ProcessInfo.processInfo.systemUptime < end {
            try Task.checkCancellation()
            let ready = poll(&fd,1,200)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { throw SyncIssue.unavailable }
            let length = Darwin.read(fd.fd,&block,block.count)
            guard length > 0, buffer.count + length < 2_097_152 else { throw SyncIssue.unavailable }
            buffer.append(contentsOf:block.prefix(length))
            while let newline = buffer.firstIndex(of:10) {
                let line = buffer[..<newline]
                buffer.removeSubrange(...newline)
                guard let object = try? JSONSerialization.jsonObject(with:line) as? [String:Any],
                      let id = object["id"] as? Int, object["method"] == nil else { continue }
                if object["error"] != nil { throw SyncIssue.unavailable }
                if id == 1 && !initialized {
                    initialized = true
                    try send(#"{"method":"initialized"}"#)
                    try send(#"{"id":2,"method":"account/rateLimits/read","params":{"excludeResetCreditDetails":true}}"#)
                } else if id == 2 && initialized {
                    return try decode(object,now:Date())
                }
            }
        }
        throw SyncIssue.timeout
    }
}

@MainActor
final class QuotaSync {
    private let reader = QuotaReader()
    private let queue = DispatchQueue(label:"local.thermobar.quota",qos:.utility)
    private var active:Task<Snapshot,Never>?
    private var timer: Timer?
    private var generation = 0
    private var lastAttempt = Date.distantPast
    private let monitor: Monitor
    var updated:(() -> Void)?
    init(_ model: Monitor) { monitor = model }
    func stop() {
        generation += 1
        active?.cancel(); active = nil
        timer?.invalidate(); timer = nil
        monitor.quotaLoading = false
    }
    func configure() {
        stop()
        monitor.snapshot = Snapshot(source:.local)
        queue.async { [reader] in reader.clear() }
        if monitor.options.readCodex { refresh() } else { updated?() }
    }
    func opened() {
        let elapsed = Date().timeIntervalSince(lastAttempt)
        if elapsed < 0 || elapsed >= (monitor.options.syncMinutes == 0 ? 5 : 60) { refresh() }
    }
    func refresh() {
        guard monitor.options.readCodex, active == nil else { return }
        #if CHECK
        let now = Date()
        let window = QuotaWindow(used:34,minutes:10080,resetSeconds:now.timeIntervalSince1970+86400)!
        monitor.snapshot = Snapshot(quota:Quota(observed:now,windows:[window]),source:.local)
        updated?()
        #else
        timer?.invalidate(); timer = nil
        monitor.quotaLoading = true
        let minutes = monitor.options.syncMinutes, id = generation
        let prior = monitor.snapshot
        lastAttempt = Date()
        let job = Task.detached(priority:.utility) { [queue,reader] () -> Snapshot in
            if minutes == 0 {
                return Snapshot(quota:queue.sync { reader.read() },source:.local)
            }
            do {
                let response = try AccountQuota.read()
                return Snapshot(quota:response, source:.account, lastSuccess:response.observed)
            } catch {
                if Task.isCancelled { return prior }
                return Snapshot.fallback(queue.sync { reader.read() },previous:prior,
                                         issue:error as? SyncIssue ?? .unavailable)
            }
        }
        active = job
        Task { [weak self] in
            let result = await job.value
            guard let self, self.generation == id else { return }
            self.active = nil
            self.monitor.quotaLoading = false
            self.monitor.snapshot = result
            self.updated?()
            let now = Date()
            let next = result.nextCheck(now:now,minutes:minutes)
            let t = Timer(fire:next,interval:0,repeats:false) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
            RunLoop.main.add(t,forMode:.common)
            self.timer = t
        }
        #endif
    }
}
