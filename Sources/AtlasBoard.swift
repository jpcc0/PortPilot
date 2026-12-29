import SwiftUI

struct AtlasBoard: View {
    let layout: AtlasLayout
    let select: (String) -> Void
    let fold: (String) -> Void
    @Binding var pathOnly: Bool
    let filtering: Bool
    let inspecting: Bool
    let toggleDetails: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var zoom: CGFloat?
    @State private var shift = CGSize.zero
    @GestureState private var dragging = CGSize.zero
    @State private var legend = false

    var body: some View {
        GeometryReader { area in
            let size = CGSize(width: area.size.width, height: max(1, area.size.height - 39))
            let fit = min(size.width / max(layout.size.width, 1), size.height / max(layout.size.height, 1), 1.28)
            let scale = zoom ?? (fit >= 0.62 ? fit : 0.82)
            VStack(spacing: 0) {
                if layout.visible.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").font(.largeTitle)
                        Text("No matching devices or ports").font(.headline)
                        Text("Clear the search or try the other view.").foregroundColor(.secondary)
                    }.frame(width: size.width, height: size.height)
                } else {
                    map(size, scale: scale, fit: fit)
                }
                Divider()
                controls(size, scale: scale, fit: fit)
            }
            .onAppear { reveal(size, scale: scale) }
            .onChange(of: layout.selection) { _ in reveal(size, scale: scale) }
            .onChange(of: layout.visible) { _ in
                zoom = nil
                shift = .zero
                reveal(size, scale: fit >= 0.62 ? fit : 0.82)
            }
            .onChange(of: size) { _ in reveal(size, scale: scale) }
        }
    }

    private func reveal(_ size: CGSize, scale: CGFloat) {
        guard let point = layout.positions[layout.selection] else { return }
        let dx = (point.x - layout.size.width / 2) * scale
        let dy = (point.y - layout.size.height / 2) * scale
        if abs(dx + shift.width) + 64 * scale > size.width / 2 + 1 { shift.width = -dx }
        if abs(dy + shift.height) + 48 * scale > size.height / 2 + 1 { shift.height = -dy }
    }
    private func pan(_ delta: CGSize, scale: CGFloat, in size: CGSize) {
        let x = max(0, (size.width + layout.size.width * scale) / 2 - 65)
        let y = max(0, (size.height + layout.size.height * scale) / 2 - 50)
        shift = CGSize(width: min(x, max(-x, shift.width + delta.width)),
                       height: min(y, max(-y, shift.height + delta.height)))
    }
    private func resize(_ next: CGFloat, from scale: CGFloat, in size: CGSize, at cursor: CGPoint? = nil) {
        let factor = next / max(zoom ?? scale, 0.001)
        let center = CGPoint(x: size.width/2, y: size.height/2)
        let anchor = cursor ?? center
        // Preserve the world position under the pointer through a pinch or wheel tick.
        shift = CGSize(width: shift.width * factor + (anchor.x - center.x) * (1 - factor),
                       height: shift.height * factor + (anchor.y - center.y) * (1 - factor))
        zoom = next
    }
    private func map(_ size: CGSize, scale: CGFloat, fit: CGFloat) -> some View {
        let origin = CGPoint(x: (size.width - layout.size.width * scale) / 2 + shift.width + dragging.width,
                             y: (size.height - layout.size.height * scale) / 2 + shift.height + dragging.height)
        let frame = CGRect(origin: .zero, size: size).insetBy(dx: -70 * scale, dy: -54 * scale)
        return ZStack(alignment: .topLeading) {
            background(size, origin: origin, scale: scale)
            ForEach(layout.visible, id: \.self) { id in
                if let node = layout.graph.nodes[id], let center = layout.positions[id] {
                    let location = CGPoint(x: origin.x + center.x * scale, y: origin.y + center.y * scale)
                    if frame.contains(location) {
                        AtlasStation(node: node, caption: layout.caption(node), selected: id == layout.selection,
                                     folded: layout.collapsed.contains(id), scale: scale,
                                     count: filtering || pathOnly ? 0 : layout.children[id]?.count ?? 0,
                                     select: { select(id) }, fold: { fold(id) })
                            .position(location)
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height).contentShape(Rectangle()).clipped()
        .background(AtlasInput { delta in
            pan(delta, scale: scale, in: size)
        } zoom: { factor, cursor in
            let next = min(3.5, max(min(fit, 0.22), (zoom ?? scale) * factor))
            resize(next, from: scale, in: size, at: cursor)
        })
        .simultaneousGesture(DragGesture(minimumDistance: 4).updating($dragging) { value, state, _ in
            state = value.translation
        }.onEnded { value in
            pan(value.translation, scale: scale, in: size)
        })
    }

    private func background(_ size: CGSize, origin: CGPoint, scale: CGFloat) -> some View {
        Canvas { context, _ in
            context.translateBy(x: origin.x, y: origin.y)
            context.scaleBy(x: scale, y: scale)
            for wire in layout.wires {
                let edge = layout.graph.edges[wire.id]
                let ordinary = edge.evidence.cableColor(scheme, contrast)
                let active = wire.highlighted ? AtlasInk.blue.color(scheme) : ordinary
                let color = edge.stale ? amber : active
                let path = wire.route
                let dash = edge.evidence.dash
                let weight: CGFloat = wire.highlighted ? (contrast == .increased ? 4.2 : 2.8) : (wire.secondary ? 1.2 : 1.6)
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: weight, lineCap: .round, dash: dash))
            }
        }.frame(width: size.width, height: size.height)
            .background(panel)
            .accessibilityHidden(true)
    }

    private func controls(_ size: CGSize, scale: CGFloat, fit: CGFloat) -> some View {
        let width = size.width
        return HStack(spacing: 10) {
            Button { resize(max(min(fit, 0.15), scale / 1.25), from: scale, in: size) } label: { Image(systemName: "minus") }
                .keyboardShortcut("-").help("Zoom out (⌘−)").accessibilityLabel("Zoom out")
            Button { resize(1, from: scale, in: size) } label: {
                Text("\(Int((scale * 100).rounded()))%").monospacedDigit().frame(width: 38)
            }.help("Actual size").accessibilityLabel("Zoom to 100 percent")
            Button { resize(min(3.5, scale * 1.25), from: scale, in: size) } label: { Image(systemName: "plus") }
                .keyboardShortcut("=").help("Zoom in (⌘=)").accessibilityLabel("Zoom in")
            Divider().frame(height: 15)
            Button { shift = .zero; zoom = fit } label: {
                Label("Fit", systemImage: "arrow.up.left.and.arrow.down.right")
            }.keyboardShortcut("0").help("Fit visible diagram (⌘0)").accessibilityLabel("Fit visible diagram")
            if width > 390 {
                Button { pathOnly.toggle() } label: {
                    Label(pathOnly ? "All" : "Path", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                }.foregroundColor(pathOnly ? .blue : .primary).disabled(layout.path.isEmpty && !pathOnly)
                    .help(pathOnly ? "Show the whole map" : "Isolate the selected path")
            }
            Spacer(minLength: 0)
            if width > 495 {
                Text("\(layout.visible.count) devices · \(layout.wires.count) links")
                    .foregroundColor(contrast == .increased ? .primary : AtlasInk.muted.color(scheme))
            }
            if !inspecting, !layout.visible.isEmpty, let selected = layout.graph.nodes[layout.selection], width > 440 {
                Button(action: toggleDetails) {
                    Label(selected.name, systemImage: "info.circle").lineLimit(1)
                }.foregroundColor(.blue).help("Open the inspector for " + selected.name)
            }
            Button { legend.toggle() } label: {
                Image(systemName: "questionmark.circle")
            }.help("Evidence legend and controls").accessibilityLabel("Evidence legend and controls")
                .popover(isPresented: $legend, arrowEdge: .top) { AtlasLegend() }
        }.font(.system(size: 12)).buttonStyle(.plain).padding(.horizontal, 14).frame(height: 38)
            .background(surface)
    }
}

private struct AtlasStation: View {
    let node: AtlasGraph.Node
    let caption: String
    let selected, folded: Bool
    let scale: CGFloat
    let count: Int
    let select, fold: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hover = false

    var body: some View {
        let warning = node.stale || node.offline
        let tone = warning ? amber : AtlasInk.blue.color(scheme)
        let muted: Color = contrast == .increased ? .primary : AtlasInk.muted.color(scheme)
        let active: Color = contrast == .increased ? .primary : (warning ? amber : AtlasInk.deep.color(scheme))
        let action = folded ? "Expand" : "Collapse"
        let label = [node.name, node.role.name, caption, node.status ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        let textScale = scale >= 0.7 ? max(scale, 0.94) : scale
        let hint = count > 0 ? label + "\nDouble-click to " + action.lowercased() + " this branch" : label
        ZStack {
            Button(action: select) {
                VStack(spacing: 2 * scale) {
                    AtlasIcon(role: node.role).frame(width: 63 * scale, height: 47 * scale)
                        .overlay(alignment: .bottomTrailing) {
                            if warning {
                                Image(systemName: "exclamationmark.circle.fill").font(.system(size: 12 * textScale))
                                    .foregroundColor(amber).background(panel, in: Circle())
                            }
                        }
                    Text(node.name).font(.system(size: 14.5 * textScale, weight: selected ? .bold : .semibold))
                        .foregroundColor(selected ? active : .primary).lineLimit(1).minimumScaleFactor(0.88)
                    Text(caption).font(.system(size: 12 * textScale)).monospacedDigit()
                        .foregroundColor(warning ? active : muted).lineLimit(1).minimumScaleFactor(0.88)
                }
                .padding(.horizontal, 4 * scale).frame(width: 127 * scale, height: 96 * scale)
                .background {
                    if selected || hover {
                        let shape = RoundedRectangle(cornerRadius: 12 * scale, style: .continuous)
                        shape.fill(panel)
                            .overlay(shape.fill(selected ? tone.opacity(0.07) : Color.primary.opacity(0.045)))
                            .overlay(shape.strokeBorder(tone.opacity(selected ? 1 : 0), lineWidth: contrast == .increased ? 2.7 : 1.6))
                    }
                }
                .contentShape(Rectangle())
            }.help(hint).accessibilityLabel(label)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .simultaneousGesture(TapGesture(count: 2).onEnded { if count > 0 { fold() } })
                .contextMenu {
                    Button("Inspect " + node.name, action: select)
                    if count > 0 { Button(action + " branch", action: fold) }
                }
                .accessibilityActions {
                    if count > 0 { Button(action + " branch", action: fold) }
                }
            if count > 0 && (hover || folded || count > 1 || node.role.isSwitch || node.role == .proxmox) {
                Button(action: fold) {
                    Image(systemName: folded ? "chevron.right" : "chevron.down")
                        .font(.system(size: max(9, 10 * textScale), weight: .semibold))
                        .foregroundColor(folded || selected ? active : muted)
                        .frame(width: 17 * textScale, height: 17 * textScale)
                        .background(panel, in: Circle())
                        .background((folded || selected ? tone : Color.primary).opacity(0.12), in: Circle())
                        .overlay(Circle().strokeBorder(muted.opacity(contrast == .increased ? 1 : 0.55), lineWidth: 1))
                        .frame(width: 23, height: 23).contentShape(Rectangle())
                }.offset(x: 46 * scale, y: -29 * scale)
                    .help("\(action) \(count) branches at \(node.name)")
                    .accessibilityLabel("\(action) \(node.name), \(count) branches")
            }
        }.buttonStyle(.plain)
            .frame(width: AtlasLayout.card.width * scale, height: AtlasLayout.card.height * scale)
            .onHover { hover = $0 }
    }
}

/// SwiftUI 4 omits the pinch location and scroll deltas. A local monitor is
/// scoped to this diagram's visible bounds and removed with its hosting view.
private struct AtlasInput: NSViewRepresentable {
    var pan: (CGSize) -> Void
    var zoom: (CGFloat, CGPoint) -> Void
    func makeNSView(context: Context) -> Receiver { Receiver() }
    func updateNSView(_ view: Receiver, context: Context) {
        view.action = { event, point in
            if event.type == .magnify {
                zoom(max(0.1, 1 + event.magnification), point)
            } else if event.hasPreciseScrollingDeltas && !event.modifierFlags.contains(.command) {
                pan(CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
            } else {
                let rate: CGFloat = event.hasPreciseScrollingDeltas ? 0.009 : 0.105
                zoom(exp(max(-0.35, min(0.35, event.scrollingDeltaY * rate))), point)
            }
        }
    }
    static func dismantleNSView(_ view: Receiver, coordinator: ()) { view.detach() }
    final class Receiver: NSView {
        var action: ((NSEvent, CGPoint) -> Void)?
        private var monitor: Any?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.magnify, .scrollWheel]) { [weak self] event in
                guard let view = self, let window = view.window, event.window === window,
                      !view.isHiddenOrHasHiddenAncestor, let action = view.action else { return event }
                let point = view.convert(event.locationInWindow, from: nil)
                guard view.visibleRect.contains(point) else { return event }
                action(event, point)
                return nil
            }
        }
        func detach() {
            if let monitor = monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
        deinit { detach() }
    }
}

private extension AtlasGraph.Evidence {
    func cableColor(_ scheme: ColorScheme, _ contrast: ColorSchemeContrast) -> Color {
        if self == .inferred { return amber }
        if self == .manual || self == .logical { return AtlasInk.violet.color(scheme) }
        return contrast == .increased ? AtlasInk.muted.color(scheme) : Color(white: scheme == .light ? 0.66 : 0.56)
    }
}

private struct AtlasLegend: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Evidence").font(.headline)
            ForEach(AtlasGraph.Evidence.allCases, id: \.self) { evidence in
                HStack {
                    Canvas { context, _ in
                        var line = Path()
                        line.move(to: CGPoint(x: 1, y: 6))
                        line.addLine(to: CGPoint(x: 32, y: 6))
                        let style = StrokeStyle(lineWidth: 2, lineCap: .round, dash: evidence.dash)
                        context.stroke(line, with: .color(evidence == .inferred ? amber : AtlasInk.muted.color(scheme)), style: style)
                    }.frame(width: 34, height: 12)
                    Text(evidence.label).fontWeight(.medium).frame(width: 76, alignment: .leading)
                    Text(evidence.explanation).foregroundColor(contrast == .increased ? .primary : AtlasInk.muted.color(scheme))
                }
            }
            Divider()
            Text("Blue highlights the selected path. Amber marks stale, uncertain or offline information. The inspector identifies the source for each connection.")
            Text("Double-click a branch to fold or expand it. Drag or swipe to pan, pinch or turn the wheel to zoom, and press ⌘0 to fit. Press ⌘F to search and Return to visit matches.")
                .foregroundColor(.secondary)
        }.font(.callout).fixedSize(horizontal: false, vertical: true).padding(18).frame(width: 420)
    }
}
