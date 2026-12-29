import SwiftUI

let amber = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ?
    NSColor.systemOrange : NSColor(calibratedRed: 0.64, green: 0.34, blue: 0, alpha: 1)
})
let panel = Color(nsColor: .controlBackgroundColor)
let surface = Color(nsColor: .windowBackgroundColor)

struct PilotWindow: View {
    @ObservedObject var app: Pilot
    @FocusState var searching: Bool
    var body: some View {
        switch app.room {
        case .devices: hardware
        case .network: NetworkWorkspace(app: app, state: app.network)
        case .security, .timeline: IncidentRoom(app: app, network: app.network, security: app.room == .security).id(app.room)
        case .places: PlaceRoom(app: app, network: app.network)
        }
    }

    private var hardware: some View {
        GeometryReader { geometry in
            let right = app.inspector && geometry.size.width >= 1030
            VStack(spacing: 0) {
                header(geometry.size.width)
                Divider()
                if let problem = app.problem {
                    notice(problem, icon: "exclamationmark.triangle", color: amber) { app.refresh() }
                } else if let warning = app.warning {
                    notice(warning, icon: "exclamationmark.triangle", color: amber) { app.warning = nil }
                }
                if let message = app.message {
                    notice(message, icon: "info.circle", color: .blue) { app.message = nil }
                }
                HStack(spacing: 0) {
                    Sidebar(app: app).frame(width: geometry.size.width < 950 ? 218 : 244)
                    Divider()
                    if app.table {
                        InventoryTable(app: app)
                    } else if let r = app.selected, !app.loading || app.problem != nil {
                        Detail(app: app, record: r, right: right).frame(maxWidth: .infinity, maxHeight: .infinity)
                        if right {
                            Divider()
                            Evidence(app: app, record: r).frame(width: 255)
                        }
                    } else {
                        empty
                    }
                }.frame(maxHeight: .infinity)
                Divider()
                bottom
            }.background(panel)
        }
        .ignoresSafeArea()
        .sheet(item: $app.dialog) { sheet in
            if sheet == .blackbox || sheet == .report {
                ExportView(journal: app.journal, selection: app.selection, demo: app.demo, blackbox: sheet == .blackbox)
            } else { EditView(app: app, sheet: sheet) }
        }
    }

    func notice(_ text: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        HStack {
            Label(text, systemImage: icon).foregroundColor(color)
            Spacer()
            Button(app.problem == nil ? "Dismiss" : "Retry", action: action)
        }.padding(.horizontal, 16).padding(.vertical, 7).background(color.opacity(0.07))
    }

