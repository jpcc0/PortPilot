import SwiftUI

struct Readiness: Identifiable {
    enum Result: String { case passed = "Passed", changed = "Changed", unknown = "Unverified" }
    var id: UUID { requirement.id }
    let requirement: Requirement
    let result: Result
    let reason: String

    static func route(_ routes: [LinkState], requireGigabit: Bool) -> (Result, String) {
        guard routes.count == 1, let primary = routes.first else {
            return (.unknown, routes.isEmpty ? "No current default route" : "Default routes use different interfaces")
        }
        if !requireGigabit {
            return (primary.kind == "Ethernet" ? .passed : .changed, "Default route · " + primary.id + " · " + primary.kind)
        }
        let speed = LinkSpeed.mbps(primary.media)
        guard primary.kind == "Ethernet", speed > 0 else {
            return (.unknown, "No negotiated Ethernet rate on the default route")
        }
        return (speed >= 1000 ? .passed : .changed, "Negotiated " + primary.media + " on " + primary.id)
    }

    init(_ rule: Requirement, app: Pilot, index: DirectoryIndex?) {
        requirement = rule
        let net = app.network
        let context = app.book.context
        let records = app.journal.live
        switch rule.kind {
        case .dock:
            guard !app.loading, app.problem == nil else {
                result = .unknown; reason = "Waiting for a hardware reading"; return
            }
            let expected = app.activePlace?.records.filter { $0.device.kinds.contains(.hub) } ?? []
            let matches = records.filter { r in
                r.device.kinds.contains(.hub) && (expected.isEmpty || expected.contains { $0.id == r.id })
            }
            guard !matches.isEmpty else { result = .changed; reason = "No matching USB hub observed"; return }
            result = matches.contains(where: { $0.review }) ? .unknown : .passed
            reason = matches.map(\.name).joined(separator: ", ")
        case .wired, .speed:
            (result, reason) = Self.route(net.stale ? [] : net.rows.filter(\.primary), requireGigabit: rule.kind == .speed)
        case .nodes:
            let reports = context?.currentReadings.filter { reading in
                !reading.map.isOld(at: net.clock) && (rule.device == nil || reading.scope == rule.device) &&
                    reading.map.nodes.contains { $0.role == "kubernetes node" }
            } ?? []
            guard reports.count == 1, let map = reports.first?.map else {
                result = .unknown
                reason = reports.isEmpty ? "Read the configured cluster again" : "Choose a single cluster"
                return
            }
            let nodes = map.nodes.filter { $0.role == "kubernetes node" && $0.ambiguous != true }
            let count = nodes.filter { $0.availability == "Ready" }.count
            let unready = nodes.filter { $0.availability == "Not ready" }.count
            if count >= 4 { result = .passed }
            else if count + unready >= 4 && nodes.count - unready < 4 { result = .changed }
            else { result = .unknown }
            reason = "\(count) Ready · \(unready) not ready · " + (map.provider ?? "Cluster")
        case .device:
            if let device = records.first(where: { DirectoryIndex.hardwareKey($0.id) == rule.device }) {
                guard app.problem == nil && !app.loading else {
                    result = .unknown; reason = "Waiting for a hardware reading"; return
                }
                result = device.review ? .unknown : .passed
                reason = device.name + " · USB"
            } else if let entry = index?.entries.first(where: { $0.id == rule.device }), entry.current, !entry.ambiguous {
                switch entry.station.availability?.lowercased() {
                case "offline", "not ready", "down", "failed", "unavailable": result = .changed
                case "unknown": result = .unknown
                default: result = .passed
                }
                reason = (entry.reading.map.provider ?? "Report") + " · " + (entry.station.availability ?? "Listed in inventory")
            } else {
                result = .unknown
                reason = "A current, unambiguous reading is missing"
            }
        }
    }
}

extension Pilot {
    var requirements: [Requirement] {
        guard let context = book.context else { return [] }
        return context.requirements[context.key] ?? []
    }
    func setRequirements(_ rules: [Requirement]) {
        guard let context = book.context else { return }
        book.context?.requirements[context.key] = rules
        persistBook()
    }
    var readiness: [Readiness] {
        guard let context = book.context, !requirements.isEmpty else { return [] }
        var relevant = context
        relevant.sources = context.currentReadings
        let index = requirements.contains(where: { $0.kind == .device }) ?
            DirectoryIndex(context: relevant, now: network.clock) : nil
        return requirements.map { Readiness($0, app: self, index: index) }
    }
}

