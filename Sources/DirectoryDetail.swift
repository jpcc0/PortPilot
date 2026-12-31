import SwiftUI

struct DirectoryDetail: View {
    @ObservedObject var app: Pilot
    @ObservedObject var network: NetworkReview
    let index: DirectoryIndex
    let entry: DirectoryEntry
    let ready: Bool
    @Binding var preview: PortTrace.Target?
    let follow: (String) -> Void
    let changed: () -> Void
    @State private var chosen: UUID?
    @State private var edit = false
    @State private var linking = false
    @State private var approval = false
    @State private var traceReading: UUID?
    @FocusState private var traceFocus: Bool

    private var context: ReviewContext { app.book.context ?? ReviewContext(sessionID: network.sessionID) }
    private var observation: DirectoryObservation {
        entry.observations.first { $0.id == chosen } ?? entry.selected
    }
    private var live: Bool {
        ready && entry.current && observation.id == entry.selected.id && network.sessionID == entry.reading.sessionID
            && network.environmentID == entry.reading.environmentID
            && !entry.reading.map.isOld(at: network.clock) && !network.stale
    }
    private var canDisplay: Bool {
        guard live, let link = network.selected else { return false }
        return entry.reading.map.matches(link)
    }
    private var links: [DirectoryEntry] { index.linked(to: entry.id, in: context) }

    var body: some View {
        if let traceReading {
            if !ready {
                ProgressView("Checking observations…")
            } else if let path = index.trace(from: entry.id, reading: traceReading,
                                             link: network.stale ? nil : network.selected, now: network.clock) {
                TracePanel(app: app, network: network, path: path, back: endTrace, preview: $preview)
            } else {
                VStack(spacing: 12) {
                    Text("The selected reading is no longer in Inventory.")
                    Button("Back to record", action: endTrace).keyboardShortcut("[")
                }
            }
        } else {
            record
        }
    }

    private func endTrace() {
        traceReading = nil
        DispatchQueue.main.async { traceFocus = true }
    }

