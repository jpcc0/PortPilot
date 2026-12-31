import Foundation

/// A trace describes separate observations. It is never a route through a merged map.
struct PortTrace {
    enum Stop: Equatable {
        case earlierReading, historical, otherInterface, identity, missingRecord, conflicting, offline
        case missingPlacement, missingAssociation, missingPort, multipleHosts, multipleLinks, multiplePorts
        case shared, trunk, aggregate, uplink, manual, inferred, indirect, cycle, limit, switchNode
    }

    struct Port {
        let socket: PortMap.Socket
        let switchKey: String
        let link: PortMap.Link
        let canLocate: Bool
    }

    enum Evidence {
        case origin
        case placement(PortMap.Link)
        case association(Date)
        case physical(Port)
    }

    struct Step: Identifiable {
        let id: String
        let name: String
        let icon: String
        let observation: DirectoryObservation
        let evidence: Evidence
        var date: Date {
            if case .association(let confirmed) = evidence { return confirmed }
            return observation.date
        }
        var source: String { observation.reading.map.provider ?? "Imported report" }

        init(_ entry: DirectoryEntry, _ evidence: Evidence, observation: DirectoryObservation? = nil) {
            id = entry.id
            icon = entry.icon
            self.evidence = evidence
            self.observation = observation ?? entry.selected
            name = entry.notes.alias.isEmpty ? self.observation.station.name : entry.notes.alias
        }
    }

    let steps: [Step]
    let stop: Stop?
    var port: Port? {
        if case .physical(let port) = steps.last?.evidence { return port }
        return nil
    }
}

enum TraceAttachment {
    case none
    case reported(PortTrace.Port)
    case unavailable(PortTrace.Stop)
}

/// Build the comparison index once per current report on the directory's worker.
/// A remote switch can report an attachment without identifying this Mac's socket.
/// Only the latter can be opened in Connection's PortFace.
struct TraceReport {
    private let assignments: [String: [PortMap.Assignment]]
    private let stations: [String: PortMap.Station]
    private let ports: [PortMap.Socket: PortMap.Port]
    private let localSwitch: Bool

