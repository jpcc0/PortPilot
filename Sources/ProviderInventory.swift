import Foundation
import CryptoKit

// A port may be empty. Its presence, VLAN or PoE state never creates a peer.
struct ProviderPort: Identifiable {
    let device: String
    let name: String
    var state: String?
    var speed: String?
    var vlan: String?
    var poe: String?
    var utilization: String?
    var uplink = false
    var trunk: Bool?
    var aggregate: Bool?
    var id: String { device + "/" + name }
    var summary: String {
        [uplink ? "Uplink" : nil, state, speed, vlan.map { "VLAN " + $0 }, poe.map { "PoE " + $0 }, utilization]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

struct ProviderInventory {
    var observed = Date()
    var scope: String?
    var provider: String?
    // Current APIs list what this user can see right now. Even a terminal
    // page cannot prove that privileges and controller visibility are unchanged.
    var complete = false
    var devices = [PortMap.Station]()
    var links = [PortMap.Link]()
    var ports = [ProviderPort]()
    var notes = [String]()
    var wired = Set<String>()
    var adopted = Set<String>() // UniFi detail is explicitly requested by opaque ID
    var account: String?
    var baseScope: String?
    var lastSeen = [String: String]() // informational only, never an availability transition

    static func sample(_ map: PortMap) -> ProviderInventory {
        var items = ProviderInventory(observed: ISO8601DateFormatter().date(from: map.observed) ?? .distantPast,
                                      scope: map.scope, provider: map.provider, complete: map.complete == true,
                                      devices: map.nodes, links: map.links)
        if let ports = map.ports {
            items.ports = ports.map { ProviderPort(device: $0.device, name: $0.name, state: $0.state,
                                                    speed: $0.speed, vlan: $0.vlan, poe: $0.poe,
                                                    utilization: $0.utilization, uplink: $0.uplink == true) }
            return items
        }
        var seen = Set<String>()
        for unit in map.nodes where unit.role == "switch" {
            for edge in map.links(at: unit.id) where edge.reported {
                let port = ProviderPort(device: unit.id, name: edge.port(unit.id), speed: edge.speed,
                                        vlan: edge.vlan, poe: edge.poe, utilization: edge.utilization)
                if seen.insert(port.id).inserted { items.ports.append(port) }
            }
        }
        return items
    }

    func candidate(on link: LinkState) -> PortMap.Station? {
        guard link.kind == "Ethernet", link.status == "Active", let ip = link.ipv4?.components(separatedBy: "/").first else { return nil }
        let matches = devices.filter { $0.ip == ip }
        guard matches.count == 1, let client = matches.first, wired.contains(client.id),
              client.ambiguous != true,
              links.filter({ $0.a == client.id || $0.b == client.id }).count == 1,
              let edge = links.first(where: { $0.b == client.id && $0.evidence == "controller" }),
              edge.trunk != true, edge.aggregate != true,
              links.filter({ ($0.a == edge.a || $0.b == edge.a) && $0.port(edge.a) == edge.portA }).count == 1,
              !ports.contains(where: {
                  ($0.uplink || $0.trunk == true || $0.aggregate == true) && $0.device == edge.a && $0.name == edge.portA
              }) else {
            return nil
        }
        return client
    }

    func validatedMap(on link: LinkState, confirmClient: Bool) async throws -> PortMap {
        try Task.checkCancellation()
        return try map(on: link, confirmClient: confirmClient)
    }

    func map(on link: LinkState, confirmClient: Bool) throws -> PortMap {
        guard let ip = link.addresses.first(where: { !$0.contains(":") }) ?? link.addresses.first,
              !devices.isEmpty else { throw ProviderIssue.format }
        let localIP = ip.components(separatedBy: "/")[0]
        var local = PortMap.Station(id: "mac", name: "This Mac", role: "computer", ip: localIP)
        var nodes = devices
        var edges = links
        if confirmClient {
            guard let client = candidate(on: link) else { throw ProviderIssue.changed }
            local.vlan = client.vlan
            nodes.removeAll { $0.id == client.id }
            for i in edges.indices {
                if edges[i].a == client.id { edges[i].a = "mac"; edges[i].portA = link.id }
                if edges[i].b == client.id { edges[i].b = "mac"; edges[i].portB = link.id }
            }
        }
        let rows = ports.map { PortMap.Port(device: $0.device, name: $0.name, state: $0.state, speed: $0.speed,
                                             vlan: $0.vlan, poe: $0.poe, utilization: $0.utilization, uplink: $0.uplink) }
        let snapshot = PortMap(version: 1, observed: ISO8601DateFormatter().string(from: observed),
                               interface: link.id, nodes: [local] + nodes, links: edges,
                               scope: scope, complete: complete, ports: rows.isEmpty ? nil : rows, provider: provider)
        return try PortMap.decode(JSONEncoder().encode(snapshot))
    }
}

// Untrusted JSON is reduced to an allowlist of scalar display fields and exact identifiers.
typealias ProviderRow = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func providerValue(_ field: String) -> String? {
        if let text = self[field] as? String { return text }
        if let number = self[field] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            return number.stringValue
        }
        return nil
    }

