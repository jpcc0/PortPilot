import SwiftUI

// One port is not necessarily one client. Preserve competing accounts in the
// detail view and never use an ambiguous edge for path highlighting.
struct PortFace {
    struct Jack: Identifiable {
        let id: String
        let info: PortMap.Port?
        let edges: [PortMap.Link]
        let stations: [PortMap.Station]
        var title: String {
            if stations.count > 1 { return "Multiple reports" }
            return stations.first?.name ?? info?.state ?? "Unknown"
        }
        var speed: String? { info?.speed ?? edges.first?.speed }
        var vlan: String? { info?.vlan ?? edges.first?.vlan }
        var up: Bool {
            if let state = info?.state?.lowercased() { return ["active","connected","up","online","enabled and connected"].contains(state) }
            return !edges.isEmpty
        }
    }
    let map: PortMap
    let name: String
    let mac: String
    let jacks: [Jack]
    let grid: Bool
    init?(_ snapshot: NetworkSnapshot, focus: String = "mac") {
        guard let report = snapshot.infrastructure, !report.isOld(at: snapshot.date),
              let socket = report.reportedSwitch else { return nil }
        let peers = report.links(at: focus).filter { $0.reported && $0.trunk != true && $0.aggregate != true }
        let peer = peers.count == 1 ? peers[0].neighbor(of: focus) : nil
        let unit = peer.flatMap { report.node($0)?.role.lowercased() == "switch" ? $0 : nil } ?? socket.device
        map = report
        name = report.node(unit)?.name ?? "Switch"
        mac = unit == socket.device ? socket.name : ""
        let links = Dictionary(grouping: report.links(at: unit).filter(\.reported)) { $0.port(unit) }
        let info = Dictionary(grouping: (report.ports ?? []).filter { $0.device == unit }, by: \.name)
        let names = Set(links.keys).union(info.keys).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        jacks = names.map { id in
            let edges = links[id] ?? []
            let clients = edges.compactMap { $0.neighbor(of: unit) }.compactMap { report.node($0) }
            return Jack(id: id, info: info[id]?.first, edges: edges, stations: clients)
        }
        // Numbered logical strip, not a drawing of an unknown chassis.
        grid = !info.isEmpty && names.count == info.count && names.count <= 96
            && names.enumerated().allSatisfy { Int($0.element) == $0.offset + 1 }
    }
    func jack(for focus: String) -> Jack? {
        jacks.first { jack in jack.stations.contains { $0.id == focus } || focus == "#port:" + jack.id }
    }
}

extension Pilot {
    var showingSaved: Bool { savedView && network.baseline != nil }
    var connection: NetworkSnapshot? {
        if showingSaved { return network.baseline }
        return network.current
    }
    var connectionChanges: [NetworkSnapshot.Change] {
        guard let value = network.current, let old = referenceFor(value) else { return [] }
        return value.changes(from: old)
    }

    // An explicit local refresh may be paired with an independently re-read
    // report. That report must be later than the finding it actually resolved.
    func checked(_ state: NetworkSnapshot, against base: NetworkSnapshot, began: Date) -> CheckOutcome {
        guard state.link.id == base.link.id, state.environmentID == base.environmentID,
              let observed = state.linkDate, observed >= began else { return .unverified }
        let relevant = book.events.filter { $0.referenceID == base.id && $0.sessionID == state.sessionID && $0.outcome == nil }
        func supplied(_ time: Date?, _ type: String) -> Bool {
            guard let time else { return false }
            if time >= began { return true }
            return relevant.contains { event in
                guard let id = event.restoredID, let restored = event.sourceDate, restored <= time,
                      let original = book.events.last(where: { $0.id == id }),
                      restored > (original.sourceDate ?? original.date) else { return false }
                switch type {
                case "LLDP": return event.field == "LLDP neighbor"
                case "Bonjour": return original.evidence.hasPrefix("Bonjour")
                default: return event.sourceScope != nil && event.sourceScope == state.infrastructure?.scope
                }
            }
        }
        let changed = state.changes(from: base)
        for change in changed {
            switch change.origin(state) {
            case "macOS": return .changed
            case "LLDP": if supplied(state.neighborDate, "LLDP") { return .changed }
            case "Bonjour": if supplied(state.servicesDate, "Bonjour") { return .changed }
            default: if supplied(state.infrastructure?.date, "Controller") { return .changed }
            }
        }
        guard changed.isEmpty, state.unavailable(from: base).isEmpty,
              base.infrastructure == nil || supplied(state.infrastructure?.date, "Controller"),
              base.neighbor == nil || supplied(state.neighborDate, "LLDP"),
              base.services == nil || supplied(state.servicesDate, "Bonjour") else { return .unverified }
        return relevant.last?.restoredID != nil ? .recovered : .matching
    }

