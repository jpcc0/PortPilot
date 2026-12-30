import SwiftUI
import UniformTypeIdentifiers

/// Export keys and labels are controlled here. Never export a display string,
/// arbitrary evidence, profile label or annotation from local storage.
struct TimelineReport: Encodable {
    let format = "portpilot.incident.v3"
    let summary: String
    let simulated: Bool
    let limitation = "Aliases apply only within this report. Names, addresses, identifiers, paths and notes are withheld. Times can correlate activity. Events within 90 seconds in one session may be unrelated. Observations cannot verify identity or establish cause."
    struct Row: Encodable {
        let utc, category, priority, subject, change, before, after, evidence: String
        let group, confidence: String
        let observedUTC: String?
        let recheck: CheckOutcome?
        let expectedMaintenance: Bool
        let acknowledged: Bool
        let bookmarked: Bool
    }
    let rows: [Row]

    init(entries: [Incident], marks: [String: Mark], simulated: Bool) {
        self.simulated = simulated
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions.insert(.withFractionalSeconds)
        var subjects = [String: String]()
        var values = [String: String]()
        let sources: Set<String> = [
            "Direct local observation", "Recorded event", "User reference", "Last known arrangement", "Reported association",
            "Advertisement only", "Local observation", "Supplied report", "Incomplete evidence", "Comparable readings",
            Confidence.consistent.rawValue, Confidence.weak.rawValue, Confidence.ambiguous.rawValue
        ]
        let titles: Set<String> = [
            "New keyboard interface", "New HID interface", "Keyboard capability observed", "Input interface observed",
            "New network interface", "Network interface observed", "Missing network interface", "Missing functions",
            "Missing accessory", "New accessory", "Interface set changed", "Reported revision changed",
            "Storage now has other functions", "Unexpected removable media", "Reported link changed",
            "Repeated reconnects", "Connection path changed", "Connected", "Disconnected", "Interfaces changed",
            "Approved", "Revoked", "Kept under review", "Observation gap", "Address observed", "Gateway observed",
            "DNS observed", "Gateway changed", "DNS servers changed", "DNS source changed", "Primary route changed",
            "VLAN changed", "Reported switch port changed", "Active interfaces changed", "Ethernet media changed",
            "Approved accessory absent", "New advertisement", "Service no longer seen", "Firewall changed", "Wi-Fi security changed",
            "Firmware changed", "Availability changed", "Switch information received", "Interface has an address",
            "Interface no longer addressed", "Environment saved", "Primary interface", "VPN changed", "MTU changed",
            "Connection rechecked", "Inventory received", "Port assignment changed", "Port assignment removed",
            "Port assignment added", "Newly observed device", "Port speed changed", "Infrastructure added", "Missing from inventory",
            "LLDP neighbor changed", "Duplex changed", "Primary interface changed", "Default gateway changed",
            "IPv4 / prefix changed", "IPv6 / prefix changed", "Link status changed", "Service priority changed"
        ]
        let rates: Set<String> = ["1.5 Mb/s", "12 Mb/s", "480 Mb/s", "100 Mb/s", "1 Gb/s", "2.5 Gb/s", "5 Gb/s", "10 Gb/s", "20 Gb/s", "Unavailable", "Disconnected", "Connected", "Online", "Offline"]
        func alias(_ input: String) -> String {
            if rates.contains(input) { return input }
            if let result = values[input] { return result }
            let value = "value-\(values.count + 1)"
            values[input] = value
            return value
        }
        let groups = IncidentGroup.ordered(entries)
        summary = "\(entries.count) observations · \(entries.filter { $0.level == .review }.count) for review · \(entries.filter { $0.outcome != nil }.count) rechecks"
        var output: [Row] = []
        for (index, group) in groups.enumerated() {
            for event in group.entries {
                // Never join stations on an arbitrary display name. Without a
                // stable scoped identifier the row gets its own local alias.
                let identity: String
                switch event.domain {
                case .hardware: identity = event.recordID?.uuidString ?? event.id.uuidString
                case .network: identity = event.interfaceID ?? event.id.uuidString
                case .infrastructure: identity = event.sourceScope != nil ? (event.field ?? event.id.uuidString) : event.id.uuidString
                case .profile: identity = event.profileID?.uuidString ?? event.id.uuidString
                }
                let key = [event.environmentID?.uuidString ?? "", event.domain.rawValue, identity].joined(separator: "\u{1f}")
                let subject = subjects[key] ?? "item-\(subjects.count + 1)"
                subjects[key] = subject
                let mark = marks[event.id.uuidString] ?? Mark()
                let title = event.restoredID != nil && event.title.hasPrefix("Restored · ")
                    ? String(event.title.dropFirst("Restored · ".count)) : event.title
                let base = titles.contains(title) ? title : event.domain.rawValue + " observation"
                let label = event.restoredID == nil ? base : "Restored · " + base
                let evidence: String
                switch event.domain {
                case .hardware: evidence = "Hardware journal"
                case .network:
                    if event.outcome != nil { evidence = "Local recheck" }
                    else { evidence = event.evidence.hasPrefix("Bonjour") ? "Bonjour advertisement" : "Interface configuration" }
                case .infrastructure: evidence = base.hasPrefix("LLDP") ? "LLDP report" : "Supplied inventory"
                case .profile: evidence = "Local preference"
                }
                let trust = sources.contains(event.confidence) ? event.confidence : "Unverified"
                let row = Row(utc: formatter.string(from: event.date), category: event.domain.rawValue,
                              priority: event.level.rawValue, subject: subject, change: label,
                              before: alias(event.old), after: event.outcome?.rawValue ?? alias(event.new),
                              evidence: evidence, group: "group-\(index + 1)", confidence: trust,
                              observedUTC: event.sourceDate.map { formatter.string(from: $0) }, recheck: event.outcome,
                              expectedMaintenance: event.maintenance == true,
                              acknowledged: mark.acknowledged, bookmarked: mark.bookmark)
                output.append(row)
            }
        }
        rows = output
    }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
    func pdf() throws -> Data {
        let pages = try ReportPages()
        pages.heading(simulated ? "Incident timeline · Simulated" : "Incident timeline")
        pages.paragraph(summary)
        pages.paragraph(limitation)
        for item in rows {
            pages.ensureSpace(112)
            pages.title(item.utc + "    /    " + item.subject + "    /    " + item.change)
            pages.paragraph([item.group, item.category, item.priority, item.evidence, item.confidence].joined(separator: " · "))
            if let date = item.observedUTC { pages.paragraph("Source observation " + date) }
            if item.expectedMaintenance { pages.paragraph("During expected maintenance") }
            if let check = item.recheck { pages.paragraph("Recheck · " + check.rawValue) }
            pages.paragraph("Before    " + item.before + "    After    " + item.after +
                            (item.acknowledged ? "    Acknowledged" : "") + (item.bookmarked ? "    Bookmarked" : ""))
        }
        return try pages.finish()
    }
}

