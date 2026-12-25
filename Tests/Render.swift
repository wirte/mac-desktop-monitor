import AppKit

@main
struct Render {
    private static func checkActivity() {
        let parent = CALayer()
        parent.isGeometryFlipped = true
        let accents = ActivityAccents(parent: parent)
        let fill = CGRect(x: 159, y: 404.5, width: 40, height: 5)
        func layout(charging: Bool, arrows: Bool = true) {
            accents.layout(compact: false, scale: 2, showArrows: arrows, down: .cyan, up: .magenta,
                           batteryFill: fill, charging: charging)
        }
        func layer(_ name: String) -> CALayer {
            parent.sublayers!.first { $0.name == name }!
        }
        let down = layer("download") as! CAShapeLayer
        let up = layer("upload") as! CAShapeLayer
        let sheen = layer("charging").sublayers!.first!
        let halo = layer("statusHalo")
        layout(charging: true)
        precondition(down.strokeColor != up.strokeColor)
        // In the flipped dashboard, increasing y points down for both path and motion.
        func shaftDelta(_ arrow: CAShapeLayer) -> CGFloat {
            var points = [CGFloat]()
            arrow.path!.applyWithBlock { points.append($0.pointee.points[0].y) }
            return points[1] - points[0]
        }
        precondition(shaftDelta(down) > 0 && shaftDelta(up) < 0)
        precondition(sheen.animationKeys() == nil && halo.animationKeys() == nil)
        accents.setEnabled(true)
        precondition(sheen.animation(forKey: "activity") != nil && halo.animation(forKey: "activity") != nil)
        accents.showTraffic(Rates(incoming: 5000, outgoing: 0))
        precondition(up.animation(forKey: "activity") == nil)
        accents.showTraffic(Rates(incoming: 0, outgoing: 16000))
        func displacement(_ arrow: CAShapeLayer) -> Double {
            let bounce = arrow.animation(forKey: "activity") as! CAKeyframeAnimation
            return (bounce.values![1] as! NSNumber).doubleValue
        }
        precondition(displacement(down) > 0 && displacement(up) < 0)
        layout(charging: false, arrows: false)
        precondition(sheen.animation(forKey: "activity") == nil && down.isHidden && up.isHidden)
        accents.setEnabled(false)
        layout(charging: true)
        accents.showTraffic(Rates(incoming: 5000, outgoing: 4000))
        precondition([halo, down, up, sheen].allSatisfy { $0.animation(forKey: "activity") == nil })
        print("PASS traffic direction, independent activity, charging sweep and reduced motion")
    }

    static func main() {
        _ = NSApplication.shared
        checkActivity()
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
