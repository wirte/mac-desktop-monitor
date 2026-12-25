import AppKit

@main
struct Render {
    static func main() {
        _ = NSApplication.shared
        let sampler = Sampler()
        let start = ProcessInfo.processInfo.systemUptime
        var reading = sampler.sample()
        for _ in 1...40 {
            Thread.sleep(forTimeInterval: 0.25)
            reading = sampler.sample()
        }
        func render(_ name: String, _ compact: Bool, _ state: Reading) throws {
            let battery = BatteryReading.current()
            let size = Dashboard.size(compact: compact, hasBattery: battery != nil)
            let window = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.backgroundColor = .clear
            window.isOpaque = false
            let view = Dashboard(frame: NSRect(origin: .zero, size: size))
            let surface = PanelSurface(dashboard: view, style: .frosted)
            window.contentView = surface
            view.battery = battery
            view.data = state
            view.compact = compact
            view.pinned = compact
            view.updateLayer()
            let direct = NSBitmapImageRep(cgImage: view.layer!.contents as! CGImage)
            try direct.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/\(name)-layer.png"))
            let solid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ||
                NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            let pixel = direct.colorAt(x: direct.pixelsWide / 2, y: 13)!
            precondition(solid ? pixel.alphaComponent > 0.98 : pixel.alphaComponent < 0.35)
            window.display()
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/\(name).png"))
        }
        // Both layers should resize together when the battery is detected or the layout changes.
        let size = Dashboard.size(compact: false, hasBattery: false)
        let rect = NSRect(origin: .zero, size: size)
        let window = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        let dashboard = Dashboard(frame: rect)
        let surface = PanelSurface(dashboard: dashboard, style: .classic)
        window.contentView = surface
        for style in PanelStyle.allCases {
            surface.style = style
            for compact in [false, true] {
                for hasBattery in [false, true] {
                    let target = Dashboard.size(compact: compact, hasBattery: hasBattery)
                    window.setContentSize(target)
                    dashboard.compact = compact
                    window.contentView?.layoutSubtreeIfNeeded()
                    precondition(dashboard.frame.size == target && surface.frame.size == target)
                    precondition(surface.subviews.allSatisfy { $0.frame.size == target })
                    precondition(dashboard.options.frame.maxX < target.width)
                    precondition(surface.hitTest(NSPoint(x: 72, y: 22)) === dashboard)
                }
            }
        }
        print("PASS glass, clear and classic layout switching, battery row size, drag target")
        try! render("first", false, reading)
        var test = reading
        test.diskRate = Rates(incoming: 2500400, outgoing: 222201)
        try! render("full", false, test)
        test.processor = 0.998
        test.network = Rates(incoming: 99999, outgoing: 99999999)
        try! render("small", true, test)
        print("Render", ProcessInfo.processInfo.systemUptime - start)
    }
}
