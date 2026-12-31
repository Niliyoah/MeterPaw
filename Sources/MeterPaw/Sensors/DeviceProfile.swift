import Foundation

struct DeviceProfile {
    let model:String
    let chip:String
    static let current = Self(model:field("hw.model"),chip:field("machdep.cpu.brand_string"))
    private static func field(_ key:String) -> String {
        var buf = [UInt8](repeating:0,count:128)
        var n = buf.count
        guard sysctlbyname(key,&buf,&n,nil,0) == 0 else { return "Unknown" }
        return String(decoding:buf.prefix { $0 != 0 },as:UTF8.self)
    }
    var verified:Bool { model == "Mac14,3" && chip == "Apple M2" }
    var hasTemperatures:Bool { !cpu.isEmpty || !gpu.isEmpty }
    var cpu:[String] { mapping.cpu }
    var gpu:[String] { mapping.gpu }
    func temperatureStatus(cpu readings:[Double?], gpu graphics:[Double?]) -> String? {
        guard hasTemperatures else { return L("此机型暂无温度映射") }
        let values = readings + graphics
        guard values.contains(where:{ $0 != nil }) else {
            return L("未读取到温度，其他系统指标仍可用")
        }
        if !verified { return L("候选测点 · 未实机验证") }
        let incomplete = readings.count != cpu.count || graphics.count != gpu.count || values.contains(nil)
        return incomplete ? L("部分测点不可用，正在重试") : nil
    }
    static let miniCPU = ["Tp05","Tp0D","Tp0j","Tp0r","Tp01","Tp09","Tp0f","Tp0n"]
    static let miniGPU = ["Tg0f","Tg0n"]
    // Candidate keys based on Stats. Never assign an unverified key to a logical CPU index.
    var mapping:(cpu:[String],gpu:[String]) {
        if chip == "Apple M2" { return (Self.miniCPU,Self.miniGPU) }
        let parts = chip.split(separator:" ")
        guard (2...3).contains(parts.count),parts[0] == "Apple",
              parts.count == 2 || ["Pro","Max","Ultra"].contains(parts[2]) else { return ([],[]) }
        switch parts[1] {
        case "M1": return (["Tp09","Tp0T","Tp01","Tp05","Tp0D","Tp0H","Tp0L","Tp0P","Tp0X","Tp0b"], ["Tg05","Tg0D","Tg0L","Tg0T"])
        case "M2": return (["Tp1h","Tp1t","Tp1p","Tp1l","Tp01","Tp05","Tp09","Tp0D","Tp0X","Tp0b","Tp0f","Tp0j"], ["Tg0f","Tg0j"])
        case "M3": return (["Te05","Te0L","Te0P","Te0S","Tf04","Tf09","Tf0A","Tf0B","Tf0D","Tf0E","Tf44","Tf49","Tf4A","Tf4B","Tf4D","Tf4E"], ["Tf14","Tf18","Tf19","Tf1A","Tf24","Tf28","Tf29","Tf2A"])
        case "M4": return (["Te05","Te0S","Te09","Te0H","Tp01","Tp05","Tp09","Tp0D","Tp0V","Tp0Y","Tp0b","Tp0e"], ["Tg0K","Tg0L","Tg0d","Tg0e","Tg0j","Tg0k"])
        case "M5": return (["Tp00","Tp04","Tp08","Tp0C","Tp0G","Tp0K","Tp0O","Tp0R","Tp0U","Tp0X","Tp0a","Tp0d","Tp0g","Tp0j","Tp0m","Tp0p","Tp0u","Tp0y"], ["Tg0U","Tg0X","Tg0d","Tg0g","Tg0j","Tg1Y","Tg1c","Tg1g"])
        default: return ([],[])
        }
    }
}

struct SensorReport: Encodable {
    let model, chip, system, appVersion:String
    let verified:Bool
    let cpu, gpu:[String:Bool]
    init(_ device:DeviceProfile,_ sample:Sample) {
        model = device.model.range(of:"^[A-Za-z]+[0-9]+,[0-9]+$",options:.regularExpression) != nil ? device.model : "Unknown"
        chip = device.hasTemperatures ? device.chip : "Unknown"
        appVersion = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "dev"
        system = ProcessInfo.processInfo.operatingSystemVersionString
        verified = device.verified
        func flags(_ keys:[String],_ readings:[Double?]) -> [String:Bool] {
            Dictionary(uniqueKeysWithValues:keys.enumerated().map { i,key in
                (key, readings.indices.contains(i) && readings[i].map(BoardReadings.valid) == true)
            })
        }
        cpu = flags(device.cpu,sample.cpu)
        gpu = flags(device.gpu,sample.gpu)
    }
    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        return try encoder.encode(self)
    }
}
