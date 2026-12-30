import Foundation
import IOKit

struct MemoryDetail {
    var app, wired, compressed, cache, swap, swapTotal: Double?
    var pressure: Int32?
    var state: String {
        switch pressure {
        case 1: L("正常")
        case 2: L("偏高")
        case 4: L("紧张")
        default: "—"
        }
    }
    static func measure(_ vm: vm_statistics64_data_t) -> Self {
        let page = Double(getpagesize())
        var res = MemoryDetail()
        res.app = max(0,Double(vm.internal_page_count)-Double(vm.purgeable_count))*page
        res.wired = Double(vm.wire_count)*page
        res.compressed = Double(vm.compressor_page_count)*page
        res.cache = Double(vm.external_page_count)*page
        var swap = xsw_usage()
        var length = MemoryLayout.size(ofValue:swap)
        if sysctlbyname("vm.swapusage",&swap,&length,nil,0) == 0 {
            res.swap = Double(swap.xsu_used); res.swapTotal = Double(swap.xsu_total)
        }
        var level:Int32 = 0
        length = 4
        if sysctlbyname("kern.memorystatus_vm_pressure_level",&level,&length,nil,0) == 0 { res.pressure = level }
        return res
    }
    static func size(_ value: Double?) -> String {
        value.map { String(format:"%.2f GiB",$0/1073741824) } ?? "—"
    }
}

final class Hardware {
    private var last = [CPUTicks]()
    private var disk: io_service_t = 0
    private var previous: Counter?
    func reset() {
        last = []
        previous = nil
        if disk != 0 { IOObjectRelease(disk); disk = 0 }
    }
    deinit { reset() }
    func cores() -> [Double?] {
        var n: natural_t = 0
        var ptr: processor_info_array_t?
        var count: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(),PROCESSOR_CPU_LOAD_INFO,&n,&ptr,&count) == KERN_SUCCESS,
              let ptr else { last = []; return [] }
        defer { vm_deallocate(mach_task_self_,vm_address_t(bitPattern:ptr),vm_size_t(count)*4) }
        guard count >= n*4 else { last = []; return [] }
        var current = [CPUTicks]()
        for i in 0..<Int(n) {
            let p = ptr.advanced(by:4*i)
            current.append(CPUTicks(user:UInt32(bitPattern:p[0]),system:UInt32(bitPattern:p[1]),
                                    idle:UInt32(bitPattern:p[2]),nice:UInt32(bitPattern:p[3])))
        }
        defer { last = current }
        guard last.count == current.count else { return [] }
        return zip(current,last).map { $0.load(since:$1) }
    }
    private func internalDrive() -> io_service_t {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching("IOBlockStorageDriver"),&it) == 0 else { return 0 }
        defer { IOObjectRelease(it) }
        while true {
            let driver = IOIteratorNext(it)
            if driver == 0 { return 0 }
            var media: io_registry_entry_t = 0
            if IORegistryEntryGetChildEntry(driver,kIOServicePlane,&media) == 0 {
                defer { IOObjectRelease(media) }
                var name = [CChar](repeating:0,count:128)
                let ok = name.withUnsafeMutableBufferPointer { b in
                    IORegistryEntryGetName(media,b.baseAddress!) == 0 && String(cString:b.baseAddress!).hasPrefix("APPLE SSD")
                }
                if ok { return driver }
            }
            IOObjectRelease(driver)
        }
    }
    func diskRates() -> Rates {
        if disk == 0 { disk = internalDrive() }
        guard disk != 0, let stats = IORegistryEntryCreateCFProperty(disk,"Statistics" as CFString,nil,0)?.takeRetainedValue() as? [String:NSNumber],
              let r = stats["Bytes (Read)"], let w = stats["Bytes (Write)"] else {
            if disk != 0 { IOObjectRelease(disk); disk = 0 }
            previous = nil
            return Rates()
        }
        let now = Counter(source:"SSD",a:r.uint64Value,b:w.uint64Value)
        defer { previous = now }
        return now.delta(previous)
    }
}

extension Sample {
    var peak: Double? { cpu.compactMap { $0 }.max() }
    var readRate: Double? { usage.io.incoming }
    var writeRate: Double? { usage.io.outgoing }
    var memoryPercent: Double? { usage.memory?.percent }
    var cpuLoad: Double? { usage.cpu }
    var gpuLoad: Double? { usage.gpu }
    func group(_ offset: Int) -> Double? { Sample.mean(Array(usage.cores.dropFirst(offset).prefix(4))) }
    static func temp(_ value: Double?) -> String { value.map { String(format:"%.1f ",Display.temperature($0)) + Display.unit } ?? "—" }
}
