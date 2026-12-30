import SwiftUI

// Base M2 numeric candidates observed locally. Recheck the type before every first read.
// Prefixes are hints only. No arbitrary user-provided keys reach the SMC.
enum ProbeKey {
    static let keys = "I000 I001 I002 I003 ID0R IMVR IO3R IO5R IP0b IP1b IP2b IP3b IP3l IP4b IP7b IP7l IP9b IP9l IPMR IPSR IPbb IPdb IPeb IR4l IR5b IR6b IR8b IRab IRcb IRcl IReb IU5C IUAC Ib0f PDTR PHPB PHPC PHPM PHPS PMVR PO3R PO5R PP0b PP1b PP2b PP3l PP4b PP7b PP7l PP9b PP9l PPMR PPSR PPbb PPdb PPeb PR4l PR5b PR6b PRab PRcb PRcl PReb PSTR PU5C PUAC PUTC PZC0 PZC1 PZCB PZCU Pb0f TAOL TCMb TCMz TH0B TH0T TH0x TIED TIOP TMVR TPD0 TPD1 TPD2 TPD3 TPD4 TPD5 TPD6 TPD7 TPDX TPMP TPSD TPSP TRD0 TRD1 TRD2 TRD3 TRD4 TRD5 TRD6 TRD7 TRDX TSCD TT0P TUAP TUCP TVA0 TVD0 TVS0 TW0P Ta08 Ta09 Ta0C Ta0D TaMP Te04 Te05 Te06 Tf10 Tf11 Tf12 Tf14 Tf15 Tf16 Tf18 Tf19 Tf1E Tg0e Tg0f Tg0m Tg0n Tg0q Tg0r Th04 Th05 Th06 Th08 Th09 Th0A Th0C Th0D Th0E Th0G Th0H Th0I Th0K Th0L Th0M Tp00 Tp01 Tp02 Tp04 Tp05 Tp06 Tp08 Tp09 Tp0A Tp0C Tp0D Tp0E Tp0a Tp0b Tp0c Tp0e Tp0f Tp0g Tp0i Tp0j Tp0k Tp0m Tp0n Tp0o Tp0q Tp0r Tp0s Ts0K Ts0L Ts0M Ts0O Ts0P Ts0Q Ts0S Ts0T Ts0U Ts0W Ts0X Ts0Y Ts0a Ts0b Ts0c Tz11 Tz12 Tz13 Tz14 Tz15 Tz16 Tz17 Tz18 Tz1j VD0R VP0b VP1b VP2b VP3b VP3l VP4b VP7b VP7l VP9b VP9l VPbb VPdb VPeb VR4l VR5b VR6b VR8b VRab VRcb VRcl VReb Vb0f".split(separator:" ").map(String.init)
    static let allowed = Set(keys)
    static let known = ["TW0P":"Wi-Fi", "TH0x":"SSD", "VD0R":"直流电压", "ID0R":"直流电流",
                        "PSTR":"系统功率","PDTR":"直流功率"]
    static func unit(_ key:String) -> String {
        switch key.first { case "T":Display.unit; case "P":"W"; case "V":"V"; default:"A" }
    }
    static func formatted(_ value:Double?, _ key:String) -> String {
        guard let value else { return "—" }
        return String(format:key.first == "T" ? "%.1f" : "%.3f",key.first == "T" ? Display.temperature(value) : value)+" "+unit(key)
    }
    static func bounds(_ key:String) -> ClosedRange<Double> {
        switch key.first { case "T":0.01...129.99; case "P":0...250; default:0...50 }
    }
    // Reserve negative periods for a stable four-character ID. Hardware uses 0 and quota uses positive periods.
    static func period(_ key:String) -> Int { -key.utf8.prefix(4).reduce(0) { $0*256 + Int($1) } }
}
struct ProbeOption:Codable,Equatable {
    var name = ""
    var pinned = false
    var limit:Double?
}
extension Preferences {
    var watched:[String] { (probes ?? [:]).keys.filter { ProbeKey.allowed.contains($0) }.sorted() }
    func label(_ key:String) -> String {
        if let n = probes?[key]?.name, !n.isEmpty { return n }
        return ProbeKey.known[key].map(L) ?? key
    }
    mutating func unpin() {
        for key in watched { probes?[key]?.pinned = false }
    }
}
struct ProbeWindow {
    var category = "T", search = ""
    var page = 0
    var detail:String?
    func matches(_ p:Preferences) -> [String] {
        let source = category == "*" ? p.watched : ProbeKey.keys.filter { $0.hasPrefix(category) }
        guard !search.isEmpty else { return source }
        return source.filter { ($0+" "+p.label($0)).localizedCaseInsensitiveContains(search) }
    }
    func visible(_ p:Preferences) -> [String] {
        if let detail { return [detail] }
        return Array(matches(p).dropFirst(page*7).prefix(7))
    }
}
struct ProbeWatch {
    var since = [String:Date](), sent = [String:Date]()
    private var limits = [String:Double]()
    mutating func evaluate(_ s:Sample,_ p:Preferences) -> (active:[String],fired:[String]) {
        var active = [String](), fired = [String]()
        let keys = p.watched
        since = since.filter { keys.contains($0.key) }
        for key in keys {
            let limit = p.probes?[key]?.limit
            if limit != limits[key] { limits[key] = limit; since[key] = nil; sent[key] = nil }
            guard let limit, let v = s.raw[key], v >= limit else { since[key] = nil; continue }
            let start = since[key] ?? s.time
            since[key] = start
            guard s.time.timeIntervalSince(start) >= Double(p.hold) else { continue }
            active.append(p.label(key))
            if s.time.timeIntervalSince(sent[key] ?? .distantPast) >= Double(p.cooldown*60) {
                fired.append(p.label(key)); sent[key] = s.time
            }
        }
        return (active,fired)
    }
}
struct ProbeMinutes {
    private var sums = [String:Double](), counts = [String:Int]()
    private var last = [String:Date]()
    private var minute:Int?
    var rows:[TrendRow] {
        last.compactMap { key,time in
            guard let n = counts[key], let v = sums[key] else { return nil }
            return TrendRow(time:time,period:ProbeKey.period(key),values:[v/Double(n)])
        }
    }
    mutating func add(_ s:Sample,keys:[String]) -> [TrendRow] {
        let current = Int(s.time.timeIntervalSince1970/60)
        var done = [TrendRow]()
        if let minute, current != minute {
            if current > minute { done = rows }
            self = Self()
        }
        minute = current
        for key in keys {
            guard let value = s.raw[key],value.isFinite else { continue }
            sums[key,default:0] += value; counts[key,default:0] += 1; last[key] = s.time
        }
        return done
    }
}

