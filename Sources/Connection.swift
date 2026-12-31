import SwiftUI

// One port is not necessarily one client. Preserve competing accounts in the
// detail view and never use an ambiguous edge for path highlighting.
struct PortFace {
    enum Focus: Equatable {
        case station(String)
        case port(PortMap.Socket)
    }

    struct Jack: Identifiable {
        let socket: PortMap.Socket
        var focus: Focus { .port(socket) }
        var id: String { socket.name }
        var client: PortMap.Station? { edges.count == 1 && !offline ? stations.first : nil }
        private var singleEdge: PortMap.Link? { client == nil ? nil : edges.first }
        let offline: Bool
        let info: PortMap.Port?
        let edges: [PortMap.Link]
        let stations: [PortMap.Station]
        var title: String {
            if edges.count > 1 { return "Multiple reports" }
            if offline { return "Attachment unverified · offline" }
            return client?.name ?? info?.state ?? "Unknown"
        }
        var speed: String? { info?.speed ?? singleEdge?.speed }
        var vlan: String? { info?.vlan ?? singleEdge?.vlan }
        var spokenName: String {
            ["Port " + id, title, info?.state, speed, vlan.map { "VLAN " + $0 }]
                .compactMap { $0 }.joined(separator: ", ")
        }
        var up: Bool {
            if let state = info?.state?.lowercased() { return ["active","connected","up","online","enabled and connected"].contains(state) }
            return !offline && !edges.isEmpty
        }
    }
    let map: PortMap
    let name: String
    let mac: String
    let jacks: [Jack]
    let grid: Bool
    init?(_ snapshot: NetworkSnapshot, focus: Focus = .station("mac")) {
        guard let report = snapshot.infrastructure, report.matches(snapshot.link), !report.isOld(at: snapshot.date),
              let socket = report.reportedSwitch else { return nil }
        let unit: String
        switch focus {
        case .station(let id):
            let peers = report.links(at: id).filter { $0.reported && $0.trunk != true && $0.aggregate != true }
            let peer = peers.count == 1 ? peers[0].neighbor(of: id) : nil
            unit = peer.flatMap { report.node($0)?.role.lowercased() == "switch" ? $0 : nil } ?? socket.device
        case .port(let selected):
            unit = report.node(selected.device).map { AtlasGraph.Role($0.role).isSwitch } == true ? selected.device : socket.device
        }
        map = report
        name = report.node(unit)?.name ?? "Switch"
        mac = unit == socket.device ? socket.name : ""
        let links = Dictionary(grouping: report.links(at: unit).filter(\.reported)) { $0.port(unit) }
        let info = Dictionary(grouping: (report.ports ?? []).filter { $0.device == unit }, by: \.name)
        let names = Set(links.keys).union(info.keys).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let offline = PortMap.Offline(report)
        jacks = names.map { id in
            let edges = links[id] ?? []
            let clients = edges.compactMap { $0.neighbor(of: unit) }.compactMap { report.node($0) }
            return Jack(socket: .init(device: unit, name: id), offline: edges.contains(where: offline.contains),
                        info: info[id]?.first, edges: edges, stations: clients)
        }
        // Numbered logical strip, not a drawing of an unknown chassis.
        grid = !info.isEmpty && names.count == info.count && names.count <= 96
            && names.enumerated().allSatisfy { Int($0.element) == $0.offset + 1 }
    }
    func jack(for focus: Focus) -> Jack? {
        switch focus {
        case .port(let socket): return jacks.first { $0.socket == socket }
        case .station("mac"): return jacks.first { $0.id == mac }
        case .station(let id):
            guard map.links(at: id).filter(\.reported).count == 1 else { return nil }
            return jacks.first { $0.client?.id == id }
        }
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
    func checked(_ state: NetworkSnapshot, against base: NetworkSnapshot, began: Date,
                 previous: NetworkSnapshot? = nil) -> CheckOutcome {
        guard state.link.id == base.link.id, state.environmentID == base.environmentID,
              let observed = state.linkDate, observed >= began, observed > (previous?.linkDate ?? .distantPast)
        else { return .unverified }
        let relevant = book.events.filter {
            $0.referenceID == base.id && $0.sessionID == state.sessionID && $0.environmentID == state.environmentID &&
            $0.interfaceID == state.link.id && $0.outcome == nil
        }
        let changed = state.changes(from: base)
        let latestFinding = relevant.last { $0.restoredID == nil }
        func supplied(_ time: Date?, since last: Date?, _ type: NetworkSnapshot.Change.Source) -> Bool {
            guard let time else { return false }
            if time >= began && time > (last ?? .distantPast) { return true }
            // A restoration from an earlier incident cannot stand in for a
            // fresh report of a new change, even on the same controller.
            guard !changed.contains(where: { $0.source == type }) else { return false }
            return relevant.contains { event in
                guard let id = event.restoredID, let restored = event.sourceDate, restored <= time,
                      restored > (latestFinding?.sourceDate ?? latestFinding?.date ?? .distantPast),
                      let original = book.events.last(where: { $0.id == id }),
                      original.referenceID == base.id, original.interfaceID == state.link.id,
                      restored > (original.sourceDate ?? original.date) else { return false }
                switch type {
                case .local: return false
                case .lldp: return event.field == "LLDP neighbor"
                case .bonjour: return original.evidence.hasPrefix("Bonjour")
                case .report:
                    guard let earlier = base.infrastructure, let current = state.infrastructure else { return false }
                    return current.sharesScope(with: earlier) && event.sourceScope == current.scope &&
                        event.sourceScope == original.sourceScope
                }
            }
        }
        let lldp = supplied(state.neighborDate, since: previous?.neighborDate, .lldp)
        let services = supplied(state.servicesDate, since: previous?.servicesDate, .bonjour)
        let report = supplied(state.infrastructure?.date, since: previous?.infrastructure?.date, .report)
        for change in changed {
            switch change.source {
            case .local: return .changed
            case .lldp: if lldp { return .changed }
            case .bonjour: if services { return .changed }
            case .report: if report { return .changed }
            }
        }
        guard changed.isEmpty, state.unavailable(from: base).isEmpty,
              base.infrastructure == nil || report, base.neighbor == nil || lldp,
              base.services == nil || services else { return .unverified }
        return relevant.last?.restoredID != nil ? .recovered : .matching
    }

    // Refresh only local OS metadata. Provider reads always require a user action.
    func checkAgain() {
        guard !network.busy else { return }
        savedView = false
        checkStatus = nil
        let verify = connectionCheck()
        if demo {
            network.simulate(network.scenario)
            verify()
        } else {
            network.afterRefresh = verify
            refresh()
        }
    }

    func connectionCheck() -> () -> Void {
        let expected = ConnectionSelection(self)
        let previous = network.current
        let began = network.clock
        return { [weak self] in
            guard let self, expected == ConnectionSelection(self) else { return }
            var outcome = CheckOutcome.unverified
            var reference: UUID?
            if let state = self.network.current, let base = self.referenceFor(state) {
                reference = base.id
                outcome = self.checked(state, against: base, began: began, previous: previous)
            }
            self.book.recordCheck(outcome.rawValue, at: self.bookTime, reference: reference, interface: expected.interface)
            self.checkStatus = self.book.events.last?.outcome ?? .unverified
            self.persistBook()
        }
    }
}

struct ConnectionRoom: View {
    @ObservedObject var app: Pilot
    @ObservedObject var net: NetworkReview
    @State private var naming = false
    @State private var name = ""
    @State private var draft: ConnectionDraft?
    @State var list = false
    @State var foreground = NSApp?.isActive ?? false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) var contrast
    enum Target { case review, check }
    @FocusState var focus: Target?
    var reviewing: Bool { !app.showingSaved && (app.room == .changes || app.inspectingChange) }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let message = app.problem ?? app.warning ?? (net.stale ? nil : net.issue) {
                        Label(message, systemImage: "info.circle").foregroundColor(amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let snapshot = app.connection {
                        content(ConnectionGuide(app, snapshot: snapshot, routes: net.rows))
                    } else {
                        unavailable
                        attached
                        if reviewing { accessoryChanges(app.connectionHardwareChanges) }
                    }
                }.padding(.horizontal, 22).padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(app.showingSaved ? "saved" : reviewing ? "review" : "current")
            Divider()
            footer
        }.background(panel).ignoresSafeArea()
        .transaction { if reduceMotion { $0.disablesAnimations = true } }
        .onChange(of: reviewing) { open in focus = open ? .check : .review }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in foreground = true }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in foreground = false }
        .alert("Save this setup", isPresented: $naming) {
            TextField("Environment name", text: $name)
            Button("Cancel", role: .cancel) { draft = nil }
            Button("Save") {
                defer { draft = nil }
                guard draft?.matches(app) == true else {
                    net.issue = "The connection changed. Review it before saving."
                    return
                }
                let existing = clean(name, limit: 60) == app.activePlace?.name ? app.activePlace : nil
                app.savePlace(name, label: existing?.label ?? "", note: existing?.note ?? "", versionOf: existing?.groupID)
                app.checkStatus = nil
            }.disabled(clean(name, limit: 60).isEmpty)
        } message: {
            Text((app.demo ? "This sample stays in memory. " : "This Mac keeps a local copy of device names, network settings and current reports. ") +
                 "Keep the name to add a version. Choose an earlier one in Saved versions. Device approvals stay unchanged.")
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Text(app.room.rawValue).font(.headline)
            Menu {
                ForEach(app.environments) { place in Button(place.name) { app.activate(place) } }
                Button("Unassigned") { app.activate(nil) }
                Divider()
                Button("Manage versions…") { app.go(.places) }
            } label: { Text(app.environmentName).lineLimit(1) }
            .menuStyle(.borderlessButton).frame(maxWidth: 156, alignment: .leading)
            .padding(.horizontal, 10).frame(height: 30).portPilotToolbar()
            .accessibilityLabel("Environment, " + app.environmentName)
            Spacer(minLength: 0)
            if net.baseline != nil {
                Picker("Observation", selection: $app.savedView) {
                    Text("Saved").tag(true)
                    Text("Current").tag(false)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 156)
                    .accessibilityLabel("Connection observation")
            }
            Button {
                name = app.activePlace?.name ?? ""
                draft = ConnectionDraft(app)
                naming = true
            } label: {
                Label("Save this setup", systemImage: "bookmark")
            }.fixedSize().disabled(!app.canSaveConnection).keyboardShortcut("s")
                .help("Save a local reference without replacing earlier versions (⌘S)")
        }.padding(.horizontal, 18).frame(height: 52).background(surface)
    }

    @ViewBuilder func content(_ guide: ConnectionGuide) -> some View {
        let snapshot = guide.snapshot
        heading(guide)
        if reviewing { review(guide) }
        if reviewing && !guide.hardware.isEmpty { accessoryChanges(guide.hardware) }
        path(guide)
        let face = PortFace(snapshot, focus: app.portFocus)
        if let face { ports(face) }
        if !reviewing {
            attached
            if app.activePlace != nil && !app.showingSaved { ReadinessView(app: app, net: net) }
        }
        if face == nil && guide.showSwitch { unknown(guide) }
        if reviewing && app.room == .changes && guide.hardware.isEmpty { accessoryChanges([]) }
    }

    private func heading(_ guide: ConnectionGuide) -> some View {
        let snapshot = guide.snapshot
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                if guide.reviewNeeded && guide.step != .pending {
                    Image(systemName: "exclamationmark.circle.fill").foregroundColor(amber)
                        .font(.title2).accessibilityHidden(true)
                }
                Text(guide.headline).font(.system(size: 22, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                primary(guide)
            }
            route(guide)
            times(guide)
            if !reviewing && !app.showingSaved {
                comparison(guide, compact: true)
                if guide.reviewNeeded || guide.noRoute {
                    if !guide.missing.isEmpty {
                        Text("Unverified · " + guide.missing.joined(separator: ", ")).foregroundColor(amber)
                    }
                    nextCheck(guide)
                } else if guide.step == .noReference {
                    Text(guide.nextCheck).foregroundColor(.secondary)
                } else if let status = guide.lastCheck?.outcome, guide.step == .checked(status) {
                    Label(status.rawValue + " · " + guide.nextCheck, systemImage: "checkmark.circle")
                } else {
                    Text("No differences in comparable settings.").foregroundColor(.secondary)
                }
                if app.activePlace == nil, let match = app.book.suggestion(current: snapshot, hardware: app.currentHardware) {
                    let reasons = match.reasons(snapshot, live: app.currentHardware).joined(separator: ", ")
                    Button("Possible match · " + match.name + " · " + reasons) {
                        app.highlightedProfile = match.id
                        app.go(.places)
                    }.buttonStyle(.link)
                }
            }
        }
    }

    @ViewBuilder private func primary(_ guide: ConnectionGuide) -> some View {
        if app.showingSaved {
            Button("Show current") { app.savedView = false }.buttonStyle(.borderedProminent)
        } else if reviewing {
            if app.room == .connection {
                Button("Close review") { app.inspectingChange = false }.keyboardShortcut(.cancelAction)
            }
        } else if guide.reviewNeeded {
            Button("Review changes") { app.inspectingChange = true }
                .buttonStyle(.borderedProminent).focused($focus, equals: .review)
        } else if guide.noRoute {
            Button("Retry now") { retry() }.buttonStyle(.borderedProminent).disabled(net.busy)
        } else if guide.snapshot.infrastructure != nil {
            Button("Open topology") { app.openPage(.map) }.buttonStyle(.borderedProminent)
        } else {
            Button("View interface") { app.openPage(.overview) }.buttonStyle(.borderedProminent)
                .accessibilityLabel("View interface " + guide.snapshot.link.id)
        }
    }

    private func route(_ guide: ConnectionGuide) -> some View {
        let link = guide.snapshot.link
        let route = Text(guide.step == .saved ? "Saved default route  " : "Default route  ").foregroundColor(.secondary) + Text(guide.route)
        let inspected = Text(guide.step == .saved ? "Saved interface  " : "Inspecting  ").foregroundColor(.secondary) +
            Text((link.primary ? "" : link.kind + " ") + link.id + " · " + link.address)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 24) { route; inspected }.fixedSize()
            VStack(alignment: .leading, spacing: 4) { route; inspected }
        }.monospacedDigit().textSelection(.enabled)
    }

    private func times(_ guide: ConnectionGuide) -> some View {
        let observed = guide.snapshot.linkDate ?? guide.snapshot.date
        let title = net.baselineID == nil ? "Saved" : "Saved · " + (net.baseline?.name ?? "Network")
        return HStack(spacing: 20) {
            if let date = guide.savedDate {
                Text(title + " · " + app.stamp(date))
            }
            if guide.step != .saved {
                Text("Current · " + app.stamp(observed))
            } else if guide.savedDate != observed {
                Text("Observed · " + app.stamp(observed))
            }
        }.font(.callout).monospacedDigit().foregroundColor(.secondary)
    }

    private func accessoryChanges(_ rows: [NetworkSnapshot.Change]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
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

    var connectionHardware: [Record] {
        if app.showingSaved { return net.baselineID == nil ? app.activePlace?.records ?? [] : [] }
        return app.currentHardware
    }

    private var attached: some View {
        let records = connectionHardware
        let saved = app.showingSaved
        return VStack(alignment: .leading, spacing: 9) {
            Divider()
            HStack {
                Text(saved ? "Saved devices" : "Attached devices").font(.headline)
                if !records.isEmpty { Text("\(records.count)").foregroundColor(.secondary) }
                Spacer()
                if saved {
                    Button("Saved versions") { app.go(.places) }.buttonStyle(.link)
                } else {
                    Button { app.go(.thunderbolt) } label: {
                        Label("Thunderbolt", systemImage: "bolt.fill")
                    }.buttonStyle(.link).help("Open Thunderbolt and check ports on demand")
                    if !records.isEmpty {
                        Button("Show devices") { app.go(.devices) }.buttonStyle(.link)
                    }
                }
            }
            if records.isEmpty {
                Text(emptyDevices).foregroundColor(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 136), alignment: .leading)], alignment: .leading) {
                    ForEach(ConnectionGuide.featured(records, interface: app.connection?.link.id)) { item in
                        let label = Label(item.name, systemImage: item.device.symbol).lineLimit(1)
                        if saved {
                            label.help(item.name)
                        } else {
                            Button { app.navigate(item.id) } label: { label }
                                .buttonStyle(.plain).help(item.name).accessibilityLabel("Inspect " + item.name)
                        }
                    }
                }
                if saved && records.count > 4 { Text("See all devices in Saved versions.").foregroundColor(.secondary) }
            }
        }
    }

    private var emptyDevices: String {
        if app.showingSaved { return net.baselineID == nil ? "No accessories saved." : "This network reference has no device list." }
        if app.problem != nil || app.loading { return "Waiting for a fresh hardware reading." }
        return "No external USB devices reported. You can check Thunderbolt ports separately."
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(net.busy ? "Checking this Mac…" : (net.stale ? "Network check missed" : "No network interface selected"),
                  systemImage: net.stale ? "clock.badge.exclamationmark" : "network")
                .font(.title2.bold())
            if net.stale {
                if let date = net.observed {
                    Text("Last successful reading · " + app.stamp(date)).monospacedDigit().foregroundColor(.secondary)
                }
                Text(app.demo ? "This simulated check failed. The saved setup is unchanged. Retry to see the new link and port." :
                        "The default route and link are unverified. PortPilot will retry automatically.")
            } else if !net.busy && net.rows.isEmpty {
                Text("macOS returned no interface to inspect. Check Wi-Fi or Ethernet and retry.").foregroundColor(.secondary)
            } else if !net.busy {
                Text("The selected interface is unavailable. Refresh to check the current default route.")
            }
            Button(app.demo ? "Retry sample check" : "Retry now") { retry() }
                .disabled(net.busy).buttonStyle(.borderedProminent).keyboardShortcut("r")
        }
    }

    private func retry() {
        if app.demo {
            if net.room == .lab && net.stale {
                let resume = app.inspectingChange
                app.simulateRefresh(2)
                app.inspectingChange = resume
            } else { net.simulate(net.scenario) }
        } else { app.refresh() }
    }

    var offerFix: Bool {
        app.demo && net.room == .lab && net.changed && reviewing && app.checkStatus == .changed
    }

    func toggleLab() {
        app.checkStatus = nil
        app.savedView = false
        app.portFocus = .station("mac")
        net.simulate(net.changed ? .normal : .slowMove)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if app.demo {
                Label(net.room == .desk ? "Simulated data" : "Simulated lab", systemImage: "play.rectangle.fill").foregroundColor(.blue)
                ScenarioMenu(app: app)
                if net.room == .lab && !offerFix && !net.stale && !app.showingSaved {
                    Button(net.changed ? "Simulate fix" : "Move to port 14") { toggleLab() }
                }
                Spacer()
                Button("Use this Mac") { app.live() }.help("Leave the sample and resume local monitoring")
            } else {
                if !reviewing && !app.showingSaved && net.current != nil {
                    Button { app.refresh() } label: {
                        Label(net.busy ? "Checking…" : "Refresh now", systemImage: "arrow.clockwise")
                    }.disabled(net.busy).keyboardShortcut("r")
                }
                Text("Every " + app.cadence.label).font(.callout).foregroundColor(.secondary)
                Spacer()
                Button("Settings…") { app.openSettings?() }.buttonStyle(.link)
                Button("Try sample lab") { app.tryLab() }.help("Explore a temporary setup with simulated devices and readings")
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
