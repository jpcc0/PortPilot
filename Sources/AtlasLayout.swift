import SwiftUI

/// A stable spanning forest drives disclosure and layout. Non-tree links still
/// draw, so a redundant cable never silently disappears from the diagram.
struct AtlasTree {
    var roots = [String]()
    var children = [String: [String]]()
    var parent = [String: String]()
    var via = [String: Int]()

    init(_ graph: AtlasGraph) {
        var seen = Set<String>()
        for root in graph.order where seen.insert(root).inserted {
            roots.append(root)
            var queue = [root]
            func append(_ edge: AtlasGraph.Edge, _ id: String) {
                let peer = edge.peer(id)
                guard seen.insert(peer).inserted else { return }
                parent[peer] = id
                via[peer] = edge.id
                children[id, default: []].append(peer)
                queue.append(peer)
            }
            // Finish the measured and reported component first. An inferred
            // shortcut cannot supersede a longer known path.
            for tier in 0...2 {
                var index = 0
                while index < queue.count {
                    let id = queue[index]
                    index += 1
                    for edge in graph.links(id) {
                        let rank: Int
                        switch edge.evidence {
                        case .inferred: rank = 2
                        case .logical, .manual: rank = 1
                        default: rank = 0
                        }
                        if rank <= tier { append(edge, id) }
                    }
                }
            }
        }
    }

    func ancestors(_ id: String) -> [String] {
        var result = [id]
        var next = parent[id]
        while let item = next {
            result.append(item)
            next = parent[item]
        }
        return result.reversed()
    }

    func path(to id: String, in graph: AtlasGraph) -> [String] {
        let chain = ancestors(id)
        guard chain.first == "mac", !chain.contains(where: { node in
            via[node].map { graph.edges[$0].evidence == .inferred } ?? false
        }) else { return [] }
        return chain
    }
}

struct AtlasLayout {
    struct Wire: Identifiable {
        let id: Int
        let start, end: CGPoint
        let secondary: Bool
        let highlighted: Bool
        let row: CGFloat
        let rail: CGFloat?
        let bus: CGFloat?
        var route: Path {
            // Keep the arch of a redundant cable inside the export bounds.
            if secondary, start.y == end.y {
                let lift = min(61, max(0, (start.y - 2) / 0.75))
                var arc = Path()
                arc.move(to: start)
                arc.addCurve(to: end, control1: CGPoint(x: start.x, y: start.y - lift),
                             control2: CGPoint(x: end.x, y: end.y - lift))
                return arc
            }
            guard !secondary, start.y != end.y else { return line }
            let bend = end.y + 46 - row * 0.5
            var corners = [start]
            if let rail = rail, let bus = bus {
                corners += [CGPoint(x: start.x, y: bus), CGPoint(x: rail, y: bus), CGPoint(x: rail, y: bend)]
            } else {
                corners.append(CGPoint(x: start.x, y: bus ?? bend))
            }
            corners += [CGPoint(x: end.x, y: corners.last?.y ?? bend), end]
            var cable = Path()
            cable.move(to: start)
            for i in 1..<(corners.count - 1) {
                let point = corners[i]
                let a = corners[i-1], b = corners[i+1]
                let d1 = hypot(a.x-point.x, a.y-point.y)
                let d2 = hypot(b.x-point.x, b.y-point.y)
                guard d1 > 0 && d2 > 0 else { cable.addLine(to: point); continue }
                let r = min(10, d1 / 2, d2 / 2)
                func toward(_ next: CGPoint, _ d: CGFloat) -> CGPoint {
                    CGPoint(x: point.x + (next.x-point.x)*r/d, y: point.y + (next.y-point.y)*r/d)
                }
                cable.addLine(to: toward(a, d1))
                cable.addQuadCurve(to: toward(b, d2), control: point)
            }
            cable.addLine(to: end)
            return cable
        }
    }
    static let column: CGFloat = 136
    static let row: CGFloat = 174
    static let card = CGSize(width: 132, height: 94)

