import Foundation
import IOKit.ps

struct BatteryReading: Equatable {
    enum State: String {
        case onBattery = "使用电池"
        case charging = "充电中"
        case finishing = "即将充满"
        case full = "已充满"
        case plugged = "已接电源"
    }

    let percent: Int
    let state: State
    let minutes: Int?
    let cycles: Int?

    var low: Bool { state == .onBattery && percent <= 20 }
    var status: String { low ? "低电量" : state.rawValue }
    var symbol: String {
        switch state {
        case .charging, .finishing: return "battery.100.bolt"
        default:
            let step = min(4, max(0, Int((Double(percent) / 25).rounded())))
            return "battery.\(step * 25)"
        }
    }
    var detail: String {
        if let minutes, minutes > 0 {
            let hours = minutes / 60, remainder = minutes % 60
            let h = hours > 0 ? "\(hours) 小时" : ""
            let m = remainder > 0 ? "\(remainder) 分钟" : ""
            let time = [h, m].filter { !$0.isEmpty }.joined(separator: " ")
            return state == .onBattery ? "预计还可用 \(time)" : "约 \(time)后充满"
        }
        switch state {
        case .onBattery: return "暂无续航估算"
        case .plugged: return "未在充电"
        case .charging, .finishing, .full: return "电源适配器供电"
        }
    }

    init?(source: [String: Any], cycles: Int?, estimatedSeconds: TimeInterval? = nil) {
        guard source[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              source[kIOPSIsPresentKey] as? Bool != false,
              let current = source[kIOPSCurrentCapacityKey] as? Int,
              let maximum = source[kIOPSMaxCapacityKey] as? Int, maximum > 0, current >= 0,
              let power = source[kIOPSPowerSourceStateKey] as? String else { return nil }
        percent = Int(min(100, (Double(current) * 100 / Double(maximum)).rounded()))
        self.cycles = cycles
        let charging = source[kIOPSIsChargingKey] as? Bool == true
        if power == kIOPSBatteryPowerValue {
            state = .onBattery
        } else if power != kIOPSACPowerValue {
            return nil
        } else if source[kIOPSIsChargedKey] as? Bool == true {
            state = .full
        } else if source[kIOPSIsFinishingChargeKey] as? Bool == true {
            state = .finishing
        } else if charging {
            state = .charging
        } else {
            state = percent == 100 ? .full : .plugged
        }
        let estimate: Int?
        switch state {
        case .onBattery:
            if let value = source[kIOPSTimeToEmptyKey] as? Int, value > 0 {
                estimate = value
            } else if let seconds = estimatedSeconds, seconds > 0, seconds.isFinite, seconds < 60 * 60 * 24 * 30 {
                estimate = Int(ceil(seconds / 60))
            } else { estimate = nil }
        case .charging, .finishing:
            estimate = source[kIOPSTimeToFullChargeKey] as? Int
        case .full, .plugged:
            estimate = nil
        }
        minutes = estimate.flatMap { $0 > 0 ? $0 : nil }
    }

    static func current() -> BatteryReading? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [Any] else { return nil }
        for source in sources {
            guard let values = IOPSGetPowerSourceDescription(snapshot, source as CFTypeRef)?
                .takeUnretainedValue() as? [String: Any],
                values[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            return BatteryReading(source: values, cycles: cycleCount(), estimatedSeconds: IOPSGetTimeRemainingEstimate())
        }
        return nil
    }

    private static func cycleCount() -> Int? {
        let item = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard item != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(item) }
        return IORegistryEntryCreateCFProperty(item, "CycleCount" as CFString, nil, 0)?
            .takeRetainedValue() as? Int
    }
}

// Power changes arrive on the main run loop, independently of the fast sampling timer.
final class BatteryMonitor {
    private var source: CFRunLoopSource?
    private var onChange: ((BatteryReading?) -> Void)?

    func start(_ handler: @escaping (BatteryReading?) -> Void) {
        onChange = handler
        guard source == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ pointer in
            guard let pointer else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(pointer).takeUnretainedValue()
            monitor.onChange?(BatteryReading.current())
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        handler(BatteryReading.current())
    }

    func stop() {
        if let source { CFRunLoopSourceInvalidate(source) }
        source = nil
        onChange = nil
    }

    deinit { stop() }
}
