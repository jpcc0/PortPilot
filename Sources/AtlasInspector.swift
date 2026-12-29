import SwiftUI

struct AtlasInspector: View {
    let layout: AtlasLayout
    let node: AtlasGraph.Node
    let select: (String) -> Void
    var inspectHardware: ((UUID) -> Void)? = nil
    @Environment(\.colorScheme) private var scheme
    private var links: [AtlasGraph.Edge] {
        layout.graph.links(node.id).filter { edge in
            // The physical inspector must not expose virtual ports as cables.
            !layout.graph.logical || layout.matches.contains(edge.peer(node.id)) || layout.visible.contains(edge.peer(node.id))
        }.sorted { a, b in
            a.port(node.id).localizedStandardCompare(b.port(node.id)) == .orderedAscending
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                heading
                if let open = inspectHardware, let id = node.recordID {
                    Button { open(id) } label: { Label("Inspect accessory", systemImage: "arrow.right.circle") }
                        .buttonStyle(.link)
                }
                if !layout.graph.hasMap && !layout.graph.logical {
                    Text("Use Network sources to open a switch map or read a local LLDP report. An IP address alone cannot identify a switch port.")
                        .font(.callout).foregroundColor(.secondary)
                }
                if node.role.isSwitch && !links.isEmpty {
                    Divider()
                    ports
                }
                Divider()
                trace
                if !links.isEmpty {
                    Divider()
                    Text("Connections").font(.headline)
                    LazyVStack(spacing: 0) {
                        ForEach(links) { edge in
                            if let peer = layout.graph.nodes[edge.peer(node.id)] {
                                connection(edge, peer: peer)
                            }
                        }
                    }
                }
                if !node.facts.isEmpty {
                    Divider()
                    Text("Details").font(.headline)
                    ForEach(Array(node.facts.enumerated()), id: \.offset) { _, fact in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fact.key).foregroundColor(.secondary).font(.caption)
                            Text(fact.value).textSelection(.enabled).font(.callout)
                        }.fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }.id(node.id).background(surface)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                AtlasIcon(role: node.role).frame(width: 51, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.name).font(.system(size: 15, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    Text(node.role.name + " · " + node.source).font(.caption).foregroundColor(.secondary)
                }
            }
            if let product = node.facts.first(where: { $0.key == "Product" }) {
                Text(product.value).font(.callout).textSelection(.enabled)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let address = node.facts.first(where: { $0.key == "Address" }) {
                    Text(address.value.components(separatedBy: "\n").first ?? "").font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                if node.stale {
                    Label("Historical", systemImage: "clock").font(.caption).foregroundColor(amber)
                } else if let state = node.status, !state.isEmpty {
                    Text(state).font(.caption.weight(.semibold))
                        .foregroundColor(node.offline ? amber : (node.online ? AtlasInk.green.color(scheme) : .secondary))
                }
            }
        }
    }

