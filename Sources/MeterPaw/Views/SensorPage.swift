import SwiftUI

struct BoardReadings {
    var temperatures = [String:Double]()
    var wifi, volts, amps, watts: Double?
    func dies(_ name:String) -> [Double] {
        (1...8).compactMap { temperatures["\(name) tdie\($0)"] }.filter(Self.valid)
    }
    static func valid(_ t:Double) -> Bool { (0.01...129.99).contains(t) }
    var nand: Double? { temperatures["NAND CH0 temp"].flatMap { Self.valid($0) ? $0 : nil } }
    func range(_ name:String) -> String {
        let values = dies(name)
        guard let low = values.min(), let high = values.max() else { return "—" }
        return String(format:"%.1f – %.1f ",Display.temperature(low),Display.temperature(high))+Display.unit
    }
}

enum HeatTab:String, CaseIterable {
    case cores = "核心", board = "传感器", cooling = "散热", advanced = "高级"
}
struct SubTabs<T:RawRepresentable & Hashable>:View where T.RawValue == String {
    let items:[T]
    @Binding var selected:T
    var body:some View {
        HStack(spacing:0) {
            ForEach(items,id:\.self) { item in
                PanelTab(selected:selected == item,height:36,action:{ selected = item }) {
                    Text(L(item.rawValue)).fontWeight(selected == item ? .semibold : .regular)
                }.controlProbe("分区"+item.rawValue)
            }
        }.background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:9))
    }
}
struct SensorSection<Content:View>:View {
    let title:String
    let icon:String
    @State private var expanded = true
    @ViewBuilder let content:()->Content
    init(_ title:String,_ icon:String,@ViewBuilder content:@escaping ()->Content) {
        self.title = title; self.icon = icon; self.content = content
    }
    var body:some View {
        VStack(spacing:8) {
            Button { expanded.toggle() } label:{
                HStack {
                    Image(systemName:icon).foregroundStyle(Color.accentColor).frame(width:20)
                    Text(title).font(.headline)
                    Spacer()
                    Image(systemName:expanded ? "chevron.down" : "chevron.right").foregroundStyle(.secondary)
                }.padding(.horizontal,4).contentShape(Rectangle())
            }.buttonStyle(PanelActionStyle(quiet:true,icon:true))
                .accessibilityValue(expanded ? L("已展开") : L("已收起")).controlProbe(title)
            if expanded { content() }
        }.monospacedDigit().tile()
    }
}

struct BoardPage:View {
    let sample:Sample
    var body:some View {
        let b = sample.board
        SensorSection(L("电源管理芯片"),"cpu") {
            ForEach(["PMU","PMU2"],id:\.self) { name in
                LabeledContent(name+(Display.english ? " · \(b.dies(name).count) sensors" : " · \(b.dies(name).count) 个测点"),value:b.range(name))
            }
        }
        SensorSection(L("存储与无线"),"externaldrive") {
            LabeledContent("SSD · NAND CH0",value:Sample.temp(b.nand))
            LabeledContent("SSD · TH0x",value:Sample.temp(sample.energy.nand))
            LabeledContent("Wi-Fi · TW0P",value:Sample.temp(b.wifi))
        }
        SensorSection(L("直流输入"),"bolt.fill") {
            LabeledContent(L("电压 · VD0R"),value:b.volts.map { String(format:"%.2f V",$0) } ?? "—")
            LabeledContent(L("电流 · ID0R"),value:b.amps.map { String(format:"%.3f A",$0) } ?? "—")
            LabeledContent(L("功率 · PDTR"),value:Energy.watts(b.watts))
        }
        Text(L("PMU 显示有效测点的最低和最高温度。两个 SSD 通道可能来自同一测点。"))
            .font(.caption).foregroundStyle(.secondary)
    }
}

struct Cooling {
    var state: ProcessInfo.ThermalState?
    var low, high, target, actual: Double?
    var mode:Int?
    var modeText:String {
        switch mode { case 0,3:L("自动"); case 1:L("手动"); default:"—" }
    }
    var pressure:String {
        switch state {
        case .nominal: L("正常")
        case .fair: L("温热")
        case .serious: L("严重")
        case .critical: L("临界")
        default: "—"
        }
    }
    var color:Color {
        switch state {
        case .nominal: .green
        case .fair: .yellow
        case .serious: .orange
        case .critical: .red
        default: .secondary
        }
    }
    static func rpm(_ n: Double?) -> String {
        guard let n, n > 0 else { return "—" }
        return String(format:"%.0f RPM",n)
    }
    var feedback:String { actual == 0 ? L("未确认 · 原始值 0 RPM") : Self.rpm(actual) }
}

struct CoolingPage:View {
    let sample:Sample
    var body:some View {
        let c = sample.cooling
        SensorSection(L("系统热状态"),"thermometer.medium") {
            HStack {
                ForEach(Array([L("正常"),L("温热"),L("严重"),L("临界")].enumerated()),id:\.offset) { index,name in
                    let active = c.state?.rawValue == index
                    VStack {
                        Capsule().fill(active ? c.color : Color.primary.opacity(0.1)).frame(height:6)
                        Text(name).foregroundStyle(active ? Color.primary : .secondary)
                            .fontWeight(active ? .semibold : .regular)
                    }.frame(maxWidth:.infinity)
                }
            }.accessibilityElement(children:.ignore).accessibilityLabel(L("热状态 ")+c.pressure)
            LabeledContent(L("CPU 最高测点"),value:Sample.temp(sample.peak))
            LabeledContent(L("性能核心活跃频率"),value:Energy.mhz(sample.energy.performance))
            LabeledContent(L("CPU 占用"),value:Usage.percent(sample.cpuLoad))
        }
        SensorSection(L("风扇"),"fan") {
            LabeledContent(L("控制模式"),value:c.modeText)
            LabeledContent(L("目标转速"),value:Cooling.rpm(c.target))
            LabeledContent(L("转速反馈"),value:c.feedback)
            Divider()
            LabeledContent(L("最低转速"),value:Cooling.rpm(c.low))
            LabeledContent(L("最高转速"),value:Cooling.rpm(c.high))
        }
        Text(L("热状态由 macOS 评估，无法单独判断是否降频。风扇仅读取数据，反馈为 0 时无法确认是否停转。"))
            .font(.caption).foregroundStyle(.secondary)
    }
}
