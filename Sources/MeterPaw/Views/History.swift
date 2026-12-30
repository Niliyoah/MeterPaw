import SwiftUI
import UserNotifications

struct LabelRow: LabeledContentStyle {
    func makeBody(configuration c: Configuration) -> some View {
        HStack(spacing:12) { c.label; Spacer(minLength:2); c.content.multilineTextAlignment(.trailing) }
    }
}
struct TaskPage: View {
    @ObservedObject var monitor: Monitor
    var body: some View {
        let rows = monitor.tasks.sorted { monitor.sortByCPU ? ($0.load ?? -1) > ($1.load ?? -1) : $0.rss > $1.rss }
        SettingChoices(title:L("排序"),selection:$monitor.sortByCPU,
                       items:[(true,L("CPU 占用")),(false,L("驻留内存"))])
        VStack(spacing:10) {
            HStack {
                Text(L("进程")); Spacer(); Text("CPU").frame(width:64,alignment:.trailing); Text(L("内存")).frame(width:80,alignment:.trailing)
            }.foregroundStyle(.secondary)
            if rows.isEmpty { Text(L("正在采样…")) }
            ForEach(rows.prefix(10)) { row in
                HStack {
                    Text(row.name).lineLimit(1).truncationMode(.middle).help("PID " + String(row.id))
                    Spacer(minLength:0)
                    Text(row.load.map {String(format:"%.1f%%",$0)} ?? "—").frame(width:64,alignment:.trailing)
                    Text(String(format:"%.0f MB",Double(row.rss)/1e6)).frame(width:80,alignment:.trailing)
                }
            }
        }.font(.system(size:12)).monospacedDigit().tile()
        Text(L("仅列可读取进程。CPU 一核为 100%，需两次采样。")).font(.caption).foregroundStyle(.secondary)
    }
}

struct TrendPoint {
    let date: Date
    let value: Double
    var reset: Double = 0
    var minute = false

    func connects(to older: Self) -> Bool {
        guard date >= older.date else { return false }
        if reset > 0 || older.reset > 0 {
            // The same window's reported deadline can drift a few seconds.
            return reset > 0 && older.reset > 0 &&
                abs(reset - older.reset) <= 60 && date.timeIntervalSince1970 < older.reset
        }
        return date.timeIntervalSince(older.date) <= (minute || older.minute ? 125 : 15)
    }
}

// Display intervals are never inserted into the archive or counted as observations.
struct QuotaStep {
    let source: TrendPoint
    let start: Date
    let end: Date
    let boundary: Bool

    static func build(_ readings: [TrendPoint], start: Date, now: Date) -> [Self] {
        var result: [Self] = []
        for i in readings.indices {
            let point = readings[i]
            let deadline = Date(timeIntervalSince1970:point.reset)
            guard point.date <= now, deadline > point.date else { continue }
            let next = i+1 < readings.count && readings[i+1].date <= now ? readings[i+1] : nil
            let end = min(deadline,next?.date ?? now)
            let left = max(start,point.date)
            guard end > left || (end == now && left == now && deadline > now) else { continue }
            result.append(Self(source:point,start:left,end:end,
                               boundary:next.map { !$0.connects(to:point) } ?? (deadline <= now)))
        }
        return result
    }

    static func at(_ date: Date, in steps: [Self]) -> Self? {
        guard let step = steps.last(where:{ $0.start <= date }),
              date < step.end || (date == step.end && !step.boundary) else { return nil }
        return step
    }
}

struct HistoryPlot: View {
    let points: [TrendPoint]
    let steps: [QuotaStep]
    let now: Date
    let span: Int
    let quota: Bool
    let unit: String
    @State private var hover: CGFloat?
    private var color: Color { quota ? .cyan : .teal }

