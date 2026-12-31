import AppKit

struct Preferences: Codable {
    // Nil on 2.0 preferences. Optional keys preserve every other saved choice.
    var languageChoice:AppLanguage?
    var usesFahrenheit:Bool?
    var priceCurrency:PriceCurrency?
    var language:AppLanguage {
        get { languageChoice ?? .system }
        set { languageChoice = newValue }
    }
    var fahrenheit:Bool {
        get { usesFahrenheit ?? false }
        set { usesFahrenheit = newValue }
    }
    var currency:PriceCurrency {
        get { priceCurrency ?? .CNY }
        set { priceCurrency = newValue }
    }
    var probes:[String:ProbeOption]?
    var priceFen:Int?
    var iconOptions:IconPreferences?
    private var pollMinutes:Int? = 0
    var syncMinutes:Int {
        get {
            guard readCodex, let minutes = pollMinutes, [1,5,10,15].contains(minutes) else { return 0 }
            return minutes
        }
        set { pollMinutes = readCodex ? newValue : 0 }
    }
    private var localQuota: Bool? = false
    private var menuQuota: Bool?
    var readCodex: Bool {
        get { localQuota == true }
        set {
            if !readCodex || !newValue { pollMinutes = 0; menuQuota = false }
            localQuota = newValue
        }
    }
    var showCodex: Bool {
        get { readCodex && (menuQuota ?? false) }
        set { if newValue { readCodex = true }; menuQuota = newValue }
    }
    var runner = 0
    var frames = [String]()
    var source = ""
    var showFile = false, showWatts = false
    var order = BarGroup.allCases
    var names = true, tintHot = false
    var ink = Ink.auto
    var typeSize = 0
    mutating func move(_ group: BarGroup, by amount:Int) {
        guard let i = order.firstIndex(of:group), order.indices.contains(i+amount) else { return }
        order.remove(at:i); order.insert(group,at:i+amount)
    }
    var cpuLimit = 85, gpuLimit = 80, loadLimit = 90, diskLimit = 20
    var alarms = Set<String>()
    var notify = false
    var hold = 30, cooldown = 10
    var twoRows = false
    var interval = 2
    var down = false, up = false
    static func restored(_ data: Data?) -> Self {
        var result = data.flatMap { try? JSONDecoder().decode(Self.self,from:$0) } ?? Self()
        // An import flag or a stale interval is not permission to contact the account.
        if !result.readCodex { result.readCodex = false }
        for group in BarGroup.allCases where !result.order.contains(group) { result.order.append(group) }
        return result
    }
    static func load(from defaults: UserDefaults = .standard) -> Self {
        #if CHECK
        return Self()
        #else
        return restored(defaults.data(forKey:"settings2"))
        #endif
    }
}

