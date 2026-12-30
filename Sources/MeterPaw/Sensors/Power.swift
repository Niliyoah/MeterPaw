import Foundation
import IOKit

struct EngineReading {
    var watts: Double?
    var pending = false
    var state:String?
    var mediaText:String {
        if watts == nil, let state { return L("—  ·  电源档位 ")+state }
        return text
    }
    var text:String {
        if let watts { return String(format:"%.3f W",watts) }
        return pending ? L("未检测到有效增量") : "—"
    }
}
struct EngineMeter {
    private var verified = Set<String>()
    mutating func read(_ name:String,delta:Int64,unit:String,seconds:Double) -> EngineReading {
        let scale:Double
        switch unit {
        case "mJ": scale = 1e-3
        case "nJ": scale = 1e-9
        case "uJ","µJ","μJ": scale = 1e-6
        default: return EngineReading()
        }
        guard seconds.isFinite, seconds >= 0.05, seconds <= 30, delta >= 0 else { return EngineReading() }
        let value = Double(delta)*scale/seconds
        guard value < 150 else { return EngineReading() }
        if value > 0 { verified.insert(name) }
        return verified.contains(name) ? EngineReading(watts:value) : EngineReading(pending:true)
    }
}
struct Energy {
    var ram = EngineReading(), ane = EngineReading(), encoder = EngineReading(), decoder = EngineReading()
    var cpu, gpu, chip, system, efficiency, performance, graphics, fan, nand: Double?
    static func watts(_ n:Double?) -> String { n.map { String(format:"%.2f W",$0) } ?? "—" }
    static func mhz(_ n:Double?) -> String { n.map { String(format:"%.0f MHz",$0) } ?? "—" }
}

private final class Channel {
    let channels: CFMutableDictionary
    let subscription: CFTypeRef
    var previous: CFDictionary?
    var last = 0.0
    init?(_ input:CFDictionary?) {
        guard let input, let copy = CFDictionaryCreateMutableCopy(nil,0,input) else { return nil }
        channels = copy
        var actual:Unmanaged<CFMutableDictionary>?
        guard let sub = IOReportCreateSubscription(nil,copy,&actual,0,nil) else { return nil }
        actual?.release()
        subscription = sub
    }
    func sample(_ apply:(String,CFDictionary,Double)->Void) {
        let now = ProcessInfo.processInfo.systemUptime
        let next = IOReportCreateSamples(subscription,channels,nil)
        defer { previous = next; last = now }
        guard let next, let previous, now-last > 0.05,
              let delta = IOReportCreateSamplesDelta(previous,next,nil),
              let entries = (delta as NSDictionary)["IOReportChannels"] as? [NSDictionary] else { return }
        for item in entries {
            let d = item as CFDictionary
            guard let key = IOReportChannelGetChannelName(d) else { continue }
            apply(key as String,d,now-last)
        }
    }
}