    var body: some View {
        let lo = points.map(\.value).min() ?? 0
        let hi = points.map(\.value).max() ?? 0
        let mid = (lo + hi) / 2
        let half = max(2,(hi-lo)*0.63)
        let lower = quota ? 0 : mid - half
        let upper = quota ? 100 : mid + half
        let start = now.addingTimeInterval(-Double(span))
        let target = min(now,start.addingTimeInterval(Double(hover ?? 1)*Double(span)))
        let step = hover == nil ? steps.last : QuotaStep.at(target,in:steps)
        let focus = quota ? step?.source : (hover == nil ? points.last : points.min {
            abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target))
        })
        let cursor = hover == nil ? step?.end : target
        VStack(spacing:6) {
            HStack {
                if let focus {
                    if quota && hover != nil {
                        Text(Quota.syncDate(target) + L("  ·  读数 ") + Quota.syncDate(focus.date))
                    } else {
                        Text((hover == nil ? L("最近  ") : "") + Quota.syncDate(focus.date))
                    }
                    Spacer()
                    Text(String(format:"%.1f",focus.value) + unit).foregroundStyle(color).fontWeight(.semibold)
                } else { Text(hover == nil ? L("所选时段暂无记录") : L("该时刻暂无有效读数")) }
            }.font(.system(size:12))
            HStack(spacing:6) {
                VStack(alignment:.trailing) {
                    Text(String(format:"%.0f",upper))
                    Spacer()
                    Text(String(format:"%.0f",(upper+lower)/2))
                    Spacer()
                    Text(String(format:"%.0f",lower))
                }.font(.caption2).foregroundStyle(.secondary).frame(width:26)
                GeometryReader { geometry in
                    Canvas { context,size in
                        let w = size.width - 8, h = size.height - 10
                        func x(_ date:Date) -> CGFloat { 4 + w * date.timeIntervalSince(start)/Double(span) }
                        func location(_ point:TrendPoint) -> CGPoint {
                            CGPoint(x:x(point.date),y:5 + h * (upper-point.value)/(upper-lower))
                        }
                        func vertical(_ x:CGFloat) -> Path {
                            Path { p in p.move(to:CGPoint(x:x,y:5)); p.addLine(to:CGPoint(x:x,y:h+5)) }
                        }
                        for i in 0...2 {
                            let y = 5+h*Double(i)/2
                            context.stroke(Path { p in
                                p.move(to:CGPoint(x:4,y:y)); p.addLine(to:CGPoint(x:w+4,y:y))
                            },with:.color(.secondary.opacity(0.23)),lineWidth:0.7)
                        }
                        var curve = Path(), dots = Path()
                        if quota {
                            var connect = false
                            for section in steps {
                                let y = location(section.source).y
                                let left = CGPoint(x:x(section.start),y:y)
                                if connect { curve.addLine(to:left) } else { curve.move(to:left) }
                                curve.addLine(to:CGPoint(x:x(section.end),y:y))
                                if section.boundary {
                                    context.stroke(vertical(x(section.end)),with:.color(.orange),
                                                   style:StrokeStyle(lineWidth:1.1,dash:[4,3]))
                                }
                                connect = !section.boundary
                            }
                        } else {
                            var previous: TrendPoint?
                            var isolated = true
                            for point in points {
                                let pt = location(point)
                                if let old = previous, point.connects(to:old) {
                                    curve.addLine(to:pt)
                                    isolated = false
                                } else {
                                    if let old = previous, isolated {
                                        let q = location(old)
                                        dots.addEllipse(in:CGRect(x:q.x-1.5,y:q.y-1.5,width:3,height:3))
                                    }
                                    curve.move(to:pt)
                                    isolated = true
                                }
                                previous = point
                            }
                            if let last = previous, isolated {
                                let q = location(last)
                                dots.addEllipse(in:CGRect(x:q.x-1.5,y:q.y-1.5,width:3,height:3))
                            }
                        }
                        context.stroke(curve,with:.color(color),style:StrokeStyle(lineWidth:1.8,lineCap:.round,lineJoin:.round))
                        context.fill(dots,with:.color(color))
                        if let focus {
                            var p = location(focus)
                            if quota, let cursor { p.x = x(cursor) }
                            if hover != nil { context.stroke(vertical(p.x),with:.color(.secondary),lineWidth:1) }
                            context.fill(Path(ellipseIn:CGRect(x:p.x-3,y:p.y-3,width:6,height:6)),with:.color(color))
                        }
                    }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active(let point) = phase {
                            hover = min(1,max(0,(point.x-4)/max(1,geometry.size.width-8)))
                        } else { hover = nil }
                    }
                }
            }.frame(height:quota ? 80 : 115)
            HStack {
                Text(axis(start)); Spacer(); Text(axis(targetMid(start))); Spacer(); Text(L("现在"))
            }.padding(.leading,32).font(.caption).foregroundStyle(.secondary)
        }
    }
    private func targetMid(_ start:Date) -> Date { start.addingTimeInterval(Double(span)/2) }
    private func axis(_ date:Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = span >= 86400 ? "M/d HH:mm" : span <= 300 ? "HH:mm:ss" : "HH:mm"
        return formatter.string(from:date)
    }
}

struct HistoryPage: View {
    @ObservedObject var monitor: Monitor
    private var span: Int { monitor.historySpan }
    private var metric: Series { monitor.metric }
    private var codex: Bool { metric == .codex }
    @State private var stored = TrendStore.Result()
    @State private var loadedQuota: Bool?
    @State private var period = 0
    private var rows:[TrendRow] { loadedQuota == codex ? stored.rows : [] }

