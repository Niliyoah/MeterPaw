import SwiftUI

struct DailyQuota: Identifiable {
    let date: Date
    var id: Date { date }
    var amount: Double?
    var resets = 0
    var readings = 0
    var partial = false

    // Rows come from TrendStore in observation order. Use the same window and
    // deadline tolerance as the balance plot, never its carried-forward vertices.
    static func week(_ rows: [TrendRow], period: Int, now: Date,
                     calendar: Calendar = .current) -> [Self] {
        let today = calendar.startOfDay(for:now)
        var days = (-6...0).compactMap { offset in
            calendar.date(byAdding:.day,value:offset,to:today).map { Self(date:$0) }
        }
        func dayIndex(_ time:Date) -> Int? {
            guard time <= now else { return nil }
            return days.lastIndex { $0.date <= time }
        }
        func noteReset(_ date:Date) {
            if let i = dayIndex(date) { days[i].resets += 1 }
        }
        let cutoff = now.addingTimeInterval(-TrendStore.week)
        var previous: TrendPoint?
        for row in rows where row.period == period && row.time >= cutoff && row.time <= now {
            guard period > 0, row.reset > row.time.timeIntervalSince1970,
                  let value = row.values.first ?? nil, (0...100).contains(value) else { continue }
            let point = TrendPoint(date:row.time,value:value,reset:row.reset)
            let old = previous
            previous = point
            let switched = old.map { !point.connects(to:$0) } ?? false
            if switched, let old {
                noteReset(min(Date(timeIntervalSince1970:old.reset),row.time))
            }
            // The part of the 168-hour archive before day one provides a baseline.
            guard let i = dayIndex(row.time) else { continue }
            days[i].readings += 1
            guard let old else {
                // Starting midway through a cycle doesn't imply all previous
                // spending happened on the first day we saw it.
                if value == 100 { days[i].amount = 0 } else { days[i].partial = true }
                continue
            }
            let baseline = switched ? 100 : old.value
            days[i].amount = (days[i].amount ?? 0) + max(0,baseline - value)
        }
        if let previous { noteReset(Date(timeIntervalSince1970:previous.reset)) }
        return days
    }

    var label: String {
        guard let amount else { return "—" }
        if amount > 0 && amount < 0.1 { return "<0.1%" }
        return String(format:abs(amount.rounded()-amount) < 0.0001 ? "%.0f%%" : "%.1f%%",amount)
    }
}

struct DailyQuotaChart: View {
    let days: [DailyQuota]
    @State private var hovered: Date?
    private func dateText(_ day:DailyQuota) -> String {
        let parts = Calendar.current.dateComponents([.month,.day],from:day.date)
        return "\(parts.month ?? 0)/\(parts.day ?? 0)"
    }
    private func detail(_ day:DailyQuota) -> String {
        let text = day.amount == nil ? L("记录不足") : (Display.english ? "Used \(day.label)" : "消耗 \(day.label)")
        let reset = day.resets > 0 ? (Display.english ? " · \(day.resets) resets" : " · 重置 \(day.resets) 次") : ""
        return dateText(day) + "  " + text + reset + (day.partial ? L(" · 部分时段") : "")
    }

    var body: some View {
        let high = days.compactMap(\.amount).max() ?? 0
        let scale = max(10,ceil(high / 10)*10)
        let active = days.first { $0.date == hovered }
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(L("每日消耗")).font(.headline)
                Text(L("近 7 天")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                HStack(spacing:4) {
                    Image(systemName:"arrow.clockwise").foregroundStyle(.orange)
                    Text(L("发生重置")).foregroundStyle(.secondary)
                }.font(.caption)
            }
            HStack(alignment:.bottom,spacing:0) {
                ForEach(days) { day in
                    let current = day.date == days.last?.date
                    let color = current ? Color.cyan : Color.blue
                    let selected = day.date == hovered
                    VStack(spacing:3) {
                        Text(day.label)
                            .font(.system(size:11,weight:.semibold)).monospacedDigit()
                            .foregroundStyle(day.amount == nil ? Color.secondary : Color.primary)
                            .lineLimit(1).minimumScaleFactor(0.78)
                        ZStack(alignment:.bottom) {
                            RoundedRectangle(cornerRadius:4)
                                .fill(.primary.opacity(0.06)).frame(width:23,height:56)
                            if let used = day.amount {
                                RoundedRectangle(cornerRadius:4)
                                    .fill(color.gradient)
                                    .frame(width:23,height:used > 0 ? max(2,56*used/scale) : 0)
                            }
                        }
                        HStack(spacing:2) {
                            if day.resets > 0 {
                                Image(systemName:"arrow.clockwise").font(.system(size:9,weight:.semibold)).foregroundStyle(.orange)
                            }
                            Text(current ? L("今天") : dateText(day))
                                .font(.system(size:10,weight:current ? .semibold : .regular))
                                .foregroundStyle(current ? Color.cyan : Color.secondary)
                        }.lineLimit(1).minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth:.infinity)
                    .padding(.vertical,3)
                    .background(color.opacity(selected ? 0.13 : 0),in:RoundedRectangle(cornerRadius:6))
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hovered = day.date } else if selected { hovered = nil }
                    }
                    .help(detail(day) + (Display.english ? " · \(day.readings) samples" : " · \(day.readings) 条读数"))
                    .accessibilityElement(children:.ignore).accessibilityLabel(detail(day))
                }
            }
            Text(active.map(detail) ?? L("按本机日期估算 · 重置前后分段累加 · — 表示记录不足"))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.86)
        }.padding(10).background(.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:14))
    }
}
