import CoreGraphics
import CoreText
import Foundation

private extension IncidentReport.Evidence {
    var summary: String {
        var parts = [classes.map(\.rawValue).joined(separator: ", ")]
        if keyboard { parts.append("keyboard capability") }
        if removableMedia { parts.append("removable media") }
        parts.append("link \(negotiatedLink)")
        parts.append("via \(upstream)")
        return parts.joined(separator: "  ·  ")
    }
}

extension IncidentReport {
    func pdf() throws -> Data {
        let document = try ReportPages()
        document.heading("Observation window")
        document.paragraph(source)
        document.paragraph("\(fromUTC)  to  \(untilUTCExclusive)  (end excluded)")
        document.heading("Topology and last approval")
        if topology.isEmpty { document.paragraph("No retained devices for this interval.") }
        for item in topology {
            document.ensureSpace(84)
            document.title("\(item.device)    /    \(item.status)")
            if let approved = item.approved, let date = item.approvedUTC {
                document.paragraph("Approved \(date)  ·  \(item.matchAtApproval ?? "Unknown match")")
                document.paragraph(approved.summary)
            } else {
                document.paragraph("No approved baseline")
            }
            if let observed = item.observed, let date = item.observedUTC {
                document.paragraph("Observed \(date)  ·  \(observed.summary)")
            } else {
                document.paragraph("No retained observation")
            }
        }
        document.heading("Notes")
        document.paragraph(notes)
        document.heading("Limitations and redactions")
        for limitation in limitations { document.paragraph(limitation) }
        document.heading("Evidence log")
        if observations.isEmpty { document.paragraph("No events within the selected interval.") }
        for item in observations {
            document.ensureSpace(50)
            document.title("\(item.utc)    \(item.device ?? "Monitor")    \(item.event.rawValue.replacingOccurrences(of: "_", with: " "))")
            if let evidence = item.evidence { document.paragraph(evidence.summary) }
        }
        return try document.finish()
    }
}

// Core Text keeps report generation independent of windows, the pasteboard and printers.
private final class ReportPages {
    private let bytes = NSMutableData()
    private let context: CGContext
    private var y: CGFloat = 0
    private var page = 0
    private let blue = CGColor(red: 0.07, green: 0.33, blue: 0.62, alpha: 1)
    private let ink = CGColor(gray: 0.16, alpha: 1)

    init() throws {
        var bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let consumer = CGDataConsumer(data: bytes),
              let pdf = CGContext(consumer: consumer, mediaBox: &bounds, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        context = pdf
        nextPage()
    }

    private func nextPage() {
        if page > 0 { context.endPDFPage() }
        page += 1
        context.beginPDFPage(nil)
        y = 742
        write("PortPilot     /     Incident report", size: 17, bold: true, color: ink)
        context.setFillColor(blue)
        context.fill(CGRect(x: 42, y: 706, width: 528, height: 1.5))
        y = 30
        let line = NSAttributedString(string: "PortPilot    ·    Redacted device metadata    /    \(page)",
                                      attributes: style(9, bold: false, color: blue))
        context.textPosition = CGPoint(x: 42, y: y)
        CTLineDraw(CTLineCreateWithAttributedString(line), context)
        y = 693
    }

    func ensureSpace(_ height: CGFloat) {
        if y - height < 48 { nextPage() }
    }

    private func style(_ size: CGFloat, bold: Bool, color: CGColor) -> [NSAttributedString.Key: Any] {
        let name = bold ? "Helvetica-Bold" : "Helvetica"
        return [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(name as CFString, size, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
    }

    private func write(_ text: String, size: CGFloat, bold: Bool, color: CGColor) {
        let content = NSAttributedString(string: text, attributes: style(size, bold: bold, color: color))
        let typesetter = CTTypesetterCreateWithAttributedString(content)
        var offset = 0
        while offset < content.length {
            let count = CTTypesetterSuggestLineBreak(typesetter, offset, 528)
            guard count > 0 else { break }
            ensureSpace(size + 5)
            let line = CTTypesetterCreateLine(typesetter, CFRange(location: offset, length: count))
            context.textPosition = CGPoint(x: 42, y: y - size)
            CTLineDraw(line, context)
            y -= size + 4
            offset += count
        }
        y -= 2
    }

    func heading(_ text: String) {
        ensureSpace(64)
        y -= 9
        write(text, size: 13, bold: true, color: blue)
    }

    func title(_ text: String) {
        y -= 5
        write(text, size: 10.5, bold: true, color: ink)
    }

    func paragraph(_ text: String) {
        write(text, size: 10, bold: false, color: ink)
    }

    func finish() throws -> Data {
        context.endPDFPage()
        context.closePDF()

        // Quartz adds the exact OS build in /Producer, even with no metadata
        // requested. Clear the Info dictionary in our own Quartz output in place
        // to preserve PDF cross-reference offsets. Fail closed on format changes.
        var data = bytes as Data
        guard let key = data.range(of: Data("/Producer ".utf8), options: .backwards),
              let start = data.range(of: Data("<<".utf8), options: .backwards, in: 0..<key.lowerBound),
              let end = data.range(of: Data(">>".utf8), in: key.upperBound..<data.count),
              end.lowerBound - start.upperBound < 1024 else {
            throw CocoaError(.fileWriteUnknown)
        }
        let metadata = start.upperBound..<end.lowerBound
        data.replaceSubrange(metadata, with: repeatElement(UInt8(0x20), count: metadata.count))
        guard let provider = CGDataProvider(data: data as CFData),
              let result = CGPDFDocument(provider), result.numberOfPages == page,
              let info = result.info, CGPDFDictionaryGetCount(info) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
        return data
    }
}