    private func timeline(_ now:Date, period:Int) -> [TrendPoint] {
        let start = now.addingTimeInterval(-Double(span))
        let live = span <= 3600 && !codex
        let firstRaw = live ? monitor.history.first?.time : nil
        var points = [TrendPoint]()
        // Retain one predecessor so a short range can begin with an existing balance.
        var preceding: TrendPoint?
        for row in rows where row.time <= now {
            if codex && row.period != period { continue }
            if row.time < start {
                if codex, let v = row.values[0] {
                    preceding = TrendPoint(date:row.time,value:v,reset:row.reset,minute:true)
                }
                continue
            }
            if let firstRaw, row.minute >= Int(firstRaw.timeIntervalSince1970/60) { continue }
            if let value = row.values[metric.column] {
                points.append(TrendPoint(date:row.time,value:value,reset:row.reset,minute:true))
            }
        }
        if let preceding, preceding.reset > start.timeIntervalSince1970 {
            points.insert(preceding,at:0)
        }
        if live {
            for s in monitor.history where s.time >= start && s.time <= now {
                if let v = metric.reading(s) { points.append(TrendPoint(date:s.time,value:v)) }
            }
        } else if !codex, let row = monitor.currentMinute.row, row.time >= start,
                  let v = row.values[metric.column] {
            if let last = points.last, Int(last.date.timeIntervalSince1970/60) == row.minute { points.removeLast() }
            points.append(TrendPoint(date:row.time,value:v,minute:true))
        }
        if metric == .cpu || metric == .gpu {
            return points.map { TrendPoint(date:$0.date,value:Display.temperature($0.value),minute:$0.minute) }
        }
        return points
    }

    var body: some View {
        let now = Date()
        let windows = monitor.quota?.windows ?? []
        let periods = codex ? Set(rows.map(\.period) + windows.map(\.minutes)).sorted() : []
        let selected = periods.contains(period) ? period : (windows.last?.minutes ?? periods.last ?? 0)
        let points = timeline(now,period:selected)
        let start = now.addingTimeInterval(-Double(span))
        let steps = codex ? QuotaStep.build(points,start:start,now:now) : []
        let values = points.filter { $0.date >= start }.map(\.value)
        let current = windows.first { $0.minutes == selected }
        let quotaText = current.map { (monitor.quota?.stale(at:now) == true ? "≈" : "") + $0.percent(at:now) } ?? "—"
        PanelMenuRow(title:L("指标"),value:L(metric.rawValue)) {
            Picker(L("指标"),selection:Binding(get:{ metric },set:{ item in
                if item == .codex { monitor.showQuotaHistory() } else { monitor.metric = item }
            })) {
                ForEach(Series.allCases) { kind in Text(L(kind.rawValue)).tag(kind) }
            }.pickerStyle(.inline)
        }
        if codex && periods.count > 1 {
            PanelMenuRow(title:L("额度周期"),value:QuotaWindow.duration(selected)) {
                Picker(L("额度周期"), selection:Binding(get:{ selected },set:{ period = $0 })) {
                    ForEach(periods,id:\.self) { p in Text(QuotaWindow.duration(p)).tag(p) }
                }.pickerStyle(.inline)
            }
        }
        VStack(spacing:5) {
            SettingChoices(title:L("范围"),selection:$monitor.historySpan,
                           items:[60,300,900,3600].map { ($0,(Display.english ? "\($0/60) min" : "\($0/60) 分钟")) })
            SettingChoices(title:L("长时段"),selection:$monitor.historySpan,
                           items:[(21600,L("6 小时")),(86400,L("24 小时")),(259200,L("3 天")),(604800,L("7 天"))])
        }
        VStack(spacing:codex ? 5 : 10) {
            HStack {
                Text(codex && selected > 0 ? "Codex · " + QuotaWindow.duration(selected) + L("剩余") : L(metric.rawValue)).font(.headline)
                Spacer()
                if codex, let current, current.reset > now {
                    Text(Quota.date(current.reset) + L(" 重置")).font(.caption).foregroundStyle(.secondary)
                }
                Text(codex ? quotaText : format(metric.reading(monitor.latest).map { metric == .cpu || metric == .gpu ? Display.temperature($0) : $0 })).font(.system(size:18,weight:.semibold,design:.rounded))
            }
            HistoryPlot(points:points,steps:steps,now:now,span:span,quota:codex,unit:metric.unit)
            Divider()
            HStack {
                stat(L("最低"),values.min())
                Spacer()
                stat(L("平均"),values.isEmpty ? nil : values.reduce(0,+)/Double(values.count))
                Spacer()
                stat(L("最高"),values.max())
            }
        }.monospacedDigit().padding(codex ? 10 : 13)
            .background(.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:14))
        if codex {
            DailyQuotaChart(days:DailyQuota.week(rows,period:selected,now:now))
        }
        VStack(alignment:.leading,spacing:4) {
            if stored.error { Text(L("本机历史存储不可用")).foregroundStyle(.orange) }
            if codex && monitor.importing { Text(L("正在补充本机额度记录…")) }
            if codex && !monitor.options.readCodex { Text(L("额度读取已关闭，仅显示已有历史。")) }
            if codex {
                Text((Display.english ? "\(values.count) samples · Orange lines mark resets or window changes" : "曲线统计 \(values.count) 条实测记录 · 橙色虚线表示重置或周期切换"))
            } else {
                Text((Display.english ? "\(points.count) samples · Minute averages beyond 1 hour. Gaps indicate missing data." : "\(points.count) 条记录 · 超过一小时显示每分钟均值，空白表示缺少读数。"))
                Text(L("仅保存最近 7 天 · 悬停查看最近的实际读数"))
            }
        }.font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
        .task(id:"\(codex)-\(monitor.historyRevision)") {
            let kind = codex
            let result = await monitor.trends.read(now:Date(),quota:kind)
            guard !Task.isCancelled else { return }
            stored = result
            loadedQuota = kind
        }
    }
    private func stat(_ label:String,_ value:Double?) -> some View {
        let layout = codex ? AnyLayout(HStackLayout(spacing:4)) : AnyLayout(VStackLayout(spacing:3))
        return layout {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(format(value)).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.85)
        }.frame(maxWidth:.infinity)
    }
    private func format(_ value: Double?) -> String {
        value.map { String(format:"%.1f",$0)+metric.unit } ?? "—"
    }
}