struct TimelineExport: View {
    let report: TimelineReport
    @Environment(\.dismiss) private var close
    @State private var result = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Redacted incident timeline").font(.title2.bold())
            Text(report.limitation).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Text(report.summary).font(.headline)
            ScrollView {
                Text((try? String(decoding: report.json(), as: UTF8.self)) ?? "Preview unavailable")
                    .font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
            }.background(panel)
            if !result.isEmpty { Text(result).foregroundColor(amber) }
            HStack {
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save JSON…") { save(false) }.disabled(report.rows.isEmpty)
                Button("Save PDF…") { save(true) }.buttonStyle(.borderedProminent).disabled(report.rows.isEmpty)
            }
        }.padding(22).frame(width: 635, height: 515)
    }
    func save(_ pdf: Bool) {
        let dialog = NSSavePanel()
        dialog.allowedContentTypes = [pdf ? .pdf : .json]
        dialog.nameFieldStringValue = "portpilot-incident." + (pdf ? "pdf" : "json")
        guard dialog.runModal() == .OK, let target = dialog.url else { return }
        do {
            let bytes = try pdf ? report.pdf() : report.json()
            try bytes.write(to: target, options: .atomic)
            close()
        } catch { result = "Could not save the report. Choose a writable folder and retry." }
    }
}