    let graph: AtlasGraph
    let tree: AtlasTree
    let selection: String
    let matches: [String]
    let path: [String]
    let highlighted: Set<Int>
    let visible: [String]
    let collapsed: Set<String>
    let children: [String: [String]]
    var positions = [String: CGPoint]()
    var wires = [Wire]()
    var size = CGSize.zero

    init(_ graph: AtlasGraph, focus: String, closed: Set<String> = [], query: String = "", onlyPath: Bool = false, compact: Bool = false) {
        self.graph = graph
        let forest = AtlasTree(graph)
        tree = forest
        let searching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var allowed = Set(graph.order)
        if graph.logical {
            // Keep reported uplinks for virtual relationships. The configured
            // gateway remains its own route, never a shortcut to an inventory IP.
            var context = Set(["mac", "\u{1f}interface"])
            for node in graph.nodes.values where [.tailnet, .proxmox, .vm, .container, .kubernetes].contains(node.role) {
                context.formUnion(forest.ancestors(node.id))
            }
            for edge in graph.edges where edge.evidence == .logical {
                context.formUnion(forest.ancestors(edge.a))
                context.formUnion(forest.ancestors(edge.b))
            }
            allowed.formIntersection(context)
        }
        let candidates = graph.matches(query).filter { allowed.contains($0) }
        matches = candidates
        if searching { allowed = Set(candidates.flatMap(forest.ancestors)) }
        let preferred = focus.isEmpty ? graph.attachment : focus
        let initial = allowed.contains(preferred) && (!searching || candidates.contains(preferred)) ? preferred : candidates.first ?? "mac"
        let route = forest.path(to: initial, in: graph)
        let pinned = onlyPath && !route.isEmpty
        if pinned { allowed = Set(route) }
        let folded: Set<String> = searching || pinned ? [] : closed
        collapsed = folded
        let branches = forest.children.mapValues { $0.filter { allowed.contains($0) } }
        children = branches
        var shown = forest.roots.filter { allowed.contains($0) }
        var index = 0
        while index < shown.count {
            let current = shown[index]
            index += 1
            if !folded.contains(current) { shown += branches[current] ?? [] }
        }
        visible = shown
        let selected = shown.contains(initial) ? initial : forest.ancestors(initial).last(where: { shown.contains($0) }) ?? "mac"
        selection = selected
        let trace = forest.path(to: selected, in: graph)
        path = trace
        highlighted = Set(trace.compactMap { forest.via[$0] })
        place(compact: compact)
        if pinned { wires.removeAll { !$0.highlighted } }
    }