    private var record: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                if entry.observations.count > 1 { history }
                evidence
                let row = observation.station
                VStack(alignment: .leading, spacing: 7) {
                    if row.name != entry.name { field("Reported", row.name) }
                    field("Address", row.ip)
                    field("VLAN", row.vlan)
                    field("Status", row.availability)
                    field("Vendor", row.vendor)
                    field("Model", row.model)
                    field("Firmware", row.firmware)
                    field("Advisory", row.advisory)
                    field("Area", row.area)
                    field("Services", row.services?.joined(separator: ", "))
                }
                if !observation.peers.isEmpty { relationships }
                associations
                personal
            }
            .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $edit) {
            DirectoryEditSheet(notes: entry.notes) { notes in
                update { state in state.updateNotes(notes, for: entry.id) }
            }
        }
        .sheet(isPresented: $linking) {
            DirectoryLinkSheet(index: index, entry: entry, context: context) { peer in
                update { state in index.link(entry.id, peer.id, in: &state, at: network.clock) }
            }
        }
        .alert(entry.notes.approved ? "Remove local approval?" : "Approve this record?", isPresented: $approval) {
            Button("Cancel", role: .cancel) {}
            Button(entry.notes.approved ? "Revoke" : "Approve") {
                var notes = entry.notes
                notes.approved.toggle()
                update { $0.updateNotes(notes, for: entry.id) }
            }
        } message: {
            Text("This preference applies only to this record in " + app.environmentName +
                 ". It does not modify a saved setup, verify identity or approve linked devices.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: entry.icon).font(.title2).foregroundColor(.blue)
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.name).font(.title3.weight(.semibold)).textSelection(.enabled)
                    Text(entry.role + " · " + (live ? "Current report" : "Historical report"))
                        .font(.callout).foregroundColor(.secondary)
                }
            }
            HStack {
                if canDisplay, let socket = entry.socket {
                    Button("Locate port " + socket.name) { show(port: true) }
                        .buttonStyle(.borderedProminent).lineLimit(1)
                    traceButton
                } else if !AtlasGraph.Role(observation.station.role).isSwitch {
                    traceButton.buttonStyle(.borderedProminent)
                }
            }
            if canDisplay {
                Button("Show in Topology") { show(port: false) }.buttonStyle(.link)
            } else if live {
                Text("Select " + entry.reading.map.interface + " with the original address to open this map.")
                    .font(.callout).foregroundColor(.secondary)
            }
        }
    }

    private var traceButton: some View {
        Button { traceReading = observation.id } label: {
            Label("Trace to port", systemImage: "point.3.connected.trianglepath.dotted")
        }.disabled(!ready).focused($traceFocus).keyboardShortcut("t")
            .help("Inspect placement, confirmed links and switch evidence (⌘T)")
            .accessibilityLabel("Trace " + entry.name + " to port")
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 7) {
            Picker("Reading", selection: Binding(get: { observation.id }, set: { chosen = $0 })) {
                ForEach(entry.observations.reversed()) { item in
                    Text(stamp(item.date)).tag(item.id)
                }
            }
            if let offset = entry.observations.firstIndex(where: { $0.id == observation.id }), offset > 0 {
                let previous = entry.observations[offset - 1]
                let lines = observation.changes(after: previous)
                if !lines.isEmpty {
                    Text("Since " + stamp(previous.date)).font(.caption.weight(.medium)).foregroundColor(.secondary)
                    ForEach(lines, id: \.self) { Text($0).font(.callout) }
                }
            }
        }
    }

    private var evidence: some View {
        VStack(alignment: .leading, spacing: 7) {
            Divider()
            field("Source", entry.sourceName)
            field("Observed", stamp(observation.date))
            if let first = entry.observations.first, let last = entry.observations.last, first.id != last.id {
                field("First seen", stamp(first.date))
                field("Last seen", stamp(last.date))
            }
            if entry.ambiguous {
                Label("Identity uncertain · This reading stands alone.", systemImage: "questionmark.circle")
                    .font(.callout)
            }
            ForEach(observation.conflicts, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle").font(.callout).foregroundColor(.primary)
            }
            if !live {
                Text("Last known only. A missing or expired observation does not prove disconnection.")
                    .font(.callout).foregroundColor(.secondary)
            }
        }
    }

    private var relationships: some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            Text("Reported relationships").font(.headline)
            ForEach(observation.peers) { peer in
                VStack(alignment: .leading, spacing: 2) {
                    Text(peer.evidence).font(.caption).foregroundColor(.secondary)
                    if let id = peer.device, let other = index[id], other.selected.id == observation.id {
                        Button { follow(id) } label: {
                            HStack(alignment: .firstTextBaseline) {
                                Text(peer.summary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                Image(systemName: "chevron.right").font(.caption)
                            }.foregroundColor(.blue)
                        }.buttonStyle(.plain).accessibilityLabel("Follow " + peer.summary)
                    } else { Text(peer.summary) }
                }
            }
        }
    }

    private var associations: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack {
                Text("Linked by you").font(.headline)
                Spacer()
                if live && !entry.ambiguous {
                    Button("Link record…") { linking = true }.buttonStyle(.link)
                }
            }
            ForEach(links) { peer in
                HStack {
                    Button { follow(peer.id) } label: {
                        Label(peer.name, systemImage: "link").foregroundColor(.blue)
                            .multilineTextAlignment(.leading)
                    }.buttonStyle(.plain)
                    Spacer()
                    Button("Unlink") {
                        update { state in DirectoryIndex.unlink(entry.id, peer.id, in: &state) }
                    }.buttonStyle(.link)
                }
                Text(peer.sourceName + " · " + (peer.current ? "Current" : "Historical"))
                    .font(.caption).foregroundColor(.secondary)
            }
            if links.isEmpty {
                Text("Records stay separate until you confirm a link across sources.")
                    .font(.callout).foregroundColor(.secondary)
            }
        }
    }

    private var personal: some View {
        let rule = context.requirements[context.key]?.first { $0.kind == .device && $0.device == entry.id }
        return VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack {
                Text("Local notes").font(.headline)
                Spacer()
                Button("Edit…") { edit = true }.buttonStyle(.link)
            }
            field("Alias", entry.notes.alias)
            field("Room", entry.notes.room)
            field("Owner", entry.notes.owner)
            field("Notes", entry.notes.note)
            HStack {
                Text(entry.notes.approved ? "Approved locally" : "Unapproved").foregroundColor(.secondary)
                if !entry.ambiguous && (live || entry.notes.approved) {
                    Button(entry.notes.approved ? "Revoke…" : "Approve…") { approval = true }.buttonStyle(.link)
                }
            }
            if !entry.ambiguous {
                Text("Readiness").foregroundColor(.secondary)
                Picker("Readiness", selection: Binding<Int>(
                    get: { rule.map { $0.optional ? 1 : 2 } ?? 0 },
                    set: { choice in update { $0.track(entry, optional: choice == 0 ? nil : choice == 1) } }
                )) {
                    Text("Off").tag(0)
                    Text("Optional").tag(1)
                    Text("Required").tag(2)
                }.labelsHidden().pickerStyle(.segmented).tint(.blue)
                    .accessibilityLabel("Readiness check for " + entry.name)
            }
        }
    }

    @ViewBuilder private func field(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(label).foregroundColor(.secondary).frame(width: 78, alignment: .leading)
                Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private func stamp(_ date: Date) -> String { app.stamp(date) }
    private func show(port: Bool) {
        guard canDisplay else { return }
        network.display(entry.reading, station: entry.station.id)
        if port {
            app.savedView = false
            app.portFocus = .station(entry.station.id)
            app.go(.connection)
        } else { app.openPage(.map) }
    }
    private func update(_ apply: (inout ReviewContext) -> Void) {
        guard var state = app.book.context, state.environmentID == entry.reading.environmentID else { return }
        apply(&state)
        app.book.context = state
        app.persistBook()
        changed()
    }
}

