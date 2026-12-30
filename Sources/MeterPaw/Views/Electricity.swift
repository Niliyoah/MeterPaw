import SwiftUI

struct PowerSum: Codable {
    var joules = 0.0, seconds = 0.0
    var mean:Double? { seconds > 0 ? joules / seconds : nil }
    mutating func add(_ j:Double,_ s:Double) { joules += j; seconds += s }
}
struct EnergyDay: Codable, Identifiable {
    let id:Date
    var total = PowerSum(), idle = PowerSum(), active = PowerSum()
    var peak = 0.0
    var wh:Double { total.joules/3600 }
    func cost(_ price:Int) -> Double { wh * Double(price)/100000 }
    var duration:String {
        let s = Int(total.seconds)
        return String(format:"%02d:%02d:%02d",s/3600,s/60%60,s%60)
    }
}
struct Electricity {
    private(set) var days:[EnergyDay] = []
    private var previous:(time:Date,watts:Double)?
    private var persisted = Date.distantPast
    private static let key = "meter26"
    static func load() -> Self {
        var meter = Self()
        #if !CHECK
        if let data = UserDefaults.standard.data(forKey:key) {
            meter.days = (try? JSONDecoder().decode([EnergyDay].self,from:data)) ?? []
        }
        #endif
        return meter
    }
    mutating func persist() {
        #if !CHECK
        if let data = try? JSONEncoder().encode(days) { UserDefaults.standard.set(data,forKey:Self.key) }
        #endif
        persisted = Date()
    }
    mutating func stop() { previous = nil; persist() }
    mutating func record(_ sample:Sample,interval:Int) {
        let idle:Bool? = sample.cpuLoad.flatMap { cpu in sample.gpuLoad.map { cpu < 10 && $0 < 10 } }
        add(sample.time,sample.energy.system,idle:idle,interval:interval)
        if abs(sample.time.timeIntervalSince(persisted)) >= 60 { persist() }
    }
    mutating func add(_ time:Date,_ watts:Double?,idle:Bool?,interval:Int,calendar:Calendar = .current) {
        let today = calendar.startOfDay(for:time)
        guard let start = calendar.date(byAdding:.day,value:-6,to:today) else { return }
        days.removeAll { $0.id < start || $0.id > today }
        guard let watts, watts > 0, watts <= 250 else { previous = nil; return }
        defer { previous = (time,watts) }
        guard let prev = previous else { return }
        let dt = time.timeIntervalSince(prev.time)
        guard dt > 0, dt <= 2.0*Double(interval)+0.5 else { return }
        // Trapezoidal integration. Split the linearly interpolated interval at local midnight.
        var t = prev.time, w = prev.watts
        while t < time {
            let day = calendar.startOfDay(for:t)
            guard let end = calendar.date(byAdding:.day,value:1,to:day), end > t else { break }
            let next = min(end,time)
            let last = prev.watts + (watts-prev.watts)*next.timeIntervalSince(prev.time)/dt
            let sec = next.timeIntervalSince(t), j = (w+last)*sec/2
            if !days.contains(where:{ $0.id == day }) { days.append(EnergyDay(id:day)) }
            if let i = days.firstIndex(where:{ $0.id == day }) {
                days[i].total.add(j,sec)
                days[i].peak = max(days[i].peak,w,last)
                if idle == true { days[i].idle.add(j,sec) }
                if idle == false { days[i].active.add(j,sec) }
            }
            t = next; w = last
        }
    }
}

enum PowerTab:String,CaseIterable { case live = "实时功耗", daily = "每日用电" }

struct ElectricityPage:View {
    @ObservedObject var monitor:Monitor
    @State private var selected:Date?
    var price:Int { monitor.options.priceFen ?? 60 }
    private func money(_ value:Double?) -> String {
        let code = monitor.options.currency.rawValue
        return value.map { $0 > 0 && $0 < 0.0001 ? "< "+code+" 0.0001" : code+String(format:" %.4f",$0) } ?? "—"
    }
    var body:some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for:Date())
        let dates = (-6...0).compactMap { cal.date(byAdding:.day,value:$0,to:today) }
        let days = monitor.meter.days.filter { dates.contains($0.id) }
        let top = max(days.map(\.wh).max() ?? 0,0.001)
        let focus = selected.flatMap { dates.contains($0) ? $0 : nil } ?? today
        let d = days.first { $0.id == focus }
        let sum = days.reduce(0.0) { $0 + $1.cost(price) }
        VStack(spacing:5) {
            HStack {
                Text(L("近 7 天 · Wh")).font(.headline)
                Spacer()
                Text(d.map { String(format:"%.3f Wh", $0.wh) } ?? L("无记录")).foregroundStyle(.teal).bold()
            }
            HStack(alignment:.bottom,spacing:3) {
                ForEach(dates,id:\.self) { date in
                    let entry = days.first { $0.id == date }
                    Button { selected = date == today ? nil : date } label:{
                        VStack(spacing:5) {
                            Text(entry.map { $0.wh < 0.1 ? "<0.1" : String(format:"%.1f",$0.wh) } ?? "—")
                                .font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                            RoundedRectangle(cornerRadius:4)
                                .fill(date == focus ? Color.teal : Color.teal.opacity(0.45))
                                .frame(width:22,height:entry.map { max(2,$0.wh/top*65) } ?? 0)
                            Text(date == today ? L("今天") : "\(cal.component(.month,from:date))/\(cal.component(.day,from:date))")
                                .font(.caption)
                        }.frame(maxWidth:.infinity,minHeight:96,alignment:.bottom)
                            .padding(.vertical,4)
                            .background(Color.teal.opacity(date == focus ? 0.12 : 0),in:RoundedRectangle(cornerRadius:6))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(date == focus ? .isSelected : [])
                }
            }
            Divider()
            LabeledContent(focus == today ? L("今日记录时长") : L("所选日记录时长"),value:d?.duration ?? "—")
            LabeledContent(L("平均 / 峰值"),value:Energy.watts(d?.total.mean)+" / "+Energy.watts(d?.peak))
            LabeledContent(L("低负载 / 活跃均值"),value:Energy.watts(d?.idle.mean)+" / "+Energy.watts(d?.active.mean))
            LabeledContent(L("当日电费估算"),value:money(d?.cost(price)))
        }.monospacedDigit().tile()
        VStack(spacing:5) {
            HStack {
                Text(L("电价 / 度")+" · "+monitor.options.currency.rawValue)
                Spacer()
                PanelStepper(title:L("电价"),value:Binding(get:{price},set:{monitor.options.priceFen = $0}),range:0...999,suffix:monitor.options.currency == .GBP ? "p" : L("分"))
            }
            SettingChoices(title:L("币种"),selection:$monitor.options.currency,items:PriceCurrency.allCases.map { ($0,$0.rawValue) })
            LabeledContent(L("近 7 天合计"),value:days.isEmpty ? "—" : money(sum))
            LabeledContent(L("按记录日均折算 30 天"),value:days.isEmpty ? "—" : money(sum*30/Double(days.count)))
        }.monospacedDigit().tile()
        Text(L("低负载指 CPU、GPU 均低于 10%。按 PSTR 估算，休眠与漏采不计。切换币种不会换汇。"))
            .font(.caption).foregroundStyle(.secondary)
    }
}
