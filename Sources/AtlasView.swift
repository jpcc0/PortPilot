import SwiftUI

struct AtlasView: View {
    @ObservedObject var app: Pilot
    @ObservedObject var network: NetworkReview

    var body: some View {
        AtlasDiagram(app: app, network: network, focusedNode: $network.focus,
                     collapsedNodes: $network.collapsedNodes, logicalTopology: $network.logicalTopology,
                     expanded: $network.atlasExpanded)
    }
}

/// A trace can inspect a single report with local presentation state, without
/// replacing the open network report, its focus or its folded branches.
struct AtlasDiagram: View {
    @ObservedObject var app: Pilot
    @ObservedObject var network: NetworkReview
    @Binding var focusedNode: String
    @Binding var collapsedNodes: Set<String>
    @Binding var logicalTopology: Bool
    @Binding var expanded: Bool
    var preview: PortMap?
    private var historical: Bool { preview?.isOld(at: network.clock) ?? network.mapOld }
    @State private var inspector: Bool?
    @State private var query = ""
    @State private var inferred = true
    @State private var accessories = true
    @State private var pathOnly = false
    @State private var exportFailed = false
    @FocusState private var searching: Bool

    var body: some View {
        if let link = network.selected {
            let graph = AtlasGraph(link: link, records: app.currentHardware, map: preview ?? network.inventory,
                                   notice: preview == nil ? network.neighbor : nil,
                                   stale: network.stale, historical: historical, logical: logicalTopology,
                                   inferred: inferred, sample: network.sample, includeAccessories: accessories)
            GeometryReader { geometry in
                let layout = AtlasLayout(graph, focus: focusedNode, closed: collapsedNodes,
                                         query: query, onlyPath: pathOnly, compact: geometry.size.height < 555)
                let inspecting = inspector ?? (geometry.size.width >= 845 && !expanded)
                let details = { inspector = !inspecting }
                VStack(spacing: 0) {
                    toolbar(layout, width: geometry.size.width, inspecting: inspecting, toggle: details)
                    Divider()
                    HStack(spacing: 0) {
                        AtlasBoard(layout: layout, select: {
                            select($0, in: layout)
                            if !inspecting && geometry.size.width >= 845 { inspector = true }
                        },
                                   fold: { fold($0, in: layout) }, pathOnly: $pathOnly,
                                   filtering: !query.isEmpty, inspecting: inspecting, toggleDetails: details)
                        if inspecting, let node = graph.nodes[layout.selection], !layout.visible.isEmpty {
                            Divider()
                            AtlasInspector(layout: layout, node: node, select: { select($0, in: layout) },
                                           inspectHardware: preview == nil ? { app.navigate($0) } : nil)
                                .frame(width: geometry.size.width > 1000 ? 265 : 236)
                        }
                    }
                }.onChange(of: focusedNode) { id in
                    if graph.nodes[id] != nil { reveal(id, in: layout) }
                }
            }.onChange(of: network.selection) { _ in resetFilters() }
                .onChange(of: logicalTopology) { _ in resetFilters() }
                .onChange(of: query) { _ in pathOnly = false }
                .alert("The diagram could not be saved.", isPresented: $exportFailed) {
                    Button("OK") {}
                } message: { Text("Choose another location and try again.") }
        }
    }

    private func resetFilters() { query = ""; pathOnly = false }
    private func reveal(_ id: String, in layout: AtlasLayout) {
        let hiding = collapsedNodes.intersection(layout.tree.ancestors(id).dropLast())
        if !hiding.isEmpty { collapsedNodes.subtract(hiding) }
    }
    private func select(_ id: String, in layout: AtlasLayout) {
        if !layout.matches.contains(id) { query = "" }
        if layout.tree.path(to: id, in: layout.graph).isEmpty { pathOnly = false }
        reveal(id, in: layout)
        focusedNode = id
    }
    private func fold(_ id: String, in layout: AtlasLayout) {
        if !collapsedNodes.insert(id).inserted {
            collapsedNodes.remove(id)
        } else if layout.tree.ancestors(layout.selection).contains(id) {
            focusedNode = id
        }
    }
    private func step(_ layout: AtlasLayout, by move: Int) {
        guard !layout.matches.isEmpty else { return }
        let position = layout.matches.firstIndex(of: focusedNode) ?? (move > 0 ? -1 : 0)
        let index = (position + move + layout.matches.count) % layout.matches.count
        select(layout.matches[index], in: layout)
    }

