import SwiftUI
import UniformTypeIdentifiers

/// Export keys and labels are controlled here. Never export a display string,
/// arbitrary evidence, profile label or annotation from local storage.
struct TimelineReport: Encodable {
    let format = "portpilot.incident.v2"
    let simulated: Bool
    let limitation = "Aliases apply only within this report. Names, addresses, identifiers, paths and notes are withheld. Times can correlate activity. Observations cannot verify identity."
    struct Row: Encodable {
        let utc, category, priority, subject, change, before, after, evidence: String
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
            "Interface no longer addressed", "Environment saved", "Primary interface", "VPN changed", "MTU changed"
        ]
        let rates: Set<String> = ["1.5 Mb/s", "12 Mb/s", "480 Mb/s", "100 Mb/s", "1 Gb/s", "2.5 Gb/s", "5 Gb/s", "10 Gb/s", "20 Gb/s", "Unavailable", "Disconnected", "Connected", "Online", "Offline"]
        func alias(_ input: String) -> String {
            if rates.contains(input) { return input }
            if let result = values[input] { return result }
            let value = "value-\(values.count + 1)"
            values[input] = value
            return value
        }
        rows = entries.sorted { $0.date < $1.date }.map { event in
            let key = event.recordID?.uuidString ?? event.subject
            if subjects[key] == nil { subjects[key] = "item-\(subjects.count + 1)" }
            let mark = marks[event.id.uuidString] ?? Mark()
            let label = titles.contains(event.title) ? event.title : event.domain.rawValue + " observation"
            let evidence: String
            switch event.domain {
            case .hardware: evidence = "Hardware journal"
            case .network: evidence = event.evidence.hasPrefix("Bonjour") ? "Bonjour advertisement" : "Interface configuration"
            case .infrastructure: evidence = "Supplied report"
            case .profile: evidence = "Local preference"
            }
            return Row(utc: formatter.string(from: event.date), category: event.domain.rawValue,
                       priority: event.level.rawValue, subject: subjects[key]!, change: label,
                       before: alias(event.old), after: alias(event.new), evidence: evidence,
                       acknowledged: mark.acknowledged, bookmarked: mark.bookmark)
        }
    }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
    func pdf() throws -> Data {
        let pages = try ReportPages()
        pages.heading(simulated ? "Incident timeline · Simulated" : "Incident timeline")
        pages.paragraph(limitation)
        for item in rows {
            pages.ensureSpace(72)
            pages.title(item.utc + "    /    " + item.subject + "    /    " + item.change)
            pages.paragraph(item.category + " · " + item.priority + " · " + item.evidence)
            pages.paragraph("Before: " + item.before + "    Current: " + item.after +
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
            Text("\(report.rows.count) filtered events · Both formats use these fields").font(.headline)
            ScrollView {
                Text((try? String(decoding: report.json(), as: UTF8.self)) ?? "Preview unavailable")
                    .font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
            }.background(panel)
            if !result.isEmpty { Text(result).foregroundColor(amber) }
            HStack {
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save JSON…") { save(false) }
                Button("Save PDF…") { save(true) }.buttonStyle(.borderedProminent)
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
