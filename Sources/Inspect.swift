import SwiftUI

extension Pilot {
    func stamp(_ date: Date) -> String {
        let format = DateFormatter()
        format.dateStyle = .medium
        format.timeStyle = .medium
        if demo { format.timeZone = TimeZone(secondsFromGMT: 0) }
        return format.string(from: date) + (demo ? " UTC" : "")
    }
}

struct Evidence: View {
    @ObservedObject var app: Pilot
    let record: Record
    var body: some View {
        ScrollView {
            EvidenceContents(app: app, record: record).padding(18)
        }.frame(maxHeight: .infinity).background(surface.opacity(0.65))
    }
}

struct EvidenceContents: View {
    @ObservedObject var app: Pilot
    let record: Record
    var d: Device { record.device }
    @State var advanced = false
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Group {
            Text("Inspector").font(.headline)
            field("Manufacturer", d.vendor.isEmpty ? nil : d.vendor)
            field("Product", d.name)
            field("Functions", d.functions)
            Divider()
            field("Connection path", app.journal.labels[d.path].map { $0 + " · " + d.path } ?? d.path, mono: true)
            field("Negotiated link", d.link)
            field("Advertised maximum", d.maximum)
            field("Requested current", d.requestMA.map { "\($0) mA" })
            }
            Text("Throughput and live power are not measured.").font(.caption).foregroundColor(.secondary)
            Divider()
            field("Recognition", record.confidence.rawValue)
            if record.confidence != .consistent {
                Text("Missing or shared identifiers make this match uncertain. Check the port and functions.").font(.callout).foregroundColor(.secondary)
            }
            DisclosureGroup("Advanced evidence", isExpanded: $advanced) {
                VStack(alignment: .leading, spacing: 12) {
                    field("Source", d.source)
                    field("Vendor / product", d.vid == nil && d.pid == nil ? nil : d.hexIDs, mono: true)
                    field("Revision", d.revision, mono: true)
                    field("Interface classes", d.interfaces.isEmpty ? nil : d.interfaces.joined(separator: "\n"), mono: true)
                    field("Reported serial", (app.serial == nil && d.digest == nil) ? nil : app.reveal ? app.serial : "••••••••", mono: true)
                    if app.serial != nil || !d.ports.isEmpty {
                        Toggle("Reveal identifiers", isOn: $app.reveal).toggleStyle(.checkbox)
                    }
                    field("First seen", app.stamp(record.first))
                    field("Last observed", app.stamp(record.last))
                    Text("Unavailable means the OS omitted the value or the device is offline.").font(.caption).foregroundColor(.secondary)
                }.padding(.top, 9)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    func field(_ title: String, _ value: String?, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.callout).foregroundColor(.secondary)
            Text(value ?? "Unavailable · Not reported").font(mono ? .system(.callout, design: .monospaced) : .body)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct Metadata: View {
    @ObservedObject var app: Pilot
    let record: Record
    var d: Device { record.device }
    func bytes(_ value: Int64?) -> String { value.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "Unavailable" }
    var body: some View {
        ForEach(Array(d.volumes.enumerated()), id: \.offset) { _, volume in
            VStack(alignment: .leading, spacing: 7) {
                Label(volume.name, systemImage: "externaldrive").font(.headline)
                Text((volume.filesystem ?? "Unavailable filesystem") + " · " + (volume.mounted ? "Mounted" : "Unmounted"))
                Text("\(bytes(volume.capacity)) capacity · \(bytes(volume.free)) free")
                if !app.demo && record.connected && Eject.eligible(d) {
                    Button(app.ejecting ? "Ejecting…" : "Eject volume…") { app.present(.eject) }
                        .disabled(app.ejecting || app.problem != nil)
                } else if volume.mounted {
                    Text("Use Finder to eject mounted volumes before unplugging.").font(.callout).foregroundColor(.secondary)
                }
            }
        }
        ForEach(d.networks, id: \.self) { network in Label(network, systemImage: "network").monospaced() }
        ForEach(Array(d.ports.enumerated()), id: \.offset) { index, port in
            HStack {
                Text(app.reveal ? port : "Serial path \(index + 1) · ••••").monospaced().textSelection(.enabled)
                Spacer()
                Button(app.reveal ? "Hide" : "Reveal") { app.reveal.toggle() }
                Button("Copy path") { app.copy(port) }.disabled(!record.connected)
            }
        }
        if d.kinds.contains(.serial) && d.ports.isEmpty { Text("Serial path unavailable · No current BSD service").foregroundColor(.secondary) }
    }
}

struct HistoryView: View {
    @ObservedObject var app: Pilot
    let record: Record
    @State var all = false
    var events: [Event] {
        let ids = Set(app.journal.branch(record.id, connectedOnly: false).map(\.id))
        return app.journal.events.reversed().filter { all || $0.recordID == nil || $0.recordID.map(ids.contains) == true }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Device history").font(.headline)
            Text("First seen  " + app.stamp(record.first))
            Text("Last seen  " + app.stamp(record.last))
            ForEach(app.journal.revisions.reversed().filter { $0.records.contains(where: { $0.id == record.id }) }) { revision in
                HStack {
                    VStack(alignment: .leading) {
                        Label(revision.name, systemImage: "bookmark")
                        Text(app.stamp(revision.date) + (revision.revoked == nil ? "" : " · Revoked")).font(.callout).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Compare") { app.chosen = revision.id; app.pane = .changes }
                }
            }
            Divider()
            HStack {
                Text("Timeline").font(.headline)
                Spacer()
                Toggle("All accessories", isOn: $all)
            }
            HStack {
                Button("Export for Blackbox…") { app.present(.blackbox) }
                Button("Incident report…") { app.present(.report) }
            }
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(events) { event in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(event.action.title).fontWeight(.medium)
                            Spacer()
                            Text(app.stamp(event.utc)).font(.caption).foregroundColor(.secondary)
                        }
                        if let d = event.device {
                            Text([d.name, d.functions, d.link ?? "Unavailable", d.path].joined(separator: " · ")).font(.callout).foregroundColor(.secondary)
                        }
                        if !event.detail.isEmpty { Text(event.detail).foregroundColor(.secondary) }
                    }
                    Divider()
                }
            }
        }
    }
}

