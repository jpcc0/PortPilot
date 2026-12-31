import Foundation

extension PortMap {
    struct Socket: Hashable {
        var device: String
        var name: String
    }

    static func isOffline(_ state: String?) -> Bool {
        ["down", "disconnected", "offline", "inactive", "disabled", "stopped"].contains(state?.lowercased() ?? "")
    }

    /// A reported edge cannot verify an attachment when either endpoint is down.
    struct Offline {
        private let devices: Set<String>
        private let ports: Set<Socket>

        init(_ map: PortMap) {
            devices = Set(map.nodes.filter { isOffline($0.availability) }.map(\.id))
            ports = Set((map.ports ?? []).filter { isOffline($0.state) }.map { Socket(device: $0.device, name: $0.name) })
        }

        func contains(_ link: Link) -> Bool {
            devices.contains(link.a) || devices.contains(link.b) ||
                ports.contains(Socket(device: link.a, name: link.portA)) ||
                ports.contains(Socket(device: link.b, name: link.portB))
        }
    }

    struct Assignment {
        enum Kind { case moved, added, removed, unknown, conflicting, offline, unchanged }
        var kind: Kind
        var client: Socket
        var old: Socket?
        var new: Socket?
        fileprivate var previous: Link?
        fileprivate var current: Link?
    }

    private var switches: Set<String> {
        Set(nodes.filter { ["switch", "managed switch", "unmanaged switch"].contains($0.role.lowercased()) }.map(\.id))
    }

    // A rate on a switch trunk belongs to the exact pair of reported sockets.
    // Comparing by device IDs alone would mix up parallel links.
    fileprivate var uplinks: [String: [Link]] {
        let units = switches.subtracting(nodes.filter { $0.ambiguous == true }.map(\.id))
        let offline = Offline(self)
        return Dictionary(grouping: links.filter {
            $0.reported && units.contains($0.a) && units.contains($0.b) && !offline.contains($0)
        }) { link in
            let ids = [link.a, link.b].sorted()
            return [ids[0], link.port(ids[0]), ids[1], link.port(ids[1])].joined(separator: "\u{1f}")
        }
    }

    // Use station IDs and the client's interface, never the display name, IP or
    // direction of a diagram edge. A switch-to-switch path isn't a client.
    private struct Index {
        var paths = [Socket: [Socket: Link]]()
        var uncertain = Set<Socket>()
        var conflicting = Set<Socket>()
        var offline = Set<Socket>()

        init(_ map: PortMap) {
            let switches = map.switches
            let unavailable = Offline(map)
            let ambiguous = Set(map.nodes.filter { $0.ambiguous == true }.map(\.id))
            let uplinks = Set((map.ports ?? []).filter { $0.uplink == true }.map { Socket(device: $0.device, name: $0.name) })
            var occupants = [Socket: Set<Socket>]()
            for link in map.links {
                let aSwitch = switches.contains(link.a)
                let bSwitch = switches.contains(link.b)
                guard aSwitch || bSwitch else { continue }
                let a = Socket(device: link.a, name: link.portA)
                let b = Socket(device: link.b, name: link.portB)
                if link.reported {
                    if aSwitch { occupants[a, default: []].insert(b) }
                    if bSwitch { occupants[b, default: []].insert(a) }
                }
                guard aSwitch != bSwitch else { continue }
                let peer = aSwitch ? b : a
                let outlet = aSwitch ? a : b
                if peer.device == "mac" && peer.name != map.interface { continue }
                if link.reported && unavailable.contains(link) {
                    offline.insert(peer)
                    uncertain.insert(peer)
                    continue
                }
                guard !["", "?", "-", "unknown"].contains(outlet.name.lowercased()),
                      link.reported, link.aggregate != true, link.trunk != true, !uplinks.contains(outlet),
                      !ambiguous.contains(peer.device), !ambiguous.contains(outlet.device) else {
                    uncertain.insert(peer)
                    continue
                }
                if let other = paths[peer]?[outlet], other.speed != link.speed || other.vlan != link.vlan {
                    conflicting.insert(peer)
                }
                paths[peer, default: [:]][outlet] = link
            }
            for peers in occupants.values where peers.count > 1 { uncertain.formUnion(peers) }
            for (peer, choices) in paths where choices.count > 1 { conflicting.insert(peer) }
        }
    }

