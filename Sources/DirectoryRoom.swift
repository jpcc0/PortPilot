import SwiftUI

struct DirectoryRoom: View {
    @ObservedObject var app: Pilot
    @ObservedObject var network: NetworkReview
    @State private var index = DirectoryIndex(context: ReviewContext(), now: .distantPast)
    @State private var selected: String?
    @State private var query = ""
    @State private var source = "*"
    @State private var history = false
    @State private var revision = 0
    @State private var building = true
    @State private var loaded: RevisionToken?
    @State private var preview: PortTrace.Target?
    @State private var listRevision = 0
    @FocusState private var listFocus: Bool
    @FocusState private var searchFocus: Bool

    init(app: Pilot, network: NetworkReview) {
        self.app = app
        self.network = network
        _selected = State(initialValue: app.highlightedDevice)
    }

    private var context: ReviewContext { app.book.context ?? ReviewContext(sessionID: network.sessionID) }
    private struct RevisionToken: Equatable {
        var session: UUID
        var environment: UUID?
        var readings: [UUID]
        var associations: [UUID]
        var revision: Int
        var fresh: [UUID]
    }
    private var token: RevisionToken {
        let values = context.sources.filter { $0.environmentID == network.environmentID }
        let now = network.clock
        return RevisionToken(session: network.sessionID, environment: network.environmentID,
                             readings: values.map(\.id), associations: context.associations.map(\.id), revision: revision,
                             fresh: values.filter { (-60...900).contains(now.timeIntervalSince($0.date)) }.map(\.id))
    }
    private var hardware: [Record] {
        guard app.problem == nil, !app.loading, source == "*" || source == "local" else { return [] }
        let previous = history ? Set(app.book.events.compactMap {
            $0.environmentID == network.environmentID ? $0.recordID : nil
        }) : []
        return app.journal.records.filter { row in
            guard row.connected || previous.contains(row.id), !row.device.internalDevice || app.showInternal else { return false }
            if query.isEmpty { return true }
            let unit = row.device
            let labels = [row.name, unit.name, unit.vendor, unit.path, unit.controller, unit.transport]
            let extra = unit.networks + unit.interfaces + unit.ports + unit.kinds.map(\.title)
            return (labels + extra).joined(separator: " ").localizedCaseInsensitiveContains(query)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    private var records: [DirectoryEntry] {
        guard loaded?.session == network.sessionID, loaded?.environment == network.environmentID else { return [] }
        return index.entries.filter {
            (source == "*" || source == $0.source) && (history || $0.current)
                && (query.isEmpty || $0.filter.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        let request = token
        let items = records
        let usb = hardware
        let visible = items.map(\.id) + usb.map { DirectoryIndex.hardwareKey($0.id) }
        let first = visible.first
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                TextField("Name, address, port or room", text: $query)
                    .textFieldStyle(.roundedBorder).focused($searchFocus)
                    .accessibilityLabel("Search inventory")
                    .background(Button("") { searchFocus = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true))
                    .onSubmit { selected = first; listFocus = true }
                HStack(spacing: 10) {
                    sourcePicker
                    Toggle("History", isOn: $history).toggleStyle(.checkbox).fixedSize()
                        .help("Include previous sessions and expired reports for this environment")
                }.padding(.horizontal, 9).frame(height: 32).portPilotToolbar()
                Button { app.openPage(.providers) } label: {
                    Label("Sources", systemImage: "externaldrive.connected.to.line.below")
                }
            }.padding(.horizontal, 18).frame(height: 52).background(surface)
            Divider()
            if building && loaded?.session != network.sessionID {
                ProgressView("Organizing reports…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if first == nil {
                empty
            } else {
                HSplitView {
                    ScrollViewReader { proxy in
                        List(selection: $selected) {
                            if !items.isEmpty {
                                Section("Reported · " + String(items.count)) {
                                    ForEach(items) { item in
                                        line(item.name, icon: item.icon, detail: item.role,
                                             previous: !item.current, warning: !item.selected.conflicts.isEmpty)
                                            .tag(item.id)
                                    }
                                }
                            }
                            if !usb.isEmpty {
                                Section("This Mac · " + String(usb.count)) {
                                    ForEach(usb) { item in
                                        line(item.name, icon: "cable.connector", detail: item.device.transport,
                                             previous: !item.connected, warning: item.review)
                                            .tag(DirectoryIndex.hardwareKey(item.id))
                                    }
                                }
                            }
                        }.listStyle(.inset).focused($listFocus)
                            .accessibilityLabel("Inventory")
                            .onChange(of: selected) { value in
                                if let value {
                                    DispatchQueue.main.async {
                                        if selected == value { proxy.scrollTo(value) }
                                    }
                                }
                            }
                            .onAppear {
                                // The bridge installs NSTableView rows after the
                                // first layout pass. Scroll once they exist.
                                if let selected {
                                    DispatchQueue.main.async { proxy.scrollTo(selected, anchor: .center) }
                                }
                            }
                    }.id(listRevision).frame(minWidth: 178, idealWidth: 215, maxWidth: 255)
                    detail(items: items, usb: usb, ready: loaded == request)
                        .frame(minWidth: 316, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .background(panel)
        .ignoresSafeArea()
        .disabled(preview != nil)
        .accessibilityHidden(preview != nil)
        .overlay {
            if let preview, loaded == request {
                TraceMap(app: app, network: network, target: preview) { self.preview = nil }
            }
        }
        .onChange(of: request) { _ in preview = nil }
        .onChange(of: selected) { _ in preview = nil }
        .task(id: request) { await rebuild(request) }
        .onChange(of: visible) { ids in
            guard loaded?.session == network.sessionID, !building else { return }
            if !ids.contains(selected ?? "") {
                let current = records.map(\.id) + hardware.map { DirectoryIndex.hardwareKey($0.id) }
                if !current.contains(selected ?? "") { selected = current.first }
            }
        }
        .onChange(of: app.highlightedDevice) { id in
            if let id, index[id] != nil {
                follow(id)
                app.highlightedDevice = nil
            }
        }
        .onChange(of: network.sessionID) { _ in
            selected = nil; source = "*"; history = false; query = ""
        }
        .onDisappear { app.highlightedDevice = nil }
    }

    @MainActor private func rebuild(_ request: RevisionToken) async {
        let state = context
        let now = network.clock
        building = true
        let task = Task.detached(priority: .userInitiated) { DirectoryIndex(context: state, now: now) }
        let next = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        guard !Task.isCancelled, request == token else { return }
        index = next
        loaded = request
        building = false
        if let key = app.highlightedDevice, next[key] != nil {
            follow(key)
            app.highlightedDevice = nil
        } else if selected == nil {
            selected = next.entries.first(where: { $0.current })?.id ?? hardware.first.map { DirectoryIndex.hardwareKey($0.id) }
        }
    }

    private var sourcePicker: some View {
        let sources = Dictionary(grouping: index.entries, by: \.source)
        let labels = sources.compactMapValues { $0.first?.sourceName }
        return Picker("Source", selection: $source) {
            Text("All sources").tag("*")
            Text("This Mac").tag("local")
            Divider()
            ForEach(labels.keys.sorted(), id: \.self) { key in
                let name = labels[key] ?? "Report"
                let duplicate = labels.values.filter { $0 == name }.count > 1
                Text(duplicate ? name + " · " + key.prefix(5) : name).tag(key)
            }
        }.labelsHidden().pickerStyle(.menu).frame(width: 145).accessibilityLabel("Filter by source")
    }

    @ViewBuilder private func detail(items: [DirectoryEntry], usb: [Record], ready: Bool) -> some View {
        if let entry = items.first(where: { $0.id == selected }) {
            DirectoryDetail(app: app, network: network, index: index, entry: entry, ready: ready, preview: $preview,
                            follow: follow, changed: { revision += 1 }).id(entry.id)
        } else if let row = usb.first(where: { DirectoryIndex.hardwareKey($0.id) == selected }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Label(row.name, systemImage: "cable.connector").font(.title3.weight(.semibold))
                    Text(row.connected ? "Connected to this Mac" : "Previously connected").foregroundColor(.secondary)
                    Text(row.device.kinds.sorted().map(\.title).joined(separator: " · "))
                    Text([row.device.vendor, row.device.path, row.device.link ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                    Text(row.confidence.rawValue)
                    Text(app.journal.approved(row.id) ? "Approved version on file" : "No approved version")
                    Divider()
                    Text("First seen  " + app.stamp(row.first))
                    Text("Last seen  " + app.stamp(row.last))
                    Button("Inspect in Devices") { app.navigate(row.id, to: row.connected ? .overview : .history) }
                        .buttonStyle(.borderedProminent).tint(.blue)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
            }
        } else {
            Text("Choose a device to see its evidence.").foregroundColor(.secondary)
        }
    }

    private func follow(_ id: String) {
        // A deep link can select a row outside the old filter. Rebind the
        // native list to the new result set before revealing that selection.
        if !query.isEmpty || source != "*" || (!history && index[id]?.current == false) { listRevision += 1 }
        if index[id]?.current == false { history = true }
        source = "*"
        query = ""
        selected = id
    }

    private func line(_ name: String, icon: String, detail: String, previous: Bool, warning: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon).frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).lineLimit(1).truncationMode(.middle)
                Text((previous ? "History · " : "") + detail).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if warning {
                Image(systemName: "exclamationmark.triangle").foregroundColor(.orange).accessibilityLabel("Review")
            }
        }.padding(.vertical, 3).help(name).accessibilityElement(children: .combine)
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "externaldrive.connected.to.line.below").font(.title).foregroundColor(.secondary)
            Text(query.isEmpty ? "No devices in this view" : "No matching devices").font(.headline)
            Text("Connect a device or open a report in Sources. History includes earlier readings for this environment.")
                .multilineTextAlignment(.center).foregroundColor(.secondary).frame(maxWidth: 320)
            if !query.isEmpty || source != "*" {
                Button("Clear filters") { query = ""; source = "*" }
            } else if !history && !index.entries.isEmpty {
                Button("Show history") { history = true }
            } else {
                Button("Open Sources") { app.openPage(.providers) }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
