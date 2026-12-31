import SwiftUI

extension PortTrace {
    struct Target {
        let reading: SourceReading
        let focus: String
        let logical: Bool
        let title: String
        let action: String
    }

    /// Show only the evidence owned by this step's source. Focusing the client
    /// exposes the exact jack in Atlas, even when the switch has many children.
    func target(for step: Step) -> Target? {
        let reading = step.observation.reading
        let station = step.observation.station
        let logical: Bool
        switch step.evidence {
        case .physical(let port):
            guard let client = steps.dropLast().last else { return nil }
            let label = "Port " + port.socket.name
            return Target(reading: reading, focus: client.observation.station.id, logical: false,
                          title: client.name + " → " + step.name + " · " + label,
                          action: "Show port " + port.socket.name + " on map")
        case .placement: logical = true
        case .origin, .association:
            guard stop == nil else { return nil }
            let links = step.observation.peers.map { reading.map.links[$0.id] }
            logical = AtlasGraph.Role(station.role) == .tailnet ||
                (links.contains { $0.evidence == "logical" } && !links.contains { $0.reported })
        }
        return Target(reading: reading, focus: station.id, logical: logical,
                      title: step.name, action: "Show step on map")
    }
}

struct TraceMap: View {
    @ObservedObject var app: Pilot
    @ObservedObject var network: NetworkReview
    let target: PortTrace.Target
    let back: () -> Void
    @State private var focus: String
    @State private var logical: Bool
    @State private var folded = Set<String>()
    @State private var expanded = false

    init(app: Pilot, network: NetworkReview, target: PortTrace.Target, back: @escaping () -> Void) {
        self.app = app
        self.network = network
        self.target = target
        self.back = back
        _focus = State(initialValue: target.focus)
        _logical = State(initialValue: target.logical)
    }

    var body: some View {
        let report = target.reading
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button(action: back) { Label("Back to trace", systemImage: "chevron.left") }
                    .keyboardShortcut(.cancelAction)
                VStack(alignment: .leading, spacing: 2) {
                    Text(target.title).font(.headline).lineLimit(1).truncationMode(.middle)
                    Text((report.map.provider ?? "Imported report") + " · " + app.stamp(report.date))
                        .font(.callout).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                if network.sample { Text("Simulated").foregroundColor(.secondary) }
            }.padding(.horizontal, 16).frame(height: 56).background(surface)
            Divider()
            if let link = network.selected, !network.stale, network.sessionID == report.sessionID,
               network.environmentID == report.environmentID, report.map.matches(link), !report.map.isOld(at: network.clock) {
                AtlasDiagram(app: app, network: network, focusedNode: $focus, collapsedNodes: $folded,
                             logicalTopology: $logical, expanded: $expanded, preview: report.map)
            } else {
                Text("This report is no longer current for the selected connection.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.background(panel).ignoresSafeArea()
    }
}
