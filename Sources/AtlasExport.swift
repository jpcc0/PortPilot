import SwiftUI
import UniformTypeIdentifiers

extension AtlasLayout {
    /// A new allow-listed document, never a screen capture. In the default
    /// mode no input strings, IDs or fields are inserted into the file.
    func svg(redacted: Bool = true) -> Data {
        let width = max(540, Int(size.width + 48))
        let height = Int(size.height + 120)
        let mode = graph.logical ? "Logical" : "Physical"
        let note = redacted ? "Redacted" : "Includes device labels"
        var output = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(width) \(height)" width="\(width)" height="\(height)" font-family="Helvetica,Arial,sans-serif">
        <title>PortPilot · \(mode) topology</title>
        <rect width="100%" height="100%" fill="#FBFDFF"/>
        <text x="24" y="32" font-size="18" font-weight="bold" fill="#243E5D">PortPilot · \(mode) topology</text>
        <text x="24" y="51" font-size="12" fill="#566D85">\(graph.sample ? "Simulated · " : "")\(note) · \(visible.count) devices · \(wires.count) links</text>
        <g transform="translate(\((CGFloat(width) - size.width) / 2) 65)" stroke-linejoin="round" stroke-linecap="round">
        """
        for wire in wires {
            let link = graph.edges[wire.id]
            let ink: AtlasInk = link.stale || link.evidence == .inferred ? .orange : (wire.highlighted ? .blue : .guide)
            let dash = link.evidence.dash.map { String(Int($0)) }.joined(separator: ",")
            output += "<path d=\"\(wire.route.svgCommands)\" fill=\"none\" stroke=\"#\(ink.hex(dark: false))\" stroke-width=\"\(wire.highlighted ? 3 : 1.8)\""
            if !dash.isEmpty { output += " stroke-dasharray=\"\(dash)\"" }
            output += "><title>\(link.evidence.label)\(link.stale ? " · Historical" : "")</title></path>\n"
        }
        for (i, id) in visible.enumerated() {
            guard let node = graph.nodes[id], let point = positions[id] else { continue }
            let title = redacted ? node.role.name + " " + String(i + 1) : node.name
            let source = tree.via[id].map { graph.edges[$0].evidence.label } ?? (id == "mac" ? "Local" : "Isolated")
            let detail = node.stale ? "Historical" : (redacted ? source : caption(node))
            output += "<g transform=\"translate(\(point.x) \(point.y))\"><title>\(title.xmlEscaped)</title>"
            if selection == id {
                output += "<rect x=\"-63\" y=\"-45\" width=\"126\" height=\"90\" rx=\"12\" fill=\"#EAF4FF\" stroke=\"#1574E6\" stroke-width=\"1.7\"/>"
            }
            output += "<g transform=\"translate(-30 -39)\">"
            for mark in AtlasDrawing(node.role).marks {
                let fill = mark.fill.map { "#" + $0.hex(dark: false) } ?? "none"
                let stroke = mark.outline.map { "#" + $0.hex(dark: false) } ?? "none"
                output += "<path d=\"\(mark.path.svgCommands)\" fill=\"\(fill)\" stroke=\"\(stroke)\" stroke-width=\"\(mark.width)\"/>"
            }
            output += "</g><text text-anchor=\"middle\" y=\"23\" font-size=\"13\" font-weight=\"bold\" fill=\"#243E5D\">\(title.atlasLabel)</text>"
            output += "<text text-anchor=\"middle\" y=\"38\" font-size=\"11\" fill=\"#566D85\">\(detail.atlasLabel)</text></g>\n"
        }
        output += "</g><text x=\"24\" y=\"\(height - 23)\" font-size=\"12\" fill=\"#566D85\">\(pathLabel) · Snapshot only · Inferred links excluded from paths</text></svg>"
        return Data(output.utf8)
    }

    @MainActor
    func save() throws {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.svg]
        panel.nameFieldStringValue = "PortPilot-Topology.svg"
        panel.title = "Export visible topology"
        panel.message = "The SVG shows the visible branches and selected path. Even a redacted diagram reveals the device roles and network structure."
        let include = NSButton(checkboxWithTitle: "Include device names, port labels and link details", target: nil, action: nil)
        include.state = .off
        include.sizeToFit()
        panel.accessoryView = include
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try svg(redacted: include.state != .on).write(to: url, options: .atomic)
    }
}

private extension String {
    var atlasLabel: String {
        let short = count > 16 ? String(prefix(15)) + "…" : self
        return short.xmlEscaped
    }
    var xmlEscaped: String {
        replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

private extension Path {
    var svgCommands: String {
        var output = ""
        cgPath.applyWithBlock { element in
            let points = element.pointee.points
            func pair(_ i: Int) -> String { " \(points[i].x) \(points[i].y)" }
            switch element.pointee.type {
            case .moveToPoint: output += "M" + pair(0)
            case .addLineToPoint: output += "L" + pair(0)
            case .addQuadCurveToPoint: output += "Q" + pair(0) + pair(1)
            case .addCurveToPoint: output += "C" + pair(0) + pair(1) + pair(2)
            case .closeSubpath: output += "Z"
            @unknown default: break
            }
        }
        return output
    }
}
