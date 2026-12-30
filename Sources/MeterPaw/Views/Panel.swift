import SwiftUI
import ServiceManagement

enum Page: String, CaseIterable, Identifiable {
    case home = "总览", thermal = "温度", energy = "能耗", memory = "内存", disk = "硬盘", network = "网络", tasks = "进程", history = "历史", settings = "设置"
    var id: Self { self }
}


enum SettingsArea: String, CaseIterable {
    case general = "通用", icons = "图标", appearance = "外观", alerts = "提醒", extras = "扩展"
}

final class Monitor: ObservableObject {
    @Published private(set) var samples = [Sample]()
    @Published var mask = MenuMetrics.selection(from: .standard) {
        didSet {
            #if !CHECK
            UserDefaults.standard.set(mask, forKey: "visibleMetrics")
            #endif
            changed?()
        }
    }
    @Published var snapshot = Snapshot(source:.local)
    var quota:Quota? { snapshot.quota }
    var clearHistory:(() -> Bool)?
    func resetReadings() {
        options.readCodex = false
        snapshot = Snapshot(source:.local)
        currentMinute = MinuteMean(); probeMinutes = ProbeMinutes()
        meter = Electricity(); meter.persist()
        samples.removeAll(); history.removeAll(); historyRevision += 1
    }
    var configureQuota:(() -> Void)?
    @Published var quotaLoading = false
    var refreshQuota: (() -> Void)?
    @Published var tasks = [TaskRow]()
    @Published var notificationError = ""
    @Published var frameReady = false
    @Published var panelHeight: CGFloat = Panel.limit
    @Published var sortByCPU = true
    @Published var historySpan = 300
    @Published var metric = Series.cpu
    @Published var historyRevision = 0
    @Published var importing = false
    let trends = TrendStore.local()
    @Published var browse = ProbeWindow()
    var probeMinutes = ProbeMinutes()
    var meter = Electricity.load()
    @Published var powerTab = PowerTab.live
    var currentMinute = MinuteMean()
    func showQuotaHistory() {
        metric = .codex
        historySpan = Int(TrendStore.week)
        page = .history
    }
    @Published var heatTab = HeatTab.cores
    @Published var area: SettingsArea = .general
    @Published var alert = ""
    private(set) var history = [Sample]()
    #if CHECK
    var areaRects: [SettingsArea: CGRect] = [:]
    var tabRects: [Page: CGRect] = [:]
    #endif
    @Published var page: Page = .home
    @Published var options = Preferences.load() {
        didSet {
            #if !CHECK
            UserDefaults.standard.set(try? JSONEncoder().encode(options), forKey: "settings2")
            #endif
            Display.configure(options)
            if options.readCodex != oldValue.readCodex || options.syncMinutes != oldValue.syncMinutes { configureQuota?() }
            if options.interval != oldValue.interval { intervalChanged?() }
            changed?()
        }
    }
    var requestRead:(() -> Void)?
    var intervalChanged: (() -> Void)?
    var changed: (() -> Void)?
    func setMetric(_ index: Int, enabled: Bool) {
        if enabled { mask |= 1 << index } else { mask &= ~(1 << index) }
    }
    var latest: Sample { samples.last ?? .empty }

    func push(_ sample: Sample) {
        if sample.time < latest.time { samples.removeAll() }
        if history.last.map({sample.time < $0.time}) == true { history.removeAll() }
        var record = sample
        record.custom = nil
        record.raw = [:]
        record.board = BoardReadings()
        record.link = Link()
        history.append(record)
        while let first = history.first, history.count > 3601 || sample.time.timeIntervalSince(first.time) > 3600 { history.removeFirst() }
        samples = Array(samples.filter { sample.time.timeIntervalSince($0.time) <= 60 }.suffix(60)) + [sample]
    }
}