struct ReadinessView: View {
    @ObservedObject var app: Pilot
    @ObservedObject var net: NetworkReview
    @State private var expanded = false
    var body: some View {
        let items = app.readiness
        let needed = items.filter { !$0.requirement.optional }
        let passed = needed.filter { $0.result == .passed }.count
        let unknown = needed.filter { $0.result == .unknown }.count
        return VStack(alignment: .leading, spacing: 9) {
            Divider()
            HStack {
                DisclosureGroup(isExpanded: $expanded) {
                    EmptyView()
                } label: {
                    Text("Readiness").font(.headline)
                    if !needed.isEmpty {
                        Text("\(passed) of \(needed.count) required checks passed").foregroundColor(.secondary)
                        if unknown > 0 { Text("\(unknown) unverified").foregroundColor(amber) }
                    }
                }
                Spacer()
                Menu {
                    ForEach([Requirement.Kind.dock, .wired, .speed], id: \.self) { kind in
                        Button(kind.rawValue) { add(Requirement(kind: kind)) }
                            .disabled(items.contains { $0.requirement.kind == kind })
                    }
                    Menu("Four ready nodes") {
                        Button("Only available cluster") { add(Requirement(kind: .nodes)) }
                        ForEach(app.book.context?.currentReadings ?? []) { item in
                            if item.map.nodes.contains(where: { $0.role == "kubernetes node" }) {
                                Button(item.map.provider ?? "Cluster") { add(Requirement(kind: .nodes, device: item.scope)) }
                            }
                        }
                    }
                    Menu("Attached accessory") {
                        ForEach(app.journal.live) { item in
                            Button(item.name) {
                                add(Requirement(kind: .device, device: DirectoryIndex.hardwareKey(item.id), label: item.name))
                            }
                        }
                    }
                    Button("Choose from inventory…") { app.go(.directory) }
                } label: {
                    Label("Add check", systemImage: "plus.circle")
                }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Add check")
            }
            if expanded {
                if items.isEmpty { Text("Add a condition or mark a device required from Inventory.").foregroundColor(.secondary) }
                ForEach(items) { check in
                    let rule = check.requirement
                    HStack {
                        Label(check.result.rawValue, systemImage: check.result == .passed ? "checkmark.circle" :
                                (check.result == .changed ? "exclamationmark.circle" : "questionmark.circle"))
                            .frame(width: 100, alignment: .leading)
                            .foregroundColor(check.result == .changed && !rule.optional ? amber : .primary)
                        Button { inspect(rule) } label: {
                            VStack(alignment: .leading) {
                                Text(rule.label ?? rule.kind.rawValue).foregroundColor(.blue)
                                Text(check.reason).font(.callout).foregroundColor(.secondary)
                            }.fixedSize(horizontal: false, vertical: true)
                        }.buttonStyle(.plain).accessibilityLabel("Inspect " + (rule.label ?? rule.kind.rawValue))
                            .accessibilityValue(check.result.rawValue + ", " + check.reason)
                        Spacer()
                        Text(rule.optional ? "Optional" : "Required").foregroundColor(.secondary)
                        Menu {
                            Button(rule.optional ? "Require" : "Make optional") {
                                var rules = app.requirements
                                if let i = rules.firstIndex(where: { $0.id == rule.id }) { rules[i].optional.toggle() }
                                app.setRequirements(rules)
                            }
                            Button("Remove check") { app.setRequirements(app.requirements.filter { $0.id != rule.id }) }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Edit " + (rule.label ?? rule.kind.rawValue))
                    }.padding(.vertical, 3)
                }
            }
        }
    }
    func add(_ rule: Requirement) {
        if !app.requirements.contains(where: { $0.kind == rule.kind && $0.device == rule.device }) {
            app.setRequirements(app.requirements + [rule])
        }
        expanded = true
    }
    func inspect(_ rule: Requirement) {
        switch rule.kind {
        case .dock: app.navigate(app.journal.live.first { $0.device.kinds.contains(.hub) }?.id)
        case .speed, .wired:
            let routes = net.rows.filter(\.primary)
            if !net.stale, routes.count == 1 { net.select(routes[0].id) }
            app.openPage(.overview)
        case .device:
            if let device = app.journal.records.first(where: { DirectoryIndex.hardwareKey($0.id) == rule.device }) {
                app.navigate(device.id)
            } else {
                app.highlightedDevice = rule.device
                app.go(.directory)
            }
        case .nodes:
            if let context = app.book.context, let entry = DirectoryIndex(context: context, now: net.clock).entries.first(where: {
                $0.current && $0.station.role == "kubernetes node" && (rule.device == nil || rule.device == $0.reading.scope)
            }) {
                app.highlightedDevice = entry.id
                app.go(.directory)
            } else { app.openPage(.providers) }
        }
    }
}
