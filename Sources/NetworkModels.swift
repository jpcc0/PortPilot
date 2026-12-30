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
    // Optional additions keep existing network baselines readable.
    var primaryIPv4: Bool?
    var primaryIPv6: Bool?
    var defaultGateways: [String]?
    var serviceOrder: Int?
    var ipv4Method: String?
    var ipv6Method: String?
    var vpn: String?
    var duplex: String?
    var mtu: Int?
    var wifiSecurity: String?
    var firewall: String?

    // Live inspector details stay out of saved networks.
    var maskedMAC: String?
    var manufacturer: String?
    var lease: Lease?
    struct Lease: Equatable {
        var server: String?
        var start: Date?
        var expiration: Date?
    }
    private enum CodingKeys: String, CodingKey {
        case id, kind, addresses, gateways, dns, dnsScope, media, status, primary
        case primaryIPv4, primaryIPv6, defaultGateways, serviceOrder, ipv4Method, ipv6Method
        case vpn, duplex, mtu, wifiSecurity, firewall
    }
    var ipv4: String? { addresses.first { !$0.contains(":") } }
    var address: String { ipv4 ?? addresses.first ?? "No address" }
    var anchor: String {
        [id, kind, status, vpn ?? "", address, gateways.joined(separator: ",")].joined(separator: "|")
    }
    var primaryRoute: String? {
        if primaryIPv4 == true && primaryIPv6 == true { return "IPv4 and IPv6" }
        if primaryIPv4 == true { return "IPv4" }
        if primaryIPv6 == true { return "IPv6" }
        if primaryIPv4 == nil && primaryIPv6 == nil { return nil }
        return "No primary route reported"
    }
    func addresses(ipv6: Bool) -> String {
        addresses.filter { $0.contains(":") == ipv6 }.sorted().joined(separator: ", ")
    }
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
struct PortMap: Codable, Equatable {
    struct Station: Codable, Identifiable, Equatable {
        var id: String
        var name: String
        var role: String
        var ip: String?
        var vendor: String?
        var model: String?
        var firmware: String?
        var availability: String?
        var advisory: String?
        var vlan: String?
        var ambiguous: Bool?
        var area: String?
        var services: [String]?
    }
    struct Port: Codable, Equatable {
        var device: String
        var name: String
        var state: String?
        var speed: String?
        var vlan: String?
        var poe: String?
        var utilization: String?
        var uplink: Bool?
    }
    struct Link: Codable, Equatable {
        var a: String
        var portA: String
        var b: String
        var portB: String
        var evidence: String
        var speed: String?
        var vlan: String?
        var poe: String?
        var utilization: String?
        var trunk: Bool?
        var aggregate: Bool?
        var reported: Bool { evidence == "controller" || evidence == "lldp" }
        func neighbor(of id: String) -> String? { id == a ? b : (id == b ? a : nil) }
        func port(_ id: String) -> String { id == a ? portA : portB }
    }
    var version: Int
    var observed: String
    var interface: String
    var nodes: [Station]
    var links: [Link]
    // Scope identifies a source, account, site and inventory selection. A missing
    // scope on a legacy map never implies it belongs to the next map we read.
    var scope: String? = nil
    var complete: Bool? = nil
    var ports: [Port]? = nil
    var provider: String? = nil
    var date: Date? {
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: observed) { return date }
        iso.formatOptions.insert(.withFractionalSeconds)
        return iso.date(from: observed)
    }
    func node(_ id: String) -> Station? { nodes.first { $0.id == id } }
    func links(at id: String) -> [Link] { links.filter { $0.a == id || $0.b == id } }
    var entry: String {
        let direct = links(at: "mac").filter { $0.reported && $0.port("mac") == interface }
        if direct.count == 1, let name = direct.first?.neighbor(of: "mac") { return name }
        return "mac"
    }
    var attachment: String? {
        guard entry != "mac", let target = node(entry), let edge = links(at: "mac").first(where: {
            $0.neighbor(of: "mac") == target.id && $0.reported && $0.port("mac") == interface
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
            for edge in links(at: current) where edge.reported {
                if current == "mac" && edge.port(current) != interface { continue }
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
        guard map.version == 1, safe(map.observed), map.date != nil, safe(map.interface),
              [map.provider, map.scope].compactMap({ $0 }).allSatisfy(safe),
              (map.ports?.count ?? 0) <= 4096,
              (1...512).contains(map.nodes.count), map.links.count <= 1024,
              map.nodes.count == ids.count, ids.contains("mac"), map.node("mac")?.ip != nil else { throw Invalid.malformed }
        for device in map.nodes {
            let values = [device.id, device.name, device.role] + [device.vendor, device.model, device.ip, device.firmware, device.availability, device.advisory, device.vlan, device.area].compactMap { $0 }
            let services = device.services ?? []
            guard services.count <= 256, services.allSatisfy(safe), Set(services).count == services.count else {
                throw Invalid.malformed
            }
            guard values.allSatisfy(safe) else { throw Invalid.malformed }
        }
        var portIDs = Set<String>()
        for port in map.ports ?? [] {
            guard ids.contains(port.device), safe(port.name),
                  portIDs.insert(port.device + "\u{1f}" + port.name).inserted,
                  [port.state, port.speed, port.vlan, port.poe, port.utilization].compactMap({ $0 }).allSatisfy(safe)
            else { throw Invalid.malformed }
        }
        for e in map.links {
            guard e.a != e.b, ids.contains(e.a), ids.contains(e.b), safe(e.portA), safe(e.portB),
                  ["lldp", "controller", "inferred", "logical", "manual"].contains(e.evidence),
                  [e.speed, e.vlan, e.poe, e.utilization].compactMap({ $0 }).allSatisfy(safe) else { throw Invalid.malformed }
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
    var infrastructure: PortMap? = nil
    var interfaces: [String]? = nil
    var environmentID: UUID? = nil
    var sessionID: UUID? = nil
    var neighborDate: Date? = nil
    var servicesDate: Date? = nil

    struct Change {
        var field: String
        var old: String
        var new: String
        var key: String? = nil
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
        compare("IPv4 / prefix", old.link.addresses(ipv6: false), link.addresses(ipv6: false))
        compare("Gateway", old.link.gateways.joined(separator: ", "), link.gateways.joined(separator: ", "))
        if old.link.gateways == link.gateways {
            compare("Default gateway", old.link.defaultGateways?.joined(separator: ", "), link.defaultGateways?.joined(separator: ", "))
        }
        if old.link.dnsScope == link.dnsScope {
            compare("DNS servers", old.link.dns.joined(separator: ", "), link.dns.joined(separator: ", "))
        } else {
            compare("DNS source", old.link.dnsScope, link.dnsScope)
        }
        compare("IPv6 / prefix", old.link.addresses(ipv6: true), link.addresses(ipv6: true))
        if old.link.primaryRoute != nil {
            compare("Primary route", old.link.primaryRoute, link.primaryRoute)
        } else {
            // Original baselines only recorded the combined primary flag.
            compare("Primary route", old.link.primary ? "Primary" : "Secondary", link.primary ? "Primary" : "Secondary")
        }
        compare("Active interfaces", old.interfaces?.joined(separator: ", "), interfaces?.joined(separator: ", "))
        compare("Firewall", old.link.firewall, link.firewall)
        compare("Wi-Fi security", old.link.wifiSecurity, link.wifiSecurity)
        let earlierVPN = old.link.kind == "Tunnel" && old.link.vpn == nil ? "Unconfirmed tunnel" : old.link.vpn
        compare("VPN", earlierVPN, link.vpn)
        compare("Duplex", old.link.duplex, link.duplex)
        compare("MTU", old.link.mtu.map(String.init), link.mtu.map(String.init))
        compare("Service priority", old.link.serviceOrder.map(String.init), link.serviceOrder.map(String.init))
        compare("Address method", old.link.ipv4Method, link.ipv4Method)
        compare("IPv6 method", old.link.ipv6Method, link.ipv6Method)
        compare("LLDP neighbor", old.neighbor, neighbor)
        compare("Reported switch port", old.attachment, attachment)
        if let before = old.infrastructure, let now = infrastructure {
            for current in now.nodes.sorted(by: { $0.id < $1.id }) {
                guard let previous = before.node(current.id) else {
                    changes.append(Change(field: "Infrastructure added", old: "Absent from report", new: current.name))
                    continue
                }
                compare("Firmware · " + current.name, previous.firmware, current.firmware)
                compare("Availability · " + current.name, previous.availability, current.availability)
                compare("VLAN · " + current.name, previous.vlan, current.vlan)
            }
            for previous in before.nodes where now.node(previous.id) == nil {
                changes.append(Change(field: "Missing from inventory", old: previous.name, new: "Absent from report"))
            }
            for edge in now.links where edge.reported {
                let pairs = before.links(at: edge.a).filter { $0.reported && $0.neighbor(of: edge.a) == edge.b }
                guard pairs.count == 1, let previous = pairs.first else { continue }
                let label = now.node(edge.a)?.name ?? "Station"
                compare("VLAN · " + label, previous.vlan, edge.vlan)
                compare("Port speed · " + label, previous.speed, edge.speed)
                if ![edge.a, edge.b].contains("mac") {
                    compare("Port assignment · " + label, previous.port(edge.a) + " ↔ " + previous.port(edge.b), edge.portA + " ↔ " + edge.portB)
                }
            }
        }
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
        if !old.link.addresses(ipv6: true).isEmpty && link.addresses(ipv6: true).isEmpty { fields.append("IPv6") }
        if !old.link.gateways.isEmpty && link.gateways.isEmpty { fields.append("gateway") }
        else if old.link.defaultGateways?.isEmpty == false && link.defaultGateways?.isEmpty != false { fields.append("default gateway") }
        if !old.link.dns.isEmpty && link.dns.isEmpty { fields.append("DNS") }
        if !old.link.media.isEmpty && link.media.isEmpty { fields.append("link speed") }
        if old.link.primaryRoute != nil && link.primaryRoute == nil { fields.append("primary route") }
        if old.link.serviceOrder != nil && link.serviceOrder == nil { fields.append("service priority") }
        if old.link.ipv4Method != nil && link.ipv4Method == nil { fields.append("IPv4 method") }
        if old.link.ipv6Method != nil && link.ipv6Method == nil { fields.append("IPv6 method") }
        if old.link.firewall != nil && link.firewall == nil { fields.append("firewall") }
        if old.link.wifiSecurity != nil && link.wifiSecurity == nil { fields.append("Wi-Fi security") }
        if old.link.vpn != nil && link.vpn == nil { fields.append("VPN") }
        if old.link.duplex != nil && link.duplex == nil { fields.append("duplex") }
        if old.link.mtu != nil && link.mtu == nil { fields.append("MTU") }
        if (old.attachment != nil && attachment == nil) || (old.infrastructure != nil && infrastructure == nil) {
            fields.append("controller map")
        }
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
        var nodes: [PortMap.Station] = [
            .init(id: "mac", name: "MacBook Pro", role: "computer", ip: "192.0.2.42"),
            .init(id: "access", name: "Studio switch", role: "switch", ip: "192.0.2.2", vendor: "Harbor", model: "Edge 24", firmware: "3.4.2", availability: "Online"),
            .init(id: "printer", name: "Print station", role: "printer", ip: "192.0.2.50"),
            .init(id: "nas", name: "Archive NAS", role: "storage", ip: "192.0.2.100"),
            .init(id: "core", name: "Core switch", role: "switch", ip: "192.0.2.3", vendor: "Harbor", model: "Core 8"),
            .init(id: "gw", name: "Studio router", role: "router", ip: changed ? "192.0.2.254" : "192.0.2.1")
        ]
        var links: [PortMap.Link] = [
            .init(a: "access", portA: changed ? "14" : "07", b: "mac", portB: "en8", evidence: "controller"),
            .init(a: "access", portA: "09", b: "printer", portB: "LAN", evidence: "controller"),
            .init(a: "access", portA: "12", b: "nas", portB: "LAN 1", evidence: "controller"),
            .init(a: "access", portA: "24", b: "core", portB: "04", evidence: "lldp"),
            .init(a: "core", portA: "08", b: "gw", portB: "LAN", evidence: "lldp")
        ]
        links[0].vlan = "20"
        links[3].speed = "10 Gb/s"
        links[4].speed = "10 Gb/s"
        for n in 1...4 {
            let id = "pi" + String(n)
            nodes.append(.init(id: id, name: "Pi " + String(n), role: "pi", ip: "192.0.2." + String(n+60), vendor: "Raspberry Pi", model: "5", availability: "Online"))
            links.append(.init(a: "access", portA: "0" + String(n), b: id, portB: "eth0", evidence: "controller", speed: "1 Gb/s", vlan: "20"))
        }
        nodes += [
            .init(id: "ap", name: "Studio AP", role: "ap", ip: "192.0.2.12", availability: "Online"),
            .init(id: "proxmox", name: "Proxmox host", role: "proxmox", ip: "192.0.2.15", availability: "Online"),
            .init(id: "vm1", name: "Build VM", role: "vm", ip: "192.0.2.16"),
            .init(id: "k8s", name: "Kubernetes", role: "kubernetes", ip: "192.0.2.17")
        ]
        links += [
            .init(a: "access", portA: "18", b: "ap", portB: "LAN", evidence: "controller", speed: "1 Gb/s", poe: "8 W", utilization: "21%"),
            .init(a: "core", portA: "02", b: "proxmox", portB: "eno1", evidence: "controller", speed: "10 Gb/s"),
            .init(a: "proxmox", portA: "VM", b: "vm1", portB: "Guest", evidence: "logical"),
            .init(a: "proxmox", portA: "VM", b: "k8s", portB: "Guest", evidence: "logical")
        ]
        return PortMap(version: 1, observed: changed ? "2026-01-15T12:00:30Z" : "2026-01-15T12:00:10Z",
                       interface: "en8", nodes: nodes, links: links, scope: "sample.lab", complete: true, provider: "Lab controller")
    }
}
