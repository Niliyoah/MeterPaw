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
    var cpu:[String] { verified ? Self.miniCPU : [] }
    var gpu:[String] { verified ? Self.miniGPU : [] }
    static let miniCPU = ["Tp05","Tp0D","Tp0j","Tp0r","Tp01","Tp09","Tp0f","Tp0n"]
    static let miniGPU = ["Tg0f","Tg0n"]
}
