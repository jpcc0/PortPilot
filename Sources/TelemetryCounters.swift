import Darwin
import Foundation

/// NET_RT_IFLIST2 returns 64-bit interface totals. The older getifaddrs if_data
/// fields can roll over several times a minute on a fast adapter.
struct TelemetryCounters: Equatable {
    var index: UInt32
    var time: TimeInterval        // monotonic, never wall time
    var up = true
    var configured: Date?         // ifi_lastchange is the last administrative change
    var received: UInt64
    var sent: UInt64
    var packetsIn: UInt64 = 0
    var packetsOut: UInt64 = 0
    var errorsIn: UInt64 = 0
    var errorsOut: UInt64 = 0
    var dropsIn: UInt64 = 0
    var dropsOut: UInt64?

    // A nonisolated async function performs the synchronous sysctl read off the
    // main actor and inherits the view task's cancellation and priority.
    static func sample(_ name: String) async -> Self? {
        Task.isCancelled ? nil : read(name)
    }

    static func read(_ name: String) -> Self? {
        #if TESTING
        LiveAccess.check()
        #endif
        guard LocalLinks.validName(name) else { return nil }
        let index = if_nametoindex(name)
        guard index > 0, index <= UInt16.max else { return nil }
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_IFLIST2, Int32(index)]
        let count = u_int(mib.count)
        var length = 0
        guard sysctl(&mib, count, nil, &length, nil, 0) == 0, (1...1_048_576).contains(length) else { return nil }
        var data = Data(count: length)
        let result = data.withUnsafeMutableBytes { sysctl(&mib, count, $0.baseAddress, &length, nil, 0) }
        guard result == 0, length <= data.count, if_nametoindex(name) == index else { return nil }
        data.count = length
        return decode(data, index: index, time: ProcessInfo.processInfo.systemUptime)
    }

    static func decode(_ data: Data, index: UInt32, time: TimeInterval) -> Self? {
        data.withUnsafeBytes { buffer -> Self? in
            var offset = 0
            while buffer.count - offset >= 4 {
                // Routing messages are variable length and need not share Swift struct alignment.
                let size = Int(buffer.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard size >= 4, size <= buffer.count - offset else { return nil }
                defer { offset += size }
                guard buffer[offset + 2] == RTM_VERSION, buffer[offset + 3] == RTM_IFINFO2,
                      size >= MemoryLayout<if_msghdr2>.size else { continue }
                let header = buffer.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                guard header.ifm_index == index else { continue }
                let totals = header.ifm_data
                let seconds = TimeInterval(totals.ifi_lastchange.tv_sec)
                let configured = seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
                return Self(index: index, time: time, up: header.ifm_flags & IFF_UP != 0, configured: configured,
                            received: totals.ifi_ibytes, sent: totals.ifi_obytes,
                            packetsIn: totals.ifi_ipackets, packetsOut: totals.ifi_opackets,
                            errorsIn: totals.ifi_ierrors, errorsOut: totals.ifi_oerrors,
                            dropsIn: totals.ifi_iqdrops, dropsOut: UInt64(exactly: header.ifm_snd_drops))
            }
            return nil
        }
    }
}

struct TrafficHistory: Equatable {
    struct Rate: Equatable {
        var time: TimeInterval
        var received: Double     // bits per second
        var sent: Double
        var segment = 0
    }

    static let limit = 900
    private(set) var latest: TelemetryCounters?
    private(set) var points = [Rate]()
    private var start: TimeInterval?
    var observed: TimeInterval? {
        guard let start = start, let latest = latest, latest.up else { return nil }
        return latest.time - start
    }

    // Both foreground Activity and opt-in Replay use this discontinuity check.
    static func rate(from old: TelemetryCounters, to next: TelemetryCounters) -> Rate? {
        guard old.index == next.index, next.up && old.up, old.configured == next.configured,
              next.time > old.time, next.time - old.time <= 4,
              next.received >= old.received && next.sent >= old.sent else { return nil }
        let scale = 8 / (next.time - old.time)
        return Rate(time: next.time, received: Double(next.received - old.received) * scale,
                    sent: Double(next.sent - old.sent) * scale)
    }

    mutating func ingest(_ next: TelemetryCounters?) {
        defer { latest = next }
        guard let next, let old = latest, let rate = Self.rate(from: old, to: next) else {
            points.removeAll(keepingCapacity: true)
            start = next?.time
            return
        }
        points.append(rate)
        if points.count > Self.limit { points.removeFirst(points.count - Self.limit) }
    }

    func recent(_ seconds: TimeInterval) -> ArraySlice<Rate> {
        guard let end = points.last?.time else { return [] }
        return points.drop(while: { $0.time < end - seconds })
    }
}

enum TelemetrySample {
    static func decorate(_ row: LinkState) -> LinkState {
        var link = row
        link.primaryIPv4 = true
        link.primaryIPv6 = false
        link.defaultGateways = row.gateways
        link.serviceOrder = 1
        link.ipv4Method = "DHCP"
        link.ipv6Method = "Automatic"
        link.duplex = "Full"
        link.mtu = 1500
        link.firewall = "On"
        link.maskedMAC = "02:00:5E:••:••:••"
        link.manufacturer = "Harbor Devices"
        link.lease = .init(server: "192.0.2.10", start: DeskDemo.clock(-3600), expiration: DeskDemo.clock(82800))
        return link
    }

    // No timer or live reader in the sample. Route identical observations through
    // the production rate calculation so changing chart ranges remains repeatable.
    static let standard = history(slow: false)
    static let reduced = history(slow: true)
    private static func history(slow: Bool) -> TrafficHistory {
        var series = TrafficHistory()
        var sample = TelemetryCounters(index: 8, time: 0, configured: DeskDemo.clock(-4200),
                                       received: 11_930_640_288, sent: 1_092_556_840,
                                       packetsIn: 9_432_391, packetsOut: 2_456_904, dropsOut: 0)
        series.ingest(sample)
        for i in 1...TrafficHistory.limit {
            let x = Double(i)
            let scale = slow ? 0.26 : 1.0
            let burst = pow(max(0, cos(x / 4.3)), 5) * 161
            let down = (76 + 23 * sin(x / 7.7) + 18 * cos(x / 2.8) + 7 * sin(x * 2.7) + burst) * scale
            let up = (18 + 10 * sin(x / 5.8) + 4 * cos(x * 1.3) + 59 * pow(max(0, sin(x / 3.8)), 7)) * scale
            sample.time = x
            sample.received += UInt64(down * 125_000)
            sample.sent += UInt64(up * 125_000)
            sample.packetsIn += UInt64(down * 93)
            sample.packetsOut += UInt64(up * 139)
            series.ingest(sample)
        }
        return series
    }
}
