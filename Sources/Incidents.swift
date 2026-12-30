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
    var environmentID: UUID? = nil
    var sessionID: UUID? = nil
    var referenceID: UUID? = nil
    var interfaceID: String? = nil
    var outcome: CheckOutcome? = nil
    var field: String? = nil
    var sourceDate: Date? = nil
    var sourceScope: String? = nil
    var maintenance: Bool? = nil
    var restoredID: UUID? = nil
    var key: String {
        [environmentID?.uuidString, referenceID?.uuidString, domain.rawValue, recordID?.uuidString ?? subject,
         field ?? title, old, new].compactMap { $0 }.joined(separator: "\u{1f}")
    }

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
        case "Reported switch port", "LLDP neighbor", "Port assignment", "Port assignment added", "Port assignment removed", "VLAN", "Availability", "Firmware", "Port speed", "Infrastructure added", "Missing from inventory":
            domain = .infrastructure
            evidence = name == "LLDP neighbor" ? "LLDP report" : "Infrastructure report · " + (state.infrastructure?.observed ?? "No timestamp")
            confidence = "Reported association"
            impact = "The reported attachment, device state or network segment differs."
            advice = "Confirm the report time, port assignment and change record with the operator."
            switch name {
            case "Firmware":
                impact = "A firmware revision can change features or compatibility."
                advice = "Compare the reported version with the vendor release notes and planned updates."
            case "VLAN":
                impact = "Network access can differ between VLANs."
                advice = "Verify the port profile and expected VLAN with the switch administrator."
            case "Infrastructure added":
                impact = "The source lists another device. This does not establish a physical connection."
                advice = "Check the inventory and any recently paired devices with the owner."
            case "Missing from inventory":
                impact = "The device is absent from this report. Its reachability is unknown."
            case "Port speed":
                level = .notice
                impact = "A slower negotiated speed may limit transfers."
                advice = "Try a known-good cable and check the negotiated rate again."
            default: break
            }
        default: break
        }
        let standalone = ["New advertisement", "Service no longer seen", "Infrastructure added", "Missing from inventory"]
        let map = domain == .infrastructure && name != "LLDP neighbor" ? state.infrastructure : nil
        let observed = map?.date ?? (name == "LLDP neighbor" ? state.neighborDate :
            (domain == .network && evidence.hasPrefix("Bonjour") ? state.servicesDate : nil))
        return Incident(date: state.date, domain: domain, level: level, title: standalone.contains(name) ? name : name + " changed",
                        subject: target.isEmpty ? state.link.id : target, old: change.old, new: change.new,
                        evidence: evidence + " · " + source, confidence: confidence, impact: impact, advice: advice,
                        interfaceID: state.link.id, field: change.key ?? change.field,
                        sourceDate: observed ?? state.linkDate ?? state.date, sourceScope: map?.scope)
    }
}

enum CheckOutcome: String, Codable {
    case unverified = "Unverified", changed = "Still changed", recovered = "Recovered", matching = "Matches reference"
}

struct ReviewPolicy: Codable {
    var deviceMutes: [String: Date] = [:]
    var notifications = true
    var maintenanceUntil: Date? = nil
    func maintenance(at date: Date) -> Bool { maintenanceUntil.map { $0 > date } ?? false }
}

struct Mark: Codable {
    var acknowledged = false
    var bookmark = false
    var note = ""
    var snoozedUntil: Date? = nil
}