    /// Use a single row for the connection chain. Each branching device owns
    /// a disjoint strip below it. Its right-hand column carries the cable down
    /// to later rows, leaving the icons and captions clear of the wiring.
    private mutating func place(compact: Bool) {
        let column = Self.column, row = compact ? 132 : Self.row
        let inset: CGFloat = compact ? 10 : 22
        let open = children.filter { !collapsed.contains($0.key) }
        let visibleSet = Set(visible)
        let detached = tree.roots.filter { $0 != "mac" && visibleSet.contains($0) && graph.incident[$0] == nil }
        let isolated = Set(detached)
        var origin: CGFloat = 0
        var widths = [String: Int]()
        var bus = [String: CGFloat]()
        var rail = [String: CGFloat]()
        let attachment = Set(tree.ancestors(graph.attachment))
        func rank(_ id: String) -> Int {
            switch graph.nodes[id]?.role {
            case .drive, .storage: return 0
            case .serial, .printer: return 1
            case .ap: return 2
            case .pi: return 4
            default: return 3
            }
        }
        for id in visible.reversed() {
            let branches = open[id] ?? []
            if branches.allSatisfy({ open[$0]?.isEmpty ?? true }) {
                widths[id] = max(1, min(branches.count, max(4, Int(ceil(sqrt(Double(branches.count)))))))
            } else {
                widths[id] = branches.reduce(0) { $0 + (widths[$1] ?? 1) }
            }
        }
        for root in tree.roots where visibleSet.contains(root) && !isolated.contains(root) {
            var spine = [root]
            while spine.count < 7, let last = spine.last, let branch = open[last] {
                let direct = branch.filter { child in
                    guard let index = tree.via[child] else { return false }
                    let source = graph.edges[index].evidence
                    return source != .logical && source != .inferred
                }
                let continuation = direct.first { attachment.contains($0) }
                    ?? direct.first { graph.nodes[$0]?.role.isSwitch == true }
                    ?? direct.first { graph.nodes[$0]?.role == .router }
                    ?? (direct.count == 1 ? direct.first : nil)
                guard let next = continuation else { break }
                spine.append(next)
            }
            let onSpine = Set(spine)
            // In a mixed dock and switch tree, pack the short USB branches
            // beside the network endpoints. A bank of like devices can occupy
            // a second shelf with its own riser through an empty column gap.
            let groups = spine.map { id in (open[id] ?? []).filter { !onSpine.contains($0) } }
            let peers = groups.flatMap { $0 }
            let accessory = peers.contains { graph.nodes[$0]?.recordID != nil }
            if accessory && peers.allSatisfy({ open[$0]?.isEmpty ?? true }) {
                let columns = spine.count
                let bank = groups.enumerated().max { $0.element.count < $1.element.count }
                let bankIndex = bank?.offset ?? 0
                let bankNodes = bank?.element ?? []
                let repeated = Dictionary(grouping: bankNodes) { graph.nodes[$0]?.role }
                let cohort = bankNodes.compactMap { repeated[graph.nodes[$0]?.role] }.max { $0.count < $1.count } ?? []
                let lower = peers.count > columns && cohort.count >= 3 ? cohort : []
                var remaining = peers.count - lower.count
                if remaining <= columns && lower.count <= columns {
                    func center(_ index: Int) -> CGFloat { origin + (CGFloat(index) + 0.5) * column }
                    var cursor = 0
                    for (i, parent) in spine.enumerated() {
                        positions[parent] = CGPoint(x: center(i), y: 0)
                        let shelf = groups[i].filter { !lower.contains($0) }.sorted { rank($0) < rank($1) }
                        guard !shelf.isEmpty else { continue }
                        let start = max(cursor, min(columns - remaining, i - shelf.count / 2))
                        let split = i > bankIndex && start > i
                        let busY = split ? row * 0.445 : row * 0.555
                        for (index, child) in shelf.enumerated() {
                            positions[child] = CGPoint(x: center(start + index), y: row)
                            bus[child] = busY
                        }
                        cursor = start + shelf.count
                        remaining -= shelf.count
                    }
                    let start = max(0, min(columns - lower.count, bankIndex - lower.count / 2))
                    for (i, child) in lower.enumerated() {
                        positions[child] = CGPoint(x: center(start + i), y: row * 2)
                        rail[child] = center(bankIndex) + (bankIndex > 0 ? -column/2 : column/2)
                        bus[child] = row * 0.555
                    }
                    origin += CGFloat(columns) * column + column / 3
                    continue
                }
            }
            var x = -1
            var occupied = 0
            var queue = [(String, [String], Int, Int, Int)]()
            for id in spine {
                let branch = (open[id] ?? []).filter { !onSpine.contains($0) }
                let span = branch.reduce(0) { $0 + (widths[$1] ?? 1) }
                let leaves = branch.allSatisfy { open[$0]?.isEmpty ?? true }
                let minimum = max(3, Int(ceil(sqrt(Double(span)))))
                let width = leaves ? min(span, max(x + 2 - occupied, minimum)) : span
                x = max(x + 1, occupied + width - 1)
                positions[id] = CGPoint(x: origin + (CGFloat(x) + 0.5) * column, y: 0)
                if width > 0 {
                    queue.append((id, branch, x, 0, width))
                    occupied = x + 1
                }
            }
            var index = 0
            while index < queue.count {
                let (_, branch, right, depth, width) = queue[index]
                index += 1
                // Keep a repeated equipment class on one shelf, ordered by
                // the supplied link order. Leave virtual guests under their host.
                let ordered = branch.enumerated().sorted { a, b in
                    return (rank(a.element), a.offset) < (rank(b.element), b.offset)
                }.map(\.element)
                let left = right - width + 1
                var cursor = left
                var shelf = depth + 1
                for (i, child) in ordered.enumerated() {
                    let w = widths[child] ?? 1
                    if cursor == right && i + 1 < ordered.count {
                        shelf += 1
                        cursor = left
                    }
                    cursor += w
                    let center = origin + (CGFloat(cursor) - 0.5) * column
                    positions[child] = CGPoint(x: center, y: CGFloat(shelf) * row)
                    if let branches = open[child], !branches.isEmpty {
                        queue.append((child, branches, cursor - 1, shelf, w))
                    }
                }
            }
            origin += CGFloat(x + 1) * column + column / 3
        }
        // Inventories can contain many unlinked stations. A separate grid
        // keeps those browsable without manufacturing physical connections.
        var contentWidth = max(0, origin - column / 3)
        if !detached.isEmpty {
            let columns = min(detached.count, Int(ceil(sqrt(Double(detached.count) * 1.4))))
            let gridWidth = CGFloat(columns) * column
            if contentWidth < gridWidth {
                let dx = (gridWidth - contentWidth) / 2
                for id in Array(positions.keys) {
                    positions[id]?.x += dx
                    rail[id]? += dx
                }
                contentWidth = gridWidth
            }
            let base = positions.values.map(\.y).max().map { $0 + row + 16 } ?? 0
            for (index, id) in detached.enumerated() {
                let x = (contentWidth - gridWidth) / 2 + (CGFloat(index % columns) + 0.5) * column
                positions[id] = CGPoint(x: x, y: base + CGFloat(index / columns) * row)
            }
        }
        guard let maxY = positions.values.map(\.y).max() else { return }
        for id in visible {
            positions[id]?.x += 10
            rail[id]? += 10
            bus[id]? += Self.card.height / 2 + inset
            positions[id]?.y += Self.card.height / 2 + inset
        }
        size = CGSize(width: contentWidth + 20, height: maxY + Self.card.height + 2 * inset)
        let principal = Set(tree.via.values)
        for edge in graph.edges {
            guard let first = positions[edge.a], let second = positions[edge.b] else { continue }
            let extra = !principal.contains(edge.id)
            var a = first, b = second
            if first.y == second.y {
                let direction: CGFloat = first.x < second.x ? 1 : -1
                a.x += direction * 30
                b.x -= direction * 30
                a.y -= 19
                b.y -= 19
            } else {
                if first.y > second.y { swap(&a, &b) }
                a.y += 52
                b.y -= 46
            }
            let child = first.y > second.y ? edge.a : edge.b
            wires.append(Wire(id: edge.id, start: a, end: b, secondary: extra,
                              highlighted: highlighted.contains(edge.id), row: row,
                              rail: rail[child], bus: bus[child]))
        }
        wires.sort { !$0.highlighted && $1.highlighted }
    }

