import AppKit
import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let monitor = Monitor()
    private let sensors = Sensors()
    private let queue = DispatchQueue(label: "local.thermobar.sample", qos: .utility)
    private var status: NSStatusItem!
    private var panel: NSPopover!
    private var outsideClick: Any?
    private var localEvent: Any?
    private var documentHeight = Panel.limit
    private let thermometer = NSImage(systemSymbolName: "thermometer.medium", accessibilityDescription: "ThermoBar")
    private var timer: Timer?
    private var demand:Task<Void,Never>?
    private var generation = 0
    private var busy = false
    private var watch = Watch()
    private var probeWatch = ProbeWatch()
    private let runner = Runner()
    private var historyImport: Task<Void,Never>?
    private lazy var quotaSync = QuotaSync(monitor)

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE,SIG_IGN)
        #if CHECK
        monitor.options.readCodex = true
        monitor.options.syncMinutes = 0
        #endif
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = status.button {
            display(.empty, on: button)
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.target = self
            button.action = #selector(toggle)
            button.setAccessibilityLabel("ThermoBar")
        }
        quotaSync.updated = { [weak self] in
            guard let self else { return }
            if let q = self.monitor.quota, self.monitor.snapshot.source != .saved {
                self.monitor.trends.save(TrendRow.quota(q))
                self.monitor.historyRevision += 1
            }
            self.render()
        }
        monitor.refreshQuota = { [weak self] in self?.quotaSync.refresh() }
        monitor.configureQuota = { [weak self] in
            self?.quotaSync.configure()
            self?.prepareHistory()
        }
        monitor.clearHistory = { [weak self] in
            guard let self else { return false }
            self.historyImport?.cancel()
            self.quotaSync.stop()
            self.generation += 1; self.busy = false
            self.queue.sync { self.sensors.clearTraffic() }
            self.monitor.resetReadings()
            #if !CHECK
            UserDefaults.standard.set(true,forKey:"historyImported23")
            #endif
            let ok = self.monitor.trends.erase()
            self.monitor.historyRevision += 1
            self.render()
            return ok
        }
        monitor.changed = { [weak self] in self?.render() }
        monitor.requestRead = { [weak self] in
            self?.demand?.cancel()
            self?.demand = Task { [weak self] in
                do { try await Task.sleep(for:.milliseconds(160)) } catch { return }
                guard let self, self.panel.isShown, self.timer != nil, [.thermal,.energy].contains(self.monitor.page) else { return }
                self.update()
            }
        }
        monitor.intervalChanged = { [weak self] in
            guard let self, self.timer != nil else { return }
            self.timer?.invalidate()
            self.start()
        }
        panel = NSPopover()
        panel.animates = false
        panel.behavior = .transient
        panel.delegate = self
        // Prevent AppKit from restoring the default 320 × 320 hosting view
        // when the status item changes width while the popover is open.
        let host = NSHostingController(rootView: Panel(resize: { [weak self] height in
            guard let self else { return }
            self.documentHeight = height
            self.fitPanel()
        }, monitor: monitor))
        let size = host.view.fittingSize
        host.sizingOptions = []
        host.preferredContentSize = size
        host.view.setFrameSize(size)
        panel.contentViewController = host
        panel.contentSize = size
        let notifications = NSWorkspace.shared.notificationCenter
        notifications.addObserver(self, selector: #selector(sleeping), name: NSWorkspace.willSleepNotification, object: nil)
        notifications.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        #if CHECK
        if CommandLine.arguments.contains("--controls") {
            Task {
                try? await Task.sleep(for:.milliseconds(500))
                toggle()
                try? await Task.sleep(for:.milliseconds(400))
                await checkActions()
            }
            return
        }
        #endif
        monitor.trends.save([])
        prepareHistory()
        quotaSync.configure()
        start()
    }

    private func prepareHistory() {
        historyImport?.cancel()
        monitor.importing = false
        guard monitor.options.readCodex else { return }
        #if CHECK
        return
        #else
        if UserDefaults.standard.bool(forKey:"historyImported23") { return }
        monitor.importing = true
        historyImport = Task { [weak self] in
            let job = Task.detached(priority:.utility) {
                QuotaReader().recent(now:Date(),cancelled:{ Task.isCancelled })
            }
            let rows = await withTaskCancellationHandler(operation:{ await job.value },onCancel:{ job.cancel() })
            guard let self, !Task.isCancelled else { return }
            self.monitor.trends.save(rows)
            let result = await self.monitor.trends.read(now:Date(),quota:true)
            guard !Task.isCancelled else { return }
            #if CHECK
            print("Local quota history",rows.count,"events",result.rows.count,"minutes",result.error)
            #else
            if !result.error { UserDefaults.standard.set(true,forKey:"historyImported23") }
            #endif
            self.monitor.importing = false
            self.monitor.historyRevision += 1
        }
        #endif
    }
    private func saveMinute() {
        monitor.trends.save(monitor.probeMinutes.rows)
        if let row = monitor.currentMinute.row { monitor.trends.save([row]) }
    }

    private func fitPanel() {
        guard let host = panel.contentViewController else { return }
        let screen = status.button?.window?.screen ?? NSScreen.main
        let available = floor((screen?.visibleFrame.height ?? 640) - 32)
        let height = min(documentHeight, Panel.limit, available)
        let size = NSSize(width:404, height:height)
        if monitor.panelHeight != height { monitor.panelHeight = height }
        guard panel.contentSize != size || host.view.frame.size != size else { return }
        // Resize the popover before the host. Resizing the live view first
        // leaves the surrounding window stuck at its previous height.
        panel.contentSize = size
        host.preferredContentSize = size
        if !panel.isShown { host.view.setFrameSize(size) }
    }

    // Listen for mouse presses in other apps only while our popover is visible.
    // AppKit's transient behavior alone can miss a click when we aren't active.
    func popoverDidShow(_ notification: Notification) {
        removeMonitors()
        if [.thermal,.energy].contains(monitor.page) { monitor.requestRead?() }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            self?.panel.performClose(nil)
        }
        localEvent = NSEvent.addLocalMonitorForEvents(matching: clicks.union(.keyDown)) { [weak self] event in
            guard let self, self.panel.isShown else { return event }
            let popover = self.panel.contentViewController?.view.window
            if event.type == .keyDown {
                if event.keyCode == 53 && event.window === popover {
                    self.panel.performClose(nil)
                    return nil
                }
            } else if let window = event.window, window !== popover,
                      window !== self.status.button?.window, window.parent !== popover,
                      window.level == .normal, !(window is NSPanel) {
                self.panel.performClose(nil)
            }
            return event
        }
    }

    private func removeMonitors() {
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        if let localEvent { NSEvent.removeMonitor(localEvent) }
        outsideClick = nil
        localEvent = nil
    }
    func popoverDidClose(_ notification: Notification) { removeMonitors() }
    func applicationDidResignActive(_ notification: Notification) {
        if panel?.isShown == true { panel.performClose(nil) }
    }

    @objc private func toggle() {
        guard let button = status.button else { return }
        if panel.isShown { panel.performClose(nil) }
        else {
            quotaSync.opened()
            fitPanel()
            panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            panel.contentViewController?.view.window?.makeKey()
        }
    }

    @objc private func sleeping() {
        monitor.meter.stop()
        saveMinute()
        if panel.isShown { panel.performClose(nil) }
        timer?.invalidate()
        timer = nil
        quotaSync.stop()
        watch.since.removeAll()
        probeWatch.since.removeAll()
        generation += 1
        busy = false
        if let button = status.button { display(.empty, on: button) }
        runner.stop()
        queue.async { [sensors] in sensors.disconnect() }
    }
    @objc private func wake() {
        if timer != nil { sleeping() }
        quotaSync.refresh()
        start()
    }
    private func start() {
        update()
        let t = Timer(timeInterval: Double(monitor.options.interval), target: self, selector: #selector(update), userInfo: nil, repeats: true)
        t.tolerance = 0.15
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func display(_ sample: Sample, on button: NSStatusBarButton) {
        let bar = BarText(sample, mask:monitor.mask, options:monitor.options, quota:monitor.quota)
        button.title = ""
        button.imagePosition = .imageOnly
        let text = bar.picture(monitor.options)
        if monitor.options.runner != 0 {
            let ready = runner.show(button,text,monitor.options,sample.cpuLoad)
            if monitor.frameReady != ready { monitor.frameReady = ready }
        } else {
            runner.stop()
            button.image = text ?? thermometer
        }
        // A single thermometer or quota ring should still be easy to target.
        let length: CGFloat = (button.image?.size.width ?? 0) < 24 ? 36 : NSStatusItem.variableLength
        if status.length != length { status.length = length }
    }
    func applicationWillTerminate(_ notification: Notification) {
        removeMonitors()
        quotaSync.stop()
        monitor.meter.stop()
        saveMinute()
        monitor.trends.flush()
        queue.sync { sensors.save() }
    }
    private func render() {
        let sample = monitor.latest
        guard let button = status.button else { return }
        display(sample, on: button)
        let temperatures = sample.error ?? String(format: "CPU %.1f °C   GPU %.1f °C",
                                                   sample.cpuMean ?? 0, sample.gpuMean ?? 0)
        button.toolTip = temperatures + "\n" + sample.usage.summary + "\n↓ " + Rates.format(sample.download) + "   ↑ " + Rates.format(sample.upload)
        if monitor.options.showCodex, let quota = monitor.quota {
            button.toolTip = (button.toolTip ?? "") + "\n" + quota.tooltip(at:Date(),source:monitor.snapshot.source)
        }
        button.setAccessibilityValue(button.toolTip ?? "ThermoBar")
    }

    private func alerts(_ sample: Sample) {
        let p = monitor.options
        let probe = probeWatch.evaluate(sample,p)
        let fired = watch.evaluate(sample,p).map(\.rawValue) + probe.fired
        let active = Alarm.allCases.filter { rule in
            guard let start = watch.since[rule] else { return false }
            return sample.time.timeIntervalSince(start) >= Double(p.hold)
        }
        let names = active.map(\.rawValue) + probe.active
        monitor.alert = names.isEmpty ? "" : "超限 · " + names.joined(separator:"、")
        #if !CHECK
        if p.notify && !fired.isEmpty {
            let content = UNMutableNotificationContent()
            content.title = "ThermoBar"
            content.body = fired.joined(separator:"、") + " 已达到提醒条件"
            let req = UNNotificationRequest(identifier: UUID().uuidString, content:content,trigger:nil)
            Task { @MainActor in
                do {
                    try await UNUserNotificationCenter.current().add(req)
                    monitor.notificationError = ""
                } catch { monitor.notificationError = error.localizedDescription }
            }
        }
        #endif
    }

    @objc private func update() {
        guard !busy else { return }
        busy = true
        let id = generation
        let source = monitor.options.source
        let media = panel.isShown && monitor.page == .energy && monitor.powerTab == .live
        let thermal = panel.isShown && monitor.page == .thermal
        let board = thermal && [.board,.cooling].contains(monitor.heatTab)
        let keys = monitor.options.watched
        let probes = Set(keys + (thermal && monitor.heatTab == .advanced ? monitor.browse.visible(monitor.options) : []))
        let list = panel.isShown && monitor.page == .tasks
        queue.async { [sensors, self] in
            let sample = sensors.sample(source:source,board:board,probes:probes,media:media)
            let rows = sensors.tasks(list)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == id else { return }
                self.busy = false
                self.monitor.tasks = rows
                if let previous = self.monitor.currentMinute.add(sample) {
                    self.monitor.trends.save([previous])
                    self.monitor.historyRevision += 1
                }
                let completed = self.monitor.probeMinutes.add(sample,keys:keys)
                if !completed.isEmpty { self.monitor.trends.save(completed) }
                self.monitor.meter.record(sample,interval:self.monitor.options.interval)
                self.monitor.push(sample)
                self.alerts(sample)
                self.render()
                #if CHECK
                self.check(sample)
                #endif
            }
        }
    }

    #if CHECK
    // Post only to this test's AppKit window, including the clear parts of each label.
    private func checkTabs(_ index: Int = 0, misses: Int = 0) {
        let pages = Page.allCases
        let points: [(CGFloat,CGFloat)] = [(0.5,0.3),(0,0.5),(1,0.5),(0,0),(1,1),(0.5,0.75)]
        if index == pages.count * points.count {
            print("Tab hits",index - misses,"of",index,"icons",monitor.options.icons.navigation)
            guard misses == 0 else { exit(19) }
            monitor.page = .settings
            monitor.area = .general
            DispatchQueue.main.asyncAfter(deadline:.now()+0.15) { self.checkSettingsTabs() }
            return
        }
        let p = pages[(index+1) % pages.count]
        guard panel.isShown, let view = panel.contentViewController?.view, let window = view.window,
              let rect = monitor.tabRects[p] else { exit(20) }
        if index == 0 { print("Tab frame", rect, "flipped",view.isFlipped) }
        let (u,v) = points[index / pages.count]
        let before = monitor.page
        clickTab(view,window,rect,u,v,index)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.065) {
            let hit = before != p && self.monitor.page == p
            if !hit { print("miss",index,p.rawValue,u,v,self.monitor.page.rawValue) }
            self.checkTabs(index+1,misses:misses + (hit ? 0 : 1))
        }
    }

    private func clickTab(_ view:NSView, _ window:NSWindow, _ rect:CGRect,
                          _ u:CGFloat, _ v:CGFloat, _ index:Int) {
        let inset = rect.insetBy(dx:1.5,dy:1.5)
        let y = inset.minY + v * inset.height
        let point = view.convert(NSPoint(x:inset.minX + u * inset.width,
                                         y:view.isFlipped ? y : view.bounds.height - y), to:nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                context:nil,eventNumber:index+1,clickCount:1,pressure:type == .leftMouseDown ? 1 : 0)!
            NSApp.postEvent(event,atStart:false)
        }
    }

    private func checkSettingsTabs(_ index: Int = 0, misses: Int = 0) {
        let areas = SettingsArea.allCases
        let points: [(CGFloat,CGFloat)] = [(0.5,0.5),(0,0.5),(1,0.5),(0.5,0),(0.5,1),(0,0),(1,1),(0,1),(1,0)]
        if index == areas.count * points.count {
            print("Settings hits",index - misses,"of",index,"icons",monitor.options.icons.navigation)
            guard misses == 0 else { exit(21) }
            if monitor.options.icons.navigation {
                monitor.options.icons.navigation = false
                DispatchQueue.main.asyncAfter(deadline:.now()+0.15) { self.checkTabs() }
            } else {
                monitor.options.icons.navigation = true
                checkChoiceRow(0)
            }
            return
        }
        let slot = (index+1) % areas.count
        let area = areas[slot]
        guard monitor.page == .settings, panel.isShown, let view = panel.contentViewController?.view,
              let window = view.window, let rect = monitor.areaRects[area],
              let top = monitor.tabRects[.settings], abs(rect.minY - top.maxY - 10) <= 1,
              abs(rect.minX - (14 + CGFloat(slot)*75.2)) <= 1,
              abs(rect.width - 75.2) <= 1, rect.height == 36 else { exit(22) }
        if index == 0 { print("Settings frame",rect) }
        let (u,v) = points[index / areas.count]
        let before = monitor.area
        clickTab(view,window,rect,u,v,index)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.065) {
            let hit = before != area && self.monitor.area == area
            if !hit { print("Settings miss",index,area.rawValue,u,v,self.monitor.area.rawValue) }
            self.checkSettingsTabs(index+1,misses:misses + (hit ? 0 : 1))
        }
    }

    private struct ChoiceProbe {
        let area: SettingsArea
        let title: String
        let count: Int
        let selected: (Preferences) -> Int
    }

    private let choiceRows: [ChoiceProbe] = [
        ChoiceProbe(area:.general, title:"菜单栏布局", count:2) { $0.twoRows ? 1 : 0 },
        ChoiceProbe(area:.general, title:"采样间隔", count:4) { [1,2,5,10].firstIndex(of:$0.interval) ?? -1 },
        ChoiceProbe(area:.icons, title:"图标大小", count:3) { $0.icons.size + 1 },
        ChoiceProbe(area:.icons, title:"组间距", count:3) { $0.icons.gap + 1 },
        ChoiceProbe(area:.icons, title:"图标颜色", count:3) { IconTint.allCases.firstIndex(of:$0.icons.tint) ?? -1 },
        ChoiceProbe(area:.icons, title:"快捷样式", count:3) { p in
            if !p.icons.enabled && p.names { return 0 }
            if p.icons.enabled && !p.names { return p.twoRows && p.icons.gap == -1 ? 2 : 1 }
            return -1
        },
        ChoiceProbe(area:.appearance, title:"字号", count:3) { $0.typeSize + 1 },
        ChoiceProbe(area:.appearance, title:"配色", count:4) { Ink.allCases.firstIndex(of:$0.ink) ?? -1 },
        ChoiceProbe(area:.extras, title:"菜单栏角色", count:3) { $0.runner }
    ]

    private func checkChoiceRow(_ group:Int) {
        guard group < choiceRows.count else {
            Task { await checkActions() }
            return
        }
        let test = choiceRows[group]
        monitor.area = test.area
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18) {
            let start = test.title == "快捷样式" ? 0 : (test.selected(self.monitor.options)+1) % test.count
            self.checkChoice(group, start:start, index:0)
        }
    }

    private func checkChoice(_ group:Int, start:Int, index:Int) {
        let test = choiceRows[group]
        let points: [(CGFloat,CGFloat)] = [(0.5,0.5),(0,0.5),(1,0.5),(0.5,0),(0.5,1),(0,0),(1,1),(0,1),(1,0)]
        guard let row = SettingFrames.rows[test.title], panel.isShown, monitor.page == .settings,
              monitor.area == test.area, let view = panel.contentViewController?.view, let window = view.window,
              row.height == 36, row.width >= 255, row.maxY < view.bounds.height - 42 else {
            print("Setting not visible",test.title,SettingFrames.rows[test.title] as Any)
            exit(23)
        }
        let slot = (start + index) % test.count
        let width = row.width / CGFloat(test.count)
        let rect = CGRect(x:row.minX + CGFloat(slot)*width, y:row.minY, width:width, height:row.height)
        let (u,v) = points[index / test.count]
        if test.title == "快捷样式" && slot == 0 {
            monitor.options.twoRows = false
            monitor.options.icons.gap = 0
        }
        let before = test.selected(monitor.options)
        clickTab(view,window,rect,u,v,index)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.08) {
            let after = test.selected(self.monitor.options)
            guard before != slot, after == slot else {
                print("Miss",test.title,slot,u,v,before,after,rect)
                exit(24)
            }
            if test.title == "采样间隔" && self.timer?.timeInterval != Double(self.monitor.options.interval) { exit(25) }
            if index+1 == points.count * test.count {
                print("Choice OK",test.title,index+1,rect.size)
                self.checkChoiceRow(group+1)
            } else {
                self.checkChoice(group, start:start, index:index+1)
            }
        }
    }

    // Only test our own window. Never log in, open user files or request permissions.
    private var openedMenus = 0
    @objc private func testMenuOpened(_ note:Notification) {
        guard let menu = note.object as? NSMenu else { return }
        openedMenus += 1
        print("Menu opened",menu.numberOfItems)
        menu.perform(#selector(NSMenu.cancelTrackingWithoutAnimation),with:nil,afterDelay:0.05,inModes:[.eventTracking,.default])
    }

    private func checkActions() async {
        func settle(_ ms:Int = 100) async { try? await Task.sleep(for:.milliseconds(ms)) }
        func require(_ ok:Bool,_ reason:String) {
            if !ok { print("Control failed",reason); exit(26) }
        }
        var clicks = 0
        func press(_ key:String,_ x:CGFloat = 0.5,_ y:CGFloat = 0.5,
                   slot:Int = 0, count:Int = 1) async {
            guard let view = panel.contentViewController?.view, let window = view.window,
                  let row = SettingFrames.rows[key], panel.isShown else {
                print("Missing",key); exit(27)
            }
            let w = row.width / CGFloat(count)
            let rect = CGRect(x:row.minX + CGFloat(slot)*w,y:row.minY,width:w,height:row.height)
            require(view.bounds.contains(rect) && w >= 36 && rect.height >= 36,"\(key) \(rect)")
            if rect.minY > 115 && key != "退出" {
                require(rect.maxY <= view.bounds.height - 55,"\(key) outside scroll area \(rect)")
            }
            clickTab(view,window,rect,x,y,clicks)
            clicks += 1
            await settle()
        }
        func visit(_ page:Page, _ area:SettingsArea = .general) async {
            monitor.area = area
            monitor.page = page
            await settle(200)
        }
        func scrollToEnd() async {
            func find(_ v:NSView) -> NSScrollView? {
                if let s = v as? NSScrollView, let doc = s.documentView,
                   doc.bounds.height > s.contentView.bounds.height + 5 { return s }
                for child in v.subviews {
                    if let s = find(child) { return s }
                }
                return nil
            }
            guard let view = panel.contentViewController?.view, let scroll = find(view),
                  let doc = scroll.documentView else { print("Missing scroll view"); exit(28) }
            scroll.contentView.scroll(to:NSPoint(x:0,y:doc.bounds.height-scroll.contentView.bounds.height))
            scroll.reflectScrolledClipView(scroll.contentView)
            await settle(250)
        }
        quotaSync.stop()
        let center = NotificationCenter.default
        center.addObserver(self,selector:#selector(testMenuOpened(_:)),name:NSMenu.didBeginTrackingNotification,object:nil)
        func menu(_ key:String) async {
            for point:CGFloat in [0,0.5,1] {
                let before = openedMenus
                await press(key,point,point)
                await settle(250)
                require(openedMenus > before && panel.isShown,"\(key) at \(point)")
            }
        }
        func intercepted(_ name:String) async {
            SettingFrames.intercepted = ""
            await press(name,1,0)
            require(SettingFrames.intercepted == name,name)
        }
        monitor.options.runner = 0
        monitor.options.icons = IconPreferences()
        monitor.options.twoRows = false
        monitor.mask = 0
        monitor.options.up = false; monitor.options.down = false; monitor.options.showWatts = false
        monitor.options.showCodex = false
        await visit(.home)
        require((status.button?.bounds.width ?? 0) >= 32,"menu width")
        monitor.mask = 24
        var refreshes = 0
        let refresh = monitor.refreshQuota
        monitor.refreshQuota = { refreshes += 1 }
        await settle()
        await press("刷新额度",0,0)
        require(refreshes == 1,"refresh")
        monitor.refreshQuota = refresh
        await press("额度历史",1,1)
        require(monitor.page == .history && monitor.metric == .codex && monitor.historySpan == 604800,"quota shortcut")
        for slot in [0,1,2,3] {
            await press("长时段",0,0,slot:slot,count:4)
            require(monitor.historySpan == [21600,86400,259200,604800][slot],"long range")
        }
        monitor.metric = .cpu
        await visit(.home)
        await press("设置入口",1,1)
        require(monitor.page == .settings,"gear")
        await settle()
        for x:CGFloat in [0,0.5,1,0.5] {
            let old = monitor.options.showCodex
            await press("菜单栏额度",x,x)
            require(monitor.options.showCodex != old,"full toggle row")
        }
        await intercepted("登录项")
        await intercepted("退出")
        await visit(.tasks)
        for slot in [1,0] {
            await press("排序",CGFloat(slot),0,slot:slot,count:2)
            require(monitor.sortByCPU == (slot == 0),"sort")
        }
        await visit(.history)
        for slot in [2,3,0,1] {
            await press("范围",1,1,slot:slot,count:4)
            require(monitor.historySpan == [60,300,900,3600][slot],"history")
        }
        await visit(.settings,.alerts)
        await intercepted("通知")
        await press("CPU 均温提醒",0,1)
        require(monitor.options.alarms == ["CPU 均温"],"alarm")
        await press("CPU 均温增加",1,1)
        require(monitor.options.cpuLimit == 86 && monitor.options.alarms == ["CPU 均温"],"plus")
        await press("CPU 均温减少",0,0)
        require(monitor.options.cpuLimit == 85,"minus")
        await press("CPU 均温提醒",1,0)
        require(monitor.options.alarms.isEmpty,"alarm off")
        monitor.options.cpuLimit = 110
        monitor.options.hold = 0
        await settle()
        await press("CPU 均温增加")
        await press("持续时间减少")
        require(monitor.options.cpuLimit == 110 && monitor.options.hold == 0,"disabled limits")
        await press("持续时间增加",0,0)
        require(monitor.options.hold == 5,"time step")
        await visit(.settings,.appearance)
        await press("上移CPU")
        require(monitor.options.order.first == .cpu,"disabled up")
        await press("下移CPU",0,1)
        require(monitor.options.order.first == .gpu,"down")
        await press("上移CPU",1,0)
        require(monitor.options.order.first == .cpu,"up")
        await scrollToEnd()
        await press("上移Codex",1,1)
        require(monitor.options.order.last != .codex,"scrolled sort")
        await visit(.settings,.extras)
        await intercepted("导入 PNG 帧…")
        await intercepted("选取文件…")
        await visit(.settings,.appearance)
        await press("还原外观",1,0)
        require(monitor.options.order == BarGroup.allCases,"restore order")
        await visit(.thermal)
        await press("分区传感器",0,0)
        require(monitor.heatTab == .board,"sensor tab")
        await press("电源管理芯片",1,1)
        await press("电源管理芯片",0,0)
        await press("分区散热",1,1)
        require(monitor.heatTab == .cooling,"cooling tab")
        monitor.browse = ProbeWindow(category:"T",search:"TW0P")
        await press("分区高级",0,1)
        await press("测点TW0P",1,1)
        require(monitor.browse.detail == "TW0P","details")
        await press("收藏测点")
        await press("测点常驻",0,1)
        require(monitor.options.probes?["TW0P"]?.pinned == true,"pin")
        await press("收藏测点")
        require(monitor.options.watched.isEmpty,"unfavorite")
        await press("返回测点")
        await visit(.energy)
        await press("分区每日用电",1,0)
        await press("电价增加")
        require(monitor.options.priceFen == 61,"electricity price")
        await press("电价减少")
        await press("分区实时功耗")
        require(monitor.options.priceFen == 60 && monitor.powerTab == .live,"live power")
        print("Controls OK",clicks,"including scroll")
        await visit(.settings,.general)
        await menu("账户同步菜单")
        await menu("菜单栏入口")
        await visit(.history)
        await menu("指标菜单")
        monitor.options.icons.tint = .system
        await visit(.settings,.icons)
        await press("恢复图标",0,1)
        require(monitor.options.icons == IconPreferences(),"restore icons")
        await scrollToEnd()
        await menu("自定义菜单")
        center.removeObserver(self,name:NSMenu.didBeginTrackingNotification,object:nil)
        print("Control checks OK",clicks,"menu openings",openedMenus)
        checkDismissal()
        sleeping(); wake()
        await settle(750)
        require(monitor.latest.usage.cpu == nil,"wake")
        print("Wake baseline OK")
        NSApp.terminate(nil)
    }

    private var checks = 0
    private var lastSync: Date?
    private var firstTop: CGFloat?
    private func checkDismissal() {
        guard panel.isShown, outsideClick != nil, localEvent != nil,
              let popup = panel.contentViewController?.view.window else { exit(13) }
        // Direct a synthetic right-click only to windows owned by this test.
        func click(_ window: NSWindow) {
            let event = NSEvent.mouseEvent(with:.rightMouseDown,location:NSPoint(x:5,y:5),
                modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            NSApp.sendEvent(event)
        }
        click(popup)
        guard panel.isShown else { exit(14) }
        let outside = NSWindow(contentRect:NSRect(x:10,y:10,width:10,height:10),
                               styleMask:.borderless,backing:.buffered,defer:false)
        click(outside)
        guard !panel.isShown, outsideClick == nil, localEvent == nil else { exit(15) }
        toggle()
        guard panel.isShown, outsideClick != nil, localEvent != nil,
              let reopened = panel.contentViewController?.view.window else { exit(16) }
        NSApp.sendEvent(NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],
            timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:reopened.windowNumber,
            context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53)!)
        guard !panel.isShown, outsideClick == nil, localEvent == nil else { exit(17) }
        toggle()
        applicationDidResignActive(Notification(name:NSApplication.didResignActiveNotification))
        guard !panel.isShown, outsideClick == nil, localEvent == nil else { exit(18) }
        print("Inside click, outside click, reopen, Esc, deactivation and cleanup OK")
    }
    private func check(_ sample: Sample) {
        checks += 1
        guard sample.error == nil, status.button?.image != nil,
              sample.usage.gpu != nil, sample.usage.memory != nil, sample.usage.disk != nil else { exit(1) }
        if checks == 2 {
            print("Sampling CPU", sample.usage.cpu != nil, "network", sample.download != nil)
            print("Cores",sample.usage.cores.count,"IO",sample.readRate != nil,"memory",sample.usage.detail.state)
            guard sample.usage.cores.count == 8, sample.readRate != nil, sample.usage.detail.swap != nil else { exit(5) }
            print("Energy",sample.energy)
            guard sample.energy.cpu != nil, sample.energy.gpu != nil, sample.energy.chip != nil else { exit(8) }
            let a = sensors.tasks(true)
            let b = sensors.tasks(true)
            print("Task sampling",!a.isEmpty,b.contains { $0.load != nil })
            guard !a.isEmpty, b.contains(where:{ $0.load != nil }) else { exit(7) }
            print("Quota", monitor.quota?.tooltip(at:Date(),source:monitor.snapshot.source) ?? "none")
            monitor.options.showCodex = true
            monitor.mask = MenuMetrics.all
            monitor.options.down = true; monitor.options.up = true
            toggle()
            checkPage(0)
        }
    }
    private func checkPage(_ step: Int) {
        let pages = Page.allCases + [.settings,.settings,.settings,.home,.home,.settings,.home,.home,.home,.home,.home,.home,.home,.tasks,.tasks,.memory,.history,.history,.history,.thermal,.thermal,.thermal,.thermal,.energy,.energy]
        if step == pages.count {
            monitor.powerTab = .live
            print("Sync result",monitor.snapshot.source.rawValue,monitor.snapshot.issue?.rawValue ?? "OK",monitor.snapshot.lastSuccess != nil)
            print("Manual sync advanced time",lastSync != nil && (monitor.snapshot.lastSuccess ?? .distantPast) > (lastSync ?? .distantFuture))
            monitor.options.icons.navigation = true
            DispatchQueue.main.asyncAfter(deadline:.now()+0.15) { self.checkTabs() }
            return
        }
        monitor.page = pages[step]
        if pages[step] == .settings {
            let areas: [SettingsArea] = [.general,.appearance,.alerts,.extras]
            monitor.area = step == 14 ? .icons : areas[step - Page.allCases.count + 1]
        }
        monitor.options.runner = step == 2 ? 1 : 0
        if step == 2 {
            lastSync = monitor.snapshot.lastSuccess
            monitor.refreshQuota?()
        }
        if step == 12 {
            monitor.options.showCodex = false
            monitor.mask = 0
            monitor.options.up = false; monitor.options.down = false
            if status.button?.image !== thermometer { exit(10) }
            panel.performClose(nil)
            toggle()
        }
        if step == 13 {
            monitor.mask = 48
            monitor.options.twoRows = true
            monitor.options.typeSize = 1
        }
        if step != 13 { monitor.options.twoRows = step % 2 == 0 }
        if step == 14 {
            monitor.options.showCodex = true; monitor.mask = 63
            monitor.options.up = true; monitor.options.down = true; monitor.options.showWatts = true
            monitor.options.names = false; monitor.options.typeSize = 0
        }
        if step == 15 { monitor.options.icons.tint = .category }
        if step == 16 { monitor.options.icons.picks["Codex"] = "brand" }
        if step == 17 { monitor.options.icons.picks["Codex"] = "terminal" }
        if step == 18 {
            monitor.options.icons.picks["Codex"] = "ring"
            monitor.options.icons.hidePercent = true
            monitor.options.icons.tint = .system
        }
        if step == 19 {
            monitor.mask = 24; monitor.options.up = false; monitor.options.down = false
            monitor.options.showWatts = false; monitor.options.names = true
            monitor.options.icons = IconPreferences()
        }
        if step == 20 { monitor.options.icons.enabled = false }
        if step == 21 {
            monitor.mask = 63; monitor.options.icons.enabled = true
            monitor.options.names = false; monitor.options.twoRows = true
            monitor.options.icons.gap = -1
        }
        if step == 22 { monitor.tasks = [] }
        if step == 23 {
            monitor.tasks = (1...10).map { TaskRow(id:Int32($0), name:"Test \($0)", rss:1048576, load:1) }
        }
        if step == 24 { monitor.options.icons.navigation = false }
        if step == 25 {
            monitor.options.icons.navigation = true
            monitor.showQuotaHistory()
        }
        if step == 26 { monitor.historySpan = 86400 }
        if step == 27 { monitor.metric = .cpu; monitor.historySpan = 604800 }
        if step == 28 { monitor.heatTab = .board }
        if step == 29 { monitor.heatTab = .cooling }
        if step == 30 { monitor.heatTab = .advanced; monitor.browse = ProbeWindow(category:"P") }
        if step == 31 {
            monitor.options.probes = ["TW0P":ProbeOption(name:"无线",pinned:true)]
            monitor.browse.detail = "TW0P"
        }
        if step == 32 { monitor.options.probes = nil; monitor.browse = ProbeWindow(); monitor.heatTab = .cores }
        if step == 33 { monitor.powerTab = .daily }
        DispatchQueue.main.asyncAfter(deadline:.now()+(step >= 28 ? 0.85 : 0.48)) {
            guard self.panel.isShown, let view = self.panel.contentViewController?.view,
                  let window = view.window, let screen = window.screen else { exit(2) }
            let rect = window.convertToScreen(view.convert(view.bounds, to: nil))
            if self.firstTop == nil { self.firstTop = rect.maxY }
            let expected = min(self.documentHeight,Panel.limit,floor(screen.visibleFrame.height-32))
            guard view.bounds.size == view.fittingSize, view.bounds.size == self.panel.contentSize,
                  view.bounds.height == expected, view.bounds.width == 404,
                  abs(rect.maxY - self.firstTop!) <= 1,
                  screen.visibleFrame.insetBy(dx:-1,dy:-1).contains(rect) else {
                print("Geometry mismatch",step,expected,view.bounds,view.fittingSize,self.panel.contentSize,rect)
                exit(3)
            }
            if pages[step] == .memory && view.bounds.height >= Panel.limit { exit(12) }
            if step == 28 {
                let b = self.monitor.latest.board
                print("Board",b.range("PMU"),b.range("PMU2"),b.nand as Any,b.wifi as Any,b.volts as Any)
                guard b.dies("PMU").count == 8, b.dies("PMU2").count == 8, b.watts != nil else { exit(30) }
            }
            if step == 29 {
                let c = self.monitor.latest.cooling
                print("Cooling",c.modeText,c.feedback,c.pressure)
                guard c.mode != nil, c.low != nil, c.high != nil, c.target != nil else { exit(31) }
            }
            if step == 31 && self.monitor.latest.raw["TW0P"] == nil { exit(32) }
            if step == 32 {
                let e = self.monitor.latest.energy
                print("Engines",e.ram.text,e.ane.text,e.encoder.mediaText,e.decoder.mediaText)
                guard e.ram.watts != nil, e.decoder.state != nil || e.decoder.watts != nil,
                      e.encoder.state != nil || e.encoder.watts != nil, view.bounds.height < Panel.limit else { exit(33) }
            }
            let path = CommandLine.arguments[1] + "/" + String(step)
            if let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                view.cacheDisplay(in:view.bounds,to:bitmap)
                let canvas = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:bitmap.pixelsWide,pixelsHigh:bitmap.pixelsHigh,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:canvas)
                let bounds = NSRect(x:0,y:0,width:bitmap.pixelsWide,height:bitmap.pixelsHigh)
                let dark = view.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
                NSColor(white:dark ? 0.15 : 0.95,alpha:1).setFill(); bounds.fill()
                bitmap.draw(in:bounds,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:false,hints:nil)
                NSGraphicsContext.restoreGraphicsState()
                try! canvas.representation(using:.png, properties:[:])!.write(to: URL(fileURLWithPath:path+".png"))
            }
            if let icon = self.status.button?.image, let data = icon.tiffRepresentation,
               NSBitmapImageRep(data:data) != nil {
                print(pages[step].rawValue, view.bounds.size, icon.size)
                if step == 13 && icon.size.width >= 100 { exit(11) }
                let preview = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(icon.size.width)*2,pixelsHigh:Int(icon.size.height)*2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:preview)
                (icon.isTemplate ? NSColor.white : NSColor(white:0.14,alpha:1)).setFill()
                NSRect(x:0,y:0,width:icon.size.width*2,height:icon.size.height*2).fill()
                NSGraphicsContext.current?.cgContext.scaleBy(x:2,y:2)
                icon.draw(at:.zero,from:.zero,operation:.sourceOver,fraction:1)
                NSGraphicsContext.restoreGraphicsState()
                try! preview.representation(using:.png, properties:[:])!.write(to: URL(fileURLWithPath:path+"bar.png"))
            }
            self.checkPage(step+1)
        }
    }
    #endif
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
