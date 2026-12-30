import Foundation
import SystemConfiguration

struct Rates {
    var incoming: Double?
    var outgoing: Double?
    static func format(_ v: Double?, short: Bool = false) -> String {
        guard var x = v, x.isFinite, x >= 0 else { return "—" }
        let units = short ? ["B","K","M","G"] : [" B/s"," KB/s"," MB/s"," GB/s"]
        var i = 0
        while x >= 1000 && i < 3 { x /= 1000; i += 1 }
        return String(format: x < 10 && i > 0 ? "%.1f" : "%.0f", x) + units[i]
    }
}
struct Counter {
    var source: String
    var a, b: UInt64
    var time = ProcessInfo.processInfo.systemUptime
    func delta(_ last: Self?) -> Rates {
        guard let last, last.source == source, time > last.time,
              a >= last.a, b >= last.b else { return Rates() }
        return Rates(incoming: Double(a-last.a)/(time-last.time), outgoing: Double(b-last.b)/(time-last.time))
    }
}
struct Link {
    var name = L("未连接"), kind = L("离线"), ip = "—"
    var rate = Rates()
    var down: Double = 0, up: Double = 0
}
struct Traffic: Codable {
    var day: Date = .distantPast
    var down = 0.0, up = 0.0
    mutating func add(_ current: Counter?, previous: Counter?, now: Date) {
        let start = Calendar.current.startOfDay(for: now)
        guard day == start else { self = Traffic(day: start); return }
        if let current, let previous, current.delta(previous).incoming != nil {
            down += Double(current.a-previous.a)
            up += Double(current.b-previous.b)
        }
    }
}
final class NetworkReader {
    private var previous: Counter?
    private var traffic = (UserDefaults.standard.data(forKey: "traffic").flatMap { try? JSONDecoder().decode(Traffic.self, from: $0) }) ?? Traffic()
    private var lastWrite = Date.distantPast
    private var types = [String:String]()
    init() {
        for item in SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [] {
            guard let name = SCNetworkInterfaceGetBSDName(item) as String? else { continue }
            types[name] = SCNetworkInterfaceGetInterfaceType(item) == kSCNetworkInterfaceTypeIEEE80211 ? "Wi-Fi" : L("以太网")
        }
    }
    func save() {
        #if !CHECK
        UserDefaults.standard.set(try? JSONEncoder().encode(traffic), forKey: "traffic")
        #endif
        lastWrite = Date()
    }
    func erase() { traffic = Traffic(); reset() }
    func reset() { previous = nil; save() }

    private func counter(_ name: String) -> Counter? {
        let index = if_nametoindex(name)
        guard index > 0 else { return nil }
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, Int32(index)]
        var n = 0
        guard sysctl(&mib, 6, nil, &n, nil, 0) == 0, n > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: n+1024)
        n = bytes.count
        guard sysctl(&mib, 6, &bytes, &n, nil, 0) == 0 else { return nil }
        return bytes.withUnsafeBytes { ptr in
            var pos = 0
            while pos + MemoryLayout<if_msghdr2>.size <= n {
                let m = ptr.loadUnaligned(fromByteOffset: pos, as: if_msghdr2.self)
                if m.ifm_type == RTM_IFINFO2 && m.ifm_index == index {
                    return Counter(source: name, a: m.ifm_data.ifi_ibytes, b: m.ifm_data.ifi_obytes)
                }
                guard m.ifm_msglen > 0 else { break }
                pos += Int(m.ifm_msglen)
            }
            return nil
        }
    }
    func read() -> Link {
        var link = Link()
        var cur: Counter?
        for family in ["IPv4","IPv6"] {
            let key = "State:/Network/Global/" + family
            guard let route = SCDynamicStoreCopyValue(nil, key as CFString) as? [String:Any],
                  let name = route["PrimaryInterface"] as? String else { continue }
            let addrKey = "State:/Network/Interface/\(name)/\(family)"
            let info = SCDynamicStoreCopyValue(nil, addrKey as CFString) as? [String:Any]
            link.ip = (info?["Addresses"] as? [String])?.first ?? "—"
            link.name = name
            link.kind = types[name] ?? (name.hasPrefix("utun") ? "VPN" : L("已连接"))
            cur = counter(name)
            break
        }
        traffic.add(cur, previous: previous, now: Date())
        if Date().timeIntervalSince(lastWrite) >= 30 { save() }
        link.rate = cur?.delta(previous) ?? Rates()
        previous = cur
        link.down = traffic.down; link.up = traffic.up
        return link
    }
}
extension Sample {
    var download: Double? { link.rate.incoming }
    var upload: Double? { link.rate.outgoing }
}
