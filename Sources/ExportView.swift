import SwiftUI
import UniformTypeIdentifiers
import PDFKit

private enum ExportFormat: String, CaseIterable {
    case blackbox = "Blackbox events"
    case json = "Incident JSON"
    case pdf = "Incident PDF"

    var filename: String {
        switch self {
        case .blackbox: return "portpilot.events.ndjson"
        case .json: return "portpilot-report.json"
        case .pdf: return "portpilot-report.pdf"
        }
    }

    var type: UTType {
        switch self {
        case .blackbox: return UTType(filenameExtension: "ndjson") ?? .data
        case .json: return .json
        case .pdf: return .pdf
        }
    }
}

private struct ExportRequest: Equatable {
    var scope: ExportScope
    var format: ExportFormat
    var notes: String?
}

private struct ExportPreview {
    let request: ExportRequest
    let data: Data
    let count: Int
}

// Run formatting outside the main actor, including PDF pagination.
private func buildPreview(_ request: ExportRequest, journal: Journal, demo: Bool) async throws -> ExportPreview {
    if request.format == .blackbox {
        let events = request.scope.blackbox(journal)
        return try ExportPreview(request: request, data: BlackboxEvent.data(events), count: events.count)
    }
    let report = IncidentReport(journal, scope: request.scope, demo: demo, notes: request.notes)
    let data = try request.format == .pdf ? report.pdf() : report.json()
    return ExportPreview(request: request, data: data, count: report.observations.count)
}

struct ExportView: View {
    @State private var journal: Journal
    let demo: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var format: ExportFormat
    @State private var scope: ExportScope
    @State private var note = ""
    @State private var includeNote = false
    @State private var preview: ExportPreview?
    @State private var failure: String?

    init(journal: Journal, selection: UUID?, demo: Bool, blackbox: Bool) {
        _journal = State(initialValue: journal)
        self.demo = demo
        _format = State(initialValue: blackbox ? .blackbox : .pdf)
        _scope = State(initialValue: ExportScope(journal, selection: selection))
    }

