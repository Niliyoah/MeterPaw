import SwiftUI
import ImageIO

enum IconTint: String, Codable, CaseIterable {
    case system = "单色", category = "分类", smart = "智能"
}
struct IconPreferences: Codable, Equatable {
    var enabled = true
    var navigation = true
    var size = 0
    var gap = 0
    var tint = IconTint.smart
    var picks = [String:String]()
    var quotaColors = true
    var hidePercent = false
    func symbol(_ group:BarGroup) -> String {
        picks[group.rawValue] ?? group.choices[0].0
    }
    func warn(_ group:BarGroup, remaining:Double?, hot:Bool, busy:Bool) -> NSColor? {
        if tint == .system { return nil }
        if group == .codex, quotaColors, let remaining {
            if remaining < 20 { return .systemRed }
            if remaining < 50 { return .systemOrange }
            return .systemGreen
        }
        if tint == .category { return group.color }
        if hot { return .systemRed }
        if busy { return .systemOrange }
        return nil
    }
}
extension Preferences {
    var icons: IconPreferences {
        get { iconOptions ?? IconPreferences() }
        set { iconOptions = newValue }
    }
}
extension Page {
    var icon:String {
        switch self {
        case .home: "square.grid.2x2"
        case .thermal: "thermometer.medium"
        case .energy: "bolt.fill"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "network"
        case .tasks: "list.bullet.rectangle"
        case .history: "chart.xyaxis.line"
        case .settings: "gearshape"
        }
    }
}
extension BarGroup {
    var choices:[(String,String)] {
        switch self {
        case .cpu: [("cpu",L("芯片")),("cpu.fill",L("实心芯片")),("thermometer.medium",L("温度计")),("gauge.with.dots.needle.50percent",L("仪表"))]
        case .gpu: [("square.3.layers.3d",L("图层")),("display",L("屏幕")),("square.stack.3d.up",L("堆叠")),("thermometer.medium",L("温度计"))]
        case .memory: [("memorychip",L("内存条")),("memorychip.fill",L("实心内存条")),("chart.bar.fill",L("柱形图"))]
        case .disk: [("internaldrive",L("硬盘")),("internaldrive.fill",L("实心硬盘")),("externaldrive",L("驱动器"))]
        case .down: [("arrow.down",L("下箭头")),("arrow.down.circle",L("圆形下载")),("arrow.down.to.line",L("下载"))]
        case .up: [("arrow.up",L("上箭头")),("arrow.up.circle",L("圆形上传")),("arrow.up.to.line",L("上传"))]
        case .power: [("bolt.fill",L("闪电")),("bolt.circle",L("圆形闪电")),("powerplug",L("插头"))]
        case .codex: [("ring",L("额度圆环")),("terminal",L("终端")),("brand",L("代码标记"))]
        case .file: [("curlybraces","JSON"),("doc.text",L("文档")),("chart.bar",L("图表"))]
        }
    }
    var color:NSColor {
        switch self {
        case .cpu: .systemOrange
        case .gpu: .systemTeal
        case .memory: .systemPurple
        case .disk: .systemBlue
        case .up,.down: .systemGreen
        case .power: .systemYellow
        case .codex: .systemMint
        case .file: .systemIndigo
        }
    }
}

@MainActor enum Glyphs {
    // Retain the old identifier for persisted preferences.
    static let brand:NSImage? = NSImage(size:NSSize(width:24,height:24),flipped:false) { _ in
        let line = NSBezierPath()
        for x:CGFloat in [3,21] {
            let sign:CGFloat = x < 12 ? 1 : -1
            line.move(to:NSPoint(x:x+5*sign,y:18))
            line.line(to:NSPoint(x:x,y:12))
            line.line(to:NSPoint(x:x+5*sign,y:6))
        }
        line.lineWidth = 2.8; line.lineCapStyle = .round
        NSColor.systemTeal.setStroke(); line.stroke()
        NSColor.systemOrange.setFill()
        NSBezierPath(ovalIn:CGRect(x:9.5,y:9.5,width:5,height:5)).fill()
        return true
    }
    static func get(_ name:String) -> NSImage? {
        if name == "brand",let brand { return brand }
        if name == "ring" { return nil }
        let s = NSImage(systemSymbolName:name,accessibilityDescription:nil) ??
            NSImage(systemSymbolName:"terminal",accessibilityDescription:nil)
        return s?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize:16,weight:.medium)) ?? s
    }
}