struct SavedPlace: Identifiable, Codable {
    var id = UUID()
    var name: String
    var label: String
    var note: String
    var date: Date
    var network: NetworkSnapshot?
    var records: [Record]
    var environmentID: UUID? = nil
    var sessionID: UUID? = nil
    var groupID: UUID { environmentID ?? id }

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
            if let now = snapshot, let environment = now.environmentID, groupID != environment {
                result.append(.init(field: "Network", old: expected.link.id, new: "Unavailable in this environment"))
            } else if let now = snapshot {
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

    var context: ReviewContext? = nil

    // Optional fields allow the original, unversioned document to be read directly.
    private var journalScopes: [String: JournalScope]? = nil
    private var policies: [String: ReviewPolicy]? = nil
    private var interfaceEnvironment: UUID? = nil
    private var activeByEnvironment: [String: Set<String>]? = nil
    private var pending: [String: [String: UUID]]? = nil
    private var inventory: [String: PortMap]? = nil

    init() {}

    private struct JournalScope: Codable {
        var environmentID: UUID?
        var sessionID: UUID?
        var maintenance: Bool
    }

    private var environment: String { context?.environmentID?.uuidString ?? "unassigned" }

    private func scope(_ interface: String) -> String {
        (context?.environmentID.map { $0.uuidString + "/" } ?? "") + interface
    }

    func previous(on interface: String) -> NetworkSnapshot? { prior[scope(interface)] }

    var policy: ReviewPolicy {
        get { policies?[environment] ?? ReviewPolicy() }
        set {
            if policies == nil { policies = [:] }
            let key = environment
            policies?[key] = newValue
        }
    }

    func permitsNotifications(at date: Date) -> Bool {
        policy.notifications && !policy.maintenance(at: date)
    }

    func canAlert(_ entry: Incident, at date: Date) -> Bool {
        guard permitsNotifications(at: date), entry.environmentID == context?.environmentID,
              entry.maintenance != true, entry.sessionID == context?.sessionID,
              marks[entry.id.uuidString]?.acknowledged != true else { return false }
        return snoozedUntil(entry, at: date) == nil
    }

    func snoozedUntil(_ entry: Incident, at date: Date) -> Date? {
        let muted = marks.compactMapValues { mark -> Date? in
            guard let until = mark.snoozedUntil, until > date else { return nil }
            return until
        }
        guard !muted.isEmpty else { return nil }
        return events.lazy.filter { muted[$0.id.uuidString] != nil && $0.key == entry.key }
            .compactMap { muted[$0.id.uuidString] }.max()
    }

    private func attribute(_ event: Incident) -> Incident {
        var row = event
        row.environmentID = context?.environmentID
        row.sessionID = context?.sessionID
        row.maintenance = policy.maintenance(at: event.date)
        return row
    }

    /// Sidecar membership leaves immutable journal records, including Blackbox IDs, intact.
    mutating func registerJournal(_ journal: Journal) {
        if journalScopes == nil { journalScopes = [:] }
        let policy = self.policy
        for event in journal.events where journalScopes?[event.id.uuidString] == nil {
            journalScopes?[event.id.uuidString] = JournalScope(environmentID: context?.environmentID,
                sessionID: context?.sessionID, maintenance: policy.maintenance(at: event.utc))
        }
    }

    func history(_ journal: Journal, in environmentID: UUID?) -> [Incident] {
        history(journal).filter { $0.environmentID == environmentID }
    }

    func history(_ journal: Journal) -> [Incident] {
        var result = events
        var previous = [String: Device]()
        let labels = Dictionary(journal.records.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        for event in journal.events {
            let association = journalScopes?[event.id.uuidString]
            let prefix = association?.environmentID?.uuidString ?? "unassigned"
            let identity = event.recordID.map { prefix + "/" + $0.uuidString }
            var row = Incident.hardware(event, previous: identity.flatMap { previous[$0] },
                                        name: event.recordID.flatMap { labels[$0] } ?? "Monitor")
            row.environmentID = association?.environmentID
            row.sessionID = association?.sessionID
            row.maintenance = association?.maintenance
            result.append(row)
            if let key = identity, let device = event.device { previous[key] = device }
        }
        return result.reversed().sorted { $0.date > $1.date }
    }

    mutating func observeHardware(_ journal: Journal, at date: Date) {
        registerJournal(journal)
        let last = context?.environmentID == nil ? activeHardware : (activeByEnvironment?[environment] ?? [])
        var active = Set<String>()
        for root in journal.live where root.parent == nil {
            for change in journal.findings(for: root.id) {
                guard let record = journal.record(change.recordID) else { continue }
                let row = attribute(Incident.finding(change, record: record, date: date))
                if active.insert(row.key).inserted && !last.contains(row.key) { events.append(row) }
            }
        }
        for item in journal.records where !item.connected && item.parent == nil && journal.baseline(item.id) != nil {
            let entry = attribute(Incident(date: date, domain: .hardware, level: .notice, title: "Approved accessory absent",
                subject: item.name, old: item.device.functions, new: "Disconnected",
                evidence: "Hardware inventory · last seen on " + item.device.path, confidence: "Last known arrangement",
                impact: "Functions provided by this accessory are no longer available.",
                advice: "If this was unexpected, check the dock, cable and power.", recordID: item.id))
            if active.insert(entry.key).inserted && !last.contains(entry.key) { events.append(entry) }
        }
        if context?.environmentID == nil { activeHardware = active }
        else {
            if activeByEnvironment == nil { activeByEnvironment = [:] }
            let key = environment
            activeByEnvironment?[key] = active
        }
    }

    mutating func observeLinks(_ rows: [LinkState], at date: Date) {
        if interfaceEnvironment != context?.environmentID {
            activeInterfaces = []
            primary = nil
            interfaceEnvironment = context?.environmentID
        }
        let first = events.endIndex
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
        for index in first..<events.endIndex { events[index] = attribute(events[index]) }
        activeInterfaces = current
        primary = route
    }

    // Compare the local link even when the provider changes. Never carry a previous
    // provider's nodes into that comparison, even on the same BSD interface.
    private func inventoryKey(_ value: NetworkSnapshot) -> String? {
        guard let map = value.infrastructure, let source = map.scope, !source.isEmpty else { return nil }
        return [scope(value.link.id), map.provider ?? "", source].joined(separator: "\u{1f}")
    }

    @discardableResult mutating func observeNetwork(_ value: NetworkSnapshot, baseline: NetworkSnapshot?) -> [Incident] {
        let id = value.link.id
        let interface = scope(id)
        guard value.environmentID == context?.environmentID,
              value.sessionID == nil || value.sessionID == context?.sessionID else { return [] }
        var previous = prior[interface]
        if let previous = previous, previous.date > value.date { return [] }
        var value = value
        let source = inventoryKey(value)
        if let source = source, let stored = inventory?[source] {
            previous?.infrastructure = stored
            previous?.attachment = stored.attachment
            // Older imports remain available in source history. They cannot
            // supersede a later reading or generate reverse move events.
            if let old = stored.date, let new = value.infrastructure?.date, new < old {
                value.infrastructure = nil
                value.attachment = nil
            }
        }
        var additions = [Incident]()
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
            additions.append(Incident(date: value.date, domain: .infrastructure, level: .info, title: "Inventory received", subject: id,
                old: previous?.infrastructure?.scope == map.scope && map.scope != nil
                    ? (previous?.infrastructure?.attachment ?? "No earlier attachment") : "No comparable report",
                new: map.attachment ?? "\(map.nodes.count) stations",
                evidence: "Inventory · " + map.observed, confidence: "Supplied report",
                impact: "This snapshot adds infrastructure context.", advice: "Review the source and observation time.",
                interfaceID: id, sourceDate: map.date, sourceScope: map.scope))
            if let source = source {
                if inventory == nil { inventory = [:] }
                inventory?[source] = map
            }
        }
        var handled = Set<String>()
        if let saved = baseline, saved.link.id == id, saved.environmentID == context?.environmentID {
            // An absent field conveys no information about whether a previously
            // reported difference was corrected. Keep its identity across gaps.
            let reference = interface + "/" + saved.id.uuidString
            var open = pending?[reference] ?? [:]
            for change in value.changes(from: saved) {
                let key = change.key ?? change.field
                guard handled.insert(key).inserted else { continue }
                var entry = Incident.network(change, state: value, source: "Saved connection")
                entry.referenceID = saved.id
                if let priorID = open[key], let last = events.last(where: { $0.id == priorID }),
                   last.new == entry.new && last.old == entry.old { continue }
                open[key] = entry.id
                additions.append(entry)
            }
            if !open.isEmpty {
                for key in value.confirmedFields(from: saved).sorted() where !handled.contains(key) {
                    guard let eventID = open[key], let last = events.last(where: { $0.id == eventID }) else { continue }
                    let date: Date?
                    if key == "LLDP neighbor" { date = value.neighborDate }
                    else if last.domain == .infrastructure { date = value.infrastructure?.date }
                    else if last.evidence.hasPrefix("Bonjour") { date = value.servicesDate }
                    else { date = value.linkDate ?? value.date }
                    guard let date = date, date >= (last.sourceDate ?? last.date) else { continue }
                    let restored = Incident(date: value.date, domain: last.domain, level: .info,
                        title: "Restored · " + last.title, subject: last.subject, old: last.new, new: last.old,
                        evidence: last.domain == .infrastructure ? "Comparable report · saved connection" : "Comparable observation · saved connection",
                        confidence: last.confidence, impact: "This reading matches the saved value again.",
                        advice: "Verify the other changed conditions independently.", referenceID: saved.id, interfaceID: id, field: key,
                        sourceDate: date, sourceScope: last.sourceScope, restoredID: eventID)
                    additions.append(restored)
                    open[key] = nil
                    handled.insert(key)
                }
            }
            if pending == nil { pending = [:] }
            pending?[reference] = open.isEmpty ? nil : open
        }
        if let previous = previous {
            for change in value.changes(from: previous) where !handled.contains(change.key ?? change.field) {
                additions.append(Incident.network(change, state: value, source: "Previous observation"))
            }
        }
        prior[interface] = value
        let stamped = additions.map(attribute)
        events.append(contentsOf: stamped)
        return stamped
    }

    /// A check records a separate observation. It cannot modify an approval,
    /// acknowledge a finding or resolve one without a comparable reading.
    mutating func recordCheck(_ result: String, at date: Date, reference: UUID?, interface: String) {
        var outcome = CheckOutcome(rawValue: result) ?? .unverified
        let last = events.last { $0.environmentID == context?.environmentID && $0.sessionID == context?.sessionID &&
            $0.referenceID == reference && $0.interfaceID == interface && $0.outcome == nil }
        if let reference {
            let key = scope(interface) + "/" + reference.uuidString
            let open = pending?[key]?.isEmpty == false
            if (outcome == .recovered && last?.restoredID == nil) ||
                (open && (outcome == .recovered || outcome == .matching)) { outcome = .unverified }
        } else { outcome = .unverified }
        if let row = events.last, row.outcome == outcome, row.date == date, row.interfaceID == interface,
           row.environmentID == context?.environmentID, row.referenceID == reference, row.sessionID == context?.sessionID { return }
        let entry = Incident(date: date, domain: .network, level: .info, title: "Connection rechecked", subject: interface,
            old: "Saved connection", new: outcome.rawValue, evidence: "Explicit local recheck",
            confidence: outcome == .unverified ? "Incomplete evidence" : "Comparable readings",
            impact: outcome == .unverified ? "At least one required reading could not be compared." :
                "This result describes the readings available at the time of the check.",
            advice: "Inspect each changed source and its observation time before making adjustments.",
            referenceID: reference, interfaceID: interface, outcome: outcome, sourceDate: date)
        events.append(attribute(entry))
    }

    mutating func trim(before cutoff: Date, hardware: Journal) {
        events.removeAll { $0.date < cutoff }
        let retained = Set(events.map { $0.id.uuidString } + hardware.events.map { $0.id.uuidString })
        marks = marks.filter { retained.contains($0.key) }
        journalScopes = journalScopes?.filter { retained.contains($0.key) }
        let known = Set(hardware.records.map { $0.id.uuidString })
        policies = policies?.mapValues { saved in
            var policy = saved
            policy.deviceMutes = saved.deviceMutes.filter { known.contains($0.key) && $0.value > cutoff }
            return policy
        }
        prior = prior.filter { $0.value.date >= cutoff }
        inventory = inventory?.filter { ($0.value.date ?? .distantPast) >= cutoff }
        activeNetwork = activeNetwork.filter { prior[$0.key] != nil }
        pending = pending?.compactMapValues { references in
            let kept = references.filter { retained.contains($0.value.uuidString) }
            return kept.isEmpty ? nil : kept
        }
    }

    func suggestion(current: NetworkSnapshot?, hardware: [Record]) -> SavedPlace? {
        var seen = Set<UUID>()
        let candidates = places.reversed().filter { seen.insert($0.groupID).inserted }.map {
            ($0, $0.reasons(current, live: hardware).count)
        }.sorted { $0.1 > $1.1 }
        guard let first = candidates.first, first.1 >= 2, candidates.dropFirst().first?.1 != first.1 else { return nil }
        return first.0
    }
}

struct IncidentStore {
    let url: URL
    private var mirror: URL { url.appendingPathExtension("recovery") }
    private struct Document: Codable {
        var version: Int
        var book: Casebook
    }
    private struct Header: Decodable { let version: Int? }
    enum StorageError: Error { case unsupportedVersion }