    // Refresh only local OS metadata. Provider reads always require a user action.
    func checkAgain() {
        guard !network.busy else { return }
        savedView = false
        checkStatus = nil
        let expected = network.baseline
        let began = network.clock
        let verify = { [weak self] in
            guard let self, expected?.id == self.network.baseline?.id else { return }
            var outcome = CheckOutcome.unverified
            if let state = self.network.current, let base = self.referenceFor(state) {
                outcome = self.checked(state, against: base, began: began)
            }
            self.book.recordCheck(outcome.rawValue, at: self.bookTime, reference: expected?.id,
                                  interface: expected?.link.id ?? self.network.selection)
            self.checkStatus = self.book.events.last?.outcome ?? .unverified
            self.persistBook()
        }
        if demo {
            network.simulate(network.scenario)
            verify()
        } else {
            network.afterRefresh = verify
            refresh()
        }
    }
}

struct ConnectionRoom: View {
    @ObservedObject var app: Pilot
    @ObservedObject var net: NetworkReview
    @State private var naming = false
    @State private var name = ""
    @State private var captured: NetworkSnapshot?
    @State private var hardware = [Device]()
    @State var rate: String?
    @State var list = false
    var changes: [NetworkSnapshot.Change] { app.connectionChanges }
    var reviewing: Bool { app.room == .changes || app.inspectingChange }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text(app.room.rawValue).font(.headline)
                Menu {
                    ForEach(app.environments) { place in Button(place.name) { app.activate(place) } }
                    Button("Unassigned") { app.activate(nil) }
                    Divider()
                    Button("Manage versions…") { app.go(.places) }
                } label: { Text(app.environmentName).lineLimit(1) }.fixedSize(horizontal: false, vertical: true)
                    .menuStyle(.borderlessButton).frame(maxWidth: 176, alignment: .leading)
                Spacer(minLength: 0)
                if net.baseline != nil {
                    Picker("Observation", selection: $app.savedView) {
                        Text("Saved").tag(true)
                        Text("Current").tag(false)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 164)
                }
                Button { prepare() } label: {
                    if net.baseline == nil { Text("Save this setup") } else { Image(systemName: "bookmark") }
                }.help("Save this setup").accessibilityLabel("Save this setup")
                    .disabled(app.loading || net.stale || app.problem != nil || app.showingSaved || (net.current == nil && app.journal.live.isEmpty))
                    .keyboardShortcut("s")
            }.padding(.horizontal, 20).frame(height: 52).background(surface)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let message = app.problem ?? app.warning ?? (net.stale ? nil : net.issue) {
                        Label(message, systemImage: "info.circle").foregroundColor(amber)
                    }
                    if let snapshot = app.connection {
                        heading(snapshot)
                        path(snapshot)
                        if let face = PortFace(snapshot, focus: app.portFocus) {
                            ports(face, snapshot)
                        } else { unknown(snapshot) }
                        if reviewing { review }
                        if !reviewing {
                            if app.activePlace != nil && !app.showingSaved { ReadinessView(app: app, net: net) }
                            attached
                        }
                    } else {
                        unavailable
                        attached
                    }
                    if app.room == .changes { accessoryChanges }
                }.padding(.horizontal, 26).padding(.vertical, 22).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            footer
        }.background(panel).ignoresSafeArea()
        .alert("Save this setup", isPresented: $naming) {
            TextField("Environment name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                guard captured?.link == net.current?.link, captured?.infrastructure == net.current?.infrastructure,
                      captured?.services == net.current?.services, captured?.neighbor == net.current?.neighbor,
                      captured?.sessionID == net.current?.sessionID, hardware == app.journal.live.map(\.device) else {
                    net.issue = "The connection changed. Review it before saving."
                    return
                }
                let existing = clean(name) == app.activePlace?.name ? app.activePlace : nil
                app.savePlace(name, label: existing?.label ?? "", note: existing?.note ?? "", versionOf: existing?.groupID)
                app.checkStatus = nil
            }.disabled(clean(name).isEmpty)
        } message: {
            Text("Save attached devices, network settings and current reports as a local reference. Keep the same name to add a version. Accessory approvals stay unchanged.")
        }
        .task(id: samplingKey) {
            rate = nil
            guard !samplingKey.isEmpty, let link = net.selected else { return }
            var history = TrafficHistory()
            while !Task.isCancelled {
                let sample = await TelemetryCounters.sample(link.id)
                guard !Task.isCancelled else { return }
                history.ingest(sample)
                rate = sample?.up == true ? history.points.last.map { TrafficPlot.rate($0.received) } : nil
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in foreground = true }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in foreground = false }
    }
    @State private var foreground = NSApp?.isActive ?? false
    var samplingKey: String {
        guard !app.demo, !app.showingSaved, app.showingWindow, foreground, !net.stale,
              let link = net.selected, link.status != "Inactive" else { return "" }
        return link.anchor + "|" + link.media
    }
    func prepare() {
        name = app.activePlace?.name ?? ""
        captured = net.current
        hardware = app.journal.live.map(\.device)
        naming = true
    }
    func heading(_ snapshot: NetworkSnapshot) -> some View {
        let link = snapshot.link
        let media = changes.first { $0.field == "Ethernet media" }
        let moved = changes.contains { $0.field == "Reported switch port" }
        let prior = net.baseline?.infrastructure?.reportedSwitch?.name
        let now = snapshot.infrastructure?.reportedSwitch?.name
        let slowed = !app.showingSaved && media.map { LinkSpeed.mbps($0.old) > LinkSpeed.mbps($0.new) && LinkSpeed.mbps($0.new) > 0 } == true
        let review = !changes.isEmpty && !app.showingSaved
        let headline = slowed ? "Ethernet slowed to " + link.media :
            (app.showingSaved ? "Saved connection" : (moved ? "Switch port changed" : (review ? "Connection changed" : (link.primary ? "Using " : "Inspecting ") + link.kind)))
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                if review { Image(systemName: "exclamationmark.circle.fill").foregroundColor(amber).font(.title2) }
                Text(headline).font(.system(size: 22, weight: .semibold))
                Spacer()
                if !reviewing && review {
                    Button("Review changes") { app.inspectingChange = true }.buttonStyle(.borderedProminent)
                } else if app.room == .connection && reviewing {
                    Button("Close review") { app.inspectingChange = false }
                } else {
                    if app.showingSaved {
                        Button("Show current") { app.savedView = false }
                    } else { Button("Open topology") { app.openPage(.map) } }
                }
            }
            explanation(snapshot, slowed: slowed, moved: moved, media: media, prior: prior, now: now)
            route(snapshot)
        }
    }
    func route(_ snapshot: NetworkSnapshot) -> some View {
        let active: LinkState? = app.showingSaved ? snapshot.link : net.rows.first(where: { $0.primary })
        var detail = "No default route reported"
        if let active { detail = (active.primary ? "Default route · " : "Selected · ") + active.id + "   " + active.address }
        return HStack {
            Text(detail).monospacedDigit().textSelection(.enabled)
            Spacer()
            Text(app.stamp(snapshot.linkDate ?? snapshot.date)).font(.callout)
        }.foregroundColor(.secondary)
    }
    @ViewBuilder func explanation(_ snapshot: NetworkSnapshot, slowed: Bool, moved: Bool,
                                  media: NetworkSnapshot.Change?, prior: String?, now: String?) -> some View {
        if slowed, let media, let prior, let now, moved {
            Text("This Mac moved from port \(prior) to \(now). Its previous link speed was \(media.old).")
        } else if app.showingSaved {
            Text("Reference saved " + app.stamp(net.baselineID == nil ? app.activePlace?.date ?? snapshot.date : snapshot.date)).foregroundColor(.secondary)
        } else if let item = changes.first {
            Text("\(item.field) changed from \(item.old) to \(item.new).")
        } else if let match = app.book.suggestion(current: snapshot, hardware: app.currentHardware), app.activePlace == nil {
            let reasons = match.reasons(snapshot, live: app.currentHardware).joined(separator: ", ")
            Button("Possible match · " + match.name + " · " + reasons) {
                app.highlightedProfile = match.id
                app.go(.places)
            }.buttonStyle(.link)
        }
    }
    var accessoryChanges: some View {
        let rows = app.activePlace?.compare(nil, journal: app.journal).filter { $0.field != "Network" } ?? []
        return VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Text("Hardware in " + app.environmentName).font(.headline)
                Spacer()
                Button("Show devices") { app.go(.devices) }.buttonStyle(.link)
            }
            if app.problem != nil || app.loading {
                Text("Waiting for a current hardware inventory.")
            } else if app.activePlace == nil {
                Text("Save a setup to track an arrangement. Device approvals are independent.")
            } else if rows.isEmpty {
                Text("No changes in the saved hardware arrangement.").foregroundColor(.secondary)
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.field).fontWeight(.semibold)
                        Difference(old: row.old, new: row.new)
                    }
                }
            }
        }
    }
    var attached: some View {
        let records = app.showingSaved ? (app.activePlace?.records ?? []) : app.currentHardware
        return VStack(alignment: .leading, spacing: 9) {
            Divider()
            HStack {
                Text("Attached devices").font(.headline)
                Spacer()
                Button("Show devices") { app.go(.devices) }.buttonStyle(.link)
            }
            if records.isEmpty {
                Text(!app.showingSaved && (app.problem != nil || app.loading) ? "Waiting for a fresh hardware reading." : "Connect a dock, drive or other accessory to see it here.").foregroundColor(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 144), alignment: .leading)], alignment: .leading) {
                ForEach(records) { item in
                    Button { app.navigate(item.id) } label: {
                        Label(item.name, systemImage: item.device.symbol).lineLimit(1)
                    }.buttonStyle(.plain).help(item.name)
                }
            }
        }
    }
    var unavailable: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(net.busy ? "Checking this Mac…" : (net.stale ? "Network check missed" : "No network connection"),
                  systemImage: net.stale ? "clock.badge.exclamationmark" : "network")
                .font(.title2.bold())
            if net.stale {
                if let date = net.observed {
                    Text("Last successful reading · " + app.stamp(date)).monospacedDigit().foregroundColor(.secondary)
                }
                Text(app.demo ? "This simulated check failed. The saved setup is unchanged. Retry to see the new link and port." :
                        "PortPilot will retry automatically. The previous reading is excluded from current comparisons.")
            } else if !net.busy {
                Text("Connect Ethernet or Wi-Fi. PortPilot will check again automatically.").foregroundColor(.secondary)
            }
            if app.demo {
                Button("Retry sample check") { app.simulateRefresh(2) }.buttonStyle(.borderedProminent)
            } else {
                Button("Retry now") { app.refresh() }.disabled(net.busy)
            }
        }
    }
    var footer: some View {
        HStack(spacing: 12) {
            if app.demo {
                Label(net.room == .desk ? "Simulated data" : "Simulated lab", systemImage: "play.rectangle.fill").foregroundColor(.blue)
                ScenarioMenu(app: app)
                if net.room == .lab {
                    Button(net.changed ? "Simulate fix" : "Move to port 14") {
                        app.checkStatus = nil
                        app.savedView = false
                        app.portFocus = "mac"
                        net.simulate(net.changed ? .normal : .slowMove)
                    }
                }
                Spacer()
                Button("Use this Mac") { app.live() }
            } else {
                if !reviewing || app.connection == nil {
                    Button { app.refresh() } label: {
                        Label(net.busy ? "Checking…" : "Refresh now", systemImage: "arrow.clockwise")
                    }.disabled(net.busy).keyboardShortcut("r")
                }
                Text("Every " + app.cadence.label).font(.callout).foregroundColor(.secondary)
                Spacer()
                Button("Settings…") { app.openSettings?() }.buttonStyle(.link)
                Button("Try sample lab") { app.tryLab() }
            }
        }.padding(.horizontal, 18).frame(height: 43).background(surface)
    }
}

enum LinkSpeed {
    static func mbps(_ text: String) -> Double {
        let parts = text.split(separator: " ")
        guard parts.count == 2, let number = Double(parts[0]) else { return 0 }
        switch parts[1] {
        case "Gb/s": return number * 1000
        case "Mb/s": return number
        default: return 0
        }
    }
}