    func header(_ width: CGFloat) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 7) {
                Image(nsImage: portGlyph()).foregroundColor(.blue)
                Text("PortPilot").font(.system(size: 15, weight: .semibold))
            }
            Spacer(minLength: 0)
            Button { app.openNetwork() } label: {
                if width >= 980 { Label("Network", systemImage: "network") }
                else { Image(systemName: "network") }
            }.help("Network topology (⌘3)").accessibilityLabel("Network topology").keyboardShortcut("3")
            Button { app.table.toggle() } label: {
                Image(systemName: app.table ? "list.bullet.indent" : "tablecells")
            }.help("Switch tree and table (⌘2)").accessibilityLabel("Switch tree and table").keyboardShortcut("2")
            Divider().frame(height: 18)
            Button { app.present(.approve) } label: {
                Label("Save baseline", systemImage: "bookmark")
            }.keyboardShortcut("s").disabled(app.selected?.connected != true || app.problem != nil || app.loading)
            Button { app.table = false; app.pane = .changes; app.chosen = nil } label: {
                Label("Compare", systemImage: "rectangle.split.2x1")
            }.help("Compare with last approved connection").keyboardShortcut("k").disabled(app.selection == nil)
            Menu {
                Button("Export for Blackbox…") { app.present(.blackbox) }
                Button("Incident report…") { app.present(.report) }
            } label: { Image(systemName: "square.and.arrow.up") }
                .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Export").help("Export a local copy")
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField("Search", text: $app.search).textFieldStyle(.plain).focused($searching)
                if !app.search.isEmpty {
                    Button { app.search = "" } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Clear search")
                }
            }.padding(6).frame(width: width < 950 ? 130 : 185).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
                .background(Button("") { searching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true))
            if width >= 1030 {
                Button { app.inspector.toggle() } label: { Image(systemName: "sidebar.right") }
                    .accessibilityLabel("Toggle inspector").help("Toggle inspector (⌘I)").keyboardShortcut("i")
            }
        }
        .buttonStyle(.plain).labelStyle(.titleAndIcon)
        .padding(.leading, 82).padding(.trailing, 18).frame(height: 52).background(surface)
    }

    var bottom: some View {
        HStack(spacing: 12) {
            if app.demo {
                Label("Simulated data", systemImage: "play.rectangle.fill").fontWeight(.semibold).foregroundColor(.blue)
                Text("Desk dock  ·  \(app.step == 0 ? "Ready" : app.step == 10 ? "Baseline saved" : app.step == 30 ? "Changes observed" : app.step == 42 ? "Serial disconnected" : app.step == 45 ? "Serial reconnected" : "Custom scenario")")
                Spacer()
                ScenarioMenu(app: app)
                if app.step > 0 && app.step < 45 { Button("Restart") { app.sample() }.buttonStyle(.link) }
                Button("Exit sample") { app.live() }
                Button(app.nextTitle) { app.advance() }.buttonStyle(.borderedProminent)
            } else {
                Button { app.openSettings?() } label: { Image(systemName: "gearshape") }.buttonStyle(.plain).accessibilityLabel("Settings")
                Text("\(app.journal.live.count) connected").foregroundColor(.secondary)
                if app.loading { ProgressView().controlSize(.small) }
                Button { app.refresh() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.plain).help("Refresh (⌘R)").accessibilityLabel("Refresh inventory").keyboardShortcut("r")
                Spacer()
                Toggle("Travel mode", isOn: Binding(get: { app.journal.travel != nil }, set: { _ in app.toggleTravel() })).toggleStyle(.switch).controlSize(.small)
                Button("Explore sample dock") { app.sample() }
            }
        }.padding(.horizontal, 16).frame(height: 43).background(surface)
    }

    var empty: some View {
        VStack(spacing: 14) {
            if app.loading { ProgressView(); Text("Reading connections…") }
            else {
                Image(systemName: "cable.connector").font(.system(size: 38)).foregroundColor(.secondary)
                Text(app.problem == nil ? "Connect an accessory" : "Inventory unavailable").font(.title2.bold())
                Text(app.problem ?? "Plug in a dock, drive or adapter to see its functions and save your first connection.").foregroundColor(.secondary).multilineTextAlignment(.center)
                if app.demo {
                    Button("Connect sample dock") { app.simulateHardware(.normal) }.buttonStyle(.borderedProminent)
                } else {
                    Button("Refresh") { app.refresh() }
                    Button("Explore sample dock") { app.sample() }.buttonStyle(.link)
                }
            }
        }.frame(maxWidth: 340).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Sidebar: View {
    @ObservedObject var app: Pilot
    @State var past = false
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    if app.search.isEmpty {
                        Text("Workspace").sectionHeading()
                        ForEach([Workspace.network, .security, .places, .timeline]) { place in
                            Button {
                                if place == .network { app.openNetwork() } else { app.go(place) }
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: place.symbol).frame(width: 18).foregroundColor(.blue)
                                    Text(place == .network ? "Network topology" : place.rawValue)
                                    Spacer()
                                }.contentShape(Rectangle()).padding(.horizontal, 10).frame(height: 26)
                            }.buttonStyle(.plain)
                        }
                        Divider().padding(.top, 7)
                    }
                    Text(app.search.isEmpty ? "Connections" : "Search results").sectionHeading()
                    if app.search.isEmpty {
                        Label("This Mac", systemImage: "laptopcomputer").fontWeight(.medium).padding(.horizontal, 10).frame(height: 29)
                        ForEach(Set(app.journal.live.map { $0.device.controller }).sorted(), id: \.self) { controller in
                            Button { toggle(&app.rootsClosed, controller) } label: {
                                HStack {
                                    chevron(!app.rootsClosed.contains(controller))
                                    Image(systemName: "cpu")
                                    Text(controller).lineLimit(1)
                                }.padding(.leading, 9).frame(height: 27)
                            }.buttonStyle(.plain).foregroundColor(app.path.contains(where: { app.journal.record($0)?.device.controller == controller }) ? .blue : .secondary)
                            if !app.rootsClosed.contains(controller) {
                                branch(nil, controller: controller, level: 0)
                            }
                        }
                    } else {
                        ForEach(app.filtered) { row($0, level: 0, canExpand: false) }
                        if app.filtered.isEmpty { Text("No matching accessories").foregroundColor(.secondary).padding(10) }
                    }
                    Divider().padding(.vertical, 12)
                    Button { past.toggle() } label: {
                        HStack {
                            chevron(past)
                            Label("Disconnected", systemImage: "clock")
                            Spacer()
                            Text("\(offline.count)").monospacedDigit()
                        }.padding(.horizontal, 9)
                    }.buttonStyle(.plain).foregroundColor(.secondary)
                    if past || app.selected?.connected == false {
                        ForEach(offline) { row($0, level: 0, canExpand: false) }
                    }
                    if !app.journal.revisions.isEmpty {
                        Text("Saved arrangements").sectionHeading().padding(.top, 12)
                        ForEach(arrangements) { snapshot in
                            Button {
                                app.table = false
                                app.select(app.journal.record(snapshot.root))
                                app.chosen = snapshot.id
                                app.pane = .changes
                            } label: {
                                Label(snapshot.name, systemImage: "bookmark").lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 11).frame(height: 29)
                            }.buttonStyle(.plain).help("Compare " + snapshot.name)
                        }
                    }
                    if app.journal.travel != nil {
                        Label("Travel mode is on", systemImage: "airplane").foregroundColor(.blue).padding(10)
                        Text("Unfamiliar devices get extra attention. Approvals stay as saved.").font(.callout).foregroundColor(.secondary).padding(.horizontal, 10)
                    }
                }.padding(9)
            }.onChange(of: app.selection) { id in if let id = id { proxy.scrollTo(id) } }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(surface)
    }
    var arrangements: [Revision] {
        var used = Set<UUID>()
        return app.journal.revisions.reversed().filter { $0.revoked == nil && used.insert($0.root).inserted }
    }
    var offline: [Record] { app.journal.records.filter { !$0.connected }.sorted { $0.last > $1.last } }
    func toggle<T: Hashable>(_ set: inout Set<T>, _ key: T) {
        if !set.insert(key).inserted { set.remove(key) }
    }
    func chevron(_ open: Bool) -> some View {
        Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 10, weight: .semibold)).frame(width: 10)
    }
    func branch(_ parent: UUID?, controller: String, level: Int) -> AnyView {
        let children = app.journal.live.filter { $0.parent == parent && ($0.device.controller == controller || parent != nil) }
        return AnyView(ForEach(children) { r in
            row(r, level: level, canExpand: true)
            if !app.closed.contains(r.id) && level < 32 {
                branch(r.id, controller: controller, level: level + 1)
            }
        })
    }
    func row(_ r: Record, level: Int, canExpand: Bool) -> some View {
        let hub = r.device.kinds.contains(.hub) || app.journal.live.contains { $0.parent == r.id }
        let open = hub ? !app.closed.contains(r.id) : app.expanded.contains(r.id)
        let selected = app.selection == r.id
        let review = r.connected && app.journal.findings(for: r.id).contains { $0.actionable && ($0.recordID == r.id || $0.title == "Missing accessory") }
        let indent = CGFloat(min(4, level + 1)) * 12
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if canExpand && (hub || !r.device.interfaces.isEmpty || !r.device.ports.isEmpty || !r.device.networks.isEmpty || !r.device.volumes.isEmpty) {
                    Button {
                        if hub { toggle(&app.closed, r.id) }
                        if !hub { toggle(&app.expanded, r.id) }
                    } label: { chevron(open) }.accessibilityLabel("\(open ? "Collapse" : "Expand") \(r.name)").foregroundColor(.secondary)
                }
                Button { app.table = false; app.select(r) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: r.device.symbol).frame(width: 18).foregroundColor(app.path.contains(r.id) ? .blue : .secondary)
                        Text(r.name).lineLimit(1).truncationMode(.middle).fontWeight(selected ? .semibold : .regular)
                        Spacer(minLength: 1)
                        if review { Image(systemName: "exclamationmark.circle.fill").foregroundColor(amber).accessibilityLabel("Needs review") }
                    }.contentShape(Rectangle())
                }.help(r.name + " · " + r.device.path)
            }
            .buttonStyle(.plain).padding(.leading, indent).padding(.trailing, 7).frame(height: 31)
            .background(selected ? Color.blue.opacity(0.17) : .clear, in: RoundedRectangle(cornerRadius: 6)).id(r.id)
            if canExpand && open {
                let fields = r.device.interfaces.filter { _ in !hub || r.device.kinds.count > 1 } + r.device.networks + r.device.volumes.map(\.name) + r.device.ports.map { app.reveal && selected ? $0 : "Serial port" }
                ForEach(Array(fields.enumerated()), id: \.offset) { _, name in
                    Button { app.table = false; app.select(r) } label: {
                        Label(name, systemImage: "arrow.turn.down.right").font(.caption).lineLimit(1).truncationMode(.middle)
                    }.buttonStyle(.plain).padding(.leading, indent + 24).foregroundColor(.secondary).help(name)
                }
            }
        }
    }
}

struct InventoryTable: View {
    @ObservedObject var app: Pilot
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Table(app.filtered, selection: $app.selection) {
                TableColumn("Accessory") { Text($0.name) }
                TableColumn("Functions") { Text($0.device.functions) }
                TableColumn("Port") { Text($0.device.path).monospaced() }
                TableColumn("Link") { Text($0.device.link ?? "Unavailable") }
            }
            Button("Open selected accessory") { app.table = false }.disabled(app.selection == nil).keyboardShortcut(.return).padding(10)
        }
    }
}

extension Text {
    func sectionHeading() -> some View {
        font(.system(size: 12, weight: .semibold)).foregroundColor(.secondary).padding(.horizontal, 9).padding(.vertical, 7)
    }
}