struct BarGlyph {
    let image:NSImage?
    let brand:Bool
    let color:NSColor
    let ring:Double?
    let amount:CGFloat
    func draw(x:CGFloat, center:CGFloat) {
        let rect = CGRect(x:x,y:center-amount/2,width:amount,height:amount)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if let image {
            let k = min(amount/image.size.width,amount/image.size.height)
            let w = image.size.width*k, h = image.size.height*k
            let target = CGRect(x:rect.midX-w/2,y:rect.midY-h/2,width:w,height:h)
            image.draw(in:target,from:.zero,operation:.sourceOver,fraction:1)
            if !brand { color.setFill(); target.fill(using:.sourceAtop) }
        } else {
            let stroke = max(1.5,amount*0.17)
            let circle = rect.insetBy(dx:stroke/2,dy:stroke/2)
            let border = NSBezierPath(ovalIn:circle)
            border.lineWidth = stroke
            color.withAlphaComponent(0.27).setStroke()
            border.stroke()
            if let ring, ring > 0 {
                let arc = NSBezierPath()
                arc.appendArc(withCenter:NSPoint(x:rect.midX,y:rect.midY),radius:circle.width/2,
                              startAngle:90,endAngle:90-360*ring,clockwise:true)
                color.setStroke(); arc.lineWidth = stroke; arc.lineCapStyle = .butt; arc.stroke()
            } else if ring == nil {
                color.setFill()
                CGRect(x:rect.midX-amount*0.18,y:rect.midY-0.6,width:amount*0.36,height:1.2).fill()
            }
        }
    }
}

struct IconSettings: View {
    @ObservedObject var monitor:Monitor
    var body:some View {
        let mode = monitor.options.icons
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text(L("菜单栏预览")).font(.headline)
                Spacer()
                Button(L("恢复图标默认值")) { monitor.options.icons = IconPreferences() }.buttonStyle(PanelActionStyle()).controlProbe("恢复图标")
            }
            // Reserve the two-line preview height so the buttons stay under the pointer.
            ScrollView(.horizontal,showsIndicators:false) {
                if let img = BarText(monitor.latest,mask:monitor.mask,options:monitor.options,quota:monitor.quota).picture(monitor.options) {
                    Image(nsImage:img).frame(height:28)
                } else {
                    Image(systemName:"thermometer.medium").frame(height:28)
                }
            }.frame(height:28)
            HStack(spacing:0) {
                PanelTab(selected:false, height:36, action:{
                    monitor.options.icons.enabled = false; monitor.options.names = true
                }) { Text(L("纯文字")) }
                PanelTab(selected:false, height:36, action:{
                    monitor.options.icons.enabled = true; monitor.options.names = false
                }) { Text(L("图标与数值")) }
                PanelTab(selected:false, height:36, action:{
                    monitor.options.icons.enabled = true; monitor.options.names = false
                    monitor.options.twoRows = true; monitor.options.icons.gap = -1
                }) { Text(L("紧凑双行")) }
            }
            .background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:9))
            #if CHECK
            .onGeometryChange(for:CGRect.self) { $0.frame(in:.named("panel")) } action: {
                SettingFrames.rows[L("快捷样式")] = $0
            }
            #endif
            Toggle(L("菜单栏图标"),isOn:$monitor.options.icons.enabled)
            Toggle(L("显示指标名称"),isOn:$monitor.options.names)
            Toggle(L("面板导航图标"),isOn:$monitor.options.icons.navigation)
        }.tile()
        if mode.enabled {
            VStack(spacing:6) {
                SettingChoices(title:L("图标大小"), selection:$monitor.options.icons.size,
                               items:[(-1,L("小")),(0,L("中")),(1,L("大"))])
                SettingChoices(title:L("组间距"), selection:$monitor.options.icons.gap,
                               items:[(-1,L("紧凑")),(0,L("标准")),(1,L("宽松"))])
                SettingChoices(title:L("图标颜色"), selection:$monitor.options.icons.tint,
                               items:IconTint.allCases.map { ($0,L($0.rawValue)) })
                if mode.tint == .smart {
                    Text(L("温度达到提醒阈值时标红，占用过高或剩余空间过低时标橙。")).font(.caption).foregroundStyle(.secondary)
                }
            }.tile()
            VStack(alignment:.leading,spacing:9) {
                choose(.codex)
                if mode.symbol(.codex) == "ring" {
                    Toggle(L("仅显示圆环，隐藏数字"),isOn:$monitor.options.icons.hidePercent)
                }
                Toggle(L("额度颜色按剩余量变化"),isOn:$monitor.options.icons.quotaColors).disabled(mode.tint == .system)
                Text(L("剩余 50% 及以上为绿色，20% 至不足 50% 为橙色，低于 20% 为红色。多周期取最低剩余比例。"))
                    .font(.caption).foregroundStyle(.secondary)
            }.tile()
            VStack(spacing:9) {
                ForEach(BarGroup.allCases.filter { $0 != .codex }) { group in choose(group) }
            }.tile()
        }
    }
    @ViewBuilder private func choose(_ group:BarGroup) -> some View {
        let options = group.choices
        let selected = monitor.options.icons.symbol(group)
        let symbol = selected == "ring" ? "circle.dashed" : selected == "brand" ? "app" : selected
        let name = options.first(where:{ $0.0 == selected })?.1 ?? options[0].1
        PanelMenuRow(title:L(group.rawValue), value:name, symbol:symbol) {
            Picker(L(group.rawValue),selection:Binding(get:{monitor.options.icons.symbol(group)},set:{monitor.options.icons.picks[group.rawValue] = $0})) {
                ForEach(options.indices,id:\.self) { i in
                    Label(options[i].1,systemImage:options[i].0 == "ring" ? "circle.dashed" : options[i].0 == "brand" ? "app" : options[i].0).tag(options[i].0)
                }
            }.pickerStyle(.inline)
        }
    }
}
