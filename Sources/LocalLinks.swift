import Foundation
import SystemConfiguration
import Darwin

enum LocalLinks {
    enum Failure: Error { case unavailable }
    static func output(_ path: String, _ arguments: [String]) throws -> String {
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: path)
        tool.arguments = arguments
        let pipe = Pipe()
        tool.standardOutput = pipe
        tool.standardError = FileHandle.nullDevice
        tool.standardInput = FileHandle.nullDevice
        try tool.run()
        let timeout = DispatchWorkItem { if tool.isRunning { tool.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 4, execute: timeout)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        tool.waitUntilExit()
        timeout.cancel()
        guard tool.terminationStatus == 0, data.count < 4_194_304 else { throw Failure.unavailable }
        return String(decoding: data, as: UTF8.self)
    }

    static func media(_ row: String) -> String {
        let lower = row.lowercased()
        for (pattern, label) in [("100000base","100 Gb/s"),("40000base","40 Gb/s"),("25000base","25 Gb/s"),
                                 ("10000base","10 Gb/s"),("10gbase","10 Gb/s"),("5000base","5 Gb/s"),
                                 ("5gbase","5 Gb/s"),("2500base","2.5 Gb/s"),("2.5gbase","2.5 Gb/s"),
                                 ("1000base","1 Gb/s"),("100base","100 Mb/s"),("10base","10 Mb/s")] {
            if lower.range(of: pattern, options: .literal) != nil { return label }
        }
        return ""
    }
    static func parse(_ raw: String) -> [LinkState] {
        var rows = [LinkState]()
        var current: LinkState?
        for line in raw.components(separatedBy: .newlines) {
            if let first = line.first, !first.isWhitespace, line.contains(": flags=") {
                if let old = current { rows.append(old) }
                let name = String(line.prefix { $0 != ":" })
                let visible = ["en","bridge","bond","vlan","utun","ppp","tun","tap","ap"].contains { name.hasPrefix($0) }
                current = visible ? LinkState(id: name) : nil
                continue
            }
            guard current != nil else { continue }
            let fields = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard fields.count >= 2 else { continue }
            switch fields[0] {
            case "inet", "inet6":
                var value = fields[1]
                if let i = fields.firstIndex(of: "netmask"), fields.count > i+1,
                   let mask = UInt32(fields[i+1].replacingOccurrences(of: "0x", with: ""), radix: 16) {
                    value += "/" + String(mask.nonzeroBitCount)
                }
                if let i = fields.firstIndex(of: "prefixlen"), fields.count > i+1 {
                    value += "/" + fields[i+1]
                }
                current?.addresses.append(value)
            case "status:": current?.status = fields[1].capitalized
            case "media:": current?.media = media(line)
            default: break
            }
        }
        if let last = current { rows.append(last) }
        return rows
    }
    static func snapshot() throws -> [LinkState] {
        var rows = parse(try output("/sbin/ifconfig", ["-a"]))
        let store = SCDynamicStoreCreate(nil, "PortPilot" as CFString, nil, nil)
        func get(_ key: String) -> [String: Any] {
            guard let store = store else { return [:] }
            return SCDynamicStoreCopyValue(store, key as CFString) as? [String:Any] ?? [:]
        }
        let network = "State:/Network/"
        let global4 = get(network + "Global/IPv4")
        let global6 = get(network + "Global/IPv6")
        let globalDNS = get(network + "Global/DNS")["ServerAddresses"] as? [String] ?? []
        var keys = [String]()
        if let store = store {
            keys = SCDynamicStoreCopyKeyList(store, "State:/Network/Service/.*/IPv[46]$" as CFString) as? [String] ?? []
        }
        let types = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        for i in rows.indices {
            let name = rows[i].id
            var gateways = [String](), dns = [String]()
            if name.hasPrefix("utun") { rows[i].kind = "Tunnel" }
            for interface in types {
                if let bsd = SCNetworkInterfaceGetBSDName(interface), (bsd as String) == name,
                   let cfType = SCNetworkInterfaceGetInterfaceType(interface) {
                    let type = cfType as String
                    rows[i].kind = type == "IEEE80211" ? "Wi-Fi" : type
                    break
                }
            }
            for global in [global4, global6] where (global["PrimaryInterface"] as? String) == name {
                rows[i].primary = true
                if let router = global["Router"] as? String { gateways.append(router) }
            }
            for key in keys.sorted() {
                let state = get(key)
                guard (state["InterfaceName"] as? String) == name else { continue }
                if let router = state["Router"] as? String { gateways.append(router) }
                let dnsKey = String(key.dropLast(4)) + "DNS"
                dns += get(dnsKey)["ServerAddresses"] as? [String] ?? []
            }
            rows[i].gateways = Set(gateways).sorted()
            let servers = dns.isEmpty ? globalDNS : dns
            rows[i].dnsScope = dns.isEmpty ? "System" : "Interface"
            var seen = Set<String>()
            rows[i].dns = servers.filter { seen.insert($0).inserted }
            if rows[i].status.isEmpty { rows[i].status = rows[i].addresses.isEmpty ? "Unknown" : "Address assigned" }
        }
        return rows.sorted { a,b in
            if a.primary != b.primary { return a.primary }
            if a.addresses.isEmpty != b.addresses.isEmpty { return !a.addresses.isEmpty }
            return a.id.localizedStandardCompare(b.id) == .orderedAscending
        }
    }
    static func notice(for id: String) -> SwitchNotice? {
        let paths = ["/opt/homebrew/sbin/lldpcli", "/opt/homebrew/bin/lldpcli", "/usr/local/sbin/lldpcli", "/usr/local/bin/lldpcli"]
        guard let tool = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }),
              let report = try? output(tool, ["-f", "keyvalue", "show", "neighbors"]) else { return nil }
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
    private var browsers = [NetServiceBrowser]()
    private var items = [String: NetService]()
    private var settling: Timer?
    private var failed = false
    private var change: (([LocalAd], String, Bool) -> Void)?
    func start(_ update: @escaping ([LocalAd], String, Bool) -> Void) {
        stop()
        failed = false
        change = update
        for type in ["_ipp._tcp.", "_smb._tcp."] {
            let browser = NetServiceBrowser()
            browser.delegate = self
            browsers.append(browser)
            browser.searchForServices(ofType: type, inDomain: "local.")
        }
        settle()
    }
    func stop() {
        change = nil
        settling?.invalidate()
        for browser in browsers { browser.delegate = nil; browser.stop() }
        for service in items.values { service.delegate = nil; service.stop() }
        items.removeAll()
        browsers.removeAll()
    }
    static func address(_ bytes: Data) -> String? {
        guard bytes.count >= MemoryLayout<sockaddr>.size, bytes.count <= MemoryLayout<sockaddr_storage>.size else { return nil }
        var storage = sockaddr_storage()
        _ = withUnsafeMutableBytes(of: &storage) { bytes.copyBytes(to: $0) }
        guard storage.ss_family == UInt8(AF_INET) || storage.ss_family == UInt8(AF_INET6),
              Int(storage.ss_len) == bytes.count else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let result = withUnsafePointer(to: &storage) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getnameinfo($0, socklen_t(bytes.count), &buffer, socklen_t(NI_MAXHOST), nil, 0, NI_NUMERICHOST)
            }
        }
        return result == 0 ? String(cString: buffer) : nil
    }
    private func emit(_ ready: Bool) {
        var ads = [String: LocalAd]()
        for service in items.values {
            let values = (service.addresses ?? []).compactMap(Self.address)
            let ip = values.first(where: { !$0.contains(":") }) ?? values.first ?? ""
            let item = LocalAd(name: clean(service.name), kind: service.type.hasPrefix("_ipp.") ? "Printer" : "File sharing", ip: ip)
            ads[item.id] = item
        }
        let rows = ads.values.sorted { $0.id < $1.id }
        let state: String
        if failed { state = "Incomplete. Check Local Network access or service limits." }
        else if !ready { state = "Waiting for advertisements…" }
        else if rows.isEmpty { state = "No results. Check permissions or the selected network." }
        else { state = "Advertisements across active links" }
        change?(rows, state, ready && !failed && !rows.isEmpty)
    }
    private func settle() {
        settling?.invalidate()
        emit(false)
        settling = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in self?.emit(true) }
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        guard change != nil else { return }
        let key = service.type + service.name
        if items[key] != nil { return }
        guard items.count < 128 else { failed = true; emit(false); return }
        items[key] = service
        service.delegate = self
        service.resolve(withTimeout: 5)
        settle()
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        let old = items.removeValue(forKey: service.type + service.name)
        old?.delegate = nil
        old?.stop()
        settle()
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        failed = true
        emit(false)
    }
    func netServiceDidResolveAddress(_ sender: NetService) { settle() }
}
