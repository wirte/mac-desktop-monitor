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
            let size = compact ? Dashboard.small : Dashboard.full
            let window = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.backgroundColor = .clear
            window.isOpaque = false
            let view = Dashboard(frame: NSRect(origin: .zero, size: size))
            window.contentView = view
            view.data = state
            view.compact = compact
            view.pinned = compact
            view.updateLayer()
            let direct = NSBitmapImageRep(cgImage: view.layer!.contents as! CGImage)
            try direct.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/\(name)-layer.png"))
            window.display()
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/\(name).png"))
        }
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
