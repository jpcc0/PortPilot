import Foundation

// Exports are built from allowlisted fields. Never serialize the journal or a Device.
private func utcFormatter() -> ISO8601DateFormatter {
    let formatter = ISO8601DateFormatter()
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter
}

private struct Aliases {
    private var names: [UUID: String] = [:]

    mutating func alias(_ id: UUID) -> String {
        if let existing = names[id] { return existing }
        let next = String(format: "device-%02d", names.count + 1)
        names[id] = next
        return next
    }
}

struct BlackboxEvent: Decodable, Equatable {
    enum Action: String, Decodable {
        case connected, disconnected, interfaces_changed
    }

    let v: Int
    let id: String
    let utc: String
    let source: String
    let event: Action
    let device: String
    let classes: [Kind]

    // JSONEncoder doesn't guarantee the fixture's key order. Quote variable fields
    // with the encoder, retaining deterministic field and class order on the wire.
    func line() throws -> String {
        let encoder = JSONEncoder()
        func quoted<T: Encodable>(_ value: T) throws -> String {
            String(decoding: try encoder.encode(value), as: UTF8.self)
        }
        return try """
        {"v":\(v),"id":\(quoted(id)),"utc":\(quoted(utc)),"source":\(quoted(source)),"event":\(quoted(event.rawValue)),"device":\(quoted(device)),"classes":\(quoted(classes))}
        """
    }

    static func data(_ events: [BlackboxEvent]) throws -> Data {
        var output = Data()
        for event in events {
            output.append(contentsOf: try event.line().utf8)
            output.append(0x0a)
        }
        return output
    }
}

struct ExportScope: Equatable {
    var selection: UUID?
    var from: Date
    var through: Date

    init(_ journal: Journal, selection: UUID?) {
        self.selection = selection
        let dates = journal.events.map(\.utc) + journal.records.flatMap { [$0.first, $0.last] }
        from = Date(timeIntervalSince1970: floor((dates.min() ?? journal.now).timeIntervalSince1970))
        through = Date(timeIntervalSince1970: floor((dates.max() ?? journal.now).timeIntervalSince1970))
    }

    // Date pickers have whole-second precision. Include the full final second.
    var end: Date { Date(timeIntervalSince1970: floor(through.timeIntervalSince1970) + 1) }

    func includes(_ id: UUID?) -> Bool {
        selection == nil || selection == id
    }

    func events(_ journal: Journal) -> [Event] {
        journal.events.filter { event in
            event.utc >= from && event.utc < end && (includes(event.recordID) || event.action == .gap)
        }.sorted { $0.utc < $1.utc }
    }

    func latestReconnect(_ journal: Journal) -> Self? {
        guard let selection else { return nil }
        var next: Date?
        for event in journal.events.sorted(by: { $0.utc > $1.utc }) where event.recordID == selection {
            if event.action == .connected { next = event.utc }
            if event.action == .disconnected, let next {
                var result = self
                result.from = Date(timeIntervalSince1970: floor(event.utc.timeIntervalSince1970))
                result.through = Date(timeIntervalSince1970: floor(next.timeIntervalSince1970))
                return result
            }
        }
        return nil
    }

    func blackbox(_ journal: Journal) -> [BlackboxEvent] {
        let iso = utcFormatter()
        var aliases = Aliases()
        return events(journal).compactMap { event in
            guard let id = event.recordID, let device = event.device,
                  let action = BlackboxEvent.Action(rawValue: event.action.rawValue) else { return nil }
            return BlackboxEvent(v: 1, id: event.id.uuidString.lowercased(),
                                 utc: iso.string(from: event.utc), source: "portpilot",
                                 event: action, device: aliases.alias(id),
                                 classes: device.kinds.isEmpty ? [.other] : device.kinds.sorted())
        }
    }
}

struct IncidentReport: Encodable {
    struct Evidence: Encodable {
        let classes: [Kind]
        let keyboard: Bool
        let negotiatedLink: String
        let removableMedia: Bool
        let upstream: String

        init(_ device: Device, upstream: String) {
            classes = device.kinds.isEmpty ? [.other] : device.kinds.sorted()
            keyboard = device.keyboard
            // A device-supplied string is never safe just because it is short.
            let speeds = ["1.5 Mb/s", "12 Mb/s", "480 Mb/s", "5 Gb/s", "10 Gb/s", "20 Gb/s"]
            negotiatedLink = speeds.first { $0 == device.link } ?? "Unavailable"
            removableMedia = device.volumes.contains { $0.removable }
            self.upstream = upstream
        }
    }

