import Foundation

/// Presentation data for the topology. Sources stay separate from the USB journal.
/// Local-only IDs start with a character the port-map decoder rejects.
struct AtlasGraph {
    enum Evidence: String, CaseIterable {
        case observed, controller, lldp, manual, logical, inferred
        var label: String { self == .lldp ? "LLDP" : rawValue.capitalized }
        var explanation: String {
            switch self {
            case .observed: return "Local hardware or interface association"
            case .controller: return "Connection reported by a controller"
            case .lldp: return "Neighbor advertisement"
            case .manual: return "Operator-supplied connection"
            case .logical: return "Routing or virtual relationship"
            case .inferred: return "Unverified and excluded from paths"
            }
        }
    }

    enum Role: String {
        case drive, serial, audio, camera, input, keyboard, peripheral
        case computer, dock, ethernet, wifi, tunnel, interface, router, printer, storage
        case `switch`, unmanaged, ap, pi, server, proxmox, vm, kubernetes, gateway, unknown
        case tailnet, client, container
        init(_ input: String) {
            switch input.lowercased() {
            case "mac", "laptop", "desktop": self = .computer
            case "hub": self = .dock
            case "adapter", "nic": self = .ethernet
            case "vpn": self = .tunnel
            case "wi-fi": self = .wifi
            case "managed", "managed switch": self = .switch
            case "unmanaged switch": self = .unmanaged
            case "access point", "access_point": self = .ap
            case "raspberry pi", "raspberrypi": self = .pi
            case "nas": self = .storage
            case "k8s", "kubernetes node": self = .kubernetes
            case "workload": self = .container
            case "bridge": self = .dock
            case "tailnet device": self = .tailnet
            case "virtual machine": self = .vm
            default: self = Self(rawValue: input.lowercased()) ?? .unknown
            }
        }
        var name: String {
            switch self {
            case .dock: return "Dock or hub"
            case .unmanaged: return "Unmanaged switch"
            case .ap: return "Access point"
            case .pi: return "Raspberry Pi"
            case .vm: return "Virtual machine"
            case .tailnet: return "Tailnet device"
            case .wifi: return "Wi-Fi"
            case .unknown: return "Device"
            default: return rawValue.capitalized
            }
        }
        var isSwitch: Bool { self == .switch || self == .unmanaged }
    }

    struct Fact: Equatable {
        let key, value: String
        init(_ key: String, _ value: String) { self.key = key; self.value = value }
    }

    struct Node: Identifiable {
        let id, name: String
        let role: Role
        let source: String
        var facts = [Fact]()
        var stale = false
        var status: String?
        var caption: String?
        var recordID: UUID?
        var offline: Bool { PortMap.isOffline(status) }
        var online: Bool { ["connected", "online", "active", "running"].contains(status?.lowercased() ?? "") }
        mutating func add(_ key: String, _ value: String?) {
            if let value = value, !value.isEmpty { facts.append(Fact(key, value)) }
        }
    }

    struct Edge: Identifiable {
        var id = 0
        var a, b: String
        var portA = "", portB = ""
        let evidence: Evidence
        var speed: String?
        var stale = false
        var facts = [Fact]()
        var offline = false
        func port(_ id: String) -> String { a == id ? portA : portB }
        func peer(_ id: String) -> String { a == id ? b : a }
    }

    private(set) var nodes: [String: Node] = [:]
    private(set) var order: [String] = []
    private(set) var edges: [Edge] = []
    private(set) var incident: [String: [Int]] = [:]
    let logical: Bool
    let sample: Bool
    private(set) var hasMap = false
    private(set) var attachment = "mac"

    private mutating func add(_ node: Node) {
        guard nodes[node.id] == nil else { return }
        nodes[node.id] = node
        order.append(node.id)
    }
    private mutating func add(_ input: Edge) {
        guard input.a != input.b, nodes[input.a] != nil, nodes[input.b] != nil else { return }
        var edge = input
        edge.id = edges.count
        incident[edge.a, default: []].append(edge.id)
        incident[edge.b, default: []].append(edge.id)
        edges.append(edge)
    }
    func links(_ id: String) -> [Edge] { incident[id, default: []].map { edges[$0] } }