    func field(_ key: String) -> String? {
        guard let raw = providerValue(key) else { return nil }
        let value = clean(raw)
        return value.isEmpty ? nil : value
    }

    // Do not join records on truncated or normalized identifiers.
    func exact(_ key: String) -> String? {
        guard let raw = providerValue(key), !raw.isEmpty, raw == clean(raw) else { return nil }
        return raw
    }

    func flag(_ key: String) -> Bool? {
        if let value = self[key] as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() { return value.boolValue }
        switch self[key] as? String {
        case "true": return true
        case "false": return false
        default: return nil
        }
    }

    func rows(_ key: String) throws -> [ProviderRow] {
        guard let rows = self[key] as? [ProviderRow] else { throw ProviderIssue.format }
        return rows
    }
}

final class ProviderReader {
    private let credential: ProviderCredential
    private let exchange: ProviderExchange
    private var count = 0
    private var remaining = 8_388_608
    private let start = ProcessInfo.processInfo.systemUptime
    private var ids = Set<String>()
    private var portIDs = Set<String>()
    var result = ProviderInventory()
    var profile: ProviderProfile { credential.profile }

    init(_ credential: ProviderCredential, exchange: @escaping ProviderExchange) {
        self.credential = credential
        self.exchange = exchange
    }

    static func fetch(_ profile: ProviderProfile) async throws -> ProviderInventory {
        let credential = try await ProviderKeychain.load(profile.kind, label: profile.label)
        guard credential.profile == profile else { throw ProviderIssue.changed }
        return try await ProviderReader(credential, exchange: ProviderHTTP.read).read()
    }

    static func fetchUniFi(_ id: String, from previous: ProviderInventory) async throws -> ProviderInventory {
        guard previous.adopted.contains(id) else { throw ProviderIssue.changed }
        let credential = try await ProviderKeychain.load(.unifi, label: previous.account)
        guard credential.profile.inventoryScope() == previous.baseScope else { throw ProviderIssue.changed }
        return try await ProviderReader(credential, exchange: ProviderHTTP.read).read(selection: id)
    }

    func read(selection: String? = nil) async throws -> ProviderInventory {
        try Task.checkCancellation()
        guard selection == nil || profile.kind == .unifi else { throw ProviderIssue.scope }
        result.baseScope = profile.inventoryScope()
        result.scope = profile.inventoryScope(selection: selection ?? "")
        result.account = profile.label
        result.provider = [profile.kind.rawValue, profile.label].compactMap { $0 }.joined(separator: " · ")
        switch profile.kind {
        case .unifi: try await unifi(selection: selection)
        case .meraki: try await meraki()
        case .mikrotik: try await mikrotik()
        case .omada: try await omada()
        case .aruba: try await aruba()
        case .proxmox: try await proxmox()
        case .tailscale: try await tailscale()
        case .kubernetes: try await kubernetes()
        case .homeAssistant: return try await HomeAssistantInventory.fetch(credential)
        }
        try Task.checkCancellation()
        return result
    }

    func get(_ path: [String], _ query: [String: String] = [:]) async throws -> Any {
        try Task.checkCancellation()
        guard count < 24, ProcessInfo.processInfo.systemUptime - start < 60 else { throw ProviderIssue.limit }
        count += 1
        let request = try credential.request(path, query: query.keys.sorted().map { URLQueryItem(name: $0, value: query[$0]) })
        let (response, data) = try await exchange(request)
        try Task.checkCancellation()
        try ProviderHTTP.validate(response, request: request)
        guard data.count <= ProviderHTTP.responseLimit, data.count <= remaining else { throw ProviderIssue.limit }
        remaining -= data.count
        guard let object = try? JSONSerialization.jsonObject(with: data) else { throw ProviderIssue.format }
        return object
    }