    var offlineAttachment: Bool {
        let offline = Offline(self)
        return links(at: "mac").contains { $0.reported && $0.port("mac") == interface && offline.contains($0) }
    }

    var reportedSwitch: Socket? {
        let peer = Socket(device: "mac", name: interface)
        let index = Index(self)
        guard !index.uncertain.contains(peer), !index.conflicting.contains(peer) else { return nil }
        return index.paths[peer]?.keys.first
    }

    func sharesScope(with old: PortMap) -> Bool {
        scope?.isEmpty == false && scope == old.scope && provider == old.provider
    }

    func assignments(from old: PortMap) -> [Assignment] {
        let a = Index(old), b = Index(self)
        let shared = sharesScope(with: old)
        let exhaustive = shared && complete == true && old.complete == true
        let peers = Set(a.paths.keys).union(b.paths.keys).union(a.uncertain).union(b.uncertain)
        return peers.sorted { ($0.device, $0.name) < ($1.device, $1.name) }.map { peer in
            let before = a.paths[peer]?.first
            let after = b.paths[peer]?.first
            let legacy = scope == nil && old.scope == nil && provider == old.provider && peer.device == "mac"
                && before?.key.device == after?.key.device
            var item = Assignment(kind: .unknown, client: peer)
            guard shared || legacy else { return item }
            if a.offline.contains(peer) || b.offline.contains(peer) {
                item.kind = .offline
                return item
            }
            if a.conflicting.contains(peer) || b.conflicting.contains(peer) {
                item.kind = .conflicting
                return item
            }
            guard !a.uncertain.contains(peer), !b.uncertain.contains(peer) else { return item }
            item.old = before?.key
            item.new = after?.key
            item.previous = before?.value
            item.current = after?.value
            if let before = item.old, let after = item.new {
                item.kind = before == after ? .unchanged : .moved
            } else if exhaustive {
                item.kind = before == nil ? .added : .removed
            }
            return item
        }
    }
}

// Recovery requires the very same fact to be measured again. The absence of a
// difference (permission missing, partial read, new scope) isn't a measurement.
struct SnapshotComparison {
    var changes = [NetworkSnapshot.Change]()
    var confirmed = Set<String>()
    var missing = Set<String>()

    mutating func compare(_ field: String, _ old: String?, _ new: String?, key: String? = nil) {
        guard let old, !old.isEmpty else { return }
        guard let new, !new.isEmpty else {
            if key != nil { missing.insert((field.components(separatedBy: " · ").first ?? field).lowercased()) }
            return
        }
        if old == new { confirmed.insert(key ?? field) }
        else { changes.append(.init(field: field, old: old, new: new, key: key)) }
    }

