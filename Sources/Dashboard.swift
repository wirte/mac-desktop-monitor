import AppKit

private extension NSColor {
    convenience init(rgb: Int, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                  green: CGFloat((rgb >> 8) & 255) / 255,
                  blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }
}
private enum Ink {
    static let white = NSColor(rgb: 0xf6f8fc)
    static let secondary = NSColor(rgb: 0xb0bbc9)
    static let hairline = NSColor(white: 1, alpha: 0.11)
    static let cpu = NSColor(rgb: 0x7cbaff)
    static let ram = NSColor(rgb: 0xb6a1ff)
    static let down = NSColor(rgb: 0x59e1bf)
    static let up = NSColor(rgb: 0x83cfff)
    static let disk = NSColor(rgb: 0xffba75)
}

private enum Alignment { case leading, trailing }

final class Dashboard: NSView {
    static let full = NSSize(width: 318, height: 388)
    static let small = NSSize(width: 286, height: 210)
    var compact = false { didSet { backdrop = nil; needsDisplay = true; layoutButtons(); updateTips() } }
    var data = Reading() {
        didSet {
            if data.diskUpdated != oldValue.diskUpdated || data.link != oldValue.link {
                backdrop = nil
            }
            if window?.occlusionState.contains(.visible) != false { needsDisplay = true }
        }
    }
    private var backdrop: CGImage?
    private var scale: CGFloat { window?.backingScaleFactor ?? 2 }
    override var wantsUpdateLayer: Bool { true }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        backdrop = nil
        needsDisplay = true
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(occlusionChanged),
                name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
    }
    @objc private func occlusionChanged() {
        if window?.occlusionState.contains(.visible) == true { needsDisplay = true }
    }
    var pinned = false { didSet { configureButtons() } }
    var pinAction: (() -> Void)?
    var menuAction: ((NSEvent?) -> Void)?
    var dragFinished: (() -> Void)?
    let options = NSButton()
    private let pin = NSButton()
    private let chip = "\(Format.chip) · \(ProcessInfo.processInfo.processorCount) 核"
    private var symbols: [String:NSImage] = [:]
    private var tips: [NSView.ToolTipTag:String] = [:]
    private var right: CGFloat { bounds.width - 19 }
    private var middle: CGFloat { bounds.midX }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        for (item, selector) in [(pin, #selector(togglePin)), (options, #selector(showMenu))] {
            item.bezelStyle = .regularSquare
            item.isBordered = false
            item.setButtonType(.momentaryChange)
            item.target = self
            item.action = selector
            item.imagePosition = .imageOnly
            item.focusRingType = .none
            addSubview(item)
        }
        configureButtons()
        layoutButtons()
        updateTips()
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("Dashboard is created in code") }

    private func layoutButtons() {
        pin.frame = NSRect(x: bounds.width - 76, y: 6, width: 30, height: 32)
        options.frame = NSRect(x: bounds.width - 43, y: 6, width: 30, height: 32)
    }

    private func configureButtons() {
        let conf = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        pin.image = NSImage(systemSymbolName: pinned ? "pin.fill" : "pin", accessibilityDescription: nil)?.withSymbolConfiguration(conf)
        pin.contentTintColor = pinned ? Ink.down : Ink.secondary
        pin.toolTip = pinned ? "取消置顶，放回桌面" : "置顶，在其他窗口上方显示"
        pin.setAccessibilityLabel(pin.toolTip)
        options.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 16, weight: .bold))
        options.contentTintColor = Ink.secondary
        options.toolTip = "显示选项"
        options.setAccessibilityLabel(options.toolTip)
    }

    private func updateTips() {
        removeAllToolTips()
        tips.removeAll()
        func add(_ y: CGFloat, _ height: CGFloat, _ hint: String) {
            let rect = NSRect(x: 0, y: y, width: y == 0 ? bounds.width - 78 : bounds.width, height: height)
            let tag = addToolTip(rect, owner: self, userData: nil)
            tips[tag] = hint
        }
        add(0, 44, "按住面板拖动位置，右键打开菜单")
        add(44, compact ? 41 : 70, "CPU 总使用率 · \(chip)\n曲线显示最近 40 次采样，纵轴按负载调整")
        add(compact ? 85 : 114, compact ? 41 : 70, "已用内存 / 物理内存 · 已扣除文件缓存和可清除内存")
        add(compact ? 126 : 184, compact ? 41 : 96, "↓ 下载速度     ↑ 上传速度\n统计物理网卡，不重复计入 VPN 与本机回环流量")
        add(compact ? 167 : 280, compact ? 43 : 108, "disk")
    }

    @objc func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag,
                    point: NSPoint, userData: UnsafeMutableRawPointer?) -> String {
        let hint = tips[tag] ?? ""
        guard hint == "disk" else { return hint }
        let total = data.space.map { "系统盘总容量 " + Format.gb($0.total) } ?? "系统盘容量暂不可用"
        let stamp = DateFormatter.localizedString(from: data.diskUpdated, dateStyle: .none, timeStyle: .medium)
        return "\(total) · 每分钟更新\n内置硬盘上一个采样周期的平均读写速度\n上次更新 \(stamp)"
    }

    override func accessibilityLabel() -> String? {
        let net = data.network.map { speed -> String in
            let down = Format.speed(speed.incoming), up = Format.speed(speed.outgoing)
            return "下载 \(down.0) \(down.1)，上传 \(up.0) \(up.1)"
        } ?? data.link.rawValue
        let label = "CPU \(Format.percent(data.processor))%，内存 \(Format.ram(data.memory))，网络 \(net)，硬盘已用 \(Format.percent(data.diskFraction))%"
        return label
    }

    @objc private func togglePin() { pinAction?() }
    @objc private func showMenu() { menuAction?(nil) }
    override func rightMouseDown(with event: NSEvent) { menuAction?(event) }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { menuAction?(event); return }
        window?.performDrag(with: event)
        dragFinished?()
    }

    // All text uses the system typefaces. Tabular digits hold their positions between samples.
    @discardableResult
    private func text(_ s: String, x: CGFloat, y: CGFloat, size: CGFloat = 13,
                      weight: NSFont.Weight = .regular, color: NSColor = Ink.white,
                      digits: Bool = false, align: Alignment = .leading, maxWidth: CGFloat = 500) -> CGFloat {
        var font = digits ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) :
                           NSFont.systemFont(ofSize: size, weight: weight)
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        var measure = (s as NSString).size(withAttributes: attributes)
        if measure.width > maxWidth {
            font = NSFontManager.shared.convert(font, toSize: size * maxWidth / measure.width)
            attributes[.font] = font
            measure = (s as NSString).size(withAttributes: attributes)
        }
        let left = align == .leading ? x : x - measure.width
        (s as NSString).draw(at: NSPoint(x: (left * 2).rounded() / 2, y: (y - measure.height/2).rounded()),
                             withAttributes: attributes)
        return ceil(measure.width)
    }

    private func icon(_ name: String, x: CGFloat, y: CGFloat, color: NSColor, size: CGFloat = 16) {
        let key = name + "\(size)"
        if symbols[key] == nil {
            let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
                .applying(.init(paletteColors: [color]))
            symbols[key] = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
        }
        guard let image = symbols[key] else { return }
        let scale = min(size * 1.16 / image.size.width, size * 1.1 / image.size.height)
        let w = image.size.width * scale, h = image.size.height * scale
        image.draw(in: NSRect(x: x - w/2, y: y - h/2, width: w, height: h),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private func pill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: NSColor) {
        guard width > 0 else { return }
        let radius = min(width, height) / 2
        color.setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height),
                     xRadius: radius, yRadius: radius).fill()
    }
    private func separator(_ y: CGFloat) {
        Ink.hairline.setFill()
        NSRect(x: 19, y: y, width: right - 19, height: 0.5).fill()
    }

    private func section(_ label: String, symbol: String, y: CGFloat, color: NSColor) {
        icon(symbol, x: 28, y: y, color: color)
        text(label, x: 45, y: y, size: 14, weight: .semibold)
    }

    private func percent(_ fraction: Double?, at y: CGFloat, size: CGFloat) {
        let symbolWidth = text("%", x: right, y: y + size * 0.10, size: size * 0.63,
                               weight: .medium, color: Ink.secondary, align: .trailing)
        text(Format.percent(fraction), x: right - symbolWidth - 2, y: y, size: size,
             weight: .semibold, digits: true, align: .trailing)
    }

    private func spark(_ values: [Double], rect: NSRect, color: NSColor, minPeak: Double) {
        let peak = max(minPeak, values.max() ?? 0)
        let base = rect.maxY
        color.withAlphaComponent(0.16).setFill()
        NSRect(x: rect.minX, y: base, width: rect.width, height: 0.5).fill()
        guard !values.isEmpty else { return }
        let spacing = rect.width / 39
        let start = rect.maxX - CGFloat(values.count - 1) * spacing
        let trace = NSBezierPath()
        var previous = NSPoint.zero
        for (index, value) in values.enumerated() {
            let p = NSPoint(x: start + CGFloat(index) * spacing, y: base - rect.height * value / peak)
            if index == 0 { trace.move(to: p) }
            else {
                let mid = (previous.x + p.x) / 2
                trace.curve(to: p, controlPoint1: NSPoint(x: mid, y: previous.y),
                            controlPoint2: NSPoint(x: mid, y: p.y))
            }
            previous = p
        }
        if values.count > 1 {
            let fill = trace.copy() as! NSBezierPath
            fill.line(to: NSPoint(x: rect.maxX, y: base))
            fill.line(to: NSPoint(x: start, y: base))
            fill.close()
            NSGraphicsContext.saveGraphicsState()
            fill.addClip()
            NSGradient(starting: color.withAlphaComponent(0.32), ending: color.withAlphaComponent(0.015))?
                .draw(from: NSPoint(x: start, y: rect.minY), to: NSPoint(x: start, y: base), options: [])
            NSGraphicsContext.restoreGraphicsState()
            trace.lineWidth = 1.5
            trace.lineCapStyle = .round
            trace.lineJoinStyle = .round
            color.setStroke()
            trace.stroke()
        }
        pill(previous.x - 2, previous.y - 2, 4, 4, color)
    }

    private func meter(fraction: Double?, x: CGFloat, y: CGFloat, width: CGFloat, color: NSColor) {
        let segments = 22
        let unit = width / CGFloat(segments)
        let lit = Int(((fraction ?? 0) * Double(segments)).rounded())
        for i in 0..<segments {
            pill(x + CGFloat(i) * unit, y - 10, unit - 1.65, 20,
                 i < lit ? color : color.withAlphaComponent(0.19))
        }
    }

    private func speed(_ value: Double?, x: CGFloat, y: CGFloat, size: CGFloat = 18) {
        let (number, unit) = Format.speed(value)
        let w = text(number, x: x + 18, y: y, size: size, weight: .semibold, digits: true)
        text(unit, x: x + 22 + w, y: y + 1.5, size: size < 16 ? 10 : 11.5, weight: .medium, color: Ink.secondary)
    }

    private func drawFullBackground() {
        let s = data
        section("CPU", symbol: "cpu", y: 67, color: Ink.cpu)
        text(chip, x: 19, y: 92, size: 12, color: Ink.secondary, maxWidth: 103)
        separator(114)

        section("内存", symbol: "memorychip", y: 137, color: Ink.ram)
        separator(184)

        section("网络", symbol: "network", y: 206, color: Ink.down)
        let w = text(s.link.rawValue, x: right, y: 206, size: 12, weight: .medium,
                     color: Ink.secondary, align: .trailing)
        if s.link == .wifi { icon("wifi", x: right - w - 13, y: 206, color: Ink.secondary, size: 12) }
        icon("arrow.down", x: 25, y: 233, color: Ink.down, size: 14.76)
        icon("arrow.up", x: middle + 20, y: 233, color: Ink.up, size: 14.76)
        separator(280)

        section("硬盘", symbol: "internaldrive", y: 303, color: Ink.disk)
        percent(s.diskFraction, at: 303, size: 17)
        pill(19, 322, right - 19, 5, NSColor(white: 1, alpha: 0.13))
        if let f = s.diskFraction, let space = s.space {
            pill(19, 322, (right - 19) * f, 5, Ink.disk)
            text("已用 " + Format.gb(space.total - space.available), x: 19, y: 343, size: 12, color: Ink.secondary, digits: true)
            text("可用 " + Format.gb(space.available), x: right, y: 343, size: 12, color: Ink.secondary, digits: true, align: .trailing)
        } else {
            text("容量暂不可用", x: 19, y: 343, size: 12, color: Ink.secondary)
        }
        if let io = s.diskRate {
            let read = Format.speed(io.incoming), write = Format.speed(io.outgoing)
            text("近 1 分钟", x: 19, y: 365, size: 11, color: Ink.secondary)
            text("读  \(read.0) \(read.1)", x: 95, y: 365, size: 11.5, weight: .medium, digits: true)
            text("写  \(write.0) \(write.1)", x: right, y: 365, size: 11.5, weight: .medium, digits: true, align: .trailing)
        } else {
            text(s.diskPending ? "每分钟更新 · 正在统计读写速度" : "每分钟更新 · 读写速度暂不可用",
                 x: 19, y: 365, size: 11, color: Ink.secondary)
        }
    }

    private func drawFullValues() {
        let s = data
        spark(s.cpuHistory, rect: NSRect(x: 129, y: 63, width: 82, height: 31), color: Ink.cpu, minPeak: 0.30)
        percent(s.processor, at: 79, size: 23)
        text(Format.ram(s.memory), x: 19, y: 162, size: 12, color: Ink.secondary, digits: true)
        meter(fraction: s.memoryFraction, x: 129, y: 149, width: 85, color: Ink.ram)
        percent(s.memoryFraction, at: 149, size: 23)
        speed(s.network?.incoming, x: 19, y: 233)
        speed(s.network?.outgoing, x: middle + 14, y: 233)
        spark(s.downloadHistory, rect: NSRect(x: 20, y: 250, width: 122, height: 15), color: Ink.down, minPeak: 1500)
        spark(s.uploadHistory, rect: NSRect(x: middle + 15, y: 250, width: 122, height: 15), color: Ink.up, minPeak: 1500)
    }


    private func drawCompactBackground() {
        section("CPU", symbol: "cpu", y: 65, color: Ink.cpu)
        section("内存", symbol: "memorychip", y: 106, color: Ink.ram)
        section("网络", symbol: "network", y: 147, color: Ink.down)
        if data.link == .offline {
            text(data.link.rawValue, x: right, y: 147, color: Ink.secondary, align: .trailing)
        } else {
            icon("arrow.down", x: 91, y: 147, color: Ink.down, size: 10.66)
            icon("arrow.up", x: 187, y: 147, color: Ink.up, size: 10.66)
        }
        section("硬盘", symbol: "internaldrive", y: 187, color: Ink.disk)
        if let space = data.space {
            text("余 " + Format.gb(space.available), x: 96, y: 187, size: 12, color: Ink.secondary, digits: true)
        }
        percent(data.diskFraction, at: 187, size: 17)
    }
    private func drawCompactValues() {
        spark(data.cpuHistory, rect: NSRect(x: 96, y: 54, width: 91, height: 20), color: Ink.cpu, minPeak: 0.30)
        percent(data.processor, at: 65, size: 17)
        meter(fraction: data.memoryFraction, x: 96, y: 106, width: 93, color: Ink.ram)
        percent(data.memoryFraction, at: 106, size: 17)
        if data.link != .offline {
            speed(data.network?.incoming, x: 85, y: 147, size: 13)
            speed(data.network?.outgoing, x: 181, y: 147, size: 13)
        }
    }

    private func drawBackground() {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 21, yRadius: 21)
        NSGraphicsContext.saveGraphicsState()
        box.addClip()
        NSGradient(starting: NSColor(rgb: 0x222e3d, alpha: 0.975), ending: NSColor(rgb: 0x111620, alpha: 0.975))?
            .draw(from: NSPoint(x: 0, y: 0), to: NSPoint(x: bounds.maxX, y: bounds.maxY), options: [])
        NSGraphicsContext.restoreGraphicsState()
        NSColor(white: 1, alpha: 0.19).setStroke()
        box.lineWidth = 0.8
        box.stroke()
        pill(17, 15, 14, 14, Ink.down.withAlphaComponent(0.14))
        pill(20.5, 18.5, 7, 7, Ink.down)
        text("桌面监控", x: 38, y: 22, size: 14, weight: .semibold)
        separator(44)
        compact ? drawCompactBackground() : drawFullBackground()
    }

    // Rasterize static art once per layout, display change or slow disk sample.
    // Reusing the backdrop avoids resubmitting the gradient and symbols to Metal every second.
    private func bitmap(base: CGImage? = nil, draw: () -> Void) -> CGImage? {
        let width = Int(bounds.width * scale), height = Int(bounds.height * scale)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
              else { return nil }
        if let base {
            context.draw(base, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    override func updateLayer() {
        if backdrop?.width != Int(bounds.width * scale) || backdrop?.height != Int(bounds.height * scale) {
            backdrop = bitmap(draw: drawBackground)
        }
        let frame = bitmap(base: backdrop) {
            compact ? drawCompactValues() : drawFullValues()
        }
        layer?.contentsScale = scale
        layer?.contents = frame
    }
}
