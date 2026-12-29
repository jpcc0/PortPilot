import Foundation

// A network is a separate observation. It is never a child in the USB journal.
struct LinkState: Codable, Identifiable, Equatable {
    var id: String                      // BSD name
    var kind = "Interface"
    var addresses: [String] = []        // CIDR when the mask is available
    var gateways: [String] = []
    var dns: [String] = []
    var dnsScope = ""
    var media = ""
    var status = ""
    var primary = false
    var ipv4: String? { addresses.first { !$0.contains(":") } }
    var address: String { ipv4 ?? addresses.first ?? "No address" }
    var anchor: String { [id, address, gateways.joined(separator: ",")].joined(separator: "|") }
}

struct SwitchNotice: Equatable {
    var system: String
    var port: String
    var description: String
    var summary: String { [system, port].filter { !$0.isEmpty }.joined(separator: " · ") }

    // Parse only a previously collected LLDP observation for this interface.
    static func read(_ report: String, interface: String) -> SwitchNotice? {
        let prefix = "lldp." + interface + "."
        var fields = [String: String]()
        for line in report.components(separatedBy: .newlines) where line.hasPrefix(prefix) {
            let pair = line.dropFirst(prefix.count).split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { continue }
            let key = String(pair[0])
            guard ["chassis.name","chassis.descr","chassis.mac","port.ifname","port.local","port.descr","port.id"].contains(key) else { continue }
            // Repeated identity fields can indicate multiple neighbors. Do not merge them.
            guard fields[key] == nil else { return nil }
            fields[key] = clean(String(pair[1]), limit: 120)
        }
        let port = fields["port.ifname"] ?? fields["port.local"] ?? fields["port.id"] ?? fields["port.descr"] ?? ""
        let system = fields["chassis.name"] ?? ""
        let descr = fields["chassis.descr"] ?? ""
        guard !port.isEmpty || !system.isEmpty else { return nil }
        return SwitchNotice(system: system, port: port, description: descr)
    }
}

// A controller export is deliberately bounded, flat and timestamped. Arbitrary cycles
// are allowed. Every inter-device edge must be supplied by the operator's inventory.
struct PortMap: Codable {
    struct Station: Codable, Identifiable {
        var id: String
        var name: String
        var role: String
        var ip: String?
        var vendor: String?
        var model: String?
    }
    struct Link: Codable {
        var a: String
        var portA: String
        var b: String
        var portB: String
        var evidence: String
        func neighbor(of id: String) -> String? { id == a ? b : (id == b ? a : nil) }
        func port(_ id: String) -> String { id == a ? portA : portB }
    }
    var version: Int
    var observed: String
    var interface: String
    var nodes: [Station]
    var links: [Link]
    var date: Date? { ISO8601DateFormatter().date(from: observed) }
    func node(_ id: String) -> Station? { nodes.first { $0.id == id } }
    func links(at id: String) -> [Link] { links.filter { $0.a == id || $0.b == id } }
    var entry: String {
        let direct = links(at: "mac").filter { $0.evidence != "inferred" }
        if direct.count == 1, let name = direct.first?.neighbor(of: "mac") { return name }
        return "mac"
    }
    var attachment: String? {
        guard entry != "mac", let target = node(entry), let edge = links(at: "mac").first(where: {
            $0.neighbor(of: "mac") == target.id && $0.evidence != "inferred"
        }) else { return nil }
        return target.name + " · " + edge.port(target.id)
    }
    func matches(_ link: LinkState) -> Bool {
        guard interface == link.id, let ip = node("mac")?.ip else { return false }
        return link.addresses.contains { $0.components(separatedBy: "/").first == ip }
    }
    func isOld(at now: Date) -> Bool {
        guard let date = date else { return true }
        let age = now.timeIntervalSince(date)
        return age > 900 || age < -60
    }
    // One shortest path supported by reported links. Never promote an inference.
    func path(to id: String) -> [String] {
        var seen = Set(["mac"])
        var queue = [["mac"]]
        var offset = 0
        while offset < queue.count {
            let chain = queue[offset]
            offset += 1
            guard let current = chain.last else { continue }
            if current == id { return chain }
            for edge in links(at: current) where edge.evidence != "inferred" {
                if let next = edge.neighbor(of: current), seen.insert(next).inserted {
                    queue.append(chain + [next])
                }
            }
        }
        return []
    }

    enum Invalid: Error { case malformed }
    static func decode(_ data: Data) throws -> PortMap {
        guard data.count <= 1_048_576 else { throw Invalid.malformed }
        let map = try JSONDecoder().decode(PortMap.self, from: data)
        let ids = Set(map.nodes.map(\.id))
        func safe(_ s: String) -> Bool { !s.isEmpty && s == clean(s, limit: 100) }
        guard map.version == 1, map.date != nil, safe(map.interface),
              (1...512).contains(map.nodes.count), map.links.count <= 1024,
              map.nodes.count == ids.count, ids.contains("mac"), map.node("mac")?.ip != nil else { throw Invalid.malformed }
        for device in map.nodes {
            let values = [device.id, device.name, device.role] + [device.vendor, device.model, device.ip].compactMap { $0 }
            guard values.allSatisfy(safe) else { throw Invalid.malformed }
        }
        for e in map.links {
            guard e.a != e.b, ids.contains(e.a), ids.contains(e.b), safe(e.portA), safe(e.portB),
                  ["lldp", "controller", "inferred"].contains(e.evidence) else { throw Invalid.malformed }
        }
        return map
    }
}

