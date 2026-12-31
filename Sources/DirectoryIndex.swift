import Foundation
import CryptoKit

struct DirectoryPeer: Identifiable {
    let id: Int // Offset in this observation's map.links
    let device: String?
    let summary: String
    let evidence: String
}

struct DirectoryObservation: Identifiable {
    let reading: SourceReading
    let station: PortMap.Station
    let peers: [DirectoryPeer]
    let conflicts: [String]
    var id: UUID { reading.id }
    var date: Date { reading.date }

    func changes(after previous: Self) -> [String] {
        var lines = [String]()
        func compare(_ label: String, _ old: String?, _ new: String?) {
            // Missing fields are gaps. Only two reported values can prove a difference.
            guard let old, let new, old != new else { return }
            lines.append(label + " · " + old + " → " + new)
        }
        compare("Name", previous.station.name, station.name)
        compare("Address", previous.station.ip, station.ip)
        compare("Role", previous.station.role, station.role)
        compare("VLAN", previous.station.vlan, station.vlan)
        compare("Firmware", previous.station.firmware, station.firmware)
        compare("Status", previous.station.availability, station.availability)
        if previous.peers.count == 1, peers.count == 1, conflicts.isEmpty, previous.conflicts.isEmpty {
            compare("Relationship", previous.peers.first?.summary, peers.first?.summary)
        }
        return lines
    }
}

struct DirectoryEntry: Identifiable {
    let id: String
    let observations: [DirectoryObservation] // dated history, oldest first
    let selected: DirectoryObservation
    let current: Bool
    let notes: DeviceNotes
    let source: String
    let filter: String
    let attachment: TraceAttachment

    var station: PortMap.Station { selected.station }
    var reading: SourceReading { selected.reading }
    var name: String { notes.alias.isEmpty ? station.name : notes.alias }
    var ambiguous: Bool { station.ambiguous == true || reading.scope?.isEmpty != false }
    var role: String {
        switch station.role.lowercased() {
        case "pi", "raspberry pi": return "Raspberry Pi"
        case "kubernetes node": return "Kubernetes node"
        case "workload": return "Pod"
        case "nas": return "NAS"
        case "vm": return "Virtual machine"
        case "ap": return "Access point"
        default: return station.role.capitalized
        }
    }
    var icon: String {
        switch station.role.lowercased() {
        case "switch", "managed switch", "unmanaged switch": return "rectangle.split.3x1"
        case "ap", "access point", "router": return "wifi"
        case "pi", "raspberry pi", "kubernetes node": return "cpu"
        case "nas", "storage": return "externaldrive"
        case "server", "proxmox": return "server.rack"
        case "printer": return "printer"
        case "workload", "vm", "container": return "shippingbox"
        case "camera": return "video"
        case "entity", "device", "bridge": return "house"
        case "computer": return "desktopcomputer"
        case "phone": return "iphone"
        default: return "network"
        }
    }

    var sourceName: String { reading.map.provider ?? "Imported report" }

    var socket: PortMap.Socket? {
        guard case .reported(let port) = attachment, port.canLocate else { return nil }
        return port.socket
    }
}

struct DirectoryIndex {
    let entries: [DirectoryEntry]
    private let byID: [String: DirectoryEntry]
    let confirmed: [String: [ConfirmedAssociation]]

