import Foundation
import IOKit

enum MenuMetrics {
    // Bits 0–3 retain the original usage selections. Bits 4–5 control temperatures.
    static let temperatures = 0b110000
    static let all = 0b111111

    static func selection(from defaults: UserDefaults) -> Int {
        if let mask = defaults.object(forKey: "visibleMetrics") as? Int {
            return mask & all
        }
        return (defaults.integer(forKey: "menuMetrics") & 15) | temperatures
    }
}

struct Sample {
    let time: Date
    let cpu, gpu: [Double?]
    let error: String?
    var usage = Usage()
    var link = Link()
    var energy = Energy()
    var raw = [String:Double]()
    var board = BoardReadings()
    var cooling = Cooling()
    var filePath = ""
    var custom: MetricFile?
    func temperature(cpu isCPU: Bool, index: Int) -> Double? {
        let values = isCPU ? cpu : gpu
        return values.indices.contains(index) ? values[index] : nil
    }
    func menuTitle(mask: Int) -> String {
        var parts = [String]()
        for (index, item) in usage.compact.enumerated() {
            var values = [String]()
            if index < 2, mask & (1 << (index + 4)) != 0 {
                values.append(Self.degrees(index == 0 ? cpuMean : gpuMean))
            }
            if mask & (1 << index) != 0 { values.append(Usage.percent(item.1)) }
            if !values.isEmpty { parts.append(([item.0] + values).joined(separator: " ")) }
        }
        return parts.joined(separator: "  ")
    }
    var cpuMean: Double? { Self.mean(cpu) }
    var gpuMean: Double? { Self.mean(gpu) }

    static func mean(_ readings: [Double?]) -> Double? {
        let values = readings.compactMap { $0 }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    static func degrees(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "\(Int(value.rounded()))°"
    }
    var title: String {
        menuTitle(mask: MenuMetrics.temperatures)
    }
    static let empty = Sample(time: .distantPast, cpu: [], gpu: [], error: nil)
}

// Read only. All calls to this class are serialized on the sampling queue.
final class Sensors: @unchecked Sendable {
    // Base M2 only. Key assignments vary between Apple Silicon generations.
    // https://github.com/exelban/stats/issues/1012
    static let cpuKeys = ["Tp05","Tp0D","Tp0j","Tp0r","Tp01","Tp09","Tp0f","Tp0n"]
    static let gpuKeys = ["Tg0f","Tg0n"]
    private var thermalClient:CFTypeRef?
    private var power: PowerReader?
    private let activity = ActivityReader()
    func tasks(_ on:Bool) -> [TaskRow] {
        if on { return activity.read() }
        activity.reset(); return []
    }
    private let usage = UsageReader()
    private let network = NetworkReader()
    func clearTraffic() { network.erase() }
    func save() { network.save() }
    private var connection: io_connect_t = 0
    private var verified = Set<String>()
    private static let supported: Bool = {
        var buf = [UInt8](repeating: 0, count: 128)
        var n = buf.count
        return sysctlbyname("machdep.cpu.brand_string", &buf, &n, nil, 0) == 0
            && String(decoding: buf.prefix { $0 != 0 }, as: UTF8.self) == "Apple M2"
    }()

    private func connect() -> Bool {
        if connection != 0 { return true }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        var handle: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, 0, &handle) == KERN_SUCCESS else { return false }
        connection = handle
        return true
    }

    func disconnect() {
        thermalClient = nil
        power = nil
        activity.reset()
        usage.reset()
        network.reset()
        closeSMC()
    }
    private func closeSMC() {
        if connection != 0 { IOServiceClose(connection) }
        connection = 0
        verified.removeAll()
    }
    deinit { disconnect() }

    // 80-byte AppleSMC structure: key at 0, keyInfo at 28, result at 40,
    // command at 42, value at 48. Only query type (9) and read bytes (5).
    private func request(_ key: String, info: Bool, bytes:UInt8 = 4) -> [UInt8]? {
        var input = [UInt8](repeating: 0, count: 80)
        var output = input
        input.replaceSubrange(0..<4, with: key.utf8.reversed())
        input[42] = info ? 9 : 5
        if !info { input[28] = bytes }
        var size = output.count
        let result = input.withUnsafeBytes { src in
            output.withUnsafeMutableBytes { dst in
                IOConnectCallStructMethod(connection, 2, src.baseAddress, src.count, dst.baseAddress, &size)
            }
        }
        guard result == KERN_SUCCESS, size >= 52, output[40] == 0 else { return nil }
        return output
    }