    var pathLabel: String {
        if path.isEmpty { return "No reported path" }
        let links = highlighted.map { graph.edges[$0] }
        if links.contains(where: \.stale) { return "Historical path" }
        if path.contains(where: { graph.nodes[$0]?.offline == true }) { return "Path · Offline device" }
        if links.contains(where: \.offline) { return "Path · Offline port" }
        if links.allSatisfy({ $0.evidence == .observed }) { return "Local observation" }
        if links.contains(where: { $0.evidence == .manual }) { return "Manual path" }
        if links.contains(where: { $0.evidence == .logical }) { return "Logical path" }
        return "Reported path"
    }

    func caption(_ node: AtlasGraph.Node) -> String {
        if node.stale { return "Historical" }
        if node.offline { return node.status ?? "Offline" }
        if let value = node.caption, !value.isEmpty { return value }
        guard let index = tree.via[node.id] else { return node.role.name }
        let edge = graph.edges[index]
        let parent = edge.peer(node.id)
        if edge.evidence == .inferred { return "Inferred" }
        if edge.evidence == .logical { return "Logical" }
        let port = graph.nodes[parent]?.role.isSwitch == true ? edge.port(parent) : edge.port(node.id)
        let label = port.allSatisfy { $0.isNumber } ? "Port " + port : port
        let parts = [port.isEmpty ? nil : label, edge.speed].compactMap { $0 }
        return parts.isEmpty ? edge.evidence.label : parts.joined(separator: " · ")
    }
}