    // Keep a local record key separate from user-visible titles and potentially
    // colliding registry IDs. A legacy import can only refer to its own reading.
    private static func key(_ fields: [String]) -> String {
        let input = fields.joined(separator: "\0")
        let digits = Array("0123456789abcdef".utf8)
        let bytes = SHA256.hash(data: Data(input.utf8)).prefix(16)
        return String(decoding: bytes.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] }, as: UTF8.self)
    }
    static func sourceKey(_ reading: SourceReading) -> String {
        key([reading.environmentID?.uuidString ?? "-", reading.map.provider ?? "-",
             reading.scope ?? reading.id.uuidString])
    }
    static func deviceKey(_ reading: SourceReading, _ station: PortMap.Station) -> String {
        deviceKey(reading, station, source: sourceKey(reading))
    }
    private static func deviceKey(_ reading: SourceReading, _ station: PortMap.Station, source: String) -> String {
        let uncertain = station.ambiguous == true || reading.scope?.isEmpty != false
        return key([source, station.id, uncertain ? reading.id.uuidString : ""])
    }
    static func hardwareKey(_ id: UUID) -> String { "usb-" + id.uuidString }

    init(context: ReviewContext, now: Date) {
        var groups = [String: [DirectoryObservation]]()
        var latest = [String: SourceReading]()
        var sources = [UUID: String]()
        for reading in context.sources where reading.environmentID == context.environmentID {
            if Task.isCancelled { break }
            let source = Self.sourceKey(reading)
            sources[reading.id] = source
            if reading.sessionID == context.sessionID, reading.date >= (latest[source]?.date ?? .distantPast) {
                latest[source] = reading
            }
            for (id, value) in Self.observations(reading, source: source) {
                groups[id, default: []].append(value)
            }
        }
        var reports = [UUID: TraceReport]()
        // Keep all reports tied at the newest observation time for conflict
        // checks. Only the selected source reading can supply current rows.
        for reading in context.sources where reading.sessionID == context.sessionID {
            if Task.isCancelled { break }
            guard let source = sources[reading.id], reading.date == latest[source]?.date,
                  (-60...900).contains(now.timeIntervalSince(reading.date)), reading.map.date == reading.date else { continue }
            reports[reading.id] = TraceReport(reading.map)
        }
        var associations = [String: [ConfirmedAssociation]]()
        for link in context.associations {
            for key in [link.first, link.second] where groups[key] != nil {
                associations[key, default: []].append(link)
            }
        }
        confirmed = associations
        var records = [DirectoryEntry]()
        for (id, rows) in groups {
            if Task.isCancelled { break }
            let sorted = rows.sorted { $0.date < $1.date }
            guard let last = sorted.last, let source = sources[last.id] else { continue }
            let recent = rows.last { latest[source]?.id == $0.id && reports[$0.id] != nil }
            let selected = recent ?? last
            let notes = context.metadata[id] ?? DeviceNotes()
            let station = selected.station
            let fields = [station.name, station.role, station.ip, station.area, station.vendor, station.model,
                          station.vlan, station.firmware, selected.reading.map.provider, notes.alias, notes.room, notes.owner]
            let terms = fields.compactMap { $0 } + (station.services ?? []) + selected.peers.map(\.summary)
            let attachment: TraceAttachment
            if let recent, let report = reports[recent.id] {
                attachment = report.attachment(for: recent, history: rows, reports: reports)
            } else if let newest = latest[source], newest.id != selected.id {
                attachment = .unavailable(.missingRecord)
            } else {
                attachment = .unavailable(.historical)
            }
            records.append(DirectoryEntry(id: id, observations: sorted, selected: selected, current: recent != nil,
                                          notes: notes, source: source, filter: terms.joined(separator: " "),
                                          attachment: attachment))
        }
        entries = records.sorted {
            if $0.current != $1.current { return $0.current }
            if $0.name == $1.name { return $0.id < $1.id }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
    }

    private static func observations(_ reading: SourceReading, source: String) -> [String: DirectoryObservation] {
        let map = reading.map
        var stations = [String: PortMap.Station]()
        var ids = [String: String]()
        var addresses = [String: Int]()
        var peers = [String: [DirectoryPeer]]()
        for unit in map.nodes {
            stations[unit.id] = unit
            if unit.id != "mac" { ids[unit.id] = deviceKey(reading, unit, source: source) }
            if let ip = unit.ip { addresses[ip, default: 0] += 1 }
        }
        var sockets = [PortMap.Socket: Set<PortMap.Socket>]()
        for (offset, link) in map.links.enumerated() {
            for id in [link.a, link.b] {
                guard let next = link.neighbor(of: id), let other = stations[next] else { continue }
                if link.reported && link.trunk != true && link.aggregate != true {
                    sockets[.init(device: id, name: link.port(id)), default: []]
                        .insert(.init(device: next, name: link.port(next)))
                }
                let via = other.name + " · " + link.port(next)
                let details = [via, link.port(id), link.speed, link.vlan.map { "VLAN " + $0 },
                               link.trunk == true ? "Trunk" : nil, link.aggregate == true ? "Aggregate" : nil]
                let evidence = link.evidence == "lldp" ? "LLDP" : link.evidence.capitalized
                let peer = DirectoryPeer(id: offset, device: ids[next],
                                         summary: details.compactMap { $0 }.joined(separator: " · "), evidence: evidence)
                peers[id, default: []].append(peer)
            }
        }
        let shared = Set(sockets.filter { $0.value.count > 1 }.flatMap { [$0.key.device] + $0.value.map(\.device) })
        var results = [String: DirectoryObservation]()
        for (id, key) in ids {
            guard let unit = stations[id] else { continue }
            var warnings = [String]()
            if unit.ambiguous == true { warnings.append("The source marked this identity as ambiguous.") }
            if let ip = unit.ip, (addresses[ip] ?? 0) > 1 {
                warnings.append("Another record in this report shares this address. Check the identities separately.")
            }
            if shared.contains(id) {
                warnings.append("Multiple peers share a reported port. A direct connection is uncertain.")
            }
            results[key] = DirectoryObservation(reading: reading, station: unit,
                                                 peers: peers[id] ?? [], conflicts: warnings)
        }
        return results
    }

    subscript(_ id: String) -> DirectoryEntry? { byID[id] }

    func linked(to id: String, in context: ReviewContext) -> [DirectoryEntry] {
        context.associations.compactMap { item in
            if item.first == id { return self[item.second] }
            if item.second == id { return self[item.first] }
            return nil
        }
    }

    func canLink(_ lhs: String, _ rhs: String, in context: ReviewContext) -> Bool {
        guard let first = self[lhs], let second = self[rhs], first.source != second.source,
              !first.ambiguous, !second.ambiguous, first.current, second.current,
              first.reading.environmentID == context.environmentID, second.reading.environmentID == context.environmentID,
              first.reading.sessionID == context.sessionID, second.reading.sessionID == context.sessionID else { return false }
        return !linked(to: lhs, in: context).contains { $0.source == second.source }
            && !linked(to: rhs, in: context).contains { $0.source == first.source }
    }

    func link(_ lhs: String, _ rhs: String, in context: inout ReviewContext, at date: Date) {
        guard canLink(lhs, rhs, in: context) else { return }
        context.associations.append(ConfirmedAssociation(first: lhs, second: rhs, date: date))
    }

    static func unlink(_ lhs: String, _ rhs: String, in context: inout ReviewContext) {
        context.associations.removeAll { ($0.first == lhs && $0.second == rhs) || ($0.first == rhs && $0.second == lhs) }
    }
}

extension ReviewContext {
    mutating func updateNotes(_ notes: DeviceNotes, for id: String) {
        metadata[id] = DeviceNotes(alias: clean(notes.alias, limit: 80), room: clean(notes.room, limit: 80),
                                   owner: clean(notes.owner, limit: 80), note: clean(notes.note, limit: 500),
                                   approved: notes.approved)
    }
    mutating func track(_ entry: DirectoryEntry, optional: Bool?) {
        let environment = key
        requirements[environment, default: []].removeAll { $0.kind == .device && $0.device == entry.id }
        if let optional {
            guard !entry.ambiguous, entry.reading.environmentID == environmentID else { return }
            requirements[environment, default: []].append(Requirement(kind: .device, device: entry.id,
                                                                      label: entry.name, optional: optional))
        }
    }
}
