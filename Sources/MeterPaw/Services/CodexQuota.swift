import Foundation
import SwiftUI

struct QuotaWindow: Decodable, Equatable {
    let used: Double
    let minutes: Int
    let reset: Date
    private enum CodingKeys: String, CodingKey {
        case used = "used_percent", minutes = "window_minutes", reset = "resets_at"
    }
    init?(used:Double, minutes:Int, resetSeconds:Double) {
        guard used.isFinite,minutes > 0,minutes <= 525600,resetSeconds > 0,resetSeconds < 1e11 else { return nil }
        self.used = used; self.minutes = minutes
        reset = Date(timeIntervalSince1970:resetSeconds)
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        used = try c.decode(Double.self, forKey:.used)
        minutes = try c.decode(Int.self, forKey:.minutes)
        reset = Date(timeIntervalSince1970:try c.decode(Double.self, forKey:.reset))
        guard minutes > 0 && minutes <= 525600 && used.isFinite && reset.timeIntervalSince1970 < 1e11 else {
            throw DecodingError.dataCorruptedError(forKey:.minutes,in:c,debugDescription:"Invalid quota")
        }
    }
    var remaining: Double { max(0,min(100,100-used)) }
    var period: String { Self.duration(minutes) }
    static func duration(_ minutes:Int) -> String {
        if minutes % 1440 == 0 { return (Display.english ? "\(minutes/1440)d" : "\(minutes/1440) 天") }
        if minutes % 60 == 0 { return (Display.english ? "\(minutes/60)h" : "\(minutes/60) 小时") }
        return (Display.english ? "\(minutes) min" : "\(minutes) 分钟")
    }
    func percent(at now:Date) -> String {
        guard reset > now else { return "—" }
        if remaining > 0 && remaining < 1 { return "<1%" }
        return "\(Int(remaining.rounded(.down)))%"
    }
}
struct Quota: Equatable {
    let observed: Date
    let windows: [QuotaWindow]

    func stale(at now:Date) -> Bool { now.timeIntervalSince(observed) >= 900 }
    func display(at now:Date) -> String {
        let items = windows.map { $0.percent(at:now) }
        return (stale(at:now) && items.contains(where:{ $0 != "—" }) ? "≈" : "") + items.joined(separator:"/")
    }
    func tooltip(at now:Date, source:QuotaSource = .local) -> String {
        let values = windows.map { w in
            w.period + L("剩余 ") + w.percent(at:now) + " · " + (w.reset > now ? Self.date(w.reset) + L(" 重置") : L("等待新周期数据"))
        }
        return "Codex · " + L(source.rawValue) + " " + Self.syncDate(observed) + "\n" + values.joined(separator:"\n")
    }
    static func syncDate(_ time:Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier:"zh_CN")
        f.dateFormat = Calendar.current.isDateInToday(time) ? "HH:mm:ss" : "M/d HH:mm"
        return f.string(from:time)
    }
    static func date(_ time:Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier:"zh_CN")
        f.dateFormat = "M/d HH:mm"
        return f.string(from:time)
    }
}

// Only decode event_msg/token_count payloads. No user text, prompts or credentials
// are collected. Scans are bounded and run on a separate queue from hardware reads.
final class QuotaReader: @unchecked Sendable {
    private struct Event: Decodable {
        let timestamp, type:String
        let payload:Payload
        struct Payload:Decodable { let type:String; let rate_limits:Limits? }
        struct Limits:Decodable {
            let limit_id:String?
            let primary, secondary:QuotaWindow?
            enum Keys:String,CodingKey { case limit_id, primary, secondary }
            init(from decoder:Decoder) throws {
                let c = try decoder.container(keyedBy:Keys.self)
                limit_id = try c.decodeIfPresent(String.self,forKey:.limit_id)
                primary = try? c.decode(QuotaWindow.self,forKey:.primary)
                secondary = try? c.decode(QuotaWindow.self,forKey:.secondary)
            }
        }
    }
    private let root:URL
    private let fractional = ISO8601DateFormatter()
    private let seconds = ISO8601DateFormatter()
    private let token = Data("\"token_count\"".utf8)
    private let marker = Data("\"rate_limits\"".utf8)
    private struct Entry {
        let modified:Date
        let size:Int
        let reading:Quota?
    }
    private var cache = [URL:Entry]()
    init(root:URL? = nil) {
        self.root = root ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
        fractional.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
    }