private struct DirectoryEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var notes: DeviceNotes
    let save: (DeviceNotes) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit local notes").font(.headline)
            Form {
                TextField("Alias", text: $notes.alias)
                TextField("Room", text: $notes.room)
                TextField("Owner", text: $notes.owner)
                TextField("Notes", text: $notes.note, axis: .vertical).lineLimit(3...5)
            }.textFieldStyle(.roundedBorder)
            Text("Local history is stored in plain text. Keep credentials out of notes.")
                .font(.caption).foregroundColor(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(notes); dismiss() }.keyboardShortcut(.defaultAction)
                    .disabled(notes.note.count > 500 || [notes.alias, notes.room, notes.owner].contains { $0.count > 80 })
            }
        }.padding(20).frame(width: 410)
    }
}

private struct DirectoryLinkSheet: View {
    @Environment(\.dismiss) private var dismiss
    let index: DirectoryIndex
    let entry: DirectoryEntry
    let context: ReviewContext
    let link: (DirectoryEntry) -> Void
    @State private var selected: String?
    @State private var query = ""
    var body: some View {
        let items = index.entries.filter {
            index.canLink(entry.id, $0.id, in: context) && (query.isEmpty || $0.filter.localizedCaseInsensitiveContains(query))
        }
        let candidate = items.first { $0.id == selected }
        VStack(alignment: .leading, spacing: 12) {
            Text("Link “" + entry.name + "” to another source").font(.headline)
            Text("Check both records independently. A shared name or IP is insufficient. Linking does not change approval or prove a cable path.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            TextField("Filter records", text: $query).textFieldStyle(.roundedBorder)
            if items.isEmpty {
                Text("No eligible records. Open a current report from a different source and check for an existing link.")
                    .foregroundColor(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(items, selection: $selected) { row in
                    VStack(alignment: .leading) {
                        Text(row.name)
                        Text([row.sourceName, row.role, row.station.ip].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Confirm link") {
                    if let candidate { link(candidate); dismiss() }
                }.disabled(candidate == nil).keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 445, height: 415)
    }
}
