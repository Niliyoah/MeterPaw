import Foundation
import Darwin

struct TaskRow: Identifiable {
    let id:Int32
    let name:String
    let rss:UInt64
    var load:Double?
}
final class ActivityReader {
    struct Tick {
        let born, ticks: UInt64
    }
    private var old = [Int32:Tick]()
    private var last = 0.0
    func reset() { old.removeAll(); last = 0 }
    func read() -> [TaskRow] {
        var ids = [Int32](repeating:0,count:max(256,Int(proc_listallpids(nil,0))+128))
        let bytes = Int32(ids.count*4)
        let n = proc_listallpids(&ids,bytes)
        guard n > 0 else { reset(); return [] }
        let now = ProcessInfo.processInfo.systemUptime
        var scale = mach_timebase_info_data_t()
        mach_timebase_info(&scale)
        let multiplier = 1e-7 * Double(scale.numer) / Double(scale.denom)
        var next = [Int32:Tick]()
        var result = [TaskRow]()
        for pid in ids.prefix(Int(n)) where pid > 0 {
            var info = proc_taskallinfo()
            let size = Int32(MemoryLayout.size(ofValue:info))
            guard proc_pidinfo(pid,PROC_PIDTASKALLINFO,0,&info,size) == size else { continue }
            let ticks = info.ptinfo.pti_total_user + info.ptinfo.pti_total_system
            let born = info.pbsd.pbi_start_tvsec*1000000 + info.pbsd.pbi_start_tvusec
            next[pid] = Tick(born:born,ticks:ticks)
            var load: Double?
            if let prev = old[pid], prev.born == born, prev.ticks <= ticks, now > last {
                load = Double(ticks-prev.ticks)*multiplier/(now-last)
            }
            var name = withUnsafeBytes(of:info.pbsd.pbi_name) { String(decoding:$0.prefix { $0 != 0 },as:UTF8.self) }
            if name.isEmpty { name = withUnsafeBytes(of:info.pbsd.pbi_comm) { String(decoding:$0.prefix { $0 != 0 },as:UTF8.self) } }
            result.append(TaskRow(id:pid,name:name,rss:info.ptinfo.pti_resident_size,load:load))
        }
        old = next; last = now
        return result
    }
}

enum Alarm: String, CaseIterable, Identifiable {
    case cpu = "CPU 均温", gpu = "GPU 均温", busy = "CPU 占用", pressure = "内存压力", disk = "磁盘剩余"
    var id: Self { self }
    func triggered(_ s: Sample, _ p: Preferences) -> Bool {
        switch self {
        case .cpu: (s.cpuMean ?? -1) >= Double(p.cpuLimit)
        case .gpu: (s.gpuMean ?? -1) >= Double(p.gpuLimit)
        case .busy: (s.usage.cpu ?? -1) >= Double(p.loadLimit)
        case .pressure: s.usage.detail.pressure == 4
        case .disk: s.usage.disk.map { ($0.total-$0.used)/1e9 < Double(p.diskLimit) } ?? false
        }
    }
}
struct Watch {
    var since = [Alarm:Date]()
    var sent = [Alarm:Date]()
    mutating func evaluate(_ s:Sample, _ p:Preferences) -> [Alarm] {
        var fired = [Alarm]()
        for alarm in Alarm.allCases {
            guard p.alarms.contains(alarm.rawValue), alarm.triggered(s,p) else {
                since[alarm] = nil; continue
            }
            let start = since[alarm] ?? s.time
            since[alarm] = start
            if s.time.timeIntervalSince(start) >= Double(p.hold),
               s.time.timeIntervalSince(sent[alarm] ?? .distantPast) >= Double(p.cooldown*60) {
                fired.append(alarm); sent[alarm] = s.time
            }
        }
        return fired
    }
}

enum Series: String, CaseIterable, Identifiable {
    case cpu = "CPU 温度", gpu = "GPU 温度", load = "CPU 占用", graphics = "GPU 占用", ram = "内存占用"
    var id:Self { self }
    case codex = "Codex 剩余额度"
    var column: Int {
        switch self {
        case .cpu, .codex: 0
        case .gpu: 1
        case .load: 2
        case .graphics: 3
        case .ram: 4
        }
    }
    func reading(_ s:Sample) -> Double? {
        switch self {
        case .cpu: s.cpuMean
        case .gpu: s.gpuMean
        case .load: s.cpuLoad
        case .graphics: s.gpuLoad
        case .ram: s.memoryPercent
        case .codex: nil
        }
    }
    var unit:String { self == .cpu || self == .gpu ? Display.unit : "%" }
}