    init(_ map: PortMap) {
        assignments = Dictionary(grouping: map.assignments(from: map), by: { $0.client.device })
        stations = Dictionary(map.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        ports = Dictionary((map.ports ?? []).map { (PortMap.Socket(device: $0.device, name: $0.name), $0) },
                           uniquingKeysWith: { first, _ in first })
        localSwitch = map.reportedSwitch != nil
    }

    private func offline(_ state: String?) -> Bool {
        ["down", "disconnected", "offline", "inactive", "disabled", "stopped"].contains(state?.lowercased() ?? "")
    }

    // Equal timestamps cannot resolve competing assignments. Compare this
    // station's links independently of names, ordering and edge direction.
    private func relationships(_ row: DirectoryObservation) -> [PortMap.Link] {
        row.peers.map { peer in
            var edge = row.reading.map.links[peer.id]
            if edge.b == row.station.id {
                (edge.a, edge.b) = (edge.b, edge.a)
                (edge.portA, edge.portB) = (edge.portB, edge.portA)
            }
            return edge
        }.sorted { ($0.b, $0.portA, $0.portB) < ($1.b, $1.portA, $1.portB) }
    }

    func attachment(for row: DirectoryObservation, history: [DirectoryObservation],
                    reports: [UUID: TraceReport]) -> TraceAttachment {
        let result = evaluate(row)
        for peer in history where peer.id != row.id && peer.date == row.date &&
            peer.reading.sessionID == row.reading.sessionID {
            guard let other = reports[peer.id], relationships(peer) == relationships(row) else {
                return .unavailable(.conflicting)
            }
            // An unchanged edge alone can hide a shared or disabled socket.
            switch (result, other.evaluate(peer)) {
            case (.none, .none): break
            case let (.reported(a), .reported(b)) where a.socket == b.socket: break
            case let (.unavailable(a), .unavailable(b)) where a == b: break
            default: return .unavailable(.conflicting)
            }
        }
        return result
    }

    private func evaluate(_ row: DirectoryObservation) -> TraceAttachment {
        if row.station.ambiguous == true || row.reading.scope?.isEmpty != false { return .unavailable(.identity) }
        if offline(row.station.availability) { return .unavailable(.offline) }
        if AtlasGraph.Role(row.station.role).isSwitch { return .unavailable(.switchNode) }
        let edges = row.peers.filter { row.reading.map.links[$0.id].reported }
        let choices = assignments[row.station.id] ?? []
        if choices.contains(where: { $0.kind == .conflicting }) { return .unavailable(.conflicting) }
        if edges.count > 1 { return .unavailable(.multiplePorts) }
        guard let edge = edges.first else {
            return row.conflicts.isEmpty ? .none : .unavailable(.identity)
        }
        let link = row.reading.map.links[edge.id]
        if link.trunk == true { return .unavailable(.trunk) }
        if link.aggregate == true { return .unavailable(.aggregate) }
        guard let key = edge.device, let peer = link.neighbor(of: row.station.id),
              let unit = stations[peer], AtlasGraph.Role(unit.role).isSwitch else { return .none }
        let socket = PortMap.Socket(device: peer, name: link.port(peer))
        if ports[socket]?.uplink == true { return .unavailable(.uplink) }
        if unit.ambiguous == true { return .unavailable(.identity) }
        if offline(unit.availability) || offline(ports[socket]?.state) { return .unavailable(.offline) }
        guard choices.count == 1, choices[0].kind == .unchanged, choices[0].new == socket else {
            return .unavailable(.shared)
        }
        guard row.conflicts.isEmpty else { return .unavailable(.identity) }
        guard !["", "?", "-", "unknown"].contains(socket.name.lowercased()) else { return .unavailable(.missingPort) }
        return .reported(.init(socket: socket, switchKey: key, link: link,
                               canLocate: localSwitch && unit.role.lowercased() == "switch"))
    }
}

extension DirectoryIndex {
    /// Walk upstream through explicit placements, at most one cross-source
    /// association and one independently reported client assignment. Never
    /// follow a host's other guests or use switch uplinks to fill a gap.
    func trace(from key: String, reading: UUID, link: LinkState?, now: Date) -> PortTrace? {
        guard var node = self[key], let origin = node.observations.first(where: { $0.id == reading }) else { return nil }
        var steps = [PortTrace.Step(node, .origin, observation: origin)]
        func end(_ reason: PortTrace.Stop?) -> PortTrace { PortTrace(steps: steps, stop: reason) }
        guard reading == node.selected.id else { return end(.earlierReading) }
        var seen: Set<String> = [node.id]
        var crossed = false

        func issue(_ entry: DirectoryEntry) -> PortTrace.Stop? {
            if case .unavailable(.missingRecord) = entry.attachment { return .missingRecord }
            guard entry.current, (-60...900).contains(now.timeIntervalSince(entry.reading.date)) else { return .historical }
            guard let link, entry.reading.map.matches(link) else { return .otherInterface }
            if entry.ambiguous { return .identity }
            return nil
        }

        if let problem = issue(node) { return end(problem) }
        while steps.count < 8 {
            switch node.attachment {
            case .unavailable(let problem): return end(problem)
            case .reported(let port):
                guard let unit = self[port.switchKey], unit.selected.id == node.selected.id else { return end(.missingRecord) }
                steps.append(.init(unit, .physical(port)))
                return end(nil)
            case .none: break
            }

            let links = node.reading.map.links
            let hosts = node.selected.peers.filter { peer in
                let edge = links[peer.id]
                guard edge.evidence == "logical", let id = peer.device, let host = self[id],
                      host.selected.id == node.selected.id else { return false }
                return Self.placement(edge, guest: node.station, host: host.station)
            }
            if hosts.count > 1 { return end(.multipleHosts) }
            if let peer = hosts.first, let id = peer.device, let host = self[id] {
                guard seen.insert(id).inserted else { return end(.cycle) }
                if let problem = issue(host) { return end(problem) }
                steps.append(.init(host, .placement(links[peer.id])))
                node = host
                continue
            }

            let associations = confirmed[node.id] ?? []
            if !crossed, !associations.isEmpty {
                guard associations.count == 1 else { return end(.multipleLinks) }
                let association = associations[0]
                let id = association.first == node.id ? association.second : association.first
                guard seen.insert(id).inserted else { return end(.cycle) }
                guard let peer = self[id] else { return end(.missingRecord) }
                if let problem = issue(peer) { return end(problem) }
                guard peer.source != node.source, association.date.timeIntervalSince(now) <= 60 else { return end(.conflicting) }
                // Honor the same one-to-one rule as the link editor in reverse.
                if confirmed[id]?.contains(where: { other in
                    other.id != association.id && self[other.first == id ? other.second : other.first]?.source == node.source
                }) == true { return end(.multipleLinks) }
                steps.append(.init(peer, .association(association.date)))
                crossed = true
                node = peer
                continue
            }
            if crossed && associations.count > 1 { return end(.indirect) }
            if node.selected.peers.contains(where: { links[$0.id].evidence == "inferred" }) { return end(.inferred) }
            if node.selected.peers.contains(where: { links[$0.id].evidence == "manual" }) { return end(.manual) }
            let role = AtlasGraph.Role(node.station.role)
            if role == .container || role == .vm { return end(.missingPlacement) }
            if !crossed && (role == .kubernetes || steps.count > 1) { return end(.missingAssociation) }
            return end(.missingPort)
        }
        return end(.limit)
    }

    private static func placement(_ edge: PortMap.Link, guest: PortMap.Station, host: PortMap.Station) -> Bool {
        // PortMap edges can be reversed. A generic logical relationship (route,
        // membership or parent) alone doesn't say where a guest is running.
        let endpoints = (edge.port(guest.id).lowercased(), edge.port(host.id).lowercased())
        switch endpoints {
        case ("pod", "node"), ("guest", "host"), ("guest", "vm"): return true
        default: return false
        }
    }
}