    mutating func inventory(_ previous: NetworkSnapshot, _ current: NetworkSnapshot) {
        guard let old = previous.infrastructure else { return }
        guard let now = current.infrastructure else { missing.insert("controller map"); return }
        guard !old.isOld(at: previous.date), !now.isOld(at: current.date),
              old.matches(previous.link), now.matches(current.link) else {
            missing.insert("expired or unrelated controller map")
            return
        }
        let shared = now.sharesScope(with: old)
        if !shared {
            missing.insert("inventory scope")
            guard now.scope == nil, old.scope == nil, now.provider == old.provider else { return }
        }
        let exhaustive = shared && old.complete == true && now.complete == true
        if shared && !exhaustive { missing.insert("inventory coverage") }
        let before = Dictionary(grouping: old.nodes, by: \.id)
        let after = Dictionary(grouping: now.nodes, by: \.id)
        func key(_ property: String, _ id: String, _ nic: String = "") -> String {
            [now.provider ?? "", now.scope ?? "", property, id, nic].joined(separator: "\u{1f}")
        }
        if shared {
            let earlier = old.uplinks, latest = now.uplinks
            for pair in earlier.keys.sorted() {
                guard let a = earlier[pair], let b = latest[pair], a.count == 1, b.count == 1 else {
                    missing.insert("switch uplink")
                    continue
                }
                let first = a[0], last = b[0]
                let label = [last.a, last.b].sorted().map { id in
                    (after[id]?.first?.name ?? "Switch") + " · " + last.port(id)
                }.joined(separator: " ↔ ")
                compare("VLAN · " + label, first.vlan, last.vlan, key: key("uplink vlan", pair))
                compare("Port speed · " + label, first.speed, last.speed, key: key("uplink speed", pair))
            }
            for id in Set(before.keys).union(after.keys).sorted() {
                let earlier = before[id] ?? [], latest = after[id] ?? []
                guard earlier.count <= 1, latest.count <= 1, earlier.first?.ambiguous != true,
                      latest.first?.ambiguous != true else { missing.insert("ambiguous identity"); continue }
                let presence = key("presence", id)
                if let a = earlier.first, let b = latest.first {
                    confirmed.insert(presence)
                    compare("Firmware · " + b.name, a.firmware, b.firmware, key: key("firmware", id))
                    compare("Availability · " + b.name, a.availability, b.availability, key: key("availability", id))
                    compare("VLAN · " + b.name, a.vlan, b.vlan, key: key("vlan", id))
                } else if exhaustive, let b = latest.first {
                    changes.append(.init(field: "Infrastructure added", old: "Absent from report", new: b.name, key: presence))
                } else if let b = latest.first {
                    // A newly visible record is positive evidence, even when the
                    // API cannot guarantee that either list is exhaustive.
                    changes.append(.init(field: "Newly observed device", old: "Not in previous report", new: b.name, key: presence))
                } else if exhaustive, let a = earlier.first {
                    changes.append(.init(field: "Missing from inventory", old: a.name, new: "Absent from report", key: presence))
                }
            }
        }
        for item in now.assignments(from: old) {
            let id = item.client.device, nic = item.client.name
            // Station presence is reported separately. Never count one missing
            // station again as a series of missing switch assignments.
            guard (shared || id == "mac"), let a = before[id]?.first, let b = after[id]?.first,
                  before[id]?.count == 1, after[id]?.count == 1, a.ambiguous != true, b.ambiguous != true else { continue }
            let socketKey = key("assignment", id, nic)
            let suffix = " · " + b.name + " · " + nic
            func label(_ socket: PortMap.Socket, _ map: PortMap) -> String {
                (map.node(socket.device)?.name ?? "Switch") + " · " + socket.name
            }
            switch item.kind {
            case .offline: missing.insert("switch attachment conflicts with offline status"); continue
            case .unknown: missing.insert("switch port"); continue
            case .conflicting: missing.insert("conflicting switch ports"); continue
            case .removed:
                if let left = item.old {
                    changes.append(.init(field: "Port assignment removed" + suffix, old: label(left, old),
                                         new: "Absent from report", key: socketKey))
                }
                continue
            case .added:
                if let right = item.new {
                    changes.append(.init(field: "Port assignment added" + suffix, old: "Absent from report",
                                         new: label(right, now), key: socketKey))
                }
                continue
            case .moved, .unchanged:
                if id == "mac" && (previous.attachment == nil || current.attachment == nil) { continue }
                if item.kind == .unchanged {
                    confirmed.insert(socketKey)
                } else if let left = item.old, let right = item.new {
                    let field = id == "mac" ? "Reported switch port" : "Port assignment" + suffix
                    changes.append(.init(field: field, old: label(left, old), new: label(right, now), key: socketKey))
                }
            }
            guard shared, let first = item.previous, let last = item.current else { continue }
            if a.vlan != first.vlan || b.vlan != last.vlan {
                compare("VLAN" + suffix, first.vlan, last.vlan, key: key("port vlan", id, nic))
            }
            if id != "mac" || first.speed != previous.link.media || last.speed != current.link.media {
                compare("Port speed" + suffix, first.speed, last.speed, key: key("port speed", id, nic))
            }
        }
    }
}