    private var request: ExportRequest {
        ExportRequest(scope: scope, format: format, notes: includeNote && format != .blackbox ? note : nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(format == .blackbox ? "Export for Blackbox" : "Export incident report").font(.title2.bold())
                Spacer()
                if demo { Label("Simulated data", systemImage: "flask").foregroundStyle(.secondary) }
            }
            Picker("File format", selection: $format) {
                ForEach(ExportFormat.allCases, id: \.self) { format in
                    Text(format.rawValue).tag(format)
                }
            }.labelsHidden().pickerStyle(.segmented)
            HStack {
                Picker("Devices", selection: $scope.selection) {
                    Text("All devices").tag(nil as UUID?)
                    ForEach(Array(journal.records.enumerated()), id: \.element.id) { offset, record in
                        Text("\(offset + 1) · \(clean(record.name, limit: 36))").tag(Optional(record.id))
                    }
                }
                Spacer(minLength: 10)
                Button("All dates") { scope = ExportScope(journal, selection: scope.selection) }
                Button("Latest reconnect") {
                    if let range = scope.latestReconnect(journal) { scope = range }
                }
                .disabled(scope.latestReconnect(journal) == nil)
                .help("Choose one device with a recorded disconnection and return.")
            }
            HStack {
                Text("From")
                UTCDateField(label: "From UTC", date: $scope.from)
                Text("Through")
                UTCDateField(label: "Through UTC", date: $scope.through)
                Text("UTC").foregroundStyle(.secondary)
            }
            if format != .blackbox {
                HStack {
                    Toggle("Include unredacted note", isOn: $includeNote)
                    TextField("Optional · Avoid personal details", text: $note)
                        .disabled(!includeNote)
                        .onChange(of: note) { value in
                            if value.unicodeScalars.count > 500 { note = clean(value, limit: 500) }
                        }
                }
            }
            HStack {
                Text("File preview").font(.headline)
                Spacer()
                if let preview, preview.request == request {
                    Text("\(preview.count) events  ·  \(ByteCountFormatter.string(fromByteCount: Int64(preview.data.count), countStyle: .file))")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            ZStack {
                if scope.from >= scope.end {
                    Text("Choose an end time on or after the start.")
                } else if let failure {
                    Text(failure).foregroundStyle(.red)
                } else if let preview, preview.request == request {
                    if preview.data.isEmpty {
                        Text("No connections, disconnections or interface changes in this range.")
                    } else if format == .pdf {
                        ReportPDFView(data: preview.data)
                    } else {
                        ExportTextView(data: preview.data)
                    }
                } else {
                    ProgressView("Preparing preview…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
            Label(format == .blackbox
                  ? "Only event IDs, UTC times, temporary aliases, event types, classes, source and version are included."
                  : "Device names, host details, paths and identifiers are withheld. Review any note before sharing.",
                  systemImage: "lock")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Text(format.filename).font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save a Copy…") { save() }.keyboardShortcut(.defaultAction)
                    .disabled(preview?.request != request || preview?.data.isEmpty != false)
            }
        }
        .padding(22)
        .frame(width: 710, height: 558)
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: request) {
            let current = request
            preview = nil
            failure = nil
            guard current.scope.from < current.scope.end else { return }
            do {
                try await Task.sleep(nanoseconds: 100_000_000)
                let result = try await buildPreview(current, journal: journal, demo: demo)
                if !Task.isCancelled { preview = result }
            } catch {
                if !Task.isCancelled { failure = "Couldn’t prepare the file. \(error.localizedDescription)" }
            }
        }
    }

    private func save() {
        guard let preview, preview.request == request, !preview.data.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format.type]
        panel.nameFieldStringValue = format.filename
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try preview.data.write(to: url, options: .atomic)
            dismiss()
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

private struct ReportPDFView: View {
    let data: Data

    var body: some View {
        if let document = PDFDocument(data: data) {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(0..<document.pageCount, id: \.self) { index in
                        if let page = document.page(at: index) {
                            let size = page.bounds(for: .mediaBox).size
                            let image = NSImage(size: size, flipped: false) { rect in
                                guard let context = NSGraphicsContext.current?.cgContext else { return false }
                                context.setFillColor(CGColor(gray: 1, alpha: 1))
                                context.fill(rect)
                                page.draw(with: .mediaBox, to: context)
                                return true
                            }
                            Image(nsImage: image)
                                .accessibilityLabel(Text(page.string ?? "Incident report page \(index + 1)"))
                        }
                    }
                }.padding(.vertical, 8)
            }.background(Color(nsColor: .underPageBackgroundColor))
        } else {
            Text("Couldn’t display the PDF. Switch to Incident JSON to review the same fields.")
        }
    }
}

private struct ExportTextView: NSViewRepresentable {
    let data: Data
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        if let text = scroll.documentView as? NSTextView {
            text.isEditable = false
            text.isSelectable = true
            text.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byCharWrapping
            paragraph.paragraphSpacing = 6
            text.defaultParagraphStyle = paragraph
            text.textContainerInset = NSSize(width: 8, height: 8)
            text.setAccessibilityLabel("Exported text preview")
        }
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        (view.documentView as? NSTextView)?.string = String(decoding: data, as: UTF8.self)
    }
}

private struct UTCDateField: NSViewRepresentable {
    let label: String
    @Binding var date: Date

    final class Coordinator: NSObject {
        var date: Binding<Date>
        init(_ date: Binding<Date>) { self.date = date }

        @objc func changed(_ sender: NSDatePicker) {
            date.wrappedValue = Date(timeIntervalSince1970: floor(sender.dateValue.timeIntervalSince1970))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator($date) }

    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay, .hourMinuteSecond]
        picker.timeZone = TimeZone(secondsFromGMT: 0)
        picker.calendar = Calendar(identifier: .gregorian)
        picker.setAccessibilityLabel(label)
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.changed(_:))
        return picker
    }

    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.date = $date
        if picker.dateValue != date { picker.dateValue = date }
    }
}
