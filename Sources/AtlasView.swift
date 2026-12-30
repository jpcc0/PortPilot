import SwiftUI

struct AtlasView: View {
    @ObservedObject var app: Pilot
    @ObservedObject var network: NetworkReview
    @State private var inspector: Bool?
    @State private var query = ""
    @State private var inferred = true
    @State private var accessories = true
    @State private var pathOnly = false
    @FocusState private var searching: Bool

    var body: some View {
        if let link = network.selected {
            let graph = AtlasGraph(link: link, records: app.currentHardware, map: network.inventory, notice: network.neighbor,
                                   stale: network.stale, historical: network.mapOld, logical: network.logicalTopology,
                                   inferred: inferred, sample: network.sample, includeAccessories: accessories)
            GeometryReader { geometry in
                let layout = AtlasLayout(graph, focus: network.focus, closed: network.collapsedNodes,
                                         query: query, onlyPath: pathOnly, compact: geometry.size.height < 555)
                let inspecting = inspector ?? (geometry.size.width >= 845 && !network.atlasExpanded)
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
                                           inspectHardware: { app.navigate($0) })
                                .frame(width: geometry.size.width > 1000 ? 265 : 236)
                        }
                    }
                }.onChange(of: network.focus) { id in
                    if graph.nodes[id] != nil { reveal(id, in: layout) }
                }
            }.onChange(of: network.selection) { _ in resetFilters() }
                .onChange(of: network.logicalTopology) { _ in resetFilters() }
                .onChange(of: query) { _ in pathOnly = false }
        }
    }

    private func resetFilters() { query = ""; pathOnly = false }
    private func reveal(_ id: String, in layout: AtlasLayout) {
        let hiding = network.collapsedNodes.intersection(layout.tree.ancestors(id).dropLast())
        if !hiding.isEmpty { network.collapsedNodes.subtract(hiding) }
    }
    private func select(_ id: String, in layout: AtlasLayout) {
        if !layout.matches.contains(id) { query = "" }
        if layout.tree.path(to: id, in: layout.graph).isEmpty { pathOnly = false }
        reveal(id, in: layout)
        network.focus = id
    }
    private func fold(_ id: String, in layout: AtlasLayout) {
        if !network.collapsedNodes.insert(id).inserted {
            network.collapsedNodes.remove(id)
        } else if layout.tree.ancestors(layout.selection).contains(id) {
            network.focus = id
        }
    }
    private func step(_ layout: AtlasLayout, by move: Int) {
        guard !layout.matches.isEmpty else { return }
        let position = layout.matches.firstIndex(of: network.focus) ?? (move > 0 ? -1 : 0)
        let index = (position + move + layout.matches.count) % layout.matches.count
        select(layout.matches[index], in: layout)
    }

    private func toolbar(_ layout: AtlasLayout, width: CGFloat, inspecting: Bool, toggle: @escaping () -> Void) -> some View {
        let wide = width >= (network.stale || network.mapOld ? 920 : 820)
        let focus = network.atlasExpanded && !inspecting
        let hasPorts = layout.graph.nodes[layout.selection]?.role.isSwitch == true
        return HStack(spacing: wide ? 15 : 11) {
            Picker("Topology layer", selection: $network.logicalTopology) {
                Text("Physical").tag(false)
                Text("Logical").tag(true)
            }.pickerStyle(.segmented).labelsHidden().frame(width: 158)
            if !network.logicalTopology && !network.stale && !network.mapOld && width >= 880 {
                Toggle("Accessories", isOn: $accessories).toggleStyle(.checkbox)
                    .fixedSize().help("Show other connected USB devices")
            }
            if network.stale || network.mapOld {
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
                catch { network.issue = "The diagram could not be saved. Choose another location and try again." }
            } label: {
                if wide { Label("Export", systemImage: "square.and.arrow.up") }
                else { Image(systemName: "square.and.arrow.up") }
            }
                .help("Export visible diagram as SVG").accessibilityLabel("Export diagram").buttonStyle(.plain)
                .disabled(layout.visible.isEmpty)
            Button {
                let focus = !network.atlasExpanded || inspecting
                network.atlasExpanded = focus
                inspector = focus ? false : nil
            } label: {
                let symbol = focus ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                if wide { Label(focus ? "Exit focus" : "Focus", systemImage: symbol) }
                else { Image(systemName: symbol) }
            }.buttonStyle(.plain).help(focus ? "Exit focus mode" : "Focus on the diagram")
                .accessibilityLabel(focus ? "Exit focus mode" : "Focus on the diagram")
            Button(action: toggle) {
                if wide || (width >= 615 && !network.stale && !network.mapOld) {
                    Label(hasPorts && !inspecting ? "View ports" : "Inspector", systemImage: "sidebar.right")
                } else { Image(systemName: "sidebar.right") }
            }
                .buttonStyle(.plain).keyboardShortcut("i")
                .foregroundColor(inspecting ? .blue : .primary)
                .help(inspecting ? "Hide inspector (⌘I)" : "Show inspector (⌘I)")
                .accessibilityLabel(inspecting ? "Hide device inspector" : (hasPorts ? "View switch ports" : "Show device inspector"))
        }.labelStyle(.titleAndIcon).lineLimit(1).padding(.horizontal, 14).frame(height: 44).background(panel)
    }

    private func options(_ layout: AtlasLayout, wide: Bool) -> some View {
        Menu {
            Group {
                Button("Previous device") { step(layout, by: -1) }.keyboardShortcut("[")
                Button("Next device") { step(layout, by: 1) }.keyboardShortcut("]")
                Button("This Mac") { resetFilters(); network.focus = "mac" }
            }
            Divider()
            if !network.logicalTopology {
                Toggle("Show other accessories", isOn: $accessories)
            }
            Toggle("Include inferred links", isOn: $inferred)
            Toggle("Selected path only", isOn: $pathOnly).disabled(layout.path.isEmpty && !pathOnly)
            Button("Expand all branches") { resetFilters(); network.collapsedNodes = [] }
            Button("Collapse switch branches") {
                resetFilters()
                let switches = layout.graph.nodes.values.filter { $0.role.isSwitch }.map(\.id)
                network.collapsedNodes = Set(switches)
                if let first = layout.path.first(where: { switches.contains($0) }) { network.focus = first }
            }
            Divider()
            Button("Toggle full screen") { NSApp.mainWindow?.toggleFullScreen(nil) }
                .keyboardShortcut("f", modifiers: [.command, .control])
        } label: {
            let symbol = inferred && !pathOnly ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
            if wide { Label("View", systemImage: symbol) }
            else { Image(systemName: symbol) }
        }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Map options").help("Filter links, unfold branches or enter full screen")
    }
}
