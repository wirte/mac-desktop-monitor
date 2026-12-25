import AppKit
import QuartzCore

/// A few small composited layers keep motion independent of metric collection
/// and the dashboard bitmap. No display link or extra sampling timer is needed.
final class ActivityAccents {
    private let halo = CALayer()
    private let download = CAShapeLayer()
    private let upload = CAShapeLayer()
    private let chargeClip = CALayer()
    private let highlight = CAGradientLayer()
    private var charging = false
    private var compact = false
    private(set) var enabled = false

    init(parent: CALayer) {
        halo.name = "statusHalo"
        halo.frame = CGRect(x: 17, y: 15, width: 14, height: 14)
        halo.cornerRadius = 7
        halo.opacity = 0.16
        download.name = "download"
        upload.name = "upload"
        for arrow in [download, upload] {
            arrow.lineCap = .round
            arrow.lineJoin = .round
            arrow.fillColor = nil
        }
        chargeClip.name = "charging"
        chargeClip.masksToBounds = true
        chargeClip.cornerRadius = 2.5
        highlight.startPoint = CGPoint(x: 0, y: 0.5)
        highlight.endPoint = CGPoint(x: 1, y: 0.5)
        highlight.colors = [0, 0.26, 0.87, 0.26, 0].map { NSColor(white: 1, alpha: $0).cgColor }
        chargeClip.addSublayer(highlight)
        for item in [halo, download, upload, chargeClip] { parent.addSublayer(item) }
    }

    func layout(compact: Bool, scale: CGFloat, showArrows: Bool, down: NSColor, up: NSColor,
                batteryFill: CGRect, charging: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        self.compact = compact
        halo.backgroundColor = down.cgColor
        for (arrow, isDownload) in [(download, true), (upload, false)] {
            arrow.isHidden = !showArrows
            arrow.contentsScale = scale
            arrow.strokeColor = (isDownload ? down : up).cgColor
            arrow.lineWidth = compact ? 1.75 : 2
            let x: CGFloat = compact ? (isDownload ? 91 : 187) : (isDownload ? 25 : 179)
            let y: CGFloat = compact ? 147 : 233
            arrow.frame = CGRect(x: x - 8, y: y - 8, width: 16, height: 16)
            let length: CGFloat = compact ? 4.5 : 6
            let end: CGFloat = isDownload ? length : -length
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 8, y: 8 - end))
            path.addLine(to: CGPoint(x: 8, y: 8 + end))
            path.move(to: CGPoint(x: 8 - length * 0.76, y: 8 + end * 0.24))
            path.addLine(to: CGPoint(x: 8, y: 8 + end))
            path.addLine(to: CGPoint(x: 8 + length * 0.76, y: 8 + end * 0.24))
            arrow.path = path
        }
        if charging != self.charging || chargeClip.frame != batteryFill {
            self.charging = charging
            chargeClip.frame = batteryFill
            highlight.frame = CGRect(x: -25, y: 0, width: 25, height: 5)
            updateCharge()
        }
    }

    func setEnabled(_ active: Bool) {
        guard active != enabled else { return }
        enabled = active
        if active {
            let breathe = CABasicAnimation(keyPath: "opacity")
            breathe.fromValue = 0.06
            breathe.toValue = 0.42
            breathe.duration = 1.55
            breathe.autoreverses = true
            breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breathe.repeatCount = .infinity
            animate(breathe, on: halo)
        } else {
            for layer in [halo, download, upload] { layer.removeAnimation(forKey: "activity") }
        }
        updateCharge()
    }

    func showTraffic(_ speed: Rates?) {
        guard enabled, !download.isHidden, let speed else { return }
        for (arrow, rate, sign) in [(download, speed.incoming, 1.0), (upload, speed.outgoing, -1.0)] where rate > 0 {
            let amplitude = sign * (compact ? 1.7 : 2.3) * min(1.35, 0.75 + rate / 500_000)
            let bounce = CAKeyframeAnimation(keyPath: "position.y")
            bounce.isAdditive = true
            bounce.values = [0, amplitude, -amplitude * 0.24, 0]
            bounce.keyTimes = [0, 0.38, 0.76, 1]
            bounce.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 3)
            bounce.duration = 0.58
            animate(bounce, on: arrow)
        }
    }

    private func updateCharge() {
        highlight.removeAnimation(forKey: "activity")
        guard enabled, charging, chargeClip.bounds.width > 0 else { return }
        let sweep = CAKeyframeAnimation(keyPath: "position.x")
        let finish = chargeClip.bounds.width + 12.5
        sweep.values = [-12.5, finish, finish]
        sweep.keyTimes = [0, 0.48, 1]
        sweep.duration = 3.6
        sweep.repeatCount = .infinity
        animate(sweep, on: highlight)
    }

    private func animate(_ animation: CAAnimation, on layer: CALayer) {
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 12, maximum: 30, preferred: 24)
        layer.add(animation, forKey: "activity")
    }
}
