import SwiftUI

struct TracePanel: View {
    @ObservedObject var app: Pilot
    @ObservedObject var network: NetworkReview
    let path: PortTrace
    let back: () -> Void
    @State private var selection: String?
    @State private var details = false
    @Binding var preview: PortTrace.Target?
    @FocusState private var focused: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selected: PortTrace.Step {
        path.steps.first { $0.id == selection } ?? path.steps[path.steps.count - 1]
    }
    private var muted: Color { contrast == .increased ? .primary : .secondary }

    var body: some View {
        let step = selected
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Trace to port").font(.title3.weight(.semibold))
                Spacer()
                Button(action: back) { Label("Back to record", systemImage: "chevron.left") }
                    .keyboardShortcut("[").help("Return to the selected inventory record (⌘[)")
            }.padding(.horizontal, 16).frame(height: 49)
            Divider()
            steps
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if let reason = path.stop {
                        Label(reason.message, systemImage: reason.symbol)
                            .font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                        Divider()
                    }
                    summary(step)
                    DisclosureGroup("Evidence details", isExpanded: $details) {
                        evidence(step).padding(.vertical, 5)
                    }.font(.callout)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }.id(step.id)
            if let target = path.target(for: step) {
                Divider()
                HStack {
                    Label(target.logical ? "Logical map" : "Physical map", systemImage: "network")
                        .font(.callout).foregroundColor(muted)
                    Spacer()
                    // SwiftUI may keep the original shortcut action after the
                    // selection moves. Resolve the current row when invoked.
                    Button(target.action) {
                        guard let current = path.target(for: selected) else { return }
                        focused = false
                        preview = current
                    }
                        .buttonStyle(.borderedProminent).lineLimit(1).truncationMode(.middle)
                        .keyboardShortcut(.return, modifiers: .command)
                        .help("Open this report in Topology (⌘Return)")
                        .id(step.observation.id)
                }.padding(.horizontal, 16).frame(height: 47).background(surface)
            }
        }
        .background(panel)
        .onChange(of: preview == nil) { if $0 { focused = true } }
        .transaction { if reduceMotion { $0.disablesAnimations = true } }
    }

    private var steps: some View {
        ScrollViewReader { reader in
            List(selection: Binding<String?>(get: { selected.id }, set: { if let id = $0 { selection = id } })) {
                ForEach(Array(path.steps.enumerated()), id: \.element.id) { index, step in
                    row(step, number: index + 1).tag(step.id)
                }
            }.listStyle(.inset).focused($focused)
                .accessibilityLabel("Trace steps")
                .onAppear {
                    DispatchQueue.main.async {
                        focused = true
                        if path.steps.count > 4 { reader.scrollTo(selected.id) }
                    }
                }
        }.frame(height: CGFloat(min(4, path.steps.count)) * 48 + 24)
    }

    private func row(_ step: PortTrace.Step, number: Int) -> some View {
        let age = Self.age(of: step.date, at: network.clock)
        return HStack(spacing: 9) {
            Text(String(number)).font(.body.weight(.medium)).monospacedDigit().foregroundColor(muted).frame(width: 14)
            Image(systemName: step.symbol).font(.title3).frame(width: 23)
            VStack(alignment: .leading, spacing: 3) {
                Text(step.title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                Text(step.caption).font(.callout).foregroundColor(muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(age).font(.caption).monospacedDigit().foregroundColor(muted).fixedSize()
        }
        .frame(height: 40).contentShape(Rectangle())
        .help(step.title + " · " + step.caption + " · " + app.stamp(step.date))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(number) of \(path.steps.count), \(step.title), \(step.caption), \(age)")
        .accessibilityAddTraits(step.id == selected.id ? .isSelected : [])
    }

    private func summary(_ step: PortTrace.Step) -> some View {
        let previous = path.steps.prefix { $0.id != step.id }.last
        return HStack(spacing: 14) {
            HStack(spacing: 4) {
                if let prior = previous {
                    AtlasIcon(role: AtlasGraph.Role(prior.observation.station.role)).frame(width: 42, height: 34)
                    Image(systemName: step.symbol).foregroundColor(muted)
                }
                AtlasIcon(role: AtlasGraph.Role(step.observation.station.role)).frame(width: 50, height: 40)
            }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(step.title).font(.headline)
                Text(explanation(step, from: previous?.name ?? ""))
            }.textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func explanation(_ step: PortTrace.Step, from previous: String) -> String {
        switch step.evidence {
        case .origin:
            return step.source + " · " + step.observation.station.role.capitalized
        case .placement:
            return step.source + " placed " + previous + " on this host. Placement alone cannot identify a cable."
        case .association:
            return "You linked " + previous + " to this record from " + step.source + ". This does not verify a cable."
        case .physical(let port):
            let origin = port.link.evidence == "lldp" ? "LLDP in " + step.source : step.source
            return origin + " reports " + previous + " on port " + port.socket.name + "."
        }
    }

    private func evidence(_ step: PortTrace.Step) -> some View {
        let observation = step.observation
        return VStack(alignment: .leading, spacing: 5) {
            Text("Reported as " + observation.station.name + " · " + observation.station.role)
            Text(step.source + " · " + app.stamp(observation.date))
            Text(app.environmentName + " · " + observation.reading.map.interface +
                 (observation.reading.map.complete == true ? " · Complete report" : " · Coverage unconfirmed"))
            switch step.evidence {
            case .association(let date):
                Text("Confirmed by you · " + app.stamp(date))
            case .physical(let port):
                Text([port.link.evidence == "lldp" ? "LLDP" : "Controller",
                      port.link.portA + " ↔ " + port.link.portB, port.link.speed, port.link.vlan.map { "VLAN " + $0 }]
                    .compactMap { $0 }.joined(separator: " · "))
            case .placement(let link):
                Text(link.portA + " ↔ " + link.portB + " · Logical")
            case .origin: EmptyView()
            }
            if path.stop != nil, step.id == path.steps.last?.id {
                ForEach(observation.peers) { peer in
                    Text(peer.evidence + " · " + peer.summary)
                }
            }
            Divider()
            Text(path.steps.map { $0.title + " · " + $0.caption + " · " + app.stamp($0.date) }
                .joined(separator: "\n"))
        }.textSelection(.enabled).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
    }

    private static func age(of date: Date, at now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: date, relativeTo: now)
    }
}

private extension PortTrace.Step {
    var title: String {
        if case .physical(let port) = evidence { return name + " · Port " + port.socket.name }
        return name
    }

    var caption: String {
        switch evidence {
        case .origin: return "Record · " + source
        case .placement: return "Logical placement · " + source
        case .association: return "User link · Confirmed by you"
        case .physical: return "Physical attachment · " + source
        }
    }

    var symbol: String {
        switch evidence {
        case .origin: return icon
        case .placement: return "square.stack.3d.up"
        case .association: return "link"
        case .physical: return "cable.connector"
        }
    }
}

private extension PortTrace.Stop {
    var symbol: String {
        switch self {
        case .earlierReading, .historical: return "clock"
        case .manual: return "pencil"
        case .inferred: return "questionmark.diamond"
        default: return "exclamationmark.triangle"
        }
    }

    var message: String {
        switch self {
        case .earlierReading: return "This is a previous reading. Choose the latest reading to check for a current port."
        case .historical: return "The trace needs a current report. A historical reading cannot verify a port in this session."
        case .otherInterface: return "Select the original interface and address to check this report."
        case .identity: return "The report needs a stable scope and an unambiguous device identity."
        case .missingRecord: return "A record is missing from the latest reports. Check the source and any user link. This does not establish disconnection."
        case .conflicting: return "Conflicting reports. A single consistent assignment is needed to identify a port."
        case .offline: return "A device or socket is reported offline. Check for an updated attachment."
        case .missingPlacement: return "No host placement reported. Check the workload or virtual machine source."
        case .missingAssociation: return "No confirmed link to a physical record. Check both records before linking them in Inventory."
        case .missingPort: return "No direct switch port reported for this device. Check the switch or LLDP report."
        case .multipleHosts: return "Several host placements reported. Verify which host runs this guest."
        case .multipleLinks: return "Several user links could lead to different devices. Verify the links before identifying a port."
        case .multiplePorts: return "Multiple reported connections. A single client attachment is needed to identify one port."
        case .shared: return "Shared or uncertain socket. The report cannot establish a dedicated client port."
        case .trunk: return "A trunk can carry several clients. Look for the device’s own access port."
        case .aggregate: return "An aggregate spans multiple links. A single physical attachment is unverified."
        case .uplink: return "The switch identifies an uplink. A dedicated client port is unverified."
        case .manual: return "Manual label only. A switch or LLDP observation is missing."
        case .inferred: return "Inferred link excluded. A reported attachment is missing."
        case .indirect: return "A second user link cannot verify an attachment. Check the directly linked device’s report."
        case .cycle: return "The relationships loop back to an earlier record. Check the placement and user links."
        case .limit: return "The trace reached its placement limit. Check the last host’s report."
        case .switchNode: return "Select a client to check its attachment to this switch."
        }
    }
}
