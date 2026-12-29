import SwiftUI

struct Detail: View {
    @ObservedObject var app: Pilot
    let record: Record
    let right: Bool
    var children: [Record] { app.journal.live.filter { $0.parent == record.id } }
    var actionable: Bool { app.changes.contains { $0.actionable } }
    var approved: Bool { app.journal.approved(record.id) }
    var state: String {
        if !record.connected { return "Disconnected" }
        if actionable || record.review { return "Needs review" }
        if !app.changes.isEmpty && approved { return "Changed since approval" }
        if approved { return "Approved locally" }
        return "First seen · No baseline"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: record.device.symbol).font(.system(size: 30, weight: .regular)).foregroundColor(.blue)
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.name).font(.title2.weight(.semibold)).lineLimit(1).truncationMode(.middle).help(record.name)
                    HStack(spacing: 6) {
                        Label(state, systemImage: actionable ? "exclamationmark.circle.fill" : approved ? "bookmark.fill" : "circle")
                            .foregroundColor(actionable ? amber : .secondary)
                        Text("·")
                        Text(record.device.transport + (record.device.kinds.contains(.hub) ? " hub" : " accessory")).foregroundColor(.secondary)
                    }.font(.callout)
                }
                Spacer(minLength: 0)
                Menu {
                    Button("Edit alias…") { app.present(.alias) }
                    Button("Show history") { app.pane = .history }
                    Button("Map port…") { app.beginCheck() }.disabled(!record.connected)
                    Button((record.mutedUntil ?? .distantPast) > app.time ? "Unmute" : "Mute for one hour") { app.mute() }
                    Button("Revoke approval…") { app.present(.revoke) }.disabled(app.journal.baseline(record.id) == nil)
                    Divider()
                    Button("Forget accessory…", role: .destructive) { app.present(.forget) }
                } label: { Image(systemName: "ellipsis.circle").font(.title2) }
                .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Accessory actions")
            }.padding(.bottom, 16)
            Picker("Detail", selection: $app.pane) {
                ForEach(Pane.allCases, id: \.self) { pane in Text(pane.rawValue).tag(pane) }
            }.pickerStyle(.segmented).labelsHidden().padding(.bottom, 15)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch app.pane {
                    case .overview: overview
                    case .changes: changes
                    case .check: PortCheck(app: app, record: record)
                    case .history: HistoryView(app: app, record: record)
                    }
                    if !right {
                        Divider()
                        DisclosureGroup("Evidence & identifiers") {
                            EvidenceContents(app: app, record: record).padding(.top, 10)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 20)
            }.id(app.pane)
            if app.pane == .changes && record.connected {
                Divider()
                HStack {
                    Button("Keep under review") { app.reviewLater() }
                    Spacer()
                    Button("Approve this version…") { app.present(.approve) }.buttonStyle(.borderedProminent)
                }.disabled(app.problem != nil).padding(.vertical, 13)
            }
        }.padding(.horizontal, 22).padding(.top, 21)
    }

    @ViewBuilder var overview: some View {
        if app.problem != nil {
            Text("Stale observation. Retry the scan to review this connection.").foregroundColor(amber)
        } else if !record.connected {
            Label("Showing the last observation. Reconnect to update.", systemImage: "clock").foregroundColor(.secondary)
        } else if app.revision == nil {
            VStack(alignment: .leading, spacing: 9) {
                Text("Recognize this connection?").font(.headline)
                Text("Check the functions below, then save a reference for next time. Approval is a local preference.").foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Save baseline…") { app.present(.approve) }.buttonStyle(.borderedProminent)
                    if actionable { Button("See changes") { app.pane = .changes } }
                }
            }
        } else if let first = app.changes.first {
            HStack(spacing: 11) {
                Image(systemName: actionable ? "exclamationmark.circle.fill" : "info.circle").foregroundColor(actionable ? amber : .blue).font(.title2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(first.title).fontWeight(.semibold)
                    if app.changes.contains(where: { $0.category == .performance }) && first.category != .performance {
                        Text("A link speed also changed.").foregroundColor(.secondary)
                    } else { Text("Compared with the saved version").foregroundColor(.secondary) }
                }
                Spacer()
                ReviewButton(app: app).fixedSize()
            }.padding(12).background((actionable ? amber : .blue).opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
        } else if let baseline = app.revision {
            Label("Matches the saved “\(baseline.name)” arrangement.", systemImage: "checkmark.circle").foregroundColor(.secondary).lineLimit(2)
        }
        if record.connected && !children.isEmpty {
            Diagram(root: record, children: Array(children.prefix(4))) { app.select($0) }
            HStack {
                Text("Connected accessories").font(.headline)
                Spacer()
                Text("Reported link").foregroundColor(.secondary).font(.callout)
            }
            VStack(spacing: 0) {
                ForEach(children) { child in
                    Divider()
                    Button { app.select(child) } label: {
                        HStack(spacing: 11) {
                            Image(systemName: child.device.symbol).font(.title3).foregroundColor(.secondary).frame(width: 21)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(child.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                Text(child.device.functions + " · " + (app.journal.labels[child.device.path] ?? child.device.path)).font(.callout).foregroundColor(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Text(child.device.link ?? "Unavailable").monospacedDigit()
                            Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                        }.frame(height: 53).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        } else {
            Text("Exposed functions").font(.headline)
            Text(record.device.functions).font(.title3)
            ForEach(record.device.interfaces, id: \.self) { Text($0).monospaced().foregroundColor(.secondary) }
            Metadata(app: app, record: record)
            if let parent = app.journal.record(record.parent) {
                Button("Connected through " + parent.name) { app.select(parent) }.buttonStyle(.link)
            }
        }
        if record.device.keyboard && record.connected {
            Label("Keyboard capability reported", systemImage: "keyboard").foregroundColor(actionable ? amber : .secondary)
        }
    }

    @ViewBuilder var changes: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(app.chosen == nil ? "Last approved connection" : "Saved revision").font(.headline)
                Text(app.revision.map { $0.name + " · " + app.stamp($0.date) } ?? "No approved match").font(.callout).foregroundColor(.secondary).lineLimit(2)
            }
            Spacer()
            if app.chosen != nil { Button("Use latest") { app.chosen = nil } }
        }
        if app.changes.isEmpty {
            Label("No differences observed", systemImage: "checkmark.circle").foregroundColor(.secondary)
        }
        ForEach(app.changes) { change in
            if change.category == .path {
                DisclosureGroup {
                    FindingRow(app: app, change: change)
                } label: {
                    Text("Path changed · " + change.before + " → " + change.after).lineLimit(1).truncationMode(.middle)
                }
            } else {
                FindingRow(app: app, change: change)
            }
        }
        Text("Approval records the current branch. A familiar identifier cannot prove authenticity.").font(.callout).foregroundColor(.secondary)
    }
}

struct FindingRow: View {
    @ObservedObject var app: Pilot
    let change: Finding
    var record: Record? { app.journal.record(change.recordID) }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack {
                Label(change.title, systemImage: change.actionable ? "exclamationmark.circle" : "arrow.left.arrow.right").font(.headline)
                    .foregroundColor(change.actionable ? amber : .primary)
                Spacer()
                Text(change.category.rawValue).foregroundColor(.secondary).font(.callout)
            }
            HStack {
                if let record = record {
                    Button { app.select(record) } label: { Text(record.name).lineLimit(1).truncationMode(.middle) }.buttonStyle(.link)
                    Text("· " + record.confidence.rawValue).foregroundColor(.secondary).font(.callout).fixedSize()
                }
            }
            Difference(old: change.before, new: change.after)
            Text(change.why + " " + change.next).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
        }
    }
}