struct NetworkSnapshot: Codable, Identifiable {
    var id = UUID()
    var name: String
    var date: Date
    var link: LinkState
    var neighbor: String?
    var attachment: String?
    var services: [String]?       // nil = no comparable observation

    struct Change {
        var field: String
        var old: String
        var new: String
    }
    func changes(from old: NetworkSnapshot) -> [Change] {
        var changes = [Change]()
        func compare(_ label: String, _ before: String?, _ after: String?) {
            guard let before = before, let after = after, !before.isEmpty, !after.isEmpty, before != after else { return }
            changes.append(Change(field: label, old: before, new: after))
        }
        compare("Interface", old.link.id, link.id)
        compare("Link status", old.link.status, link.status)
        compare("Ethernet media", old.link.media, link.media)
        compare("IPv4 / prefix", old.link.ipv4, link.ipv4)
        compare("Gateway", old.link.gateways.joined(separator: ", "), link.gateways.joined(separator: ", "))
        if old.link.dnsScope == link.dnsScope {
            compare("DNS servers", old.link.dns.joined(separator: ", "), link.dns.joined(separator: ", "))
        } else {
            compare("DNS source", old.link.dnsScope, link.dnsScope)
        }
        compare("LLDP neighbor", old.neighbor, neighbor)
        compare("Reported switch port", old.attachment, attachment)
        if let was = old.services, let now = services {
            for item in Set(was).subtracting(now).sorted() {
                changes.append(Change(field: "Service no longer seen", old: item, new: "Not advertised in this observation"))
            }
            for item in Set(now).subtracting(was).sorted() {
                changes.append(Change(field: "New advertisement", old: "Not seen before", new: item))
            }
        }
        return changes
    }
    func unavailable(from old: NetworkSnapshot) -> [String] {
        var fields = [String]()
        if old.link.ipv4 != nil && link.ipv4 == nil { fields.append("IPv4") }
        if !old.link.gateways.isEmpty && link.gateways.isEmpty { fields.append("gateway") }
        if !old.link.dns.isEmpty && link.dns.isEmpty { fields.append("DNS") }
        if !old.link.media.isEmpty && link.media.isEmpty { fields.append("link speed") }
        if old.attachment != nil && attachment == nil { fields.append("controller map") }
        if old.neighbor != nil && neighbor == nil { fields.append("LLDP") }
        if old.services != nil && services == nil { fields.append("Bonjour") }
        return fields
    }
}

enum SampleNetwork {
    static func link(_ changed: Bool) -> LinkState {
        LinkState(id: "en8", kind: "Ethernet", addresses: ["192.0.2.42/24", "2001:db8:1::42/64"],
                  gateways: [changed ? "192.0.2.254" : "192.0.2.1"],
                  dns: [changed ? "192.0.2.54" : "192.0.2.53"], dnsScope: "Interface",
                  media: changed ? "100 Mb/s" : "1 Gb/s", status: "Active", primary: true)
    }
    static func map(_ changed: Bool) -> PortMap {
        let nodes: [PortMap.Station] = [
            .init(id: "mac", name: "This Mac", role: "computer", ip: "192.0.2.42"),
            .init(id: "access", name: "Studio switch", role: "switch", ip: "192.0.2.2", vendor: "Harbor", model: "Edge 24"),
            .init(id: "printer", name: "Print station", role: "printer", ip: "192.0.2.50"),
            .init(id: "nas", name: "Archive NAS", role: "storage", ip: "192.0.2.100"),
            .init(id: "core", name: "Core switch", role: "switch", ip: "192.0.2.3", vendor: "Harbor", model: "Core 8"),
            .init(id: "gw", name: "Studio router", role: "router", ip: changed ? "192.0.2.254" : "192.0.2.1")
        ]
        let links: [PortMap.Link] = [
            .init(a: "access", portA: changed ? "14" : "07", b: "mac", portB: "en8", evidence: "controller"),
            .init(a: "access", portA: "09", b: "printer", portB: "LAN", evidence: "controller"),
            .init(a: "access", portA: "12", b: "nas", portB: "LAN 1", evidence: "controller"),
            .init(a: "access", portA: "24", b: "core", portB: "04", evidence: "lldp"),
            .init(a: "core", portA: "08", b: "gw", portB: "LAN", evidence: "lldp")
        ]
        return PortMap(version: 1, observed: changed ? "2026-01-15T12:00:30Z" : "2026-01-15T12:00:10Z",
                       interface: "en8", nodes: nodes, links: links)
    }
}
