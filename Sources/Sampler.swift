import Foundation
import Darwin

struct Rates {
    var incoming: Double
    var outgoing: Double
}

enum Link: String {
    case wifi = "Wi-Fi"
    case wired = "有线网络"
    case several = "多网卡"
    case offline = "未连接"
    case unknown = "暂不可用"
}

struct Reading {
    var processor: Double?
    var memory: MemoryInfo?
    var network: Rates?
    var link = Link.unknown
    var space: DiskSpace?
    var diskRate: Rates?
    var diskPending = true
    var diskUpdated = Date.distantPast
    var diskPeriod = 0.0
    var cpuHistory: [Double] = []
    var downloadHistory: [Double] = []
    var uploadHistory: [Double] = []
    var memoryFraction: Double? {
        guard let m = memory, m.total > 0 else { return nil }
        return min(1, Double(m.used) / Double(m.total))
    }
    var diskFraction: Double? {
        guard let s = space, s.total > 0 else { return nil }
        return 1 - Double(s.available) / Double(s.total)
    }
}

enum Format {
    static let chip: String = {
        var length = 0
        let key = "machdep.cpu.brand_string"
        guard sysctlbyname(key, nil, &length, nil, 0) == 0, length > 0 else { return "Mac" }
        var bytes = [CChar](repeating: 0, count: length)
        guard sysctlbyname(key, &bytes, &length, nil, 0) == 0 else { return "Mac" }
        let name = String(cString: bytes)
        return name.hasPrefix("Apple ") ? name : "Intel"
    }()

    static func speed(_ bytes: Double?) -> (String, String) {
        guard let b = bytes, b >= 0, b.isFinite else { return ("—", "") }
        if b < 1000 { return ("\(Int(b))", "B/s") }
        let (amount, unit) = b >= 1e9 ? (b / 1e9, "GB/s") : b >= 1e6 ? (b / 1e6, "MB/s") : (b / 1000, "KB/s")
        let digits = amount < 100 ? "%.1f" : "%.0f"
        return (String(format: digits, amount), unit)
    }
    static func percent(_ fraction: Double?) -> String {
        guard let f = fraction else { return "—" }
        return f >= 0.9995 ? "100" : String(format: "%.1f", f * 100)
    }
    static func gb(_ bytes: UInt64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1e9)
    }
    static func ram(_ m: MemoryInfo?) -> String {
        guard let m else { return "暂不可用" }
        return String(format: "%.1f / %.0f GB", Double(m.used) / 1073741824, Double(m.total) / 1073741824)
    }
}

final class Sampler {
    static let diskInterval: TimeInterval = 60
    private static let limit = 40
    private let wifi = wifiPort()
    private var lastCPU: ProcessorTicks?
    private var lastPorts: [UInt32:PortTotals] = [:]
    private var lastDisk: DiskTotals?
    private var lastTime: TimeInterval?
    private var lastDiskTime: TimeInterval?
    private var state = Reading()

    static func cpuUsage(_ now: ProcessorTicks, _ old: ProcessorTicks) -> Double? {
        let active = UInt64(now.user &- old.user) + UInt64(now.system &- old.system) + UInt64(now.nice &- old.nice)
        let all = active + UInt64(now.idle &- old.idle)
        return all > 0 ? Double(active) / Double(all) : nil
    }

    static func rate(_ now: UInt64, _ old: UInt64, _ period: TimeInterval) -> Double? {
        guard period > 0 && now >= old else { return nil }
        return Double(now - old) / period
    }

    private func readNetwork(_ duration: Double) {
        var ports = [PortTotals](repeating: PortTotals(), count: 32)
        let count = readPorts(&ports, Int32(ports.count))
        var current: [UInt32:PortTotals] = [:]
        defer { lastPorts = current }
        state.network = nil
        guard count > 0 else {
            state.link = count == 0 ? .offline : .unknown
            return
        }
        var total = Rates(incoming: 0, outgoing: 0)
        var valid = false
        for port in ports.prefix(Int(count)) {
            current[port.index] = port
            guard let old = lastPorts[port.index],
                  let down = Self.rate(port.received, old.received, duration),
                  let up = Self.rate(port.sent, old.sent, duration) else { continue }
            total.incoming += down
            total.outgoing += up
            valid = true
        }
        if Set(current.keys) != Set(lastPorts.keys) {
            state.downloadHistory.removeAll()
            state.uploadHistory.removeAll()
        }
        state.network = valid ? total : nil
        state.link = count > 1 ? .several : current[wifi] != nil ? .wifi : .wired
    }

    private func updateDisk(_ time: TimeInterval) {
        // Both operations are on the slow cadence, independent of the fast refresh menu.
        let elapsed = time - (lastDiskTime ?? time)
        if lastDiskTime != nil && elapsed < Self.diskInterval { return }
        var space = DiskSpace()
        state.space = readDiskSpace(&space) ? space : nil
        var io = DiskTotals()
        let hasIO = readDiskTotals(&io)
        state.diskRate = nil
        state.diskPending = hasIO
        if hasIO, let previous = lastDisk, elapsed <= 75,
           let read = Self.rate(io.readBytes, previous.readBytes, elapsed),
           let write = Self.rate(io.writtenBytes, previous.writtenBytes, elapsed) {
            state.diskRate = Rates(incoming: read, outgoing: write)
            state.diskPeriod = elapsed
            state.diskPending = false
        }
        lastDisk = hasIO ? io : nil
        lastDiskTime = time
        state.diskUpdated = Date()
    }

    private static func append(_ x: Double?, to series: inout [Double]) {
        guard let x else { series.removeAll(); return }
        if series.count >= limit { series.removeFirst() }
        series.append(x)
    }

    // Called on the sampling queue, never concurrently.
    func sample(at time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Reading {
        let duration = time - (lastTime ?? time)
        if duration > 10 {
            lastCPU = nil
            lastPorts.removeAll()
        }
        var ticks = ProcessorTicks()
        let hasCPU = readProcessor(&ticks)
        state.processor = hasCPU ? lastCPU.flatMap { Self.cpuUsage(ticks, $0) } : nil
        lastCPU = hasCPU ? ticks : nil
        var memory = MemoryInfo()
        state.memory = readMemory(&memory) ? memory : nil
        readNetwork(duration)
        updateDisk(time)
        Self.append(state.processor, to: &state.cpuHistory)
        Self.append(state.network?.incoming, to: &state.downloadHistory)
        Self.append(state.network?.outgoing, to: &state.uploadHistory)
        lastTime = time
        return state
    }
}

final class Monitor {
    private let queue = DispatchQueue(label: "local.desktop.monitor.read", qos: .utility)
    private let sampler = Sampler()
    private var timer: DispatchSourceTimer?

    func start(interval: Int, onChange: @escaping (Reading) -> Void) {
        stop()
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now(), repeating: .seconds(interval), leeway: .milliseconds(80 * interval))
        source.setEventHandler { [sampler] in
            autoreleasepool {
                let snapshot = sampler.sample()
                DispatchQueue.main.async { onChange(snapshot) }
            }
        }
        timer = source
        source.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }
}