struct Difference: View {
    let old: String
    let new: String
    var body: some View {
        HStack(spacing: 12) {
            value("Before", old)
            Image(systemName: "arrow.right").foregroundColor(.secondary)
            value("Now", new)
        }.padding(.horizontal, 12).padding(.vertical, 9).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
    }
    func value(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value.isEmpty ? "Unavailable" : value).fontWeight(.medium).textSelection(.enabled)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Diagram: View {
    let root: Record
    let children: [Record]
    let select: (Record) -> Void
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let spacing = width / CGFloat(children.count)
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let mid = size.width/2
                    var line = Path()
                    line.move(to: CGPoint(x: mid, y: 0))
                    line.addLine(to: CGPoint(x: mid, y: 24))
                    for index in children.indices {
                        let target = spacing * (CGFloat(index) + 0.5)
                        let source = mid + (CGFloat(index) - CGFloat(children.count - 1)/2) * 32
                        line.move(to: CGPoint(x: source, y: 52))
                        line.addCurve(to: CGPoint(x: target, y: 102), control1: CGPoint(x: source, y: 84), control2: CGPoint(x: target, y: 68))
                    }
                    context.stroke(line, with: .color(.blue.opacity(0.65)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    let box = CGRect(x: mid-82, y: 18, width: 164, height: 38)
                    context.fill(Path(roundedRect: box.offsetBy(dx: 0, dy: 4), cornerRadius: 10), with: .color(.blue.opacity(0.45)))
                    context.fill(Path(roundedRect: box, cornerRadius: 10), with: .color(.blue))
                    for index in children.indices {
                        let x = mid + (CGFloat(index) - CGFloat(children.count-1)/2) * 32
                        let port = Path(roundedRect: CGRect(x: x-9, y: 34, width: 18, height: 7), cornerRadius: 4)
                        context.stroke(port, with: .color(.white), lineWidth: 1.8)
                    }
                }
                ForEach(Array(children.enumerated()), id: \.element.id) { i, r in
                    Button { select(r) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: r.device.symbol).font(.system(size: 23)).foregroundColor(.blue)
                                .frame(width: 44, height: 36).background(panel, in: RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.blue.opacity(0.38)))
                            Text(r.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                        }.frame(width: spacing - 6)
                    }.buttonStyle(.plain).position(x: spacing * (CGFloat(i)+0.5), y: 128)
                }
            }
        }.frame(height: 169).background(.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain).accessibilityLabel("Downstream connections of " + root.name)
    }
}

/// The capture driver presses the same AppKit button as a person reviewing a change.
struct ReviewButton: NSViewRepresentable {
    let app: Pilot
    final class Handler: NSObject {
        let app: Pilot
        init(_ app: Pilot) { self.app = app }
        @objc func openChanges() { app.pane = .changes }
    }
    func makeCoordinator() -> Handler { Handler(app) }
    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: "See changes", target: context.coordinator, action: #selector(Handler.openChanges))
        button.bezelStyle = .rounded
        button.bezelColor = .systemBlue
        button.setAccessibilityLabel("See changes")
        app.seeChangesButton = button
        return button
    }
    func updateNSView(_ button: NSButton, context: Context) {}
}