    // Build page numbers locally. Never use a URL, query, header or cursor from a response.
    func pages(_ path: [String], field: String, parameters: [String: String] = [:]) async throws -> [ProviderRow] {
        var rows = [ProviderRow]()
        var expected: Int?
        for page in 1...6 {
            var query = parameters
            if profile.kind == .omada {
                query["page"] = String(page)
                query["pageSize"] = "100"
            } else {
                query["offset"] = String(rows.count)
                query["limit"] = "100"
            }
            guard var body = try await get(path, query) as? ProviderRow else { throw ProviderIssue.format }
            if profile.kind == .omada {
                guard body.exact("errorCode") == "0", let payload = body["result"] as? ProviderRow else {
                    throw ProviderIssue.format
                }
                body = payload
            }
            let items = try body.rows(field)
            rows += items
            guard rows.count <= 511 else { throw ProviderIssue.limit }
            let total = body.exact("totalCount") ?? body.exact("totalRows") ?? body.exact("total")
            if let total {
                guard let n = Int(total), n >= rows.count, expected == nil || expected == n else { throw ProviderIssue.format }
                guard n <= 511 else { throw ProviderIssue.limit }
                expected = n
            } else if ["totalCount", "totalRows", "total"].contains(where: { body[$0] != nil }) {
                throw ProviderIssue.format
            }
            if let expected {
                if expected == rows.count { return rows }
                guard !items.isEmpty else { throw ProviderIssue.format }
            } else if items.count < 100 { return rows }
        }
        throw ProviderIssue.limit
    }

    // Native keys stay out of exported graphs and baselines. Scope the stable ID to the controller.
    func id(_ category: String, _ key: String) -> String {
        let input = [profile.inventoryScope(), category, key].joined(separator: "\0")
        return "inventory-" + SHA256.hash(data: Data(input.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    func add(_ station: PortMap.Station) throws {
        guard ids.insert(station.id).inserted else { throw ProviderIssue.format }
        guard ids.count <= 511 else { throw ProviderIssue.limit }
        result.devices.append(station)
    }

    func port(_ value: ProviderPort) throws {
        guard portIDs.insert(value.id).inserted else { throw ProviderIssue.format }
        guard portIDs.count <= 4096 else { throw ProviderIssue.limit }
        result.ports.append(value)
    }

    func connect(_ a: String, _ portA: String, _ b: String, _ portB: String,
                 evidence: String, vlan: String? = nil, metrics: ProviderPort? = nil) throws {
        guard a != b, ids.contains(a), ids.contains(b) else { throw ProviderIssue.format }
        guard result.links.count < 1024 else { throw ProviderIssue.limit }
        result.links.append(.init(a: a, portA: portA, b: b, portB: portB, evidence: evidence,
                                  speed: metrics?.speed, vlan: vlan ?? metrics?.vlan,
                                  poe: metrics?.poe, utilization: metrics?.utilization,
                                  trunk: metrics?.trunk, aggregate: metrics?.aggregate))
    }

    func assignment(_ client: PortMap.Station, device: String?, port: String?) throws {
        guard let device = device, let name = port, ids.contains(device), name != "0", name != "-" else { return }
        let metrics = result.ports.first { $0.device == device && $0.name == name }
        guard metrics?.state != "Disconnected", metrics?.state != "Disabled", metrics?.state != "Down" else { return }
        try connect(device, name, client.id, "Client", evidence: "controller", vlan: client.vlan, metrics: metrics)
        result.wired.insert(client.id)
    }
}

extension ProviderInventory {
    struct Target: Equatable {
        let id: String
        var logical: Bool?
    }

    // A logical edge elsewhere in an inventory must not hide the selected switch.
    func destination(in map: PortMap, kind: ProviderKind?, requested: Target?) -> Target {
        let first = map.links.first(where: { $0.reported })?.a ?? map.links.first?.a ?? devices.first?.id ?? "mac"
        let preferred = requested?.id ?? (map.entry == "mac" ? first : map.entry)
        let id = map.node(preferred) == nil ? "mac" : preferred
        let edges = map.links(at: id)
        let virtual = kind == .tailscale || kind == .proxmox || kind == .kubernetes || kind == .homeAssistant ||
            (!edges.isEmpty && edges.allSatisfy { $0.evidence == "logical" })
        return Target(id: id, logical: requested?.logical ?? virtual)
    }
}