struct AdvancedPage:View {
    @ObservedObject var monitor:Monitor
    var body:some View {
        if let key = monitor.browse.detail {
            ProbeDetail(monitor:monitor,key:key).id(key)
        } else {
            let p = monitor.options
            let window = monitor.browse
            let total = max(1,(window.matches(p).count+6)/7)
            SubTabs(items:ProbeKind.allCases,selected:Binding(get:{ ProbeKind.code(window.category) },
                set:{ monitor.browse.category = $0.prefix; monitor.browse.page = 0 }))
            HStack {
                TextField(L("搜索键名或别名"),text:Binding(get:{window.search},set:{monitor.browse.search = $0; monitor.browse.page = 0}))
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                Button { monitor.browse.page -= 1 } label:{ Image(systemName:"chevron.left") }
                    .disabled(window.page == 0).accessibilityLabel(L("上一页"))
                Text("\(window.page+1)/\(total)").monospacedDigit()
                Button { monitor.browse.page += 1 } label:{ Image(systemName:"chevron.right") }
                    .disabled(window.page+1 >= total).accessibilityLabel(L("下一页"))
            }.buttonStyle(PanelActionStyle(icon:true))
            VStack(spacing:2) {
                let keys = window.visible(p)
                if keys.isEmpty { Text(L("暂无测点，切换分类或清除搜索条件。")).foregroundStyle(.secondary).padding(.vertical,10) }
                ForEach(keys,id:\.self) { key in
                    Button { monitor.browse.detail = key } label:{
                        HStack {
                            Image(systemName:p.probes?[key] == nil ? "circle" : "star.fill")
                                .foregroundStyle(p.probes?[key] == nil ? Color.secondary : .orange)
                            Text(key).font(.system(.body,design:.monospaced))
                            if p.label(key) != key { Text(p.label(key)).foregroundStyle(.secondary).lineLimit(1) }
                            Spacer()
                            Text(ProbeKey.formatted(monitor.latest.raw[key],key)).monospacedDigit()
                            Image(systemName:"chevron.right").foregroundStyle(.secondary)
                        }.padding(.horizontal,4).contentShape(Rectangle())
                    }.buttonStyle(PanelActionStyle(quiet:true,icon:true)).controlProbe("测点"+key)
                }
            }.tile()
            Text(L("点选测点可收藏、改名或设置提醒。原始键按前缀推测单位，可能是重复值或内部参数，不能据此判断硬件故障。"))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
enum ProbeKind:String,CaseIterable {
    case favorite = "收藏", temp = "温度", power = "功率", volts = "电压", amps = "电流"
    var prefix:String { switch self { case .favorite:"*"; case .temp:"T"; case .power:"P"; case .volts:"V"; case .amps:"I" } }
    static func code(_ c:String)->Self { allCases.first { $0.prefix == c } ?? .temp }
}

private struct ProbeDetail:View {
    @ObservedObject var monitor:Monitor
    let key:String
    @State private var draft = ""
    @State private var history = TrendStore.Result()
    @State private var span = 86400
    var option:ProbeOption? { monitor.options.probes?[key] }
    var limit:Double? {
        guard let entered = Double(draft.replacingOccurrences(of:",",with:".")) else { return nil }
        let value = key.first == "T" ? Display.celsius(entered) : entered
        guard value > 0,
              ProbeKey.bounds(key).contains(value) else { return nil }
        return value
    }
    var body:some View {
        HStack {
            Button { monitor.browse.detail = nil } label:{ Label(L("返回"),systemImage:"chevron.left") }
                .controlProbe("返回测点")
            Text(key).font(.headline)
            Spacer()
            Text(ProbeKey.formatted(monitor.latest.raw[key],key)).monospacedDigit().bold()
            Button {
                if option == nil {
                    if monitor.options.probes == nil { monitor.options.probes = [:] }
                    monitor.options.probes?[key] = ProbeOption()
                } else {
                    monitor.options.probes?[key] = nil
                    monitor.browse.page = 0
                    draft = ""
                }
            } label:{ Image(systemName:option == nil ? "star" : "star.fill").foregroundStyle(.orange) }
                .accessibilityLabel(option == nil ? L("收藏") : L("移除收藏")).controlProbe("收藏测点")
        }.buttonStyle(PanelActionStyle())
        if let option {
            VStack(spacing:6) {
                HStack {
                    Text(L("别名"))
                    TextField(ProbeKey.known[key].map(L) ?? key,text:Binding(get:{monitor.options.probes?[key]?.name ?? ""},
                        set:{monitor.options.probes?[key]?.name = String($0.prefix(12))}))
                        .textFieldStyle(.roundedBorder).controlSize(.large)
                }
                Toggle(L("在菜单栏显示"),isOn:Binding(get:{option.pinned},set:{monitor.options.probes?[key]?.pinned = $0}))
                    .controlProbe("测点常驻")
                HStack {
                    Text(L("上限"))
                    TextField(L("输入正数"),text:$draft).textFieldStyle(.roundedBorder).controlSize(.large)
                    Text(ProbeKey.unit(key))
                    Button(L("应用")) { monitor.options.probes?[key]?.limit = limit }.disabled(limit == nil)
                    Button(L("关闭")) { monitor.options.probes?[key]?.limit = nil; draft = "" }.disabled(option.limit == nil)
                }.buttonStyle(PanelActionStyle())
                Text(option.limit.map { L("达到 ")+ProbeKey.formatted($0,key)+L(" 后按「设置 → 提醒」的持续与冷却时间提醒。") } ?? L("提醒已关闭。输入上限并点击「应用」。"))
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
            }.tile()
        } else {
            Text(L("点击星标后可设置别名、菜单栏和上限提醒。取消收藏会清除该测点设置并停止记录。"))
                .font(.caption).foregroundStyle(.secondary)
        }
        VStack(spacing:8) {
            SettingChoices(title:L("分钟均值"),selection:$span,items:[(3600,L("1 小时")),(86400,L("24 小时")),(604800,L("7 天"))])
            let now = monitor.latest.time
            let partial = monitor.probeMinutes.rows.filter { $0.period == ProbeKey.period(key) }
            let data = history.rows.filter { $0.minute != partial.first?.minute } + partial
            let points = data.compactMap { row -> TrendPoint? in
                guard let value = row.values.first ?? nil, row.time <= now, now.timeIntervalSince(row.time) <= Double(span) else { return nil }
                return TrendPoint(date:row.time,value:key.first == "T" ? Display.temperature(value) : value,minute:true)
            }
            HistoryPlot(points:points,steps:[],now:now,span:span,quota:false,unit:ProbeKey.unit(key))
            if history.error { Text(L("历史读取失败")).foregroundStyle(.orange) }
        }.tile()
        .task(id:monitor.historyRevision) {
            let result = await monitor.trends.readProbe(key,now:Date())
            if !Task.isCancelled { history = result }
        }
        .onAppear { draft = option?.limit.map { String(key.first == "T" ? Display.temperature($0) : $0) } ?? "" }
    }
}
