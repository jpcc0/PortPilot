import Foundation
import Darwin

enum LocalLinks {
    enum Failure: Error { case unavailable }

    // Fixed local utilities only. Bound both the time and the bytes accepted from a helper.
    static func output(_ path: String, _ arguments: [String]) throws -> String {
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: path)
        tool.arguments = arguments
        tool.environment = ["LC_ALL": "C", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        let pipe = Pipe()
        tool.standardOutput = pipe
        tool.standardError = FileHandle.nullDevice
        tool.standardInput = FileHandle.nullDevice
        try tool.run()
        let timeout = DispatchWorkItem { if tool.isRunning { tool.terminate() } }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4, execute: timeout)
        defer {
            timeout.cancel()
            try? pipe.fileHandleForReading.close()
            if tool.isRunning { tool.terminate() }
        }
        var data = Data()
        while let chunk = try pipe.fileHandleForReading.read(upToCount: 65_536), !chunk.isEmpty {
            guard data.count + chunk.count <= 4_194_304 else { throw Failure.unavailable }
            data.append(chunk)
        }
        tool.waitUntilExit()
        guard tool.terminationReason == .exit, tool.terminationStatus == 0 else { throw Failure.unavailable }
        return String(decoding: data, as: UTF8.self)
    }

    private static func activeMedia(_ raw: String) -> String {
        // ifconfig can report both configured media and the active result in parentheses.
        guard let open = raw.firstIndex(of: "(") else { return raw.lowercased() }
        let rest = raw[raw.index(after: open)...]
        return rest.prefix(while: { $0 != ")" }).lowercased()
    }

    private static let rates = [10, 100, 1_000, 2_500, 5_000, 10_000, 20_000, 25_000,
                                40_000, 50_000, 100_000, 200_000, 400_000, 800_000]
    private static func speed(_ mbps: Int) -> String {
        if mbps == 2_500 { return "2.5 Gb/s" }
        return mbps >= 1_000 ? "\(mbps / 1_000) Gb/s" : "\(mbps) Mb/s"
    }
    static func capacity(_ media: String) -> Double? {
        rates.first(where: { speed($0) == media }).map { Double($0) * 1_000_000 }
    }
    static func media(_ row: String) -> String {
        for token in activeMedia(row).split(whereSeparator: \.isWhitespace) {
            guard let base = token.range(of: "base") else { continue }
            let value = token[..<base.lowerBound]
            let giga = value.hasSuffix("g")
            let number = giga ? value.dropLast() : value
            if let rate = Double(number), let mbps = Int(exactly: rate * (giga ? 1000 : 1)),
               rates.contains(mbps) { return speed(mbps) }
        }
        return ""
    }

    static func prefix(_ text: String) -> Int? {
        let mask: UInt32
        if text.lowercased().hasPrefix("0x") {
            guard let value = UInt32(text.dropFirst(2), radix: 16) else { return nil }
            mask = value
        } else {
            var address = in_addr()
            guard inet_pton(AF_INET, text, &address) == 1 else { return nil }
            mask = UInt32(bigEndian: address.s_addr)
        }
        // Counting bits alone would turn a non-contiguous mask into a different network.
        guard (~mask & (~mask &+ 1)) == 0 else { return nil }
        return mask.nonzeroBitCount
    }

    static func mask(for address: String) -> String? {
        let parts = address.split(separator: "/", omittingEmptySubsequences: false)
        let v6 = address.contains(":")
        guard parts.count == 2, let bits = Int(parts[1]), (0...(v6 ? 128 : 32)).contains(bits) else { return nil }
        var bytes = (0..<(v6 ? 16 : 4)).map { i in UInt8.max << (8 - min(8, max(0, bits - i * 8))) }
        var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        guard inet_ntop(v6 ? AF_INET6 : AF_INET, &bytes, &buf, socklen_t(buf.count)) != nil else { return nil }
        return String(cString: buf)
    }

    static func maskedMAC(_ raw: String) -> String? {
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 6, parts.allSatisfy({ $0.count == 2 && $0.allSatisfy(\.isHexDigit) }),
              parts.contains(where: { $0 != "00" }) else { return nil }
        return parts.prefix(3).joined(separator: ":").uppercased() + ":••:••:••"
    }

    static func validName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count < Int(IFNAMSIZ) && name.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95
        }
    }

    static func parse(_ raw: String) -> [LinkState] {
        var rows = [LinkState]()
        var current: LinkState?
        func finish() {
            guard var row = current else { return }
            if row.status.isEmpty { row.status = row.addresses.isEmpty ? "Unknown" : "Address assigned" }
            if row.status != "Active" {
                row.media = ""
                row.duplex = nil
            }
            rows.append(row)
        }
        for line in raw.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace).map(String.init)
            guard fields.count >= 2 else { continue }
            func after(_ key: String) -> String? {
                guard let i = fields.firstIndex(of: key), fields.count > i + 1 else { return nil }
                return fields[i + 1]
            }
            if line.first?.isWhitespace == false, fields[0].hasSuffix(":"), fields[1].hasPrefix("flags=") {
                finish()
                current = nil
                let name = String(fields[0].dropLast())
                let kinds = ["en", "bridge", "bond", "vlan", "utun", "ppp", "tun", "tap", "ipsec", "gif", "stf", "ap", "pdp_ip"]
                guard validName(name), kinds.contains(where: { name.hasPrefix($0) }) else { continue }
                var link = LinkState(id: name)
                if ["utun", "ppp", "tun", "tap", "ipsec", "gif", "stf"].contains(where: { name.hasPrefix($0) }) {
                    link.kind = "Tunnel"
                } else if name.hasPrefix("bridge") { link.kind = "Bridge" }
                else if name.hasPrefix("vlan") { link.kind = "VLAN" }
                else if name.hasPrefix("bond") { link.kind = "Bond" }
                if let size = after("mtu").flatMap(Int.init), size > 0 { link.mtu = size }
                current = link
                continue
            }
            guard current != nil else { continue }
            switch fields[0] {
            case "inet", "inet6":
                let v6 = fields[0] == "inet6"
                let address = fields[1].components(separatedBy: "%")[0]
                var buffer = in6_addr()
                guard inet_pton(v6 ? AF_INET6 : AF_INET, address, &buffer) == 1 else { continue }
                let bits = v6 ? after("prefixlen").flatMap(Int.init) : after("netmask").flatMap(prefix)
                let suffix = bits.flatMap { (0...(v6 ? 128 : 32)).contains($0) ? "/\($0)" : nil }
                current?.addresses.append(fields[1] + (suffix ?? ""))
            case "ether": current?.maskedMAC = maskedMAC(fields[1])
            case "status:": current?.status = fields[1].capitalized
            case "media:":
                let active = activeMedia(String(line))
                current?.media = media(active)
                if active.contains("full-duplex") { current?.duplex = "Full" }
                else if active.contains("half-duplex") { current?.duplex = "Half" }
            default: break
            }
        }
        finish()
        return rows
    }

    static func snapshot() throws -> [LinkState] {
        #if TESTING
        LiveAccess.check()
        #endif
        let raw = try output("/sbin/ifconfig", ["-a"])
        guard raw.contains("flags=") else { throw Failure.unavailable }
        return TelemetryConfiguration.current(parse(raw))
    }

    static func notice(for id: String) -> SwitchNotice? {
        #if TESTING
        LiveAccess.check()
        #endif
        let paths = ["/opt/homebrew/sbin/lldpcli", "/opt/homebrew/bin/lldpcli", "/usr/local/sbin/lldpcli", "/usr/local/bin/lldpcli"]
        guard validName(id), let tool = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }),
              let report = try? output(tool, ["-f", "keyvalue", "show", "neighbors", "ports", id]) else { return nil }
        return notice(in: report, for: id)
    }

    static func notice(in report: String, for id: String) -> SwitchNotice? {
        guard validName(id) else { return nil }
        let prefix = "lldp." + id + "."
        // Reject repeated records even when the two neighbors supplied different optional fields.
        let records = report.split(whereSeparator: \.isNewline).filter { $0.hasPrefix(prefix + "via=") }
        guard records.count <= 1, records.first.map({ $0.lowercased() == prefix.lowercased() + "via=lldp" }) ?? true else { return nil }
        return SwitchNotice.read(report, interface: id)
    }
}

