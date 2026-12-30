import AppKit
import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let monitor = Monitor()
    let sensors = Sensors()
    private let queue = DispatchQueue(label: "local.thermobar.sample", qos: .utility)
    var status: NSStatusItem!
    var panel: NSPopover!
    var outsideClick: Any?
    var localEvent: Any?
    var documentHeight = Panel.limit
    let thermometer = NSImage(systemSymbolName: "thermometer.medium", accessibilityDescription: "ThermoBar")
    var timer: Timer?
    private var demand:Task<Void,Never>?
    private var generation = 0
    private var busy = false
    private var watch = Watch()
    private var probeWatch = ProbeWatch()
    let runner = Runner()
    private var historyImport: Task<Void,Never>?
    lazy var quotaSync = QuotaSync(monitor)

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE,SIG_IGN)
        #if CHECK
        monitor.options.language = .zh
        monitor.options.readCodex = true
        monitor.options.syncMinutes = 0
        #endif
        Display.configure(monitor.options)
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

    @objc func toggle() {
        guard let button = status.button else { return }
        if panel.isShown { panel.performClose(nil) }
        else {
            quotaSync.opened()
            fitPanel()
            panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            panel.contentViewController?.view.window?.makeKey()
        }
    }

    @objc func sleeping() {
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
    @objc func wake() {
        if timer != nil { sleeping() }
        quotaSync.refresh()
        start()
    }
    func start() {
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
        let temperatures = sample.error ?? ("CPU " + Sample.temp(sample.cpuMean) + "   GPU " + Sample.temp(sample.gpuMean))
        button.toolTip = temperatures + "\n" + sample.usage.summary + "\n↓ " + Rates.format(sample.download) + "   ↑ " + Rates.format(sample.upload)
        if monitor.options.showCodex, let quota = monitor.quota {
            button.toolTip = (button.toolTip ?? "") + "\n" + quota.tooltip(at:Date(),source:monitor.snapshot.source)
        }
        button.setAccessibilityValue(button.toolTip ?? "ThermoBar")
    }

    func alerts(_ sample: Sample) {
        let p = monitor.options
        let probe = probeWatch.evaluate(sample,p)
        let fired = watch.evaluate(sample,p).map { L($0.rawValue) } + probe.fired
        let active = Alarm.allCases.filter { rule in
            guard let start = watch.since[rule] else { return false }
            return sample.time.timeIntervalSince(start) >= Double(p.hold)
        }
        let names = active.map { L($0.rawValue) } + probe.active
        monitor.alert = names.isEmpty ? "" : L("超限 · ") + names.joined(separator:"、")
        #if !CHECK
        if p.notify && !fired.isEmpty {
            let content = UNMutableNotificationContent()
            content.title = "ThermoBar"
            content.body = fired.joined(separator:"、") + L(" 已达到提醒条件")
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
            #if CHECK
            var safe = sensors.sample(source:source,board:board,probes:probes,media:media)
            safe.link.ip = "—"
            let sample = safe
            let rows = sensors.tasks(list).map { TaskRow(id:$0.id,name:"Demo",rss:$0.rss,load:$0.load) }
            #else
            let sample = sensors.sample(source:source,board:board,probes:probes,media:media)
            let rows = sensors.tasks(list)
            #endif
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
    var openedMenus = 0
    var checks = 0
    var lastSync: Date?
    var firstTop: CGFloat?
    #endif
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