struct Rules: View {
    @ObservedObject var monitor: Monitor
    @State private var permission = ""
    private func enabled(_ item: Alarm) -> Binding<Bool> {
        Binding(get:{ monitor.options.alarms.contains(item.rawValue) },set:{ on in
            if on { monitor.options.alarms.insert(item.rawValue) }
            else { monitor.options.alarms.remove(item.rawValue) }
        })
    }
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Text(L("连续超限提醒")).font(.headline)
            ForEach(Alarm.allCases) { rule in
                HStack(spacing:10) {
                    Toggle(L(rule.rawValue),isOn:enabled(rule)).controlProbe(rule.rawValue + "提醒")
                    switch rule {
                    case .cpu: PanelStepper(title:L(rule.rawValue),value:$monitor.options.cpuLimit,range:30...110,suffix:"°C",prefix:"≥ ")
                    case .gpu: PanelStepper(title:L(rule.rawValue),value:$monitor.options.gpuLimit,range:30...110,suffix:"°C",prefix:"≥ ")
                    case .busy: PanelStepper(title:L(rule.rawValue),value:$monitor.options.loadLimit,range:10...100,suffix:"%",prefix:"≥ ",step:5)
                    case .disk: PanelStepper(title:L(rule.rawValue),value:$monitor.options.diskLimit,range:1...200,suffix:"GB",prefix:"< ")
                    case .pressure: Text(L("紧张")).frame(width:158)
                    }
                }
            }
            Divider()
            HStack {
                Text(L("持续时间")); Spacer()
                PanelStepper(title:L("持续时间"),value:$monitor.options.hold,range:0...600,suffix:L("秒"),step:5)
            }
            HStack {
                Text(L("冷却时间")); Spacer()
                PanelStepper(title:L("冷却时间"),value:$monitor.options.cooldown,range:1...120,suffix:L("分钟"))
            }
            Toggle(L("同时发送 macOS 通知"),isOn:Binding(get:{monitor.options.notify},set:{ value in
                #if CHECK
                SettingFrames.intercepted = "通知"
                #else
                if !value { monitor.options.notify = false; permission = ""; return }
                Task { @MainActor in
                    do {
                        let ok = try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])
                        monitor.options.notify = ok
                        permission = ok ? "" : L("请在系统设置中允许通知。")
                    } catch { permission = error.localizedDescription }
                }
                #endif
            })).controlProbe("通知")
            if !monitor.notificationError.isEmpty { Text(monitor.notificationError).foregroundStyle(.orange) }
            if !permission.isEmpty { Text(permission).foregroundStyle(.orange) }
            Text(L("达到持续时间后在面板底部提醒。系统通知须另外授权。")).font(.caption).foregroundStyle(.secondary)
        }.tile()
    }
}