struct Trace: View {
    let samples: [Sample]
    let field: KeyPath<Sample, Double?>
    let color: Color
    var span = 60.0
    var body: some View {
        Canvas { context, size in
            let values = samples.compactMap { $0[keyPath: field] }
            guard let minValue = values.min(), let maxValue = values.max(),
                  let now = samples.last?.time else { return }
            let mid = (minValue + maxValue) / 2
            let scale = max(4, (maxValue - minValue) * 1.35)
            var path = Path()
            var area = Path()
            var start: CGPoint?
            var last: CGPoint?
            var lastTime: Date?
            func finish() {
                guard let start, let last else { return }
                area.addLine(to: CGPoint(x: last.x, y: size.height))
                area.addLine(to: CGPoint(x: start.x, y: size.height))
                area.closeSubpath()
            }
            for s in samples {
                let v = s[keyPath: field]
                if v == nil || s.time.timeIntervalSince(lastTime ?? s.time) > 15 {
                    finish()
                    start = nil
                    last = nil
                }
                guard let v else { continue }
                let x = (1 - now.timeIntervalSince(s.time)/span) * (size.width - 8) + 4
                let y = (0.5 - (v - mid)/scale) * size.height
                let p = CGPoint(x: x, y: y)
                if start == nil {
                    start = p
                    path.move(to: p)
                    area.move(to: p)
                } else {
                    path.addLine(to: p)
                    area.addLine(to: p)
                }
                last = p
                lastTime = s.time
            }
            finish()
            context.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.26), color.opacity(0)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            if let last {
                context.fill(Path(ellipseIn: CGRect(x: last.x-3, y: last.y-3, width: 6, height: 6)), with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }
}

extension View {
    func tile() -> some View {
        self.padding(13).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct Reading: View {
    let name: String
    let symbol: String
    let color: Color
    let samples: [Sample]
    let field: KeyPath<Sample, Double?>

    var body: some View {
        let values = samples.compactMap { $0[keyPath: field] }
        let value = samples.last?[keyPath: field]
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(color)
                Text(name).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(L("均温")).font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value.map { String(format: "%.1f", Display.temperature($0)) } ?? "—")
                    .font(.system(size: 27, weight: .medium, design: .rounded)).monospacedDigit()
                Text(Display.unit).foregroundStyle(.secondary)
            }
            Trace(samples: samples, field: field, color: color).frame(height: 34)
            HStack {
                Text(L("60 秒"))
                Spacer()
                Text(range(values))
            }.font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
        }.tile()
    }

    private func range(_ values: [Double]) -> String {
        guard let lo = values.min(), let hi = values.max() else { return "—" }
        return String(format: "%.1f – %.1f°", Display.temperature(lo), Display.temperature(hi))
    }
}

private struct Meter: View {
    let label: String
    let color: Color
    let percent: Double?
    var detail: String? = nil

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                if let group = BarGroup(rawValue:label) {
                    Image(systemName:group.choices[0].0).foregroundStyle(color).frame(width:16)
                }
                Text(label).fontWeight(.medium)
                Spacer()
                if let detail {
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Text(Usage.percent(percent)).fontWeight(.semibold).monospacedDigit()
                    .frame(width: 39, alignment: .trailing)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.09))
                    if let percent {
                        Capsule().fill(color.gradient)
                            .frame(width: proxy.size.width * min(1, max(0, percent / 100)))
                    }
                }
            }.frame(height: 5)
        }.font(.system(size: 12)).lineLimit(1)
    }
}

private struct Resources: View {
    let usage: Usage
    var body: some View {
        VStack(spacing: 11) {
            Meter(label: "CPU", color: .orange, percent: usage.cpu)
                .help(L("所有 CPU 核心在两次采样间的平均使用率"))
            Meter(label: "GPU", color: .teal, percent: usage.gpu)
                .help(L("系统报告的 GPU 设备使用率"))
            Meter(label: L("内存"), color: .indigo, percent: usage.memory?.percent,
                  detail: usage.memory?.description(unit: 1073741824, label: "GiB") ?? "—")
                .help(L("估算已用物理内存 / 物理内存总量，排除文件缓存"))
            Meter(label: L("硬盘"), color: .blue, percent: usage.disk?.percent,
                  detail: usage.disk?.description(unit: 1e9, label: "GB") ?? "—")
                .help(L("启动盘总空间减去当前可用空间，每 10 秒刷新"))
        }.tile()
    }
}

// Measure the document inside the scroll view, not its constrained viewport.
private struct SectionHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value += nextValue()
    }
}

private extension View {
    func measuredSection() -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(key: SectionHeight.self, value: proxy.size.height)
        })
    }
}

struct PanelTab<Label: View>: View {
    let selected: Bool
    let height: CGFloat
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            label()
                .frame(maxWidth:.infinity, minHeight:height - 4)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? Color.accentColor : Color.primary.opacity(hovered ? 0.09 : 0),
                            in:RoundedRectangle(cornerRadius:7))
                .padding(.horizontal,1).padding(.vertical,2)
                // Keep gutters and rounded corners inside the rectangular hit target.
                .contentShape(Rectangle())
                .onHover { hovered = $0 }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onDisappear { hovered = false }
    }
}