    func parse(_ line:Data, now:Date) -> Quota? {
        guard line.count <= 32768, line.range(of:token) != nil, line.range(of:marker) != nil,
              let event = try? JSONDecoder().decode(Event.self,from:line), event.type == "event_msg",
              event.payload.type == "token_count", let r = event.payload.rate_limits,
              r.limit_id == "codex" || r.limit_id == nil,
              let date = fractional.date(from:event.timestamp) ?? seconds.date(from:event.timestamp),
              date.timeIntervalSince(now) < 60 else { return nil }
        let windows = [r.primary,r.secondary].compactMap { $0 }.sorted { $0.minutes < $1.minutes }
        guard !windows.isEmpty else { return nil }
        return Quota(observed:date,windows:windows)
    }
    private func tail(_ file:URL, now:Date) -> Quota? {
        guard let handle = try? FileHandle(forReadingFrom:file) else { return nil }
        defer { try? handle.close() }
        guard var end = try? handle.seekToEnd() else { return nil }
        let floor = end - min(end, 2*1024*1024)
        var fragment = Data()
        while end > floor {
            let start = end - min(end-floor,65536)
            do {
                try handle.seek(toOffset:start)
                guard var chunk = try handle.read(upToCount:Int(end-start)) else { return nil }
                chunk.append(fragment)
                var stop = chunk.endIndex
                while let index = chunk[..<stop].lastIndex(of:10) {
                    let first = index+1
                    if stop-first <= 32768, let record = parse(chunk[first..<stop], now:now) { return record }
                    stop = index
                }
                fragment = stop <= 32768 ? Data(chunk[..<stop]) : Data()
                if start == 0 { return parse(fragment,now:now) }
                end = start
            } catch { return nil }
        }
        return nil
    }

    func clear() { cache.removeAll() }
    func read(now:Date = Date()) -> Quota? {
        let keys: [URLResourceKey] = [.contentModificationDateKey,.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey]
        guard let files = FileManager.default.enumerator(at:root,includingPropertiesForKeys:keys,options:[.skipsHiddenFiles,.skipsPackageDescendants]) else { clear(); return nil }
        var candidates = [(file:URL, date:Date, size:Int)]()
        for case let file as URL in files where file.pathExtension == "jsonl" {
            guard let p = try? file.resourceValues(forKeys:Set(keys)), p.isRegularFile == true,
                  p.isSymbolicLink != true, let date = p.contentModificationDate, let size = p.fileSize, size > 0 else { continue }
            candidates.append((file,date,size))
        }
        var next = [URL:Entry]()
        var best:Quota?
        for (file,date,size) in candidates.sorted(by:{$0.date > $1.date}).prefix(12) {
            if let best, date < best.observed.addingTimeInterval(-2) { break }
            let value:Quota?
            if let existing = cache[file],existing.modified == date,existing.size == size {
                value = existing.reading
            } else {
                var reading = tail(file,now:now)
                if let old = cache[file], old.size < size, let prior = old.reading,
                   prior.observed > (reading?.observed ?? .distantPast) { reading = prior }
                value = reading
            }
            next[file] = Entry(modified:date,size:size,reading:value)
            if let value, value.observed > (best?.observed ?? .distantPast) { best = value }
        }
        cache = next
        return best
    }
}