    private func decode(_ bytes: Data) throws -> Casebook {
        let decoder = JSONDecoder()
        switch try decoder.decode(Header.self, from: bytes).version {
        case nil: return try decoder.decode(Casebook.self, from: bytes)
        case 2: return try decoder.decode(Document.self, from: bytes).book
        default: throw StorageError.unsupportedVersion
        }
    }

    func read() throws -> Casebook {
        guard FileManager.default.fileExists(atPath: url.path) else { return Casebook() }
        do { return try decode(Data(contentsOf: url)) }
        catch is DecodingError {
            // Preserve the original until the next explicit save. Never downgrade
            // a future version, bypass permission errors or undo a deletion.
            return try decode(Data(contentsOf: mirror))
        }
    }

    func save(_ data: Casebook) throws {
        let bytes = try JSONEncoder().encode(Document(version: 2, book: data))
        // The recovery file mirrors the current revision. A previous revision
        // could resurrect a forgotten record if a write were interrupted.
        try removeIfPresent(mirror)
        for target in [url, mirror] {
            try bytes.write(to: target, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        }
    }

    private func removeIfPresent(_ target: URL) throws {
        do { try FileManager.default.removeItem(at: target) }
        catch CocoaError.fileNoSuchFile {}
    }

    func delete() throws {
        try removeIfPresent(mirror)
        try removeIfPresent(url)
    }
}
