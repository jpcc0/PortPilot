import Foundation

enum Importance: String, CaseIterable, Codable {
    case review = "Review", notice = "Notice", info = "Info"
}

enum Domain: String, CaseIterable, Codable {
    case hardware = "Hardware", network = "Network", infrastructure = "Infrastructure", profile = "Environment"
    var icon: String {
        switch self {
        case .hardware: return "cable.connector"
        case .network: return "network"
        case .infrastructure: return "server.rack"
        case .profile: return "bookmark"
        }
    }
}

struct Incident: Codable, Identifiable {
    var id = UUID()
    let date: Date
    var domain: Domain
    var level: Importance
    var title: String
    var subject: String
    var old: String
    var new: String
    var evidence: String
    var confidence: String
    var impact: String
    var advice: String
    var recordID: UUID?
    var profileID: UUID?
    var key: String { [domain.rawValue, recordID?.uuidString ?? subject, title, old, new].joined(separator: "\u{1f}") }

    static func hardware(_ event: Event, previous: Device?, name: String) -> Incident {
        let description: (Device?) -> String = { device in
            guard let d = device else { return "No earlier evidence" }
            return [d.functions, d.link, d.path].compactMap { $0 }.joined(separator: " · ")
        }
        let detail = event.detail.isEmpty ? description(event.device) : event.detail
        return Incident(id: event.id, date: event.utc, domain: .hardware, level: .info,
                        title: event.action.title, subject: name,
                        old: event.action == .gap ? "Observation interrupted" : description(previous),
                        new: event.action == .disconnected ? "Disconnected" : detail,
                        evidence: event.device?.source ?? "Local journal", confidence: "Recorded event",
                        impact: event.action == .gap ? "Changes during the gap may be missing." : "This event records the state of the local connection.",
                        advice: "Inspect the accessory’s saved versions for context.", recordID: event.recordID)
    }

    static func finding(_ change: Finding, record: Record, date: Date) -> Incident {
        let d = record.device
        let details = d.interfaces.prefix(8).joined(separator: ", ")
        return Incident(date: date, domain: .hardware, level: change.actionable ? .review : .notice,
                        title: change.title, subject: record.name, old: change.before, new: change.after,
                        evidence: [d.source, d.path, details].filter { !$0.isEmpty }.joined(separator: " · "),
                        confidence: record.confidence.rawValue, impact: change.why, advice: change.next, recordID: record.id)
    }

    static func network(_ change: NetworkSnapshot.Change, state: NetworkSnapshot, source: String) -> Incident {
        let name = String(change.field.components(separatedBy: " · ").first ?? change.field)
        let target = change.field.components(separatedBy: " · ").dropFirst().joined(separator: " · ")
        var domain = Domain.network
        var level = Importance.review
        var impact = "The active network configuration has changed."
        var advice = "Confirm the interface, VPN and location in System Settings."
        var evidence = "macOS interface settings"
        var confidence = "Direct local observation"
        switch name {
        case "Gateway", "Default gateway":
            impact = "The next hop for traffic may have changed."
            advice = "Check the router and VPN configuration with the network administrator."
        case "DNS servers", "DNS source":
            impact = "Name resolution can now use different settings."
            advice = "Compare the resolver list with the expected DHCP, VPN or manual configuration."
        case "Firewall", "Wi-Fi security", "VPN":
            impact = "Network protection settings differ from the previous observation."
            advice = "Verify this change in System Settings or with your administrator."
        case "Ethernet media", "Duplex", "MTU", "Service priority":
            level = .notice
            impact = "The link configuration can affect performance. This is not a throughput measurement."
            advice = "Check cable and switch settings before changing network preferences."
        case "New advertisement", "Service no longer seen":
            evidence = "Bonjour · active interfaces"
            confidence = "Advertisement only"
            level = .notice
            impact = "Service visibility changed. The host may still be online."
            advice = "Check sleep, Local Network permission and multicast settings."
        case "IPv4 / prefix", "IPv6 / prefix", "Address method":
            level = .notice
            impact = "DHCP renewal or a privacy address may explain the change."
        case "Reported switch port", "LLDP neighbor", "Port assignment", "VLAN", "Availability", "Firmware", "Port speed", "Infrastructure added", "Missing from inventory":
            domain = .infrastructure
            evidence = name == "LLDP neighbor" ? "LLDP report" : "Infrastructure report · " + (state.infrastructure?.observed ?? "No timestamp")
            confidence = "Reported association"
            impact = "The reported attachment, device state or network segment differs."
            advice = "Confirm the report time, port assignment and change record with the operator."
        default: break
        }
        let standalone = ["New advertisement", "Service no longer seen", "Infrastructure added", "Missing from inventory"]
        return Incident(date: state.date, domain: domain, level: level, title: standalone.contains(name) ? name : name + " changed",
                        subject: target.isEmpty ? state.link.id : target, old: change.old, new: change.new,
                        evidence: evidence + " · " + source, confidence: confidence, impact: impact, advice: advice)
    }
}