#if CHECK
@MainActor enum SettingFrames {
    static var rows = [String: CGRect]()
    static var intercepted = ""
}
#endif

// Match the navigation hit targets without changing the compact native menu.
struct SettingChoices<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let items: [(Value, String)]

    var body: some View {
        HStack(spacing:8) {
            Text(title).lineLimit(1).minimumScaleFactor(0.78).frame(width:80,alignment:.leading)
            HStack(spacing:0) {
                ForEach(items.indices, id:\.self) { index in
                    let item = items[index]
                    let selected = selection == item.0
                    PanelTab(selected:selected, height:36, action:{
                        if selection != item.0 { selection = item.0 }
                    }) {
                        Text(item.1)
                            .font(.system(size:13, weight:selected ? .semibold : .regular))
                            .monospacedDigit().lineLimit(1)
                    }
                }
            }
            .background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:9))
            .accessibilityElement(children:.contain)
            .accessibilityLabel(title)
            #if CHECK
            .onGeometryChange(for:CGRect.self) { $0.frame(in:.named("panel")) } action: {
                SettingFrames.rows[title] = $0
            }
            #endif
        }
    }
}

struct Panel: View {
    #if CHECK
    private static let appIcon = NSImage(contentsOfFile:"Docs/Images/MeterPaw.png")!
    private static let version = ProcessInfo.processInfo.environment["METERPAW_TEST_VERSION"] ?? "Dev"
    #else
    private static let appIcon = NSApplication.shared.applicationIconImage!
    private static let version = Bundle.main.object(forInfoDictionaryKey:"MeterPawVersion") as? String ?? "Dev"
    #endif