struct LocalAd: Equatable, Identifiable {
    var name: String
    var kind: String
    var ip: String
    var id: String { name + " · " + kind }
}

// DNS-SD only for the two classes the user explicitly requests. The browser
// operates across active links, so these services never become switch edges.
final class LocalAds: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private struct Item {
        let service: NetService
        var ad: LocalAd
    }
    private var browsers = [String: NetServiceBrowser]()
    private var items = [String: Item]()
    private var settling: Timer?
    private var failed = false
    private var change: (([LocalAd], String, Bool) -> Void)?
    private let browse: (NetServiceBrowser, String) -> Void
    private let resolve: (NetService) -> Void

    init(browse: @escaping (NetServiceBrowser, String) -> Void = { $0.searchForServices(ofType: $1, inDomain: "local.") },
         resolve: @escaping (NetService) -> Void = { $0.resolve(withTimeout: 5) }) {
        self.browse = browse
        self.resolve = resolve
    }

    func start(_ update: @escaping ([LocalAd], String, Bool) -> Void) {
        #if TESTING
        LiveAccess.check()
        #endif
        stop()
        failed = false
        change = update
        for type in ["_ipp._tcp.", "_smb._tcp."] {
            guard change != nil else { return }
            let browser = NetServiceBrowser()
            browser.delegate = self
            browsers[type] = browser
            browse(browser, type)
        }
        settle()
    }

    func stop() {
        change = nil
        settling?.invalidate()
        settling = nil
        for browser in browsers.values { browser.delegate = nil; browser.stop() }
        for item in items.values { item.service.delegate = nil; item.service.stop() }
        items.removeAll()
        browsers.removeAll()
    }

    deinit { stop() }

    static func address(_ bytes: Data) -> String? {
        guard bytes.count >= MemoryLayout<sockaddr>.size, bytes.count <= MemoryLayout<sockaddr_storage>.size else { return nil }
        var storage = sockaddr_storage()
        _ = withUnsafeMutableBytes(of: &storage) { bytes.copyBytes(to: $0) }
        let v4 = storage.ss_family == UInt8(AF_INET) && bytes.count == MemoryLayout<sockaddr_in>.size
        let v6 = storage.ss_family == UInt8(AF_INET6) && bytes.count == MemoryLayout<sockaddr_in6>.size
        guard (v4 || v6), Int(storage.ss_len) == bytes.count else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let result = withUnsafePointer(to: &storage) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getnameinfo($0, socklen_t(bytes.count), &buffer, socklen_t(NI_MAXHOST), nil, 0, NI_NUMERICHOST)
            }
        }
        return result == 0 ? String(cString: buffer) : nil
    }

    private func emit(_ ready: Bool) {
        guard let change = change else { return }
        var ads = [String: LocalAd]()
        for item in items.values { ads[item.ad.id] = item.ad }
        let rows = ads.values.sorted { $0.id < $1.id }
        let complete = !failed && rows.count == items.count && !rows.contains { $0.ip.isEmpty }
        let state: String
        if failed { state = "Incomplete. Check Local Network access or service limits." }
        else if !ready { state = "Waiting for advertisements…" }
        else if rows.isEmpty { state = "No results. Check permissions or the selected network." }
        else if !complete { state = "Some services are unresolved or share a name. Comparison is paused." }
        else { state = "Advertisements across active links" }
        change(rows, state, ready && complete && !rows.isEmpty)
    }

    private func settle() {
        guard change != nil else { return }
        settling?.invalidate()
        settling = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] timer in
            guard let self = self, self.settling === timer else { return }
            self.settling = nil
            self.emit(true)
        }
        emit(false)
    }

    private func key(_ service: NetService) -> String { service.type.lowercased() + service.name }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        let type = service.type.lowercased()
        guard browsers[type] === browser, service.domain.lowercased() == "local.",
              items[key(service)] == nil else { return }
        let name = clean(service.name)
        guard items.count < 128, !name.isEmpty else { failed = true; emit(false); return }
        let ad = LocalAd(name: name, kind: type == "_ipp._tcp." ? "Printer" : "File sharing", ip: "")
        items[key(service)] = Item(service: service, ad: ad)
        service.delegate = self
        resolve(service)
        settle()
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        guard browsers[service.type.lowercased()] === browser, service.domain.lowercased() == "local.",
              let old = items.removeValue(forKey: key(service)) else { return }
        old.service.delegate = nil
        old.service.stop()
        settle()
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        guard browsers.values.contains(where: { $0 === browser }) else { return }
        failed = true
        emit(false)
    }

    func netServiceBrowserDidStopSearch(_ browser: NetServiceBrowser) {
        // Our own stop() first removes the delegate. Unexpected stops are incomplete.
        netServiceBrowser(browser, didNotSearch: [:])
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        let id = key(sender)
        guard items[id]?.service === sender else { return }
        let values = (sender.addresses ?? []).prefix(32).compactMap(Self.address)
        items[id]?.ad.ip = values.first(where: { !$0.contains(":") }) ?? values.first ?? ""
        settle()
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        guard items[key(sender)]?.service === sender else { return }
        items[key(sender)]?.ad.ip = ""
        settle()
    }
}