struct Mark: Codable {
    var acknowledged = false
    var bookmark = false
    var note = ""
}

struct SavedPlace: Identifiable, Codable {
    var id = UUID()
    var name: String
    var label: String
    var note: String
    var date: Date
    var network: NetworkSnapshot?
    var records: [Record]

    func reasons(_ current: NetworkSnapshot?, live: [Record]) -> [String] {
        var matches = [String]()
        if let saved = network, let current = current {
            if !saved.link.gateways.isEmpty && saved.link.gateways == current.link.gateways { matches.append("Gateway") }
            if !saved.link.dns.isEmpty && saved.link.dnsScope == current.link.dnsScope && saved.link.dns == current.link.dns { matches.append("DNS") }
            if saved.attachment != nil && saved.attachment == current.attachment { matches.append("Attachment") }
        }
        if records.contains(where: { old in live.contains { $0.id == old.id && $0.confidence == .consistent } }) { matches.append("Accessory") }
        return matches
    }

    func compare(_ snapshot: NetworkSnapshot?, journal: Journal) -> [NetworkSnapshot.Change] {
        var result = [NetworkSnapshot.Change]()
        if let expected = network {
            if let now = snapshot {
                result += now.changes(from: expected)
                for field in now.unavailable(from: expected) {
                    result.append(.init(field: field.capitalized, old: "Observed", new: "Unavailable"))
                }
            } else {
                result.append(.init(field: "Network", old: expected.link.id, new: "Unavailable"))
            }
        }
        for item in records {
            guard let current = journal.record(item.id), current.connected else {
                result.append(.init(field: "Missing accessory", old: item.name, new: "Not connected"))
                continue
            }
            if item.device.signature != current.device.signature {
                result.append(.init(field: item.name, old: item.device.functions, new: current.device.functions))
            }
            if item.device.link != current.device.link {
                result.append(.init(field: item.name + " link", old: item.device.link ?? "Unavailable", new: current.device.link ?? "Unavailable"))
            }
            if item.parent != current.parent || item.device.path != current.device.path {
                result.append(.init(field: item.name + " route", old: item.device.path, new: current.device.path))
            }
            if current.review { result.append(.init(field: item.name, old: "Saved arrangement", new: "Recheck identity")) }
        }
        for item in journal.live where !records.contains(where: { $0.id == item.id }) {
            result.append(.init(field: "Additional hardware", old: "Not in profile", new: item.name))
        }
        return result
    }
}

/// Additional local history. It never extends, rewrites, or renumbers v1 serial events.
struct Casebook: Codable {
    var events: [Incident] = []
    var marks = [String: Mark]()
    var places: [SavedPlace] = []
    var prior: [String: NetworkSnapshot] = [:]
    var activeHardware = Set<String>()
    var activeNetwork = [String: Set<String>]()
    var activeInterfaces = [String]()
    var primary: String?

    func history(_ journal: Journal) -> [Incident] {
        var result = events
        var previous = [UUID: Device]()
        let labels = Dictionary(uniqueKeysWithValues: journal.records.map { ($0.id, $0.name) })
        for event in journal.events {
            result.append(.hardware(event, previous: event.recordID.flatMap { previous[$0] },
                                    name: event.recordID.flatMap { labels[$0] } ?? "Monitor"))
            if let id = event.recordID, let device = event.device { previous[id] = device }
        }
        return result.reversed().sorted { $0.date > $1.date }
    }

    mutating func observeHardware(_ journal: Journal, at date: Date) {
        var active = Set<String>()
        for root in journal.live where root.parent == nil {
            for change in journal.findings(for: root.id) {
                guard let record = journal.record(change.recordID) else { continue }
                let row = Incident.finding(change, record: record, date: date)
                if active.insert(row.key).inserted && !activeHardware.contains(row.key) { events.append(row) }
            }
        }
        for item in journal.records where !item.connected && item.parent == nil && journal.baseline(item.id) != nil {
            let entry = Incident(date: date, domain: .hardware, level: .notice, title: "Approved accessory absent",
                subject: item.name, old: item.device.functions, new: "Disconnected",
                evidence: "Hardware inventory · last seen on " + item.device.path, confidence: "Last known arrangement",
                impact: "Functions provided by this accessory are no longer available.",
                advice: "If this was unexpected, check the dock, cable and power.", recordID: item.id)
            if active.insert(entry.key).inserted && !activeHardware.contains(entry.key) { events.append(entry) }
        }
        activeHardware = active
    }

