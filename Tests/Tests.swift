import Foundation

@main
struct Tests {
    static func checkHistoryLocation() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let old = root.appendingPathComponent("ThermoBar/history.sqlite")
        let new = root.appendingPathComponent("MeterPaw/history.sqlite")
        defer { try? files.removeItem(at:root) }
        precondition(TrendStore.historyURL(in:root) == new)
        try files.createDirectory(at:old.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data().write(to:old)
        precondition(TrendStore.historyURL(in:root) == old)
        try files.createDirectory(at:new.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data().write(to:new)
        precondition(TrendStore.historyURL(in:root) == new)
        print("Passed: fresh, upgraded and coexisting history paths")
    }

    static func main() async throws {
        try checkHistoryLocation()
        let board = BoardReadings(temperatures:["PMU tdie1":35,"PMU tdie2":40,"PMU tdie8":0,
            "PMU2 tdie3":Double.nan,"PMU tcal":50,"NAND CH0 temp":31])
        precondition(board.dies("PMU") == [35,40] && board.range("PMU2") == "—" && board.nand == 31)
        let fan = Cooling(state:.serious,target:1700,actual:0,mode:0)
        precondition(fan.feedback.contains("未确认") && !fan.feedback.contains("1700"))
        precondition(fan.modeText == "自动" && fan.pressure == "严重" && Cooling().feedback == "—")
        var meter = Electricity()
        let midnight = Calendar.current.startOfDay(for:Date())
        func record(_ delta:Double,_ w:Double?) { meter.add(midnight.addingTimeInterval(delta),w,idle:true,interval:2) }
        record(-2,10); record(2,30)
        precondition(meter.days.count == 2 && meter.days[0].total.joules == 30 && meter.days[1].total.joules == 50)
        precondition(meter.days[1].idle.mean == 25 && meter.days[1].active.mean == nil && meter.days[1].peak == 30)
        precondition(abs(meter.days[1].cost(60)-50/3600000*0.6) < 1e-10)
        record(4,nil); record(6,30); record(100,50); record(99,80)
        precondition(meter.days[1].total.seconds == 2)
        let savedMeter = try! JSONEncoder().encode(meter.days)
        let restoredMeter = try! JSONDecoder().decode([EnergyDay].self,from:savedMeter)
        precondition(restoredMeter.last?.total.seconds == 2)
        record(8*86400,40); precondition(meter.days.isEmpty)
        print("Passed: PMU, fan, thermal state, energy integration, daily rollover, gaps, cost and retention")
        var custom = Preferences()
        custom.probes = ["TW0P":ProbeOption(name:"无线",pinned:true,limit:40),"ZZZZ":ProbeOption()]
        custom.hold = 1
        precondition(custom.watched == ["TW0P"] && Set(ProbeKey.keys.map(ProbeKey.period)).count == 222)
        let probeStore = TrendStore(path:":memory:")
        var pw = ProbeWatch(), pm = ProbeMinutes()
        func wireless(_ sec:Double, _ temp:Double?) -> Sample {
            var s = Sample(time:midnight.addingTimeInterval(sec),cpu:[],gpu:[],error:nil)
            s.raw["TW0P"] = temp
            return s
        }
        precondition(pw.evaluate(wireless(1,41),custom).active.isEmpty)
        precondition(pw.evaluate(wireless(2,41),custom).fired == ["无线"])
        precondition(pw.evaluate(wireless(3,41),custom).fired.isEmpty)
        precondition(pw.evaluate(wireless(4,nil),custom).active.isEmpty)
        precondition(BarText(wireless(1,45),mask:0,options:custom).parts == ["无线 45.0 °C"])
        custom.unpin()
        precondition(BarText(wireless(2,45),mask:0,options:custom).parts.isEmpty)
        _ = pm.add(wireless(1,35),keys:custom.watched)
        _ = pm.add(wireless(2,37),keys:custom.watched)
        let archive = pm.add(wireless(61,38),keys:custom.watched)
        let when = midnight.addingTimeInterval(62)
        probeStore.save(archive,now:when)
        let result = await probeStore.readProbe("TW0P",now:when)
        let isolated = await probeStore.read(now:when,quota:false)
        precondition(result.rows.first?.values[0] == 36 && isolated.rows.isEmpty)
        print("Passed: raw key isolation, minute history, menu, threshold and cooldown")
        precondition(EngineReading(pending:true,state:"0/2").mediaText.contains("电源档位"))
        precondition(EngineReading(watts:0.5,state:"2/2").mediaText == "0.500 W")
        var engines = EngineMeter()
        precondition(engines.read("ANE",delta:0,unit:"nJ",seconds:1).pending)
        precondition(engines.read("RAM",delta:500000000,unit:"nJ",seconds:2).watts == 0.25)
        precondition(engines.read("AVE",delta:125,unit:"mJ",seconds:0.5).watts == 0.25)
        precondition(engines.read("AVE",delta:0,unit:"mJ",seconds:1).watts == 0)
        precondition(engines.read("VDEC",delta:0,unit:"mJ",seconds:1).watts == nil)
        precondition(engines.read("AVE",delta:-1,unit:"mJ",seconds:1).watts == nil)
        precondition(engines.read("AVE",delta:1,unit:"???",seconds:1).watts == nil)
        print("Passed: separate engine counters, units, missing values and valid idle")
        let mini = DeviceProfile(model:"Mac14,3",chip:"Apple M2")
        let unknown = DeviceProfile(model:"?",chip:"Unknown")
        precondition(mini.verified && mini.cpu.count == 8 && !unknown.hasTemperatures)
        for n in 1...5 {
            for suffix in [""," Pro"," Max"," Ultra"] {
                let device = DeviceProfile(model:"Example",chip:"Apple M\(n)"+suffix)
                let keys = device.cpu + device.gpu
                precondition(!device.verified && device.hasTemperatures && keys.allSatisfy { $0.utf8.count == 4 })
                precondition(Set(keys).count == keys.count)
            }
        }
        var sensitive = Sample(time:Date(),cpu:[32,nil],gpu:[nil],error:"PRIVATE")
        sensitive.filePath = "PRIVATE"
        let report = SensorReport(mini,sensitive)
        let encoded = String(decoding:try! report.data(),as:UTF8.self)
        precondition(report.cpu["Tp05"] == true && report.cpu["Tp0D"] == false && !encoded.contains("PRIVATE"))
        precondition(!DeviceProfile(model:"?",chip:"Apple M10").hasTemperatures)
        let fields = try JSONSerialization.jsonObject(with:report.data()) as! [String:Any]
        precondition(Set(fields.keys) == ["model","chip","system","appVersion","verified","cpu","gpu"])
        precondition(unknown.temperatureStatus(cpu:[],gpu:[]) == L("此机型暂无温度映射"))
        let candidate = DeviceProfile(model:"Example",chip:"Apple M4")
        precondition(candidate.temperatureStatus(cpu:[nil],gpu:[nil]) == L("未读取到温度，其他系统指标仍可用"))
        precondition(candidate.temperatureStatus(cpu:[32],gpu:[nil]) == L("候选测点 · 未实机验证"))
        precondition(mini.temperatureStatus(cpu:[32],gpu:[33]) == L("部分测点不可用，正在重试"))
        precondition(mini.temperatureStatus(cpu:Array(repeating:32,count:8),gpu:[33,34]) == nil)
        precondition(SensorReport(unknown,sensitive).cpu.isEmpty)
        print("Sensor profiles, missing readings and diagnostic field allowlist OK")
        var style3 = Preferences()
        style3.language = .en; style3.fahrenheit = true; style3.currency = .USD
        Display.configure(style3)
        precondition(L("总览") == "Home" && L("菜单栏") == "Menu Bar")
        precondition(Sample.temp(20) == "68.0 °F" && Sample.degrees(100) == "212°")
        precondition(Display.celsius(77) == 25 && ProbeKey.formatted(25,"TW0P") == "77.0 °F")
        precondition(Preferences.restored(try! JSONEncoder().encode(style3)).currency == .USD)
        style3.language = .zh; style3.fahrenheit = false
        Display.configure(style3)
        print("Locale, temperature and rate units OK")
        do {
            _ = try AccountQuota.read(paths:[])
            preconditionFailure("Missing CLI must not launch")
        } catch SyncIssue.missing {} catch { preconditionFailure("Unexpected CLI error") }
        let invalidPreferences = Preferences.restored(Data("{}".utf8))
        precondition(!invalidPreferences.readCodex && invalidPreferences.syncMinutes == 0)
        let reader = QuotaReader()
        let event = #"{"timestamp":"2026-12-29T11:31:18.206Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"codex","primary":{"used_percent":36,"window_minutes":10080,"resets_at":1799112852},"secondary":null}}}"#
        let eventTime = ISO8601DateFormatter().date(from:"2026-12-29T11:32:00Z")!
        let quota = reader.parse(Data(event.utf8),now:eventTime)!
        precondition(quota.display(at:eventTime) == "64%")
        precondition(quota.windows.first?.period == "7 天")
        precondition(quota.display(at:eventTime.addingTimeInterval(1000)) == "≈64%")
        precondition(quota.display(at:Date(timeIntervalSince1970:1799112852)) == "—")
        let both = event.replacingOccurrences(of:"null",with:#"{"used_percent":0,"window_minutes":300,"resets_at":1798550000}"#)
        precondition(reader.parse(Data(both.utf8),now:eventTime)?.display(at:eventTime) == "100%/64%")
        precondition(reader.parse(Data(event.replacingOccurrences(of:"codex",with:"different-bucket").utf8),now:eventTime) == nil)
        precondition(reader.parse(Data(event.replacingOccurrences(of:"36,",with:"null,").utf8),now:eventTime) == nil)
        precondition(reader.parse(Data(event.replacingOccurrences(of:"36,",with:"100,").utf8),now:eventTime)?.display(at:eventTime) == "0%")
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at:scratch,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:scratch) }
        let log = scratch.appendingPathComponent("example.jsonl")
        let logReader = QuotaReader(root:scratch)
        precondition(logReader.read(now:eventTime) == nil)
        try! Data(("\n"+event+"\n"+String(repeating:"x",count:65500)+"\n{").utf8).write(to:log)
        precondition(logReader.read(now:eventTime) == quota)
        try! Data(both.utf8).write(to:log)
        precondition(logReader.read(now:eventTime)?.windows.count == 2)
        let week = TrendStore.week
        precondition(week == 604800)
        // macOS exposes temporary files via /var, a symlink to /private/var.
        let canonical = realpath(scratch.path,nil)!
        defer { free(canonical) }
        let storePath = String(cString:canonical) + "/history.sqlite"
        let parsed = logReader.recent(now:eventTime)
        precondition(parsed.count == 2 && Set(parsed.map(\.period)) == [300,10080])
        let edge = eventTime.addingTimeInterval(-week)
        let prior = TrendRow(time:edge,values:[33,nil,4,5,50])
        let nowRow = TrendRow(time:eventTime,values:[38,37,11,0,42])
        let newQuota = TrendRow(time:quota.observed.addingTimeInterval(5),period:10080,
            reset:quota.windows[0].reset.timeIntervalSince1970,values:[49])
        do {
            let db = TrendStore(path:storePath)
            db.save([prior,nowRow,newQuota] + parsed + parsed,now:eventTime)
            let saved = await db.read(now:eventTime,quota:true)
            precondition(!saved.error && saved.rows.count == 2, "history open or load failed, rows = \(saved.rows.count), error = \(saved.error)")
            precondition(saved.rows.first { $0.period == 10080 }?.values[0] == 49)
            let history1 = await db.read(now:eventTime,quota:false)
            precondition(history1.rows == [prior,nowRow])
        }
        let reopened = TrendStore(path:storePath)
        let future = eventTime.addingTimeInterval(1)
        let history2 = await reopened.read(now:eventTime,quota:false)
        precondition(history2.rows.count == 2)
        reopened.save([],now:future)
        let history3 = await reopened.read(now:eventTime,quota:false)
        precondition(history3.rows == [nowRow])
        reopened.save([],now:future.addingTimeInterval(week))
        let history4 = await reopened.read(now:eventTime,quota:true)
        precondition(history4.rows.isEmpty)
        do {
            func point(_ t:Double,_ value:Double,_ deadline:Double) -> TrendPoint {
                TrendPoint(date:eventTime.addingTimeInterval(t),value:value,reset:eventTime.timeIntervalSince1970+deadline)
            }
            let a = point(0,85,86400), b = point(36000,43,86405), c = point(90000,100,172800)
            let end = eventTime.addingTimeInterval(96000)
            let steps = QuotaStep.build([a,b,c],start:eventTime,now:end)
            precondition(steps.count == 3 && steps[0].end == b.date && !steps[0].boundary)
            precondition(steps[1].boundary && steps[1].end == eventTime.addingTimeInterval(86405))
            precondition(steps[2].start == c.date && steps[2].end == end && !steps[2].boundary)
            precondition(QuotaStep.at(b.date.addingTimeInterval(-1),in:steps)?.source.value == 85)
            precondition(QuotaStep.at(b.date,in:steps)?.source.value == 43)
            precondition(QuotaStep.at(eventTime.addingTimeInterval(86405),in:steps) == nil)
            precondition(QuotaStep.at(c.date.addingTimeInterval(-1),in:steps) == nil)
            precondition(QuotaStep.at(end,in:steps)?.source.value == 100)
            let window = QuotaStep.build([c],start:end.addingTimeInterval(-60),now:end)
            precondition(window.first?.start == end.addingTimeInterval(-60) && window.first?.end == end)
            precondition(QuotaStep.build([a],start:c.date,now:end).isEmpty)
            let early = QuotaStep.build([b,point(40000,100,120000)],start:eventTime,now:end)
            precondition(early[0].boundary && early[0].end == early[1].start)
            precondition(!TrendPoint(date:end,value:50).connects(to:TrendPoint(date:eventTime,value:40)))
            print("Passed: quota holds, reset boundaries, gap hover, carry-in and hardware gaps")
        }
        do {
            var calendar = Calendar(identifier:.gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT:8*3600)!
            let midnight = calendar.startOfDay(for:eventTime)
            func row(_ second:Int, _ left:Double, _ until:Int, _ period:Int = 10080) -> TrendRow {
                TrendRow(time:midnight.addingTimeInterval(Double(second)),period:period,
                         reset:midnight.timeIntervalSince1970+Double(until),values:[left])
            }
            func days(_ input:[TrendRow], at t:Int = 5000) -> [DailyQuota] {
                DailyQuota.week(input,period:10080,now:midnight.addingTimeInterval(Double(t)),calendar:calendar)
            }
            let before = row(-60,80,3600)
            let changes = [before,row(0,70,3600),row(1000,60,3604),row(3604,95,7200),
                           row(3700,92,7200),row(3800,20,7200,300),row(3900,92,7200)]
            let daily = days(changes)
            precondition(daily.count == 7 && daily[6].date == midnight)
            precondition(daily[5].amount == nil && daily[6].amount == 28 && daily[6].resets == 1)
            let twice = days(changes + [row(9000,2,90000)], at:10000)
            precondition(twice[6].amount == 126 && twice[6].resets == 2)
            precondition(days([]).allSatisfy { $0.amount == nil && $0.resets == 0 })
            precondition(days([before,row(0,80,3600)])[6].amount == 0)
            precondition(days([before,row(10,83,3600)])[6].amount == 0)
            precondition(days([row(0,85,90000),row(10,84,90000)])[6].amount == 1)
            precondition(days([row(-100,21,0),row(10,91,90000)])[6].amount == 9)
            precondition(days([row(-90000,20,0)])[6].resets == 1)
            precondition(days([row(-86400*6-60,70,90000),row(-86400*6,51,90000)])[0].amount == 19)
            print("Daily quota OK: midnight, two resets, >100%, jitter, missing days, credits, period isolation")
        }
        var bucket = MinuteMean()
        _ = bucket.add(Sample(time:eventTime,cpu:[30],gpu:[nil],error:nil))
        _ = bucket.add(Sample(time:future,cpu:[36],gpu:[35],error:nil))
        let finished = bucket.add(Sample(time:eventTime.addingTimeInterval(60),cpu:[90],gpu:[60],error:nil))
        precondition(finished?.values == [33,35,nil,nil,nil])
        print("Passed: local import, one-minute averages, persistence, duplicate windows, gaps, reset and 7-day purge")
        precondition(!Preferences().readCodex && Preferences().syncMinutes == 0)
        var old = try! JSONSerialization.jsonObject(with:JSONEncoder().encode(Preferences())) as! [String:Any]
        old["localQuota"] = nil; old["pollMinutes"] = nil
        let priorDefault = Preferences.restored(try! JSONSerialization.data(withJSONObject:old))
        precondition(!priorDefault.readCodex && priorDefault.syncMinutes == 0)
        let migrationSuite = "MeterPaw.Consent." + UUID().uuidString
        let defaults = UserDefaults(suiteName:migrationSuite)!
        defer { defaults.removePersistentDomain(forName:migrationSuite) }
        defaults.set(true, forKey:"historyImported23")
        precondition(!Preferences.load(from:defaults).readCodex)
        for enabled in [nil, false, true] as [Bool?] {
            for minutes in [nil, 0, 1, 5, 10, 15, 999] as [Int?] {
                old["localQuota"] = enabled
                old["pollMinutes"] = minutes
                defaults.set(try JSONSerialization.data(withJSONObject:old), forKey:"settings2")
                var restored = Preferences.load(from:defaults)
                precondition(restored.readCodex == (enabled == true))
                let expected = enabled == true && minutes != 999 ? minutes ?? 0 : 0
                precondition(restored.syncMinutes == expected)
                restored.readCodex = false
                defaults.set(try JSONEncoder().encode(restored), forKey:"settings2")
                var next = Preferences.load(from:defaults)
                precondition(!next.readCodex && next.syncMinutes == 0 && !next.showCodex)
                next.showCodex = true
                precondition(next.readCodex && next.syncMinutes == 0)
            }
        }
        print("Passed: 21 consent migrations, marker-only install and opt-out restart")
        precondition(probeStore.erase())
        let erased = await probeStore.readProbe("TW0P",now:when)
        precondition(erased.rows.isEmpty && !erased.error)
        print("Privacy defaults, legacy migration and erase OK")
        var legacyStyle = Preferences()
        legacyStyle.twoRows = true
        legacyStyle.order.removeAll { $0 == .codex }
        let migrated = Preferences.restored(try! JSONEncoder().encode(legacyStyle))
        precondition(migrated.twoRows && migrated.order.last == .codex && !migrated.showCodex)
        legacyStyle.showCodex = true
        legacyStyle.readCodex = false
        precondition(!legacyStyle.showCodex)
        print("Quota: weekly, dual windows, expiry, stale, missing, exhausted, split lines, migration OK")
        let liveWindow: [String:Any] = ["usedPercent":26.5,"windowDurationMins":10080,"resetsAt":1799112852]
        let emptyResponse:[String:Any] = ["result":["rateLimits":["primary":["usedPercent":NSNull()]]]]
        let payload:[String:Any] = ["result":["rateLimitsByLimitId":["codex":["primary":liveWindow,"secondary":NSNull()]], "rateLimits":["limitId":"other"]]]
        let account = try! AccountQuota.decode(payload,now:eventTime)
        precondition(account.display(at:eventTime) == "73%")
        precondition((try? AccountQuota.decode(emptyResponse,now:eventTime)) == nil)
        precondition((try? AccountQuota.decode(payload,now:Date(timeIntervalSince1970:1799112852))) == nil)
        let recent = Snapshot(quota:account,source:.account,lastSuccess:eventTime)
        let failed = Snapshot.fallback(quota,previous:recent,issue:.timeout)
        precondition(failed.source == .saved && failed.quota == account && failed.lastSuccess == eventTime)
        precondition(Snapshot.fallback(account,previous:Snapshot(source:.local),issue:.missing).source == .local)
        precondition(recent.nextCheck(now:eventTime,minutes:5).timeIntervalSince(eventTime) == 300)
        let reset = account.windows[0].reset
        precondition(recent.nextCheck(now:reset.addingTimeInterval(-5),minutes:5) == reset.addingTimeInterval(0.5))
        precondition(failed.nextCheck(now:eventTime,minutes:5).timeIntervalSince(eventTime) == 60)
        precondition(recent.nextCheck(now:eventTime,minutes:0).timeIntervalSince(eventTime) == 30)
        var styled = migrated
        styled.icons.picks["Codex"] = "terminal"; styled.icons.size = 1; styled.readCodex = true; styled.syncMinutes = 10
        let restored = Preferences.restored(try! JSONEncoder().encode(styled))
        precondition(restored.icons == styled.icons && restored.syncMinutes == 10)
        precondition(IconPreferences().warn(.codex,remaining:10,hot:false,busy:false) == .systemRed)
        print("Passed: account response, stale snapshots, local fallback, retries, reset scheduling, icon preferences.")
        let before = Counter(source:"en0",a:50,b:75,time:2)
        let after = Counter(source:"en0",a:250,b:175,time:4)
        precondition(after.delta(before).incoming == 100 && after.delta(before).outgoing == 50)
        precondition(before.delta(after).incoming == nil && before.delta(nil).outgoing == nil)
        precondition(Counter(source:"en1",a:80,b:75,time:3).delta(before).incoming == nil)
        var traffic = Traffic()
        traffic.add(before,previous:nil,now:Date())
        traffic.add(after,previous:before,now:Date())
        precondition(traffic.down == 200)
        traffic.add(after,previous:before,now:Date().addingTimeInterval(86400*2))
        precondition(traffic.down == 0)
        var prefs = Preferences()
        prefs.alarms = [Alarm.cpu.rawValue]
        var engine = Watch()
        func hot(_ time:Double, _ temp:Double? = 90) -> Sample {
            Sample(time:Date(timeIntervalSince1970:time),cpu:[temp],gpu:[],error:nil)
        }
        precondition(engine.evaluate(hot(0),prefs).isEmpty)
        precondition(engine.evaluate(hot(30),prefs) == [.cpu])
        precondition(engine.evaluate(hot(40),prefs).isEmpty)
        precondition(engine.evaluate(hot(600,nil),prefs).isEmpty && engine.since.isEmpty)
        precondition(engine.evaluate(hot(620),prefs).isEmpty)
        precondition(engine.evaluate(hot(650),prefs) == [.cpu])
        let empty = Sample.empty
        precondition(empty.title == "CPU —  GPU —")
        let now = Date()
        let partial = Sample(time: now, cpu: [39.5, 40], gpu: [], error: "测试")
        precondition(partial.cpuMean == 39.75 && partial.gpuMean == nil)
        precondition(partial.title == "CPU 40°  GPU —")
        let monitor = Monitor()
        for i in 0...100 {
            monitor.push(Sample(time: now.addingTimeInterval(Double(i)*2),cpu:[41],gpu:[35,36],error:nil))
        }
        precondition(monitor.samples.count == 31 && monitor.latest.title == "CPU 41°  GPU 36°")
        monitor.push(Sample(time: now.addingTimeInterval(300), cpu: [], gpu: [], error: "测试"))
        precondition(monitor.samples.count == 1 && monitor.latest.cpuMean == nil)
        monitor.push(partial)
        precondition(monitor.samples.count == 1 && monitor.latest.gpuMean == nil)
        let mixed = Sample(time: now, cpu: [39, nil, 43, 44], gpu: [nil, 38], error: "测试")
        precondition(mixed.cpuMean == 42 && mixed.gpuMean == 38)
        precondition(mixed.temperature(cpu: true, index: 1) == nil)
        precondition(mixed.temperature(cpu: true, index: 2) == 43)
        precondition(mixed.temperature(cpu: false, index: 0) == nil)
        precondition(mixed.temperature(cpu: false, index: 1) == 38)
        let start = CPUTicks(user: 500, system: 200, idle: 1000, nice: 10)
        let end = CPUTicks(user: 520, system: 210, idle: 1060, nice: 20)
        precondition(end.load(since: start) == 40 && start.load(since: start) == nil)
        let high = CPUTicks(user: .max, system: 5, idle: 1, nice: 0)
        let wrap = CPUTicks(user: 0, system: 5, idle: 4, nice: 0)
        precondition(wrap.load(since: high) == 25)
        let cap = Capacity(used: 3, total: 4)
        precondition(cap?.percent == 75 && Capacity(used: 3, total: 2) == nil)
        precondition(Capacity(used: 0, total: 0) == nil)
        var menu = mixed
        menu.usage = Usage(cpu: 22.45, gpu: 0, memory: cap, disk: nil)
        precondition(menu.menuTitle(mask: 63) == "CPU 42° 22%  GPU 38° 0%  内存 75%  硬盘 —")
        precondition(menu.menuTitle(mask: 52) == "CPU 42°  GPU 38°  内存 75%")
        precondition(menu.menuTitle(mask: 48) == menu.title)
        precondition(menu.menuTitle(mask: 0).isEmpty)
        precondition(menu.menuTitle(mask: 15) == "CPU 22%  GPU 0%  内存 75%  硬盘 —")
        precondition(menu.menuTitle(mask: 18) == "CPU 42°  GPU 0%")
        precondition(menu.menuTitle(mask: 33) == "CPU 22%  GPU 38°")
        precondition(menu.menuTitle(mask: 16) == "CPU 42°")
        precondition(menu.menuTitle(mask: 32) == "GPU 38°")
        var style = Preferences()
        style.move(.gpu,by:-1)
        precondition(BarText(menu,mask:63,options:style).parts.first == "GPU 38° 0%")
        style.names = false
        precondition(BarText(menu,mask:48,options:style).parts == ["38°","42°"])
        precondition(BarText(menu,mask:0,options:style).parts.isEmpty)
        style.twoRows = true
        precondition(BarText(menu,mask:17,options:style).parts == ["42°","22%"])
        let loaded = try! JSONDecoder().decode(Preferences.self,from:JSONEncoder().encode(style))
        precondition(loaded.twoRows && !loaded.names && loaded.order == style.order)
        precondition(MetricFile.read("Tools/Example.json")?.short == "构建 3/5")
        precondition(MetricFile.read("Resources/Info.plist") == nil && MetricFile.read("") == nil)
        for i in 0...3670 { monitor.push(hot(Double(i))) }
        precondition(monitor.history.count == 3601 && monitor.samples.count == 61)
        print("Passed: history cap, preferences, JSON sample and invalid JSON, double row.")
        let suite = "MeterPawTests." + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        for legacy in 0..<16 {
            preferences.set(legacy, forKey: "menuMetrics")
            precondition(MenuMetrics.selection(from: preferences) == legacy + 48)
        }
        for mask in 0..<64 {
            preferences.set(mask, forKey: "visibleMetrics")
            precondition(MenuMetrics.selection(from: preferences) == mask)
            let title = menu.menuTitle(mask: mask)
            for (i, text) in ["22%", " 0%", "内存", "硬盘", "42°", "38°"].enumerated() {
                precondition(title.contains(text) == (mask & (1 << i) != 0))
            }
            precondition(BarText(menu,mask:mask,options:Preferences()).parts.joined(separator:"  ") == title)
            precondition(title.contains("CPU") == (mask & 17 != 0))
            precondition(title.contains("GPU") == (mask & 34 != 0))
        }
        print("Passed: 64 combinations and 16 legacy preference migrations.")
        print("Passed: CPU load, rollover, capacity, stable core positions, menu settings")
        print("Passed: missing readings, means, rounding, 60s retention, wake gap, clock change.")
    }
}
