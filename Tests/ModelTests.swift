import Foundation
import IOKit.ps

@main
struct ModelTests {
    private static func powerTests() {
        var source: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType, kIOPSIsPresentKey: true,
            kIOPSCurrentCapacityKey: 800, kIOPSMaxCapacityKey: 4000,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue, kIOPSTimeToEmptyKey: 95
        ]
        let low = BatteryReading(source: source, cycles: 287)
        precondition(low?.low == true && low?.percent == 20 && low?.cycles == 287)
        precondition(low?.detail == "预计还可用 1 小时 35 分钟")
        source[kIOPSTimeToEmptyKey] = -1
        let estimated = BatteryReading(source: source, cycles: nil, estimatedSeconds: 604)
        precondition(estimated?.minutes == 11 && estimated?.cycles == nil)
        precondition(BatteryReading(source: source, cycles: nil, estimatedSeconds: -2)?.minutes == nil)
        source[kIOPSPowerSourceStateKey] = kIOPSACPowerValue
        source[kIOPSIsChargingKey] = true
        source[kIOPSTimeToFullChargeKey] = 47
        let charging = BatteryReading(source: source, cycles: 287)
        precondition(charging?.state == .charging && charging?.low == false)
        precondition(charging?.detail == "约 47 分钟后充满")
        source[kIOPSIsChargingKey] = false
        source[kIOPSCurrentCapacityKey] = 3200
        let held = BatteryReading(source: source, cycles: 287)
        precondition(held?.state == .plugged && held?.minutes == nil)
        source[kIOPSCurrentCapacityKey] = 4000
        source[kIOPSIsFinishingChargeKey] = true
        source[kIOPSTimeToFullChargeKey] = 0
        let finishing = BatteryReading(source: source, cycles: 287)
        precondition(finishing?.state == .finishing && finishing?.percent == 100 && finishing?.minutes == nil)
        source[kIOPSIsChargedKey] = true
        precondition(BatteryReading(source: source, cycles: 287)?.state == .full)
        source[kIOPSIsPresentKey] = false
        precondition(BatteryReading(source: source, cycles: nil) == nil)
        source[kIOPSIsPresentKey] = true
        source[kIOPSTypeKey] = kIOPSUPSType
        precondition(BatteryReading(source: source, cycles: nil) == nil)
        let power = BatteryMonitor()
        var samples = 0
        power.start { _ in samples += 1 }
        power.start { _ in samples += 1 }
        power.stop()
        power.start { _ in samples += 1 }
        power.stop()
        precondition(samples == 2)
        print("PASS battery power, time, low, charging, held, finishing, full, no battery, UPS, notifications")
    }

    static func main() {
        powerTests()
        let a = ProcessorTicks(user: 10, system: 2, nice: 0, idle: 20)
        let b = ProcessorTicks(user: 12, system: 3, nice: 1, idle: 26)
        precondition(Sampler.cpuUsage(b, a) == 0.4)
        precondition(Sampler.cpuUsage(a, a) == nil)
        var wrap = a
        wrap.idle = UInt32.max - 3
        precondition(Sampler.cpuUsage(b, wrap) == 4.0 / 34.0)
        precondition(Sampler.rate(900, 100, 2) == 400)
        precondition(Sampler.rate(1, 100, 2) == nil)
        precondition(Sampler.rate(200, 100, 0) == nil)
        precondition(Format.speed(0) == ("0", "B/s"))
        precondition(Format.speed(72500) == ("72.5", "KB/s"))
        precondition(Format.speed(12900000) == ("12.9", "MB/s"))
        let sampler = Sampler()
        let first = sampler.sample(at: 0)
        precondition(first.diskPending && first.diskRate == nil && first.network == nil)
        for i in 1...59 {
            let next = sampler.sample(at: Double(i))
            precondition(next.diskUpdated == first.diskUpdated)
        }
        let next = sampler.sample(at: 60)
        precondition(next.diskUpdated > first.diskUpdated && next.diskRate != nil && !next.diskPending)
        precondition(sampler.sample(at: 61).diskUpdated == next.diskUpdated)
        precondition(sampler.sample(at: 200).diskRate == nil)
        print("PASS CPU, wrap, counter reset, format, 60-second disk gate, long pause")
    }
}
