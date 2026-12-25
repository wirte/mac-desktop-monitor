import AppKit

let app = NSApplication.shared
let delegate = DesktopMonitor()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