struct BarText {
    var parts = [String]()
    var hot = Set<Int>()
    var groups = [BarGroup]()
    var high = Set<BarGroup>()
    var overheat = Set<BarGroup>()
    var remaining:Double?
    var fresh = false
    var probeStart = Int.max
    init(_ s: Sample, mask: Int, options o: Preferences, quota: Quota? = nil) {
        let now = Date()
        remaining = quota?.windows.filter { $0.reset > now }.map(\.remaining).min()
        fresh = quota.map { !$0.stale(at:now) && $0.windows.allSatisfy { $0.reset > now } } ?? false
        if (s.cpuLoad ?? 0) >= Double(o.loadLimit) { high.insert(.cpu) }
        if (s.gpuLoad ?? 0) >= 90 { high.insert(.gpu) }
        if s.usage.detail.pressure == 4 { high.insert(.memory) }
        if let d = s.usage.disk, d.total - d.used < Double(o.diskLimit)*1e9 { high.insert(.disk) }
        if (s.cpuMean ?? -1) >= Double(o.cpuLimit) { overheat.insert(.cpu) }
        if (s.gpuMean ?? -1) >= Double(o.gpuLimit) { overheat.insert(.gpu) }
        for group in o.order {
            var value = ""
            var warn = false
            switch group {
            case .cpu,.gpu:
                let cpu = group == .cpu
                var vals = [String]()
                if mask & (cpu ? 16 : 32) != 0 {
                    let temp = cpu ? s.cpuMean : s.gpuMean
                    vals.append(Sample.degrees(temp))
                    warn = o.tintHot && (temp ?? -1) >= Double(cpu ? o.cpuLimit : o.gpuLimit)
                }
                if mask & (cpu ? 1 : 2) != 0 { vals.append(Usage.percent(cpu ? s.cpuLoad : s.gpuLoad)) }
                value = vals.joined(separator:" ")
            case .memory: if mask & 4 != 0 { value = Usage.percent(s.memoryPercent) }
            case .disk: if mask & 8 != 0 { value = Usage.percent(s.usage.disk?.percent) }
            case .codex:
                if o.showCodex { value = quota?.display(at:Date()) ?? "—" }
            case .power: if o.showWatts { value = s.energy.chip.map { String(format:"%.1fW",$0) } ?? "—" }
            case .file: if o.showFile && !o.source.isEmpty { value = s.filePath == o.source ? (s.custom?.short ?? "—") : "—" }
            case .down: if o.down { value = "↓"+Rates.format(s.download,short:true) }
            case .up: if o.up { value = "↑"+Rates.format(s.upload,short:true) }
            }
            if !value.isEmpty {
                if warn { hot.insert(parts.count) }
                let label = o.names && group != .up && group != .down && group != .file ? L(group.rawValue) + " " : ""
                groups.append(group)
                parts.append(label+value)
            }
        }
        probeStart = parts.count
        for key in o.watched where o.probes?[key]?.pinned == true {
            let label = o.names ? String(o.label(key).prefix(6))+" " : ""
            groups.append(.file)
            parts.append(label+ProbeKey.formatted(s.raw[key],key))
        }
        if o.twoRows, probeStart == parts.count, parts.count == 1, (mask == 17 || mask == 34),
           let split = parts[0].lastIndex(of:" ") {
            probeStart += 1
            groups.append(groups[0])
            let part = parts[0]
            parts = [String(part[..<split]),String(part[part.index(after:split)...])]
        }
    }
    @MainActor func picture(_ o: Preferences) -> NSImage? {
        guard !parts.isEmpty else { return nil }
        let rows = o.twoRows && parts.count > 1 ? 2 : 1
        let line: CGFloat = rows == 2 ? min(12,floor(NSStatusBar.system.thickness / 2)) : 20
        let height = line * CGFloat(rows)
        let pointSize = rows == 2 ? min(line-0.5,9+CGFloat(o.typeSize)) : 12+CGFloat(o.typeSize)
        let font = NSFont.monospacedDigitSystemFont(ofSize:pointSize,weight:.medium)
        let config = o.icons
        let ringOnly = config.enabled && config.symbol(.codex) == "ring" && config.hidePercent && fresh
        let colored = groups.map {
            config.enabled ? config.warn($0,remaining:fresh ? remaining : nil,
                hot:overheat.contains($0),busy:high.contains($0)) : nil
        }
        let useBrand = config.enabled && config.symbol(.codex) == "brand" && groups.contains(.codex) && Glyphs.brand != nil
        let template = o.ink == .auto && hot.isEmpty && !useBrand && colored.allSatisfy { $0 == nil }
        let baseColor = template ? NSColor.black : (o.ink == .auto ? .labelColor : o.ink.color)
        let iconSize:CGFloat = rows == 2 ? min(line - 0.5,9.5+CGFloat(config.size)) : 14+CGFloat(config.size)*2
        let gap:CGFloat = 9 + CGFloat(config.gap)*3
        var texts = [NSAttributedString]()
        var glyphs = [BarGlyph?]()
        for (idx,group) in groups.enumerated() {
            let split = groups.count == 2 && groups[0] == groups[1]
            let symbol = idx >= probeStart ? "gauge.medium" : split && idx == 0 ? "thermometer.medium" : config.symbol(group)
            let brand = symbol == "brand" && useBrand
            let color = colored[idx] ?? baseColor
            var label = parts[idx]
            if config.enabled {
                if group == .up || group == .down { label = String(label.dropFirst()) }
                if group == .codex && ringOnly { label = "" }
                glyphs.append(BarGlyph(image:Glyphs.get(symbol),brand:brand,color:color,
                    ring:fresh ? remaining.map { $0/100 } : nil, amount:iconSize))
            } else { glyphs.append(nil) }
            let textColor = hot.contains(idx) ? NSColor.systemRed : baseColor
            texts.append(NSAttributedString(string:label,attributes:[.font:font,.foregroundColor:textColor]))
        }
        var width:CGFloat = 0
        var centers = [NSPoint]()
        let offset = config.enabled ? iconSize + (rows == 2 ? 2 : 3) : 0
        for i in stride(from:0,to:texts.count,by:rows) {
            var col:CGFloat = 0
            for j in i..<min(i+rows,texts.count) {
                let y:CGFloat = rows == 1 || i+1 == texts.count ? height/2 : (j == i ? line*1.5 : line/2)
                centers.append(NSPoint(x:width+1,y:y))
                col = max(col, texts[j].length == 0 ? iconSize : ceil(texts[j].size().width+offset))
            }
            width += col+gap
        }
        let positions = centers, strings = texts, icons = glyphs
        let image = NSImage(size:NSSize(width:ceil(width-gap+2),height:height),flipped:false) { _ in
            for (i,t) in strings.enumerated() {
                let origin = positions[i]
                icons[i]?.draw(x:origin.x,center:origin.y)
                t.draw(at:NSPoint(x:origin.x+offset,y:floor(origin.y-t.size().height/2)))
            }
            return true
        }
        image.isTemplate = template
        return image
    }
}
