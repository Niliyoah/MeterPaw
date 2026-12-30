import SwiftUI

enum BarGroup: String, CaseIterable, Codable, Identifiable {
    case cpu = "CPU", gpu = "GPU", memory = "内存", disk = "硬盘", down = "下载", up = "上传", power = "芯片", file = "自定义", codex = "Codex"
    var id:Self { self }
}
enum Ink: String, CaseIterable, Codable, Identifiable {
    case auto = "自动", gold = "琥珀", blue = "蓝色", green = "青绿"
    var id:Self { self }
    var color: NSColor {
        switch self {
        case .auto: .black
        case .gold: .systemOrange
        case .blue: .systemBlue
        case .green: .systemTeal
        }
    }
}
struct Appearance: View {
    @ObservedObject var monitor: Monitor
    var body: some View {
        VStack(alignment:.leading,spacing:5) {
            SettingChoices(title:L("字号"), selection:$monitor.options.typeSize,
                           items:[(-1,L("小")),(0,L("中")),(1,L("大"))])
            SettingChoices(title:L("配色"), selection:$monitor.options.ink,
                           items:Ink.allCases.map { ($0,L($0.rawValue)) })
            Toggle(L("显示指标名称"),isOn:$monitor.options.names).controlProbe("指标名称")
            Toggle(L("超过提醒温度时标红"),isOn:$monitor.options.tintHot)
        }.tile()
        VStack(spacing:5) {
            HStack {
                Text(L("顺序")).font(.headline)
                Text(L("拖动或点击箭头")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L("还原外观")) {
                    monitor.options.order = BarGroup.allCases
                    monitor.options.ink = .auto
                    monitor.options.names = true; monitor.options.tintHot = false; monitor.options.typeSize = 0
                }.buttonStyle(PanelActionStyle()).controlProbe("还原外观")
            }
            ForEach(monitor.options.order) { item in
                HStack(spacing:10) {
                    HStack { Image(systemName:"line.3.horizontal"); Text(L(item.rawValue)); Spacer() }
                        .frame(minHeight:36).contentShape(Rectangle()).draggable(item.rawValue).help(L("拖动调整顺序"))
                    Button { monitor.options.move(item,by:-1) } label: { Image(systemName:"chevron.up") }
                        .buttonStyle(PanelActionStyle(icon:true))
                        .disabled(item == monitor.options.order.first).help(L("上移"))
                        .accessibilityLabel(L("上移") + L(item.rawValue)).controlProbe("上移" + item.rawValue)
                    Button { monitor.options.move(item,by:1) } label: { Image(systemName:"chevron.down") }
                        .buttonStyle(PanelActionStyle(icon:true))
                        .disabled(item == monitor.options.order.last).help(L("下移"))
                        .accessibilityLabel(L("下移") + L(item.rawValue)).controlProbe("下移" + item.rawValue)
                }
                .dropDestination(for:String.self) { values,_ in
                    guard let v = values.first, let from = BarGroup(rawValue:v),
                          let a = monitor.options.order.firstIndex(of:from),
                          let b = monitor.options.order.firstIndex(of:item) else { return false }
                    monitor.options.move(from,by:b-a)
                    return true
                }
            }
        }.tile()
    }
}