    nonisolated static let limit: CGFloat = 680
    private let inset: CGFloat = 14
    private let spacing: CGFloat = 10
    let resize: @MainActor @Sendable (CGFloat) -> Void
    @ObservedObject var monitor: Monitor
    private func basic(_ mask:Int) {
        monitor.options.unpin()
        monitor.options.showCodex = false
        monitor.options.up = false; monitor.options.down = false
        monitor.options.showWatts = false; monitor.options.showFile = false; monitor.options.runner = 0
        monitor.mask = mask
    }
    private func selection(_ index: Int) -> Binding<Bool> {
        Binding(get: { monitor.mask & (1 << index) != 0 },
                set: { monitor.setMetric(index, enabled: $0) })
    }

    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginNote = ""
    private var rowPicker: some View {
        Picker(L("菜单栏布局"), selection: $monitor.options.twoRows) {
            Text(L("单行")).tag(false)
            Text(L("双行")).tag(true)
        }
    }
    @ViewBuilder private func overview(_ sample: Sample) -> some View {
        HStack(spacing: 10) {
            Reading(name: "CPU", symbol: "cpu", color: .orange, samples: monitor.samples, field: \.cpuMean)
            Reading(name: "GPU", symbol: "square.3.layers.3d", color: .teal, samples: monitor.samples, field: \.gpuMean)
        }
        if monitor.options.readCodex {
            QuotaCard(snapshot:monitor.snapshot,online:monitor.options.syncMinutes != 0,now:Date(),refresh:{monitor.refreshQuota?()},history:{ monitor.showQuotaHistory() },loading:monitor.quotaLoading)
        }
        Resources(usage: sample.usage)
        HStack {
            Text(L("用户 ") + Usage.percent(sample.usage.user))
            Spacer()
            Text(L("系统 ") + Usage.percent(sample.usage.system))
            Spacer()
            Text(L("闲置 ") + Usage.percent(sample.usage.idle))
        }.font(.caption).monospacedDigit().foregroundStyle(.secondary).padding(.horizontal,10)
        HStack {
            Label(Rates.format(sample.download), systemImage: "arrow.down").foregroundStyle(.teal)
            Spacer()
            Label(Rates.format(sample.upload), systemImage: "arrow.up").foregroundStyle(.orange)
        }.monospacedDigit().tile()
        if !monitor.options.source.isEmpty {
            VStack(alignment:.leading,spacing:8) {
                if let file = sample.custom, monitor.options.source == sample.filePath {
                    Text(file.title).font(.headline)
                    ForEach(file.metrics.indices,id:\.self) { i in
                        LabeledContent(file.metrics[i].title,value:file.metrics[i].formattedValue)
                    }
                } else { Text(L("JSON 指标暂不可用")).foregroundStyle(.orange) }
            }.frame(maxWidth:.infinity,alignment:.leading).tile()
        }
    }
    @ViewBuilder private var general: some View {
        VStack(alignment:.leading,spacing:6) {
            SettingChoices(title:L("菜单栏布局"), selection:$monitor.options.twoRows,
                           items:[(false,L("单行")),(true,L("双行"))])
            SettingChoices(title:L("采样间隔"), selection:$monitor.options.interval,
                           items:[1,2,5,10].map { ($0,(Display.english ? "\($0) s" : "\($0) 秒")) })
            if !monitor.options.readCodex {
                Text(L("启用后读取本机会话中的额度事件。账户同步还会调用已登录的 Codex CLI 联网查询。"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle(L("显示 Codex 剩余额度"),isOn:$monitor.options.readCodex).controlProbe("显示额度")
            if monitor.options.readCodex {
                Toggle(L("在菜单栏显示 Codex 剩余额度"),isOn:$monitor.options.showCodex).controlProbe("菜单栏额度")
                let minutes = monitor.options.syncMinutes
                PanelMenuRow(title:L("账户同步"), value:minutes == 0 ? L("仅本机记录") : (Display.english ? "Every \(minutes) min" : "每 \(minutes) 分钟")) {
                    Picker(L("账户同步"),selection:$monitor.options.syncMinutes) {
                        Text(L("仅本机记录")).tag(0)
                        ForEach([1,5,10,15],id:\.self) { n in Text((Display.english ? "Every \(n) min" : "每 \(n) 分钟")).tag(n) }
                    }.pickerStyle(.inline)
                }
                Text(monitor.options.syncMinutes == 0 ? L("每 30 秒检查本机记录。切换账户后可能有延迟。") : L("通过 Codex 查询账户。重置时重新查询，失败时使用本机记录或上次结果。"))
                    .font(.caption).foregroundStyle(.secondary)
                if let last = monitor.snapshot.lastSuccess {
                    LabeledContent(L("上次账户同步"),value:Quota.syncDate(last)).font(.caption)
                }
            }
            Toggle(L("登录时启动 MeterPaw"), isOn: Binding(get:{login}, set:{ value in
                #if CHECK
                SettingFrames.intercepted = "登录项"
                #else
                do {
                    if value { try SMAppService.mainApp.register() }
                    else { try SMAppService.mainApp.unregister() }
                    loginNote = SMAppService.mainApp.status == .requiresApproval ? L("请在系统设置的登录项中批准。") : ""
                } catch { loginNote = error.localizedDescription }
                login = SMAppService.mainApp.status == .enabled
                #endif
            })).controlProbe("登录项")
            Text(L("更改应用位置后，请在系统设置中重新检查登录项。")).font(.caption).foregroundStyle(.secondary)
            if !loginNote.isEmpty { Text(loginNote).font(.caption) }
            if SMAppService.mainApp.status == .requiresApproval {
                Button(L("打开登录项设置")) { SMAppService.openSystemSettingsLoginItems() }.buttonStyle(PanelActionStyle())
            }
        }.frame(maxWidth:.infinity,alignment:.leading).tile().onAppear {
            login = SMAppService.mainApp.status == .enabled
        }
    }
    @ViewBuilder private func content(_ sample: Sample) -> some View {
        switch monitor.page {
        case .home: overview(sample)
        case .thermal:
            switch monitor.heatTab {
            case .cores:
                if DeviceProfile.current.verified { CorePage(sample:sample) }
                else { GenericCores(sample:sample) }
            case .board:
                if DeviceProfile.current.verified { BoardPage(sample:sample) }
                else { Text(L("此机型暂无主板映射")).tile() }
            case .cooling: CoolingPage(sample:sample)
            case .advanced:
                if DeviceProfile.current.verified { AdvancedPage(monitor:monitor) }
                else { Text(L("此机型暂无原始测点映射")).tile() }
            }
        case .energy:
            switch monitor.powerTab {
            case .live: PowerPage(sample:sample)
            case .daily: ElectricityPage(monitor:monitor)
            }
        case .memory: MemoryPage(sample:sample,samples:monitor.samples)
        case .disk: StoragePage(sample:sample,samples:monitor.samples)
        case .network:
            let link = sample.link
            VStack(spacing:10) {
                LabeledContent(L("主接口"), value: link.kind + " · " + link.name)
                LabeledContent(L("本地 IP"), value: link.ip)
            }.tile()
            ForEach([true,false],id:\.self) { down in
                VStack {
                    LabeledContent(down ? L("下载") : L("上传"), value: Rates.format(down ? sample.download : sample.upload))
                    Trace(samples: monitor.samples, field: down ? \.download : \.upload, color: down ? .teal : .orange).frame(height:40)
                    LabeledContent(L("近 60 秒 · 今日已记录"), value: String(format:"%.2f MB",(down ? link.down : link.up)/1e6))
                        .font(.caption).foregroundStyle(.secondary)
                }.monospacedDigit().tile()
            }
        case .tasks: TaskPage(monitor:monitor)
        case .history: HistoryPage(monitor:monitor)
        case .settings:
            switch monitor.area {
            case .icons: IconSettings(monitor:monitor)
            case .appearance:
                VStack(spacing:6) {
                    SettingChoices(title:L("语言"),selection:$monitor.options.language,
                        items:[(.system,L("系统默认")),(.zh,"中文"),(.en,"English")])
                    SettingChoices(title:L("温标"),selection:$monitor.options.fahrenheit,items:[(false,"°C"),(true,"°F")])
                }.tile()
                Appearance(monitor:monitor)
            case .alerts: Rules(monitor:monitor)
            case .extras: Extras(monitor:monitor)
            case .general:
                general
                VStack(alignment:.leading,spacing:9) {
                    Text(L("布局预览")).font(.headline)
                    if let icon = BarText(sample, mask:monitor.mask, options:monitor.options, quota:monitor.quota).picture(monitor.options) {
                        Image(nsImage:icon).resizable().scaledToFit().frame(maxWidth:icon.size.width,maxHeight:icon.size.height)
                    } else { Image(nsImage:PawMark.template) }
                    Text(L("在右上角「菜单栏」勾选指标，在「外观」调整顺序。双行模式将相邻两组上下排列。")).font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,alignment:.leading).tile()
            }
        }
    }
    private var navigation: some View {
        VStack(spacing:spacing) {
            HStack(spacing:0) {
                ForEach(Page.allCases) { p in
                    PanelTab(selected:monitor.page == p, height:monitor.options.icons.navigation ? 50 : 36,
                             action:{ monitor.page = p }) {
                        VStack(spacing:3) {
                            if monitor.options.icons.navigation {
                                Image(systemName:p.icon).font(.system(size:15,weight:.medium)).frame(height:18)
                            }
                            Text(L(p.rawValue)).lineLimit(1).minimumScaleFactor(0.68).font(.system(size:12, weight:monitor.page == p ? .semibold : .regular))
                        }
                    }
                    .help(L(p.rawValue))
                    #if CHECK
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("panel")) } action: {
                        monitor.tabRects[p] = $0
                    }
                    #endif
                }
            }.background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:9))

            if monitor.page == .energy {
                SubTabs(items:PowerTab.allCases,selected:$monitor.powerTab)
            }
            if monitor.page == .thermal {
                SubTabs(items:HeatTab.allCases,selected:$monitor.heatTab)
            }
            if monitor.page == .settings {
                HStack(spacing:0) {
                    ForEach(SettingsArea.allCases, id: \.self) { area in
                        PanelTab(selected:monitor.area == area, height:36, action:{ monitor.area = area }) {
                            Text(L(area.rawValue)).lineLimit(1).minimumScaleFactor(0.8).font(.system(size:13, weight:monitor.area == area ? .semibold : .regular))
                        }
                        #if CHECK
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("panel")) } action: {
                            monitor.areaRects[area] = $0
                        }
                        #endif
                    }
                }
                .background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:9))
                .accessibilityElement(children:.contain)
                .accessibilityLabel(L("设置分区"))
            }
        }
    }

    var body: some View {
        let sample = monitor.latest
        VStack(spacing: spacing) {
            HStack(spacing: 6) {
                Image(nsImage:Self.appIcon).resizable().frame(width:24, height:24).accessibilityHidden(true)
                Text("MeterPaw").font(.system(size: 14, weight: .semibold))
                Text(Self.version).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { monitor.page = .settings } label: { Image(systemName:"gearshape") }
                    .buttonStyle(PanelActionStyle(icon:true)).help(L("设置")).accessibilityLabel(L("设置")).controlProbe("设置入口")
                Menu {
                    rowPicker.pickerStyle(.inline)
                    Toggle(L("显示图标"),isOn:$monitor.options.icons.enabled)
                    Toggle(L("显示指标名称"),isOn:$monitor.options.names)
                    Button(L("图标设置…")) { monitor.area = .icons; monitor.page = .settings }
                    Divider()
                    ForEach(4..<6, id: \.self) { index in
                        Toggle(index == 4 ? L("CPU 温度") : L("GPU 温度"), isOn: selection(index))
                    }
                    Divider()
                    ForEach(0..<4, id: \.self) { index in
                        Toggle(sample.usage.compact[index].0 + L(" 占用率"), isOn: selection(index))
                    }
                    Divider()
                    if monitor.options.readCodex {
                        Toggle(L("Codex 剩余额度"), isOn:$monitor.options.showCodex)
                    } else {
                        Button(L("配置 Codex…")) { monitor.area = .general; monitor.page = .settings }
                    }
                    Toggle(L("芯片功耗"), isOn:$monitor.options.showWatts)
                    Toggle(L("下载速度"), isOn:$monitor.options.down)
                    Toggle(L("上传速度"), isOn:$monitor.options.up)
                    Divider()
                    Button(L("只显示温度")) { basic(MenuMetrics.temperatures) }
                    Button(L("只显示图标")) { basic(0) }
                } label: {
                    HStack(spacing:5) {
                        Label(L("菜单栏"), systemImage:"menubar.rectangle")
                        Image(systemName:"chevron.down").font(.caption)
                    }
                }.menuIndicator(.hidden).menuStyle(.button).buttonStyle(PanelActionStyle())
                .fixedSize().controlProbe("菜单栏入口")
            }.padding(.horizontal, 4).padding(.bottom, 2).fixedSize(horizontal:false,vertical:true).measuredSection()
            navigation
                .fixedSize(horizontal:false,vertical:true).measuredSection()
            ScrollView {
                VStack(spacing:10) { content(sample) }
                    .toggleStyle(PanelToggleStyle())
                    .frame(maxWidth:.infinity).padding(.horizontal,3).padding(.vertical,2).measuredSection()
            }.id(monitor.page.rawValue + (monitor.page == .settings ? monitor.area.rawValue : monitor.page == .thermal ? monitor.heatTab.rawValue : monitor.page == .energy ? monitor.powerTab.rawValue : ""))
            HStack(spacing: 6) {
                Circle().fill(sample.error == nil ? Color.green : Color.orange).frame(width: 6, height: 6)
                if !monitor.alert.isEmpty {
                    Text(monitor.alert).foregroundStyle(.orange).lineLimit(1).help(monitor.alert)
                } else if let error = sample.error {
                    Text(error)
                } else if monitor.samples.isEmpty {
                    Text(L("正在读取…"))
                } else {
                    Text(L("更新于") + " " + Quota.syncDate(sample.time))
                        .monospacedDigit()
                }
                Spacer()
                Button(L("退出")) {
                    #if CHECK
                    SettingFrames.intercepted = "退出"
                    #else
                    NSApplication.shared.terminate(nil)
                    #endif
                }
                    .font(.system(size:13)).buttonStyle(PanelActionStyle()).help(L("退出 MeterPaw"))
                    .controlProbe("退出")
            }.font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 4).padding(.top, 2)
            .fixedSize(horizontal:false,vertical:true).measuredSection()
        }
        .id(Display.english ? "en" : "zh")
        .onChange(of:monitor.page) { if [.thermal,.energy].contains(monitor.page) { monitor.requestRead?() } }
        .onChange(of:monitor.powerTab) { monitor.requestRead?() }
        .onChange(of:monitor.heatTab) { monitor.requestRead?() }
        .onChange(of:monitor.browse.visible(monitor.options)) { monitor.requestRead?() }
        .onPreferenceChange(SectionHeight.self) { [resize, spacing, inset] total in
            guard total > 0 else { return }
            let height = ceil(total + 3 * spacing + 2 * inset)
            Task { @MainActor in resize(height) }
        }
        .padding(inset).frame(width: 404, height: monitor.panelHeight)
        .background(Color(nsColor:.windowBackgroundColor)).labeledContentStyle(LabelRow())
        #if CHECK
        .coordinateSpace(name:"panel")
        #endif
    }
}