extension Action {
    var title: String {
        switch self {
        case .gap: return "Observation gap"
        case .link: return "Link changed"
        case .review: return "Kept under review"
        case .interfaces_changed: return "Interfaces changed"
        default: return rawValue.capitalized
        }
    }
}

struct PortCheck: View {
    @ObservedObject var app: Pilot
    let record: Record
    var baseline: Revision? {
        if let test = app.reference, test.root == record.id || app.replugged == record.id { return test }
        return app.revision
    }
    var old: Record? { baseline?.records.first { $0.id == record.id } ?? baseline?.records.first }
    var missing: [String] {
        let current = app.journal.branch(record.id)
        return baseline?.records.flatMap { r -> [String] in
            guard r.id == record.id || r.parent == record.id else { return [] }
            guard let match = current.first(where: { $0.id == r.id }) else { return [r.name] }
            return r.device.kinds.subtracting(match.device.kinds).sorted().map(\.title) +
                (r.device.keyboard && !match.device.keyboard ? ["Keyboard"] : [])
        } ?? []
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Compare two connections").font(.headline)
                Spacer()
                Button { app.openThunderbolt() } label: {
                    Label("Thunderbolt ports", systemImage: "bolt.fill")
                }.buttonStyle(.link)
            }
            if app.reference != nil {
                Text("A recorded · " + (app.unplugged ? (app.replugged == nil ? "Waiting for one matching accessory" : "Check the reconnected accessory") : "Waiting for disconnect"))
                if let candidate = app.journal.record(app.replugged), candidate.id != record.id {
                    Button("Inspect reconnected accessory") { app.select(candidate); app.pane = .check }
                }
            } else if let base = baseline {
                Text("Using “\(base.name)” as the reference.").foregroundColor(.secondary)
            }
            if let previous = old, record.connected {
                Text("Connection path").fontWeight(.medium)
                Difference(old: previous.device.path, new: record.device.path)
                Text("Negotiated link").fontWeight(.medium)
                Difference(old: previous.device.link ?? "Unavailable", new: record.device.link ?? "Unavailable")
                Text("Missing functions · " + (missing.isEmpty ? "None observed" : missing.joined(separator: ", ")))
            }
            Divider()
            Text("Eject mounted drives in Finder before moving anything.").fontWeight(.semibold)
            Text("Record A. Unplug, wait for Disconnected, then change just one cable or port and reconnect for B. Return here to label the observed port.").lineSpacing(2)
            HStack {
                Button("Record A") { app.beginCheck() }.disabled(!record.connected)
                if app.reference != nil {
                    Button("Cancel check") { app.reference = nil; app.replugged = nil }
                }
                if app.replugged == record.id && app.reference != nil && record.device.path != "Unavailable" {
                    Button("Label this port…") { app.present(.port) }.buttonStyle(.borderedProminent)
                }
            }
            Text("Keep the cable and try the Mac directly to isolate the dock. Then swap only the cable. If both links stay slow, check the host and device limits.").foregroundColor(.secondary).lineSpacing(2)
            Text("No data is written to the drive. Paths identify routes, not physical sides.").font(.callout).foregroundColor(.secondary)
        }
    }
}
