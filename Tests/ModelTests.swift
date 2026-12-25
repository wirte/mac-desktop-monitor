import Foundation

@main
struct ModelTests {
    static func main() {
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