    private func read(_ key: String) -> Double? { numeric(key, range:0.01...129.99) }
    private func numeric(_ key:String, range:ClosedRange<Double>) -> Double? {
        if !verified.contains(key) {
            guard let meta = request(key, info: true),
                  meta[28..<32].elementsEqual([4,0,0,0]),
                  meta[32..<36].elementsEqual(" tlf".utf8) else { return nil }
            verified.insert(key)
        }
        guard let data = request(key, info: false) else { return nil }
        let value = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 48, as: Float.self) }
        guard value.isFinite, range.contains(Double(value)) else { return nil }
        return Double(value)
    }

    private func fanMode() -> Int? {
        let key = "F0Md"
        guard let meta = request(key,info:true) else { return nil }
        if meta[28] == 1, meta[32..<36].elementsEqual(" 8iu".utf8),
           let data = request(key,info:false,bytes:1) { return Int(data[48]) }
        return numeric(key,range:0...3).flatMap { Int(exactly:$0) }
    }

    func sample(source:String, board:Bool = false, probes:Set<String> = [], media:Bool = false) -> Sample {
        var current = temperatures()
        current.usage = usage.read()
        current.link = network.read()
        current.filePath = source
        current.custom = MetricFile.read(source)
        if Self.supported {
            if power == nil { power = PowerReader() }
            current.energy = power?.read() ?? Energy()
            if media {
                if current.energy.encoder.watts == nil { current.energy.encoder.state = MediaState.read("AppleAVE2Driver") }
                if current.energy.decoder.watts == nil { current.energy.decoder.state = MediaState.read("AppleAVD") }
            }
            if connection != 0 {
                for key in probes where ProbeKey.allowed.contains(key) {
                    current.raw[key] = numeric(key,range:ProbeKey.bounds(key))
                }
                if board {
                    if thermalClient == nil { thermalClient = TBCreateThermalClient() }
                    if let thermalClient, let values = TBCopyTemperatures(thermalClient) {
                        current.board.temperatures = (values as NSDictionary) as? [String:Double] ?? [:]
                    }
                    current.board.wifi = read("TW0P")
                    current.board.volts = numeric("VD0R",range:0.1...30)
                    current.board.amps = numeric("ID0R",range:0...30)
                    current.board.watts = numeric("PDTR",range:0.01...250)
                } else { thermalClient = nil }
                current.energy.nand = read("TH0x")
                current.energy.fan = numeric("F0Ac", range:0...10000)
                current.cooling.actual = current.energy.fan
                if board {
                    current.cooling.state = ProcessInfo.processInfo.thermalState
                    current.cooling.mode = fanMode()
                    current.cooling.low = numeric("F0Mn",range:1...10000)
                    current.cooling.high = numeric("F0Mx",range:1...10000)
                    current.cooling.target = numeric("F0Tg",range:1...10000)
                }
                current.energy.system = numeric("PSTR",range:0.01...250)
            }
        }
        return current
    }

    private func temperatures() -> Sample {
        guard Self.supported else {
            return Sample(time: Date(), cpu: [], gpu: [], error: "此版本仅支持 Apple M2 基础款")
        }
        guard connect() else {
            return Sample(time: Date(), cpu: [], gpu: [], error: "无法连接 AppleSMC，正在重试")
        }
        let cpu = Self.cpuKeys.map(read)
        let gpu = Self.gpuKeys.map(read)
        if cpu.allSatisfy({ $0 == nil }) || gpu.allSatisfy({ $0 == nil }) { closeSMC() }
        let partial = cpu.contains(nil) || gpu.contains(nil)
        return Sample(time: Date(), cpu: cpu, gpu: gpu,
                      error: partial ? "部分测点不可用，正在重试" : nil)
    }
}
