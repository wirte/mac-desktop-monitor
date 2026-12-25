import AppKit
import ServiceManagement

final class MonitorPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override var acceptsFirstResponder: Bool { false }
}

final class DesktopMonitor: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let defaults = UserDefaults.standard
    private var panel: MonitorPanel!
    private var dashboard: Dashboard!
    private var surface: PanelSurface!
    private var tray: NSStatusItem!
    private let monitor = Monitor()
    private let power = BatteryMonitor()
    private var preview: DispatchWorkItem?
    private var sleeping = false
    private var showing = true
    private var pinned: Bool {
        get { defaults.bool(forKey: "Pinned") }
        set { defaults.set(newValue, forKey: "Pinned") }
    }
    private var compact: Bool {
        get { defaults.bool(forKey: "Compact") }
        set { defaults.set(newValue, forKey: "Compact") }
    }
    private var seconds: Int {
        get {
            let n = defaults.integer(forKey: "Seconds")
            return [1, 2, 5].contains(n) ? n : 1
        }
        set { defaults.set(newValue, forKey: "Seconds") }
    }
    private var size: NSSize {
        Dashboard.size(compact: compact, hasBattery: dashboard?.battery != nil)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let rect = NSRect(origin: .zero, size: size)
        panel = MonitorPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovable = true
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isExcludedFromWindowsMenu = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        dashboard = Dashboard(frame: rect)
        let style = PanelStyle(rawValue: defaults.integer(forKey: "PanelStyle")) ?? .frosted
        surface = PanelSurface(dashboard: dashboard, style: style)
        panel.contentView = surface
        dashboard.compact = compact
        dashboard.pinned = pinned
        dashboard.motionEnabled = !defaults.bool(forKey: "DisableMotion")
        dashboard.pinAction = { [weak self] in self?.togglePin() }
        dashboard.menuAction = { [weak self] event in self?.showMenu(event) }
        dashboard.dragFinished = { [weak self] in self?.finishMove() }
        restoreFrame()
        tray = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let symbol = NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "桌面监控")
        symbol?.isTemplate = true
        tray.button?.image = symbol
        tray.button?.toolTip = "桌面监控"
        let menu = NSMenu()
        menu.delegate = self
        tray.menu = menu

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            center.addObserver(self, selector: #selector(sleep), name: name, object: nil)
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            center.addObserver(self, selector: #selector(wake), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                    name: NSApplication.didChangeScreenParametersNotification, object: nil)
        present(peek: !defaults.bool(forKey: "Opened"))
        defaults.set(true, forKey: "Opened")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if panel != nil {
            if !showing { present(peek: true) } else { bringForward() }
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopMonitoring()
        preview?.cancel()
        if panel != nil { savePosition() }
    }

    private func stopMonitoring() {
        dashboard?.paused = true
        power.stop()
        monitor.stop()
    }

    private func refresh() {
        guard showing, !sleeping else { stopMonitoring(); return }
        dashboard.paused = false
        power.start { [weak self] battery in
            guard let self, self.dashboard.battery != battery else { return }
            let visibilityChanged = (self.dashboard.battery == nil) != (battery == nil)
            let point = NSPoint(x: self.panel.frame.minX, y: self.panel.frame.maxY)
            self.dashboard.battery = battery
            if visibilityChanged { self.place(topLeft: point) }
        }
        monitor.start(interval: seconds) { [weak self] reading in
            guard let self, self.showing, !self.sleeping else { return }
            self.dashboard.data = reading
        }
    }
    @objc private func sleep() { sleeping = true; stopMonitoring() }
    @objc private func wake() {
        guard sleeping else { return }
        sleeping = false
        refresh()
    }
    @objc private func screensChanged() { restoreFrame() }

    private func initialPosition() -> NSPoint {
        let screen = (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        return NSPoint(x: screen.minX + 22, y: screen.maxY - 22)
    }
    private func restoreFrame() {
        var point = initialPosition()
        if let stored = defaults.string(forKey: "TopLeft") {
            let saved = NSPointFromString(stored)
            if NSScreen.screens.contains(where: { $0.frame.contains(NSPoint(x: saved.x + 20, y: saved.y - 20)) }) {
                point = saved
            }
        }
        place(topLeft: point)
    }
    private func place(topLeft: NSPoint) {
        var frame = NSRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height)
        let hit = NSScreen.screens.max { a, b in
            let l = a.frame.intersection(frame), r = b.frame.intersection(frame)
            return l.width * l.height < r.width * r.height
        }
        if let visible = hit?.visibleFrame {
            frame.origin.x = max(visible.minX, min(frame.minX, visible.maxX - frame.width))
            frame.origin.y = max(visible.minY, min(frame.minY, visible.maxY - frame.height))
        }
        panel.setFrame(frame, display: true)
    }
    private func savePosition() {
        let p = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        defaults.set(NSStringFromPoint(p), forKey: "TopLeft")
    }
    private func finishMove() {
        place(topLeft: NSPoint(x: panel.frame.minX, y: panel.frame.maxY))
        savePosition()
    }
    private func applyLevel() {
        preview?.cancel()
        preview = nil
        panel.level = pinned ? .floating : NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
        dashboard.pinned = pinned
        if showing { panel.orderFrontRegardless() }
    }
    private func present(peek: Bool) {
        showing = true
        refresh()
        if peek { bringForward() } else { applyLevel() }
    }
    private func bringForward() {
        applyLevel()
        guard !pinned else { return }
        panel.level = .floating
        panel.orderFrontRegardless()
        let reset = DispatchWorkItem { [weak self] in self?.applyLevel() }
        preview = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: reset)
    }
    @objc private func togglePin() {
        pinned.toggle()
        applyLevel()
    }
    @objc private func toggleCompact() {
        let point = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        compact.toggle()
        place(topLeft: point)
        dashboard.compact = compact
        savePosition()
        if !showing { present(peek: true) }
    }
    @objc private func togglePanel() {
        if showing {
            showing = false
            stopMonitoring()
            preview?.cancel()
            panel.orderOut(nil)
        } else {
            present(peek: true)
        }
    }
    @objc private func reveal() {
        if showing { bringForward() } else { present(peek: true) }
    }
    @objc private func resetPosition() {
        place(topLeft: initialPosition())
        savePosition()
        reveal()
    }
    @objc private func toggleMotion() {
        dashboard.motionEnabled.toggle()
        defaults.set(!dashboard.motionEnabled, forKey: "DisableMotion")
    }
    @objc private func setStyle(_ sender: NSMenuItem) {
        guard let choice = PanelStyle(rawValue: sender.tag) else { return }
        surface.style = choice
        defaults.set(choice.rawValue, forKey: "PanelStyle")
    }
    @objc private func setInterval(_ sender: NSMenuItem) {
        guard seconds != sender.tag else { return }
        seconds = sender.tag
        refresh()
    }
    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval:
                SMAppService.openSystemSettingsLoginItems()
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法更改登录项"
            alert.informativeText = "可以在“系统设置 → 通用 → 登录项与扩展”中手动调整。\n\n" + error.localizedDescription
            alert.addButton(withTitle: "好")
            alert.addButton(withTitle: "打开系统设置")
            if alert.runModal() == .alertSecondButtonReturn { SMAppService.openSystemSettingsLoginItems() }
        }
    }
    @objc private func openActivityMonitor() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil)
        }
    }
    @objc private func quitApp() { NSApp.terminate(nil) }

    private func showMenu(_ event: NSEvent?) {
        let menu = NSMenu()
        menuNeedsUpdate(menu)
        if let event { NSMenu.popUpContextMenu(menu, with: event, for: dashboard) }
        else {
            menu.popUp(positioning: nil,
                       at: NSPoint(x: dashboard.bounds.width - 42, y: 40), in: dashboard)
        }
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, check: Bool = false, to parent: NSMenu? = nil,
                 key: String = "", tag: Int = 0) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            item.state = check ? .on : .off
            item.tag = tag
            (parent ?? menu).addItem(item)
        }
        if menu === tray.menu && showing && !pinned { add("临时置顶 8 秒", #selector(reveal)) }
        add(showing ? "隐藏面板并暂停" : "显示监控面板", #selector(togglePanel))
        add("保持置顶", #selector(togglePin), check: pinned)
        add("精简模式", #selector(toggleCompact), check: compact)
        let styles = NSMenu()
        for style in PanelStyle.allCases {
            add(style.title, #selector(setStyle(_:)), check: surface.style == style,
                to: styles, tag: style.rawValue)
        }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ||
            NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
            styles.addItem(.separator())
            styles.addItem(withTitle: "系统辅助功能已关闭透明效果", action: nil, keyEquivalent: "")
        }
        styles.addItem(.separator())
        add("界面动效", #selector(toggleMotion), check: dashboard.motionEnabled, to: styles)
        let styleItem = NSMenuItem(title: "面板外观", action: nil, keyEquivalent: "")
        styleItem.submenu = styles
        menu.addItem(styleItem)
        add("移回左上角", #selector(resetPosition))
        menu.addItem(.separator())
        let rates = NSMenu()
        for n in [1, 2, 5] {
            add("每 \(n) 秒", #selector(setInterval(_:)), check: seconds == n, to: rates, tag: n)
        }
        rates.addItem(.separator())
        rates.addItem(withTitle: "硬盘固定每分钟更新", action: nil, keyEquivalent: "")
        let rateItem = NSMenuItem(title: "刷新间隔", action: nil, keyEquivalent: "")
        rateItem.submenu = rates
        menu.addItem(rateItem)
        let login = SMAppService.mainApp.status
        add(login == .requiresApproval ? "登录时启动（待批准）" : "登录时启动", #selector(toggleLogin), check: login == .enabled)
        menu.addItem(.separator())
        add("打开活动监视器", #selector(openActivityMonitor))
        add("退出桌面监控", #selector(quitApp), key: "q")
    }
}