    private func toolbar(_ layout: AtlasLayout, width: CGFloat, inspecting: Bool, toggle: @escaping () -> Void) -> some View {
        let wide = width >= (network.stale || historical ? 920 : 820)
        let focus = expanded && !inspecting
        let hasPorts = layout.graph.nodes[layout.selection]?.role.isSwitch == true
        return HStack(spacing: wide ? 15 : 11) {
            Picker("Topology layer", selection: $logicalTopology) {
                Text("Physical").tag(false)
                Text("Logical").tag(true)
            }.pickerStyle(.segmented).labelsHidden().frame(width: 158)
            if !logicalTopology && !network.stale && !historical && width >= 880 {
                Toggle("Accessories", isOn: $accessories).toggleStyle(.checkbox)
                    .fixedSize().help("Show other connected USB devices")
            }
            if network.stale || historical {
                Label("Historical", systemImage: "clock").foregroundColor(amber).font(.callout)
                    .help("The local observation is stale or the map is outside its freshness window.")
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField("Device or port", text: $query).textFieldStyle(.plain).focused($searching)
                    .onSubmit { step(layout, by: 1) }
                    .onExitCommand { query = ""; searching = false }
                if !query.isEmpty {
                    Text("\(layout.matches.count)").foregroundColor(.secondary).monospacedDigit()
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel("Clear search")
                }
            }.padding(6).frame(minWidth: 95, maxWidth: wide ? 208 : 174).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
                .background(Button("") { searching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true))
            options(layout, wide: wide)
            Divider().frame(height: 18)
            Button {
                do { try layout.save() }
                catch {
                    if preview == nil { network.issue = "The diagram could not be saved. Choose another location and try again." }
                    else { exportFailed = true }
                }
            } label: {
                if wide { Label("Export", systemImage: "square.and.arrow.up") }
                else { Image(systemName: "square.and.arrow.up") }
            }
                .help("Export visible diagram as SVG").accessibilityLabel("Export diagram").buttonStyle(.plain)
                .disabled(layout.visible.isEmpty)
            HStack(spacing: 12) {
                Button {
                    let focus = !expanded || inspecting
                    expanded = focus
                    inspector = focus ? false : nil
                } label: {
                    let symbol = focus ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                    if wide { Label(focus ? "Exit focus" : "Focus", systemImage: symbol) }
                    else { Image(systemName: symbol) }
                }.buttonStyle(.plain).help(focus ? "Exit focus mode" : "Focus on the diagram")
                    .accessibilityLabel(focus ? "Exit focus mode" : "Focus on the diagram")
                Button(action: toggle) {
                    if wide || (width >= 615 && !network.stale && !historical) {
                        Label(hasPorts && !inspecting ? "View ports" : "Inspector", systemImage: "sidebar.right")
                    } else { Image(systemName: "sidebar.right") }
                }
                    .buttonStyle(.plain).keyboardShortcut("i")
                    .foregroundColor(inspecting ? .blue : .primary)
                    .help(inspecting ? "Hide inspector (⌘I)" : "Show inspector (⌘I)")
                    .accessibilityLabel(inspecting ? "Hide device inspector" : (hasPorts ? "View switch ports" : "Show device inspector"))
            }.padding(.horizontal, 9).frame(height: 30).portPilotToolbar(.secondary)
        }.labelStyle(.titleAndIcon).lineLimit(1).padding(.horizontal, 14).frame(height: 44).background(panel)
    }

    private func options(_ layout: AtlasLayout, wide: Bool) -> some View {
        Menu {
            Group {
                Button("Previous device") { step(layout, by: -1) }.keyboardShortcut("[")
                Button("Next device") { step(layout, by: 1) }.keyboardShortcut("]")
                Button("This Mac") { resetFilters(); focusedNode = "mac" }
            }
            Divider()
            if !logicalTopology {
                Toggle("Show other accessories", isOn: $accessories)
            }
            Toggle("Include inferred links", isOn: $inferred)
            Toggle("Selected path only", isOn: $pathOnly).disabled(layout.path.isEmpty && !pathOnly)
            Button("Expand all branches") { resetFilters(); collapsedNodes = [] }
            Button("Collapse switch branches") {
                resetFilters()
                let switches = layout.graph.nodes.values.filter { $0.role.isSwitch }.map(\.id)
                collapsedNodes = Set(switches)
                if let first = layout.path.first(where: { switches.contains($0) }) { focusedNode = first }
            }
            if preview == nil {
                Divider()
                Button("Toggle full screen") { NSApp.mainWindow?.toggleFullScreen(nil) }
                    .keyboardShortcut("f", modifiers: [.command, .control])
            }
        } label: {
            let symbol = inferred && !pathOnly ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
            if wide { Label("View", systemImage: symbol) }
            else { Image(systemName: symbol) }
        }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Map options").help("Filter links, unfold branches or enter full screen")
    }
}
