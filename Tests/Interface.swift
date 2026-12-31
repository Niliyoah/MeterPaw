import AppKit
import SwiftUI

extension AppDelegate {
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

    private var choiceRows: [ChoiceProbe] { [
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
    ] }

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
    @objc private func testMenuOpened(_ note:Notification) {
        guard let menu = note.object as? NSMenu else { return }
        openedMenus += 1
        print("Menu opened",menu.numberOfItems)
        menu.perform(#selector(NSMenu.cancelTrackingWithoutAnimation),with:nil,afterDelay:0.05,inModes:[.eventTracking,.default])
    }

    func checkActions() async {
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
        await press("温标",1,1,slot:1,count:2)
        require(monitor.options.fahrenheit && Display.unit == "°F","Fahrenheit selection")
        await press("温标",0,0,slot:0,count:2)
        require(!monitor.options.fahrenheit,"Celsius selection")
        await press("语言",1,1,slot:2,count:3)
        await settle(200)
        require(Display.english,"English selection")
        await press("Language",0,0,slot:1,count:3)
        await settle(200)
        require(!Display.english,"Chinese selection")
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
        await press("币种",0,0,slot:1,count:4)
        require(monitor.options.currency == .USD,"USD selection")
        await press("币种",0,0,slot:0,count:4)
        require(monitor.options.currency == .CNY,"CNY selection")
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
        monitor.options.readCodex = true
        monitor.options.syncMinutes = 5
        require(monitor.options.syncMinutes == 5,"explicit sync choice")
        require(monitor.clearHistory?() == true && !monitor.options.readCodex && monitor.samples.isEmpty,"test history reset")
        let emptied = await monitor.trends.read(now:Date(),quota:true)
        require(emptied.rows.isEmpty,"in-memory quota reset")
        require(!monitor.options.showCodex && monitor.options.syncMinutes == 0,"reset clears account sync")
        monitor.options.readCodex = true
        require(monitor.options.syncMinutes == 0,"restart in local mode")
        monitor.options.readCodex = false
        print("Test-only history reset and local re-enable OK")
        sleeping(); wake()
        await settle(750)
        require(monitor.latest.usage.cpu == nil,"wake")
        print("Wake baseline OK")
        NSApp.terminate(nil)
    }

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
    func check(_ sample: Sample) {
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
        let pages = Page.allCases + [.settings,.settings,.settings,.home,.home,.settings,.home,.home,.home,.home,.home,.home,.home,.tasks,.tasks,.memory,.history,.history,.history,.thermal,.thermal,.thermal,.thermal,.energy,.energy,.home,.thermal,.thermal,.energy,.energy,.settings,.settings,.settings,.history,.home,.thermal,.settings]
        if step == pages.count {
            monitor.options.language = .zh
            monitor.options.fahrenheit = false
            monitor.options.currency = .CNY
            monitor.options.readCodex = true
            monitor.heatTab = .cores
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
            switch step {
            case 14: monitor.area = .icons
            case 39,45: monitor.area = .general
            case 40: monitor.area = .appearance
            case 41: monitor.area = .extras
            default: monitor.area = areas[step - Page.allCases.count + 1]
            }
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
            guard status.button?.image === pawIcon, pawIcon.isTemplate,
                  pawIcon.size == NSSize(width: 18, height: 18) else { exit(10) }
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
        if step == 34 {
            monitor.options.language = .en
            monitor.options.fahrenheit = true
            monitor.options.currency = .USD
            monitor.options.names = true; monitor.options.showCodex = true
            monitor.mask = 48
        }
        if step == 35 { monitor.heatTab = .board }
        if step == 36 { monitor.heatTab = .cooling }
        if step == 37 { monitor.powerTab = .live }
        if step == 38 { monitor.powerTab = .daily }
        if step == 42 { monitor.showQuotaHistory() }
        if step == 43 { monitor.options.readCodex = false }
        if step == 44 { monitor.heatTab = .cores }
        if step == 45 { monitor.options.language = .zh }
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
            if (34...44).contains(step) && (!Display.english || Display.unit != "°F") { exit(34) }
            if step == 43 && self.monitor.quota != nil { exit(35) }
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
}