    private var ports: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Switch ports").font(.headline)
                Spacer()
                Text("\(links.count) links").font(.caption).foregroundColor(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 5) {
                ForEach(links) { edge in
                    if let peer = layout.graph.nodes[edge.peer(node.id)] {
                        let ink = color(edge)
                        let jack = edge.port(node.id)
                        let summary = "Port " + jack + " · " + peer.name + " · " + edge.evidence.label
                        Button { select(peer.id) } label: {
                            VStack(spacing: 2) {
                                Canvas { context, _ in
                                    var socket = Path()
                                    socket.addRect(CGRect(x: 1, y: 1, width: 20, height: 11))
                                    socket.addRect(CGRect(x: 7, y: 11, width: 8, height: 4))
                                    context.fill(socket, with: .color(ink))
                                    for n in 0..<6 {
                                        let pin = CGRect(x: CGFloat(3 + n * 3), y: 2, width: 1.3, height: 4)
                                        context.fill(Path(pin), with: .color(.white.opacity(0.85)))
                                    }
                                }.frame(width: 22, height: 16)
                                Text(jack).lineLimit(1).font(.system(size: 11, weight: .medium, design: .monospaced))
                            }.frame(maxWidth: .infinity).padding(.vertical, 4)
                                .background(ink.opacity(layout.highlighted.contains(edge.id) ? 0.18 : 0.07), in: RoundedRectangle(cornerRadius: 5))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).help(summary).accessibilityLabel(summary)
                    }
                }
            }
            Text("Select a port to follow its link.").font(.caption).foregroundColor(.secondary)
        }
    }

    private func color(_ edge: AtlasGraph.Edge) -> Color {
        if edge.stale { return amber }
        if layout.highlighted.contains(edge.id) { return AtlasInk.blue.color(scheme) }
        return (edge.evidence == .controller ? AtlasInk.muted : edge.evidence.ink).color(scheme)
    }

    private var trace: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(layout.pathLabel).font(.headline)
                Spacer(minLength: 0)
                if !layout.path.isEmpty {
                    Text("\(layout.highlighted.count) links").font(.caption).foregroundColor(.secondary)
                }
            }
            if layout.path.isEmpty {
                Text("This observation contains no path to this Mac. Inferred links are excluded.").font(.callout).foregroundColor(.secondary)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(layout.path, id: \.self) { id in
                        if let hop = layout.graph.nodes[id] { hopRow(hop) }
                    }
                }
            }
        }
    }

    private func hopRow(_ hop: AtlasGraph.Node) -> some View {
        let final = hop.id == node.id
        let pathColor = hop.stale ? amber : AtlasInk.blue.color(scheme)
        let via = layout.tree.via[hop.id].map { layout.graph.edges[$0] }
        let detail = [via?.evidence.label, via?.speed].compactMap { $0 }.joined(separator: " · ")
        return Button { select(hop.id) } label: {
            HStack(spacing: 8) {
                ZStack {
                    VStack(spacing: 0) {
                        Rectangle().fill(hop.id == layout.path.first ? Color.clear : pathColor.opacity(0.6))
                        Rectangle().fill(final ? Color.clear : pathColor.opacity(0.6))
                    }.frame(width: 1.5)
                    Circle().fill(final ? pathColor : surface).frame(width: 8, height: 8)
                        .overlay(Circle().stroke(pathColor, lineWidth: 1.5))
                }.frame(width: 12)
                AtlasIcon(role: hop.role).frame(width: 27, height: 21)
                VStack(alignment: .leading, spacing: 2) {
                    Text(hop.name).font(.callout.weight(final ? .semibold : .medium)).lineLimit(1)
                        .foregroundColor(final ? pathColor : .primary)
                    if !detail.isEmpty {
                        Text(detail).font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if !final { Image(systemName: "chevron.right").font(.caption2).foregroundColor(.secondary) }
            }.frame(height: detail.isEmpty ? 30 : 38).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(final ? .isSelected : []).help("Inspect " + hop.name).accessibilityLabel(hop.name + " " + detail)
    }

    private func connection(_ edge: AtlasGraph.Edge, peer: AtlasGraph.Node) -> some View {
        let local = edge.port(node.id), remote = edge.port(peer.id)
        let extra = edge.facts.map { $0.key + " " + $0.value }
        let fields = [edge.evidence.label, edge.speed, remote.isEmpty ? nil : remote].compactMap { $0 } + extra
        return Button { select(peer.id) } label: {
            HStack(spacing: 8) {
                if !local.isEmpty {
                    Text(local).font(.system(.callout, design: .monospaced)).fontWeight(.semibold)
                        .lineLimit(1).frame(maxWidth: 42, alignment: .leading).foregroundColor(color(edge))
                } else {
                    AtlasIcon(role: peer.role).frame(width: 27, height: 22)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(peer.name).font(.callout.weight(.medium)).lineLimit(2)
                    Text(fields.joined(separator: " · ")).font(.caption).foregroundColor(edge.stale ? amber : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
            }.padding(.vertical, 7).contentShape(Rectangle())
        }.buttonStyle(.plain).help("Open " + peer.name + " · " + local + " ↔ " + remote)
    }
}