struct QuotaCard: View {
    let snapshot:Snapshot
    var quota:Quota? { snapshot.quota }
    let online:Bool
    let now: Date
    let refresh: () -> Void
    let history: () -> Void
    let loading: Bool
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:6) {
                Image(systemName:"terminal").foregroundStyle(.teal)
                Text(L("Codex 剩余额度")).font(.headline)
                Spacer()
                if loading {
                    Text(online ? L("同步中…") : L("读取中…")).font(.caption).foregroundStyle(.secondary)
                } else if let q = quota {
                    Text(L(snapshot.source.rawValue) + " " + Quota.syncDate(q.observed)).font(.caption)
                        .foregroundStyle(q.stale(at:now) ? Color.orange : Color.secondary)
                }
                Button(action:history) { Image(systemName:"chart.xyaxis.line") }
                    .buttonStyle(PanelActionStyle(icon:true)).accessibilityLabel(L("额度历史"))
                    .help(L("查看近 7 天额度")).controlProbe("额度历史")
                Button(action:refresh) { Image(systemName:"arrow.clockwise") }
                    .buttonStyle(PanelActionStyle(icon:true)).accessibilityLabel(L("刷新额度")).controlProbe("刷新额度")
                    .disabled(loading).help(online ? L("立即查询 Codex 账户") : L("重新读取本机记录"))
            }
            if let q = quota {
                ForEach(q.windows.indices,id:\.self) { i in
                    let w = q.windows[i]
                    HStack(spacing:9) {
                        Text(w.period).foregroundStyle(.secondary)
                        Text(w.percent(at:now)).fontWeight(.semibold).monospacedDigit()
                        if now < w.reset {
                            ProgressView(value:w.remaining,total:100).tint(w.remaining <= 15 ? .orange : .teal)
                            Text(Quota.date(w.reset) + L(" 重置")).font(.caption).foregroundStyle(.secondary)
                        } else { Spacer(); Text(L("已过重置时间，等待新记录")).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                if q.stale(at:now) { Text(L("数据已超过 15 分钟，可能有延迟。")).font(.caption).foregroundStyle(.orange) }
            } else {
                Text(loading ? L("正在获取额度…") : L("暂无有效记录"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let issue = snapshot.issue {
                Text(L(issue.rawValue) + L("，稍后自动重试。")).font(.caption).foregroundStyle(.orange)
                if let last = snapshot.lastSuccess {
                    Text(L("上次账户同步 ") + Quota.date(last)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }.tile()
    }
}

extension QuotaReader {
    // One bounded pass over recent local quota events. Ignore partial lines, long
    // records and symbolic links. This never makes an account request.
    func recent(now: Date, cancelled: () -> Bool = { false }) -> [TrendRow] {
        let cutoff = now.addingTimeInterval(-TrendStore.week)
        let keys: Set<URLResourceKey> = [.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]
        guard let files = FileManager.default.enumerator(at:root,includingPropertiesForKeys:Array(keys),
            options:[.skipsHiddenFiles,.skipsPackageDescendants]) else { return [] }
        var candidates = [(URL,Date)]()
        for case let url as URL in files where url.pathExtension == "jsonl" {
            if cancelled() { return [] }
            guard let p = try? url.resourceValues(forKeys:keys), p.isRegularFile == true,
                  p.isSymbolicLink != true, let date = p.contentModificationDate, date >= cutoff else { continue }
            candidates.append((url,date))
        }
        var rows = [TrendRow]()
        var budget = 256 * 1024 * 1024
        for (url,_) in candidates.sorted(by:{$0.1 > $1.1}).prefix(256) {
            guard budget > 0, !cancelled() else { break }
            guard let handle = try? FileHandle(forReadingFrom:url) else { continue }
            defer { try? handle.close() }
            guard let size = try? handle.seekToEnd() else { continue }
            let start = size - min(UInt64(budget),size)
            do { try handle.seek(toOffset:start) } catch { continue }
            var carry = Data()
            var skip = start > 0
            while budget > 0, let block = try? handle.read(upToCount:min(524288,budget)), !block.isEmpty {
                if cancelled() { return [] }
                budget -= block.count
                carry.append(block)
                var offset = carry.startIndex
                while let nl = carry[offset...].firstIndex(of:10) {
                    if !skip, nl-offset <= 32768, let hit = parse(carry[offset..<nl],now:now),
                       hit.observed >= cutoff, hit.observed <= now {
                        rows += TrendRow.quota(hit)
                    }
                    skip = false
                    offset = nl+1
                }
                if carry.endIndex-offset > 32768 {
                    carry = Data()
                    skip = true
                } else { carry = Data(carry[offset...]) }
            }
            // A complete final JSON object may lack a terminating newline.
            if !skip, !carry.isEmpty, let hit = parse(carry,now:now),
               hit.observed >= cutoff, hit.observed <= now {
                rows += TrendRow.quota(hit)
            }
        }
        return rows
    }
}