final class PowerReader {
    // M2 / macOS 27 channel identifiers. Reference catalog:
    // https://github.com/vladkens/macmon/blob/main/src/clpc.rs
    private static func counters() -> CFDictionary? {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27 else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AppleCLPC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var id: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(service,&id) == 0,
              IORegistryEntryCreateCFProperty(service,"CFBundleIdentifier" as CFString,nil,0)?.takeRetainedValue() as? String == "com.apple.driver.AppleT8112CLPC" else { return nil }
        let lookup:[String:Int64] = ["CPU":0x10b5435137,"GPU":0x19638d9d52,"SoC":0x9824bcad4,
                                    "ANE":0x18ea089c36,"RAM":0x1a8b6e0faa]
        let entries = NSMutableArray()
        for (name,key) in lookup {
            let row = NSMutableDictionary()
            row["DriverID"] = NSNumber(value:id)
            row["DriverName"] = "AppleCLPC"
            row["IOReportGroupName"] = "CLPC"
            row["IOReportSubGroupName"] = "Energy Counters"
            row["IOReportChannelInfo"] = ["IOReportChannelUnit":Int64(0x0300007600000000)]
            row["LegendChannel"] = [NSNumber(value:key),NSNumber(value:Int64(0x100020001)),name] as [Any]
            entries.add(row)
        }
        return ["IOReportChannels":entries] as CFDictionary
    }
    // Select only the two media counters. Unverified zeros are not power readings.
    private static func mediaGroup() -> CFDictionary? {
        guard let group = IOReportCopyChannelsInGroup("Energy Model" as CFString,nil,0,0,0),
              let copy = (group as NSDictionary).mutableCopy() as? NSMutableDictionary,
              let entries = copy["IOReportChannels"] as? [NSDictionary] else { return nil }
        let selected = entries.filter { entry in
            guard let name = IOReportChannelGetChannelName(entry as CFDictionary) else { return false }
            return ["AVE","VDEC"].contains(name as String)
        }
        guard !selected.isEmpty else { return nil }
        copy["IOReportChannels"] = selected
        return copy as CFDictionary
    }
    private var meter = EngineMeter()
    private let media = Channel(mediaGroup())
    private let power = Channel(counters())
    private let cpu = Channel(IOReportCopyChannelsInGroup("CPU Stats" as CFString,"CPU Complex Performance States" as CFString,0,0,0))
    private let gpu = Channel(IOReportCopyChannelsInGroup("GPU Stats" as CFString,"GPU Performance States" as CFString,0,0,0))
    private var tables = [String:[Double]]()
    init() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,IOServiceNameMatching("pmgr"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        for (name,number) in ["ECPU":1,"PCPU":5,"GPUPH":9] {
            let key = "voltage-states\(number)-sram"
            guard let d = IORegistryEntryCreateCFProperty(service,key as CFString,nil,0)?.takeRetainedValue() as? Data, d.count % 8 == 0 else { continue }
            tables[name] = d.withUnsafeBytes { ptr in
                stride(from:0,to:d.count,by:8).map { Double(ptr.loadUnaligned(fromByteOffset:$0,as:UInt32.self))/1e6 }.filter { $0 > 0 }
            }
        }
    }
    private func frequency(_ key:String,_ d:CFDictionary) -> Double? {
        guard let table = tables[key], !table.isEmpty else { return nil }
        let count = Int(IOReportStateGetCount(d))
        guard count > table.count, count < 100 else { return nil }
        var sum = 0.0, ticks = 0.0
        for i in 1..<count {
            let time = Double(IOReportStateGetResidency(d,Int32(i)))
            guard time >= 0 else { return nil }
            if i > table.count { if time > 0 { return nil }; continue }
            sum += table[i-1]*time; ticks += time
        }
        return ticks > 0 ? sum/ticks : nil
    }
    func read() -> Energy {
        var e = Energy()
        power?.sample { key, d, seconds in
            let delta = IOReportSimpleGetIntegerValue(d,0)
            if key == "RAM" || key == "ANE" {
                let reading = self.meter.read(key,delta:delta,unit:"nJ",seconds:seconds)
                if key == "RAM" { e.ram = reading } else { e.ane = reading }
                return
            }
            let watts = Double(delta)/1e9/seconds
            guard watts >= 0, watts < 150 else { return }
            switch key {
            case "CPU": e.cpu = watts > 0 ? watts : nil
            case "GPU": e.gpu = watts
            case "SoC": e.chip = watts > 0 ? watts : nil
            default: break
            }
        }
        media?.sample { key,d,seconds in
            guard let label = IOReportChannelGetUnitLabel(d) else { return }
            let reading = self.meter.read(key,delta:IOReportSimpleGetIntegerValue(d,0),
                                          unit:label as String,seconds:seconds)
            if key == "AVE" { e.encoder = reading }
            if key == "VDEC" { e.decoder = reading }
        }
        cpu?.sample { key, d, _ in
            if key == "ECPU" { e.efficiency = self.frequency(key,d) }
            if key == "PCPU" { e.performance = self.frequency(key,d) }
        }
        gpu?.sample { key,d,_ in if key == "GPUPH" { e.graphics = self.frequency(key,d) } }
        return e
    }
}
struct MediaState {
    static func read(_ driver:String) -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching(driver))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let pm = IORegistryEntryCreateCFProperty(service,"IOPowerManagement" as CFString,nil,0)?.takeRetainedValue() as? [String:Any],
              let state = pm["CurrentPowerState"] as? Int, let maxState = pm["MaxPowerState"] as? Int,
              maxState > 0, (0...maxState).contains(state) else { return nil }
        return "\(state)/\(maxState)"
    }
}