    struct Comparison: Encodable {
        var device: String
        var observedUTC: String?
        var status: String
        var observed: Evidence?
        var approvedUTC: String?
        var approved: Evidence?
        var matchAtApproval: String?
    }

    struct Observation: Encodable {
        var utc: String
        var event: Action
        var device: String?
        var evidence: Evidence?
    }

    var source: String
    var fromUTC: String
    var untilUTCExclusive: String
    var topology: [Comparison]
    var observations: [Observation]
    var notes: String
    let limitations = [
        "Topology uses the last retained observation by the end of the interval. A disconnected accessory shows its last known details.",
        "An approval is a local preference. Descriptors can be copied. Neither identity nor safety is verified.",
        "A reported link is not measured throughput. Gaps and missing OS fields can hide changes.",
        "Aliases apply only to this report. Names, paths, unique identifiers and host details are withheld."
    ]

    init(_ journal: Journal, scope: ExportScope, demo: Bool, notes: String? = nil) {
        let iso = utcFormatter()
        var aliases = Aliases()
        func upstream(_ parent: UUID?) -> String {
            guard let parent else { return "Host or unknown" }
            return aliases.alias(parent)
        }
        source = demo ? "Simulated Desk dock" : "macOS metadata (IOKit and Disk Arbitration where available)"
        fromUTC = iso.string(from: scope.from)
        untilUTCExclusive = iso.string(from: scope.end)
        let text = clean(notes ?? "", limit: 500)
        self.notes = text.isEmpty ? "Withheld" : text
        let events = scope.events(journal)
        observations = events.map { event in
            Observation(utc: iso.string(from: event.utc), event: event.action,
                        device: event.recordID.map { aliases.alias($0) },
                        evidence: event.device.map { Evidence($0, upstream: upstream(event.parent)) })
        }

        // Reconstruct the requested historical cut without projecting today's state
        // or a later approval into an earlier report.
        var observed: [UUID: (utc: Date, device: Device, parent: UUID?)] = [:]
        var connection: [UUID: Bool] = [:]
        for event in journal.events.sorted(by: { $0.utc < $1.utc }) where event.utc < scope.end {
            guard let id = event.recordID, scope.includes(id) else { continue }
            if let device = event.device { observed[id] = (event.utc, device, event.parent) }
            switch event.action {
            case .connected, .interfaces_changed, .link, .moved, .updated: connection[id] = true
            case .disconnected: connection[id] = false
            default: break
            }
        }
        // Retention can remove the original connect event of a still-present device.
        for record in journal.records where record.connected && scope.includes(record.id) && record.last < scope.end {
            if record.last >= (observed[record.id]?.utc ?? .distantPast) {
                observed[record.id] = (record.last, record.device, record.parent)
                connection[record.id] = true
            }
        }
        var approved: [UUID: (Date, Record)] = [:]
        for revision in journal.revisions.sorted(by: { $0.date < $1.date }) where revision.date < scope.end {
            for record in revision.records where scope.includes(record.id) {
                if let revoked = revision.revoked, revoked < scope.end {
                    approved[record.id] = nil
                } else {
                    approved[record.id] = (revision.date, record)
                }
            }
        }
        let active = connection.filter { $0.value }.map(\.key)
        let ids = Set(events.compactMap(\.recordID) + active + Array(approved.keys))
        topology = ids.sorted { $0.uuidString < $1.uuidString }.map { id in
            let event = observed[id]
            let baseline = approved[id]
            let status = connection[id].map { $0 ? "Connected" : "Disconnected" } ?? "Unknown"
            return Comparison(
                device: aliases.alias(id), observedUTC: event.map { iso.string(from: $0.utc) },
                status: status, observed: event.map { Evidence($0.device, upstream: upstream($0.parent)) },
                approvedUTC: baseline.map { iso.string(from: $0.0) },
                approved: baseline.map { Evidence($0.1.device, upstream: upstream($0.1.parent)) },
                matchAtApproval: baseline?.1.confidence.rawValue
            )
        }.sorted { $0.device < $1.device }
    }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