    /// Reject broken, duplicate or cyclic associations instead of drawing a guessed cable.
    static func accessories(_ records: [Record], for name: String, saved: Bool = false) -> [Record] {
        let live = records.filter { $0.connected && (saved || !$0.device.token.isEmpty) }
        let matches = live.filter { $0.device.networks.contains(name) }
        guard matches.count == 1, var current = matches.first else { return [] }
        var chain = [current]
        var seen: Set<UUID> = [current.id]
        while let id = current.parent {
            guard seen.insert(id).inserted, let parent = live.first(where: { $0.id == id }) else { return [] }
            current = parent
            chain.append(parent)
        }
        return chain.reversed()
    }

    private static func hardwareRole(_ d: Device) -> Role {
        if d.kinds.contains(.hub) { return .dock }
        if d.keyboard { return .keyboard }
        if d.kinds.contains(.storage) { return .drive }
        if d.kinds.contains(.camera) { return .camera }
        if d.kinds.contains(.audio) { return .audio }
        if d.kinds.contains(.serial) { return .serial }
        if d.kinds.contains(.hid) { return .input }
        if d.kinds.contains(.network) { return .interface }
        return .peripheral
    }

    /// Keep the network chain separate from sibling accessories. Attach a branch
    /// only when its entire observed ancestry leads back to this Mac.
    private mutating func otherHardware(_ records: [Record], chain: [Record]) {
        let linked = Set(chain.map(\.id))
        let active = records.filter { $0.connected && !$0.device.token.isEmpty }
        let children = Dictionary(grouping: active, by: \.parent)
        var queue = children[nil] ?? []
        var seen = Set<UUID>()
        var index = 0
        while index < queue.count {
            let item = queue[index]
            index += 1
            guard seen.insert(item.id).inserted else { continue }
            queue += children[item.id] ?? []
            if linked.contains(item.id) { continue }
            let d = item.device
            let id = "\u{1f}usb/" + item.id.uuidString
            let upstream = item.parent.map { "\u{1f}usb/" + $0.uuidString } ?? "mac"
            var node = Node(id: id, name: item.name, role: Self.hardwareRole(d), source: d.source,
                            caption: d.link ?? d.functions, recordID: item.id)
            node.add("Vendor", d.vendor)
            node.add("Functions", d.functions)
            node.add("Controller", d.controller)
            node.add("Connection path", d.path)
            node.add("Reported link", d.link)
            node.add("Interfaces", d.networks.joined(separator: ", "))
            add(node)
            add(Edge(a: upstream, b: id, evidence: .observed, speed: d.link,
                     facts: [Fact("Transport", d.transport)]))
        }
    }

