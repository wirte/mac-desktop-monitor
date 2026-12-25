import AppKit

enum PanelStyle: Int, CaseIterable {
    case frosted, clear, classic

    var title: String {
        switch self {
        case .frosted: return "磨砂玻璃"
        case .clear: return "轻透玻璃"
        case .classic: return "经典深色"
        }
    }
}

/// Keep the effect behind the bitmap layer so updates never change text opacity
/// or recreate the system's live background blur.
final class PanelSurface: NSView {
    static let cornerRadius: CGFloat = 21
    let dashboard: Dashboard
    private var material: NSView?
    var style: PanelStyle {
        didSet {
            if style != oldValue { updateMaterial() }
        }
    }

    init(dashboard: Dashboard, style: PanelStyle) {
        self.dashboard = dashboard
        self.style = style
        super.init(frame: dashboard.frame)
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        dashboard.autoresizingMask = [.width, .height]
        addSubview(dashboard)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(updateMaterial),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        updateMaterial()
    }

    required init?(coder: NSCoder) { fatalError("PanelSurface is created in code") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.hasShadow = dashboard.style == .classic
    }

    @objc private func updateMaterial() {
        let workspace = NSWorkspace.shared
        let opaque = workspace.accessibilityDisplayShouldReduceTransparency ||
                     workspace.accessibilityDisplayShouldIncreaseContrast
        let effective: PanelStyle = opaque ? .classic : style
        material?.removeFromSuperview()
        material = nil
        dashboard.style = effective
        window?.hasShadow = effective == .classic
        guard effective != .classic else { return }

        let background: NSView
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: bounds)
            glass.cornerRadius = Self.cornerRadius
            glass.style = effective == .clear ? .clear : .regular
            let content = NSView(frame: bounds)
            content.autoresizingMask = [.width, .height]
            glass.contentView = content
            background = glass
        } else {
            background = visualEffect(effective)
        }
        #else
        background = visualEffect(effective)
        #endif
        background.autoresizingMask = [.width, .height]
        addSubview(background, positioned: .below, relativeTo: dashboard)
        material = background
    }

    private func visualEffect(_ style: PanelStyle) -> NSView {
        let effect = NSVisualEffectView(frame: bounds)
        effect.blendingMode = .behindWindow
        effect.material = style == .clear ? .hudWindow : .fullScreenUI
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = Self.cornerRadius
        effect.layer?.masksToBounds = true
        return effect
    }
}
