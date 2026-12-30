import Foundation
import IOKit

struct Capacity {
    let used: Double
    let total: Double

    init?(used: Double, total: Double) {
        guard total.isFinite, total > 0, used >= 0, used <= total else { return nil }
        self.used = used
        self.total = total
    }
    var percent: Double { 100 * used / total }

    func description(unit: Double, label: String) -> String {
        String(format: "%.1f / %.1f %@", used / unit, total / unit, label)
    }
}

struct Usage {
    var cores = [Double?]()
    var detail = MemoryDetail()
    var io = Rates()
    var cpu, gpu: Double?
    var user, system, idle: Double?
    var memory, disk: Capacity?

    static func percent(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))%" } ?? "—"
    }
    var compact: [(String, Double?)] {
        [("CPU",cpu), ("GPU",gpu), (L("内存"),memory?.percent), (L("硬盘"),disk?.percent)]
    }
    var summary: String {
        compact.map { "\($0.0) \(Self.percent($0.1))" }.joined(separator: "   ")
    }
}

struct CPUTicks {
    let user, system, idle, nice: UInt32
    func load(since previous: Self) -> Double? {
        let work = Double(user &- previous.user) + Double(system &- previous.system) + Double(nice &- previous.nice)
        let total = work + Double(idle &- previous.idle)
        return total > 0 ? 100 * work / total : nil
    }
}

// Called only on the serial sampling queue. No external processes or privileged helper.
final class UsageReader {
    private let hardware = Hardware()
    private var detail = MemoryDetail()
    private var split: (Double, Double, Double)?
    private var previous: CPUTicks?
    private var accelerator: io_service_t = 0
    private var lastStorage: (Date, Capacity)?

    func reset() {
        hardware.reset()
        previous = nil
        lastStorage = nil
        releaseGPU()
    }
    private func releaseGPU() {
        if accelerator != 0 { IOObjectRelease(accelerator) }
        accelerator = 0
    }
    deinit { releaseGPU() }

    private func cpu() -> Double? {
        split = nil
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
        let n = Int(count)
        let result = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: n) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { previous = nil; return nil }
        let t = info.cpu_ticks
        let current = CPUTicks(user: t.0, system: t.1, idle: t.2, nice: t.3)
        defer { previous = current }
        guard let prior = previous, let value = current.load(since:prior) else { return nil }
        let u = Double(current.user &- prior.user) + Double(current.nice &- prior.nice)
        let sys = Double(current.system &- prior.system)
        let total = u + sys + Double(current.idle &- prior.idle)
        split = (100*u/total,100*sys/total,100-value)
        return value
    }

    private func gpu() -> Double? {
        if accelerator == 0 {
            accelerator = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        }
        guard accelerator != 0 else { return nil }
        let value = IORegistryEntryCreateCFProperty(accelerator, "PerformanceStatistics" as CFString,
                                                     kCFAllocatorDefault, 0)?.takeRetainedValue()
        guard let statistics = value as? [String: Any],
              let number = statistics["Device Utilization %"] as? NSNumber,
              (0.0...100.0).contains(number.doubleValue) else {
            releaseGPU()
            return nil
        }
        return number.doubleValue
    }

    private func memory() -> Capacity? {
        detail = MemoryDetail()
        var info = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.stride)
        let n = Int(count)
        let result = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: n) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        detail = MemoryDetail.measure(info)
        // Anonymous pages without purgeable pages, plus wired memory and the compressor's footprint.
        let anonymous = max(0, Double(info.internal_page_count) - Double(info.purgeable_count))
        let pages = anonymous + Double(info.wire_count) + Double(info.compressor_page_count)
        return Capacity(used: pages * Double(getpagesize()), total: Double(ProcessInfo.processInfo.physicalMemory))
    }

    private func storage() -> Capacity? {
        let now = Date()
        if let (last, capacity) = lastStorage, (0..<10).contains(now.timeIntervalSince(last)) { return capacity }
        var fs = statfs()
        guard statfs("/System/Volumes/Data", &fs) == 0, fs.f_blocks >= fs.f_bavail,
              let cap = Capacity(used: Double(fs.f_blocks - fs.f_bavail) * Double(fs.f_bsize),
                                 total: Double(fs.f_blocks) * Double(fs.f_bsize)) else { return nil }
        lastStorage = (now, cap)
        return cap
    }

    func read() -> Usage {
        let mem = memory()
        return Usage(cores:hardware.cores(), detail:detail, io:hardware.diskRates(), cpu:cpu(),gpu:gpu(),user:split?.0,system:split?.1,idle:split?.2,memory:mem,disk:storage())
    }
}