    init(link: LinkState, records: [Record], map: PortMap?, notice: SwitchNotice? = nil,
         stale: Bool = false, historical: Bool = false, logical: Bool = false,
         inferred: Bool = true, sample: Bool = false, includeAccessories: Bool = false) {
        self.logical = logical
        self.sample = sample
        var mac = Node(id: "mac", name: "This Mac", role: .computer, source: "macOS",
                       stale: stale, caption: link.id)
        mac.add("Interface", link.kind + " · " + link.id)
        mac.add("Status", link.status)
        mac.add("Media", link.media)
        mac.add("Address", link.addresses.joined(separator: "\n"))
        if logical {
            mac.add("Gateway", link.gateways.joined(separator: "\n"))
            mac.add(link.dnsScope + " DNS", link.dns.joined(separator: "\n"))
        }
        add(mac)

        var anchor = "mac"
        let chain = logical || stale ? [] : Self.accessories(records, for: link.id)
        for record in chain {
            let device = record.device
            let adapter = record.id == chain.last?.id
            let id = "\u{1f}usb/" + record.id.uuidString
            let label = adapter ? [link.id, link.media].filter { !$0.isEmpty }.joined(separator: " · ") : device.link
            let role: Role = adapter ? Role(link.kind) : Self.hardwareRole(device)
            var node = Node(id: id, name: record.name, role: role, source: device.source,
                            status: adapter ? link.status : nil, caption: label, recordID: record.id)
            node.add("Vendor", device.vendor)
            node.add("USB path", device.path)
            node.add("USB link", device.link)
            if adapter {
                node.add("Interface", link.id)
                node.add("Media", link.media)
                node.add("Address", link.addresses.joined(separator: "\n"))
            }
            add(node)
            add(Edge(a: anchor, b: id, evidence: .observed, speed: device.link,
                     facts: [Fact("Transport", device.transport)]))
            anchor = id
        }
        if chain.isEmpty {
            let role = Role(link.kind)
            let interface = Node(id: "\u{1f}interface", name: link.kind + " · " + link.id,
                                 role: role == .unknown ? .interface : role, source: "macOS",
                                 facts: mac.facts, stale: stale, status: link.status,
                                 caption: link.media.isEmpty ? link.status : link.media)
            add(interface)
            add(Edge(a: anchor, b: interface.id, evidence: .observed, stale: stale))
            anchor = interface.id
        }

        if includeAccessories && !logical && !stale { otherHardware(records, chain: chain) }
        attachment = anchor
        if let map = map, map.matches(link) {
            hasMap = true
            if !stale && !historical, let vlan = map.node("mac")?.vlan { nodes[anchor]?.add("VLAN", vlan) }
            let allEndpoints = Set(map.links.flatMap { [$0.a, $0.b] })
            let visible = map.links.filter { (logical || $0.evidence != "logical") && (inferred || $0.evidence != "inferred") }
            let included = Set(visible.flatMap { [$0.a, $0.b] })
            for station in map.nodes where station.id != "mac" {
                // Keep isolates, but omit guests whose only edges were filtered.
                if allEndpoints.contains(station.id) && !included.contains(station.id) { continue }
                if !logical && Role(station.role) == .tailnet { continue }
                var node = Node(id: station.id, name: station.name, role: Role(station.role),
                                source: "Port map", stale: historical || stale, status: station.availability)
                node.add("Address", station.ip)
                node.add("Product", [station.vendor, station.model].compactMap { $0 }.joined(separator: " "))
                if node.role == .unknown { node.add("Role", station.role) }
                node.add("VLAN", station.vlan)
                node.add("Firmware", station.firmware)
                node.add("Advisory", station.advisory)
                node.add("Reported", map.observed)
                add(node)
            }
            let offline = PortMap.Offline(map)
            for item in visible {
                guard let evidence = Evidence(rawValue: item.evidence) else { continue }
                // The report may describe another interface on this Mac.
                if (item.a == "mac" || item.b == "mac") && item.port("mac") != link.id { continue }
                let a = item.a == "mac" && item.portA == link.id ? anchor : item.a
                let b = item.b == "mac" && item.portB == link.id ? anchor : item.b
                var facts = [Fact]()
                if (a == anchor || b == anchor) && !link.media.isEmpty {
                    facts.append(Fact("Local media", link.media))
                }
                let unavailable = item.reported && offline.contains(item)
                if unavailable { facts.append(Fact("Attachment", "Unverified · device or port offline")) }
                if let vlan = item.vlan { facts.append(Fact("VLAN", vlan)) }
                if let poe = item.poe { facts.append(Fact("PoE", poe)) }
                if let utilization = item.utilization { facts.append(Fact("Utilization", utilization)) }
                add(Edge(a: a, b: b, portA: item.portA, portB: item.portB,
                         evidence: evidence, speed: item.speed, stale: historical || stale, facts: facts, offline: unavailable))
            }
        }
        if let notice = notice {
            var peer = Node(id: "\u{1f}notice", name: notice.system.isEmpty ? "LLDP neighbor" : notice.system,
                            role: .unknown, source: "Local LLDP", stale: stale, caption: notice.port)
            peer.add("Description", notice.description)
            add(peer)
            if !hasMap { attachment = peer.id }
            add(Edge(a: anchor, b: peer.id, portA: link.id, portB: notice.port, evidence: .lldp, stale: stale))
        }
        // An IP route has no authority over the cable diagram, even when a
        // station in the file advertises the same address as the gateway.
        if logical {
            for (i, ip) in link.gateways.enumerated() {
                let node = Node(id: "\u{1f}route/\(i)", name: "Gateway", role: .gateway, source: "macOS route",
                                facts: [Fact("Address", ip), Fact("Interface", link.id)], stale: stale, caption: ip)
                add(node)
                add(Edge(a: anchor, b: node.id, evidence: .logical, stale: stale))
            }
        }
    }

    func matches(_ query: String) -> [String] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return order }
        return order.filter { id in
            guard let node = nodes[id] else { return false }
            var fields = [node.name, node.role.name, node.source, node.status ?? ""]
            fields += node.facts.map(\.value)
            for edge in links(id) {
                let port = edge.port(id)
                if !port.isEmpty { fields += [port, "Port " + port] }
                fields += [edge.speed ?? "", edge.evidence.label]
                fields += edge.facts.map(\.value)
            }
            return fields.contains { $0.localizedCaseInsensitiveContains(text) }
        }
    }
}