    mutating func observeLinks(_ rows: [LinkState], at date: Date) {
        let current = rows.filter { !$0.addresses.isEmpty }.map(\.id).sorted()
        for id in Set(activeInterfaces).symmetricDifference(current).sorted() {
            let up = current.contains(id)
            events.append(Incident(date: date, domain: .network, level: .info, title: up ? "Interface has an address" : "Interface no longer addressed",
                subject: id, old: up ? "No active address recorded" : "Address assigned", new: up ? "Address assigned" : "No active address observed",
                evidence: "macOS interface list", confidence: "Direct local observation",
                impact: "Available network paths may change.", advice: "Check interface status and VPN settings."))
        }
        let primaries = rows.filter { $0.primary || $0.primaryIPv4 == true || $0.primaryIPv6 == true }.map { row -> String in
            let families = [row.primaryIPv4 == true ? "IPv4" : nil, row.primaryIPv6 == true ? "IPv6" : nil].compactMap { $0 }
            return ([row.id] + families).joined(separator: " ")
        }.sorted()
        let route = primaries.isEmpty ? nil : primaries.joined(separator: ", ")
        if route != primary {
            events.append(Incident(date: date, domain: .network, level: primary == nil ? .info : .notice, title: "Primary interface",
                subject: "Default route", old: primary ?? "Unavailable", new: route ?? "Unavailable", evidence: "System Configuration",
                confidence: "Direct local observation", impact: "The default route may use a different interface.",
                advice: "Confirm service order and active VPNs."))
        }
        activeInterfaces = current
        primary = route
    }

    @discardableResult mutating func observeNetwork(_ value: NetworkSnapshot, baseline: NetworkSnapshot?) -> [Incident] {
        let id = value.link.id
        let previous = prior[id]
        var additions = [Incident]()
        var keys = Set<String>()
        if previous == nil {
            for (name, detail) in [("Address observed", value.link.addresses.joined(separator: ", ")),
                                   ("Gateway observed", value.link.gateways.joined(separator: ", ")),
                                   ("DNS observed", value.link.dns.joined(separator: ", "))] where !detail.isEmpty {
                additions.append(Incident(date: value.date, domain: .network, level: .info, title: name, subject: id,
                    old: "No earlier observation", new: detail, evidence: "System Configuration", confidence: "Local observation",
                    impact: "This is the first retained configuration.", advice: "Review this link before saving a reference."))
            }
        }
        if let map = value.infrastructure, map != previous?.infrastructure {
            additions.append(Incident(date: value.date, domain: .infrastructure, level: .info, title: "Switch information received", subject: id,
                old: previous?.attachment ?? "No earlier attachment", new: map.attachment ?? "\(map.nodes.count) stations",
                evidence: "Inventory · " + map.observed, confidence: "Supplied report",
                impact: "This snapshot adds infrastructure context.", advice: "Review the source and observation time."))
        }
        let reference = baseline.flatMap { $0.link.id == id ? $0 : nil }
        let differences = reference.map { value.changes(from: $0) } ?? []
        let changed = Set(differences.map(\.field))
        if reference != nil {
            for change in differences {
                let entry = Incident.network(change, state: value, source: "Saved connection")
                if keys.insert(entry.key).inserted && activeNetwork[id]?.contains(entry.key) != true { additions.append(entry) }
            }
        }
        if let previous = previous {
            for change in value.changes(from: previous) {
                var entry = Incident.network(change, state: value, source: "Previous observation")
                if additions.contains(where: { $0.title == entry.title && $0.subject == entry.subject && $0.new == entry.new }) { continue }
                if reference != nil, !changed.contains(change.field), !change.field.contains("advertisement"), !change.field.contains("seen"), entry.domain != .infrastructure {
                    entry.level = .info
                    entry.title = "Restored · " + entry.title
                }
                additions.append(entry)
            }
        }
        activeNetwork[id] = keys
        prior[id] = value
        events.append(contentsOf: additions)
        return additions
    }

    mutating func trim(before cutoff: Date, hardware: Journal) {
        events.removeAll { $0.date < cutoff }
        let retained = Set(events.map { $0.id.uuidString } + hardware.events.map { $0.id.uuidString })
        marks = marks.filter { retained.contains($0.key) }
        prior = prior.filter { $0.value.date >= cutoff }
        activeNetwork = activeNetwork.filter { prior[$0.key] != nil }
    }

    func suggestion(current: NetworkSnapshot?, hardware: [Record]) -> SavedPlace? {
        var seen = Set<String>()
        let candidates = places.reversed().filter { seen.insert($0.name).inserted }.map {
            ($0, $0.reasons(current, live: hardware).count)
        }.sorted { $0.1 > $1.1 }
        guard let first = candidates.first, first.1 >= 2, candidates.dropFirst().first?.1 != first.1 else { return nil }
        return first.0
    }
}

struct IncidentStore {
    let url: URL
    func read() throws -> Casebook {
        guard FileManager.default.fileExists(atPath: url.path) else { return Casebook() }
        return try JSONDecoder().decode(Casebook.self, from: Data(contentsOf: url))
    }
    func save(_ data: Casebook) throws {
        try JSONEncoder().encode(data).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
