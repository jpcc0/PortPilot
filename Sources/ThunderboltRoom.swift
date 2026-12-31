import SwiftUI

struct ThunderboltRoom: View {
    // A non-string scroll target keeps the summary out of port selection.
    private enum Anchor { case summary }
    @ObservedObject var app: Pilot
    @ObservedObject var session: ThunderboltSession
    @State private var editing: ThunderboltPort?
    @State private var selection: String?
    @FocusState private var listFocused: Bool
    @AccessibilityFocusState private var readingSummary: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            ScrollViewReader { proxy in
                List(selection: $selection) {
                    VStack(alignment: .leading, spacing: 18) {
                        summary
                            .accessibilityElement(children: .combine)
                            .accessibilityFocused($readingSummary)
                        if let report = session.report, !report.ports.isEmpty { portHeading }
                    }
                    .padding(.top, 10).padding(.bottom, 4)
                    .listRowSeparator(.hidden)
                    .id(Anchor.summary)
                    if let report = session.report {
                        let best = session.step == .overview ? Set(report.picks.map(\.id)) : []
                        ForEach(report.ports) { port in
                            row(port, best: best.contains(port.id)).tag(port.id)
                                .listRowSeparator(.hidden)
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        if let hint = session.hint {
                            Label(hint, systemImage: "macwindow")
                        }
                        if let warning = app.warning {
                            Label(warning, systemImage: "exclamationmark.triangle").foregroundColor(amber)
                        }
                        Text("Idle means no Thunderbolt link. Check for a USB or charging cable. Limits and link rates don’t measure file transfer speed.")
                            .font(.callout).foregroundColor(contrast == .increased ? .primary : .secondary)
                    }.padding(.top, 6).listRowSeparator(.hidden)
                    notes.listRowSeparator(.hidden)
                }
                .listStyle(.inset)
                .focused($listFocused)
                .accessibilityLabel("Thunderbolt ports")
                .textSelection(.enabled)
                .scrollContentBackground(.hidden)
                .frame(maxWidth: 860).frame(maxWidth: .infinity)
                .background(panel)
                .onChange(of: session.checked) { _ in
                    editing = nil
                    selection = nil
                    proxy.scrollTo(Anchor.summary, anchor: .top)
                }
                .onChange(of: session.busy) { if !$0 { readingSummary = true } }
                .onChange(of: session.step) { _ in if !session.busy { readingSummary = true } }
            }
            if app.demo { Divider(); simulation }
        }
        .ignoresSafeArea(edges: .top)
        .sheet(item: $editing) { port in
            ThunderboltLabelEditor(app: app, session: session, port: port, draft: app.journal.labels[port.id] ?? "")
        }
        .onAppear { if app.showingWindow { session.refresh(demo: app.demo) } }
        .onChange(of: app.showingWindow) { visible in
            if visible { session.refresh(demo: app.demo) }
            else { editing = nil; session.reset() }
        }
        .onChange(of: app.demo) { demo in
            editing = nil
            session.reset()
            if app.room == .thunderbolt && app.showingWindow { session.refresh(demo: demo) }
        }
        .onDisappear { editing = nil; session.reset() }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Label("Thunderbolt", systemImage: Workspace.thunderbolt.symbol).font(.headline)
            Spacer()
            HStack(spacing: 10) {
                if session.step != .overview || session.busy {
                    Button("Cancel") { session.endIdentification() }.keyboardShortcut(.cancelAction)
                }
                if !session.busy {
                    switch session.step {
                    case .overview where session.report != nil:
                        checkAgain
                        Button("Find a port") { session.refresh(demo: app.demo, identify: true) }
                            .buttonStyle(.borderedProminent)
                            .keyboardShortcut("f")
                            .help("Match a physical socket to a new Thunderbolt connection (⌘F)")
                    case .overview, .connect:
                        checkAgain.buttonStyle(.borderedProminent)
                    case .confirm(let port):
                        Button("Name this port…") { editing = port }
                            .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    case .restart:
                        Button("Retry") { session.refresh(demo: app.demo, identify: true) }
                            .buttonStyle(.borderedProminent).keyboardShortcut("r")
                            .help("Start Find a port again with an empty socket")
                    case .starting: EmptyView()
                    }
                }
            }.padding(.horizontal, 7).frame(height: 34).portPilotToolbar()
        }
        .padding(.horizontal, 18).frame(height: 52).background(surface)
    }

    private var checkAgain: some View {
        Button { session.refresh(demo: app.demo) } label: {
            Label("Check again", systemImage: "arrow.clockwise")
        }.keyboardShortcut("r")
    }

    private var simulation: some View {
        HStack {
            Label("Simulated Mac", systemImage: "play.rectangle.fill").font(.headline)
            Spacer()
            Button("Show a tie") { session.sampleTie(true) }.disabled(session.step != .overview)
            Button("Reset sample") { session.sampleTie(false) }
            Button("Use this Mac") {
                app.live()
                if !app.demo { app.go(.thunderbolt) }
            }
        }
        .padding(.horizontal, 18).frame(height: 46).background(surface)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            if session.step != .overview {
                HStack(spacing: 8) {
                    if session.busy && !reduceMotion { ProgressView().controlSize(.small) }
                    Text(progress).font(.headline).foregroundColor(.secondary)
                }
                identification
                Label("Eject mounted drives in Finder before moving a cable.", systemImage: "eject")
                    .font(.callout)
            } else if session.busy {
                HStack {
                    if !reduceMotion { ProgressView().controlSize(.small) }
                    Text("Checking Thunderbolt ports…").font(.headline)
                }
            } else if let report = session.report {
                let answer = report.recommendation(labels: app.journal.labels)
                Text(answer.title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(answer.detail).font(.title3)
            } else {
                Text("No current reading").font(.title2.bold())
                Text(session.error ?? "Choose Check again to read the Mac’s Thunderbolt ports.")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var progress: String {
        switch session.step {
        case .starting: return "Find a port · Step 1 of 3"
        case .connect: return "Find a port · Step 2 of 3"
        case .confirm: return "Find a port · Step 3 of 3"
        case .restart, .overview: return "Find a port"
        }
    }

    @ViewBuilder private var identification: some View {
        switch session.step {
        case .starting:
            Text("Checking for a stable reading…").font(.title2.bold())
            Text("Leave one Mac socket empty. Keep other connections unchanged for both readings.")
        case .connect(_, let delayed):
            if session.busy {
                Text("Checking for one new connection…").font(.title2.bold())
            } else if delayed {
                Text("No new Thunderbolt link yet").font(.title2.bold())
                Text("Check the device and Thunderbolt cable. A USB-only device won’t work. Wait a moment, then check again.")
            } else {
                Text("Connect one Thunderbolt device").font(.title2.bold())
                Text(app.demo ? "Choose Check again to simulate plugging a Thunderbolt SSD directly into one empty Mac socket."
                     : "Use a Thunderbolt cable and an empty socket directly on your Mac. USB-only devices won’t work. Leave other connections alone, then choose Check again.")
            }
        case .confirm(let port):
            Text("New connection on \(port.address)").font(.title2.bold())
            Text("Was this the only device you connected? Choose Name this port to confirm the socket’s location, or cancel if unsure.")
        case .restart(let reason):
            Text("No socket identified").font(.title2.bold())
            Text(reason)
        case .overview: EmptyView()
        }
    }

    private var portHeading: some View {
        HStack {
            if case .connect(_, delayed: false) = session.step {
                Text("Mac ports · Initial reading").font(.headline)
            } else { Text("Mac ports").font(.headline) }
            Spacer()
            if !app.demo, let checked = session.checked {
                Text("System Information · Checked \(app.stamp(checked))").font(.callout).foregroundColor(.secondary)
            }
        }
    }

    private func row(_ port: ThunderboltPort, best: Bool) -> some View {
        let label = app.journal.labels[port.id]
        let marker = best ? "Highest reported" : session.match == port ? "New connection" : nil
        let ceiling = port.state == .connected ? port.limit.map { "Up to \($0) Gb/s" } : nil
        let description = [label, port.address, port.status, port.accessory, port.speed, marker, ceiling]
            .compactMap { $0 }.joined(separator: ", ")
        return HStack(spacing: 12) {
            Group {
                if marker != nil { Image(systemName: "checkmark.circle.fill").foregroundColor(selection == port.id ? .primary : .blue) }
                else { Image(systemName: "bolt.circle").foregroundColor(.secondary) }
            }.font(.title2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(label ?? port.title).font(.headline)
                if label != nil { Text(port.address).font(.callout).foregroundColor(.secondary) }
                else if let bus = port.bus { Text("Bus \(bus)").font(.callout).foregroundColor(.secondary) }
                else { Text("Bus unknown").font(.callout).foregroundColor(.secondary) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(port.status)
                if let accessory = port.accessory { Text(accessory).font(.callout).foregroundColor(.secondary) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 3) {
                Text(port.speed).font(.body.weight(.semibold)).monospacedDigit()
                if let marker {
                    Text(marker).font(.callout)
                } else if let ceiling {
                    Text(ceiling).font(.callout).foregroundColor(.secondary)
                }
            }.fixedSize().frame(minWidth: 120, alignment: .trailing)
            if session.step == .overview {
                Button { editing = port } label: { Image(systemName: "pencil") }
                    .help(port.bus == nil ? "Missing bus ID" : label == nil ? "Name this port" : "Edit or remove label")
                    .disabled(!session.canEdit(port))
                    .buttonStyle(.bordered)
                    .keyboardShortcut(listFocused && selection == port.id ? KeyboardShortcut(.return, modifiers: []) : nil)
                    .accessibilityLabel("Edit label for \(port.address)")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.tint.opacity(marker != nil && selection != port.id ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 8))
        .background(selection == port.id ? Color.clear : surface, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(description))
        .accessibilityHint(session.canEdit(port) ? "Press Return to edit the name of this socket" : "")
    }

    private var notes: some View {
        DisclosureGroup("How to read these ports") {
            VStack(alignment: .leading, spacing: 6) {
                Text("“Up to” is a reported limit. A connected link is the rate negotiated with the cable and device. Only idle Mac ports with reported limits are compared.")
                Text("The USB-C shape alone doesn’t prove Thunderbolt support. A bus number can’t tell you which side a socket is on. Use Find a port to match and name a socket.")
                Text("Find a port compares two initial readings from System Information. Check again after changing connections. Ports on a dock are excluded.")
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.callout)
    }
}

private struct ThunderboltLabelEditor: View {
    @ObservedObject var app: Pilot
    @ObservedObject var session: ThunderboltSession
    let port: ThunderboltPort
    @State var draft: String
    @FocusState private var editingName: Bool
    @Environment(\.dismiss) private var dismiss

    private var value: String { clean(draft, limit: 40) }
    private var duplicate: Bool {
        session.report?.ports.contains {
            $0.id != port.id && (app.journal.labels[$0.id] ?? $0.title).localizedCaseInsensitiveCompare(value) == .orderedSame
        } == true
    }
    private var canSave: Bool { !value.isEmpty && !duplicate && session.canEdit(port) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Name \(port.address)").font(.title2.bold())
            Text(session.match == port ? "Confirm the name of the socket you just used." : "Confirm the physical socket before naming it. Use Find a port if you’re unsure.")
            TextField("For example, Rear center", text: $draft)
                .accessibilityLabel("Location of \(port.address)").focused($editingName)
                .onAppear { editingName = true }
                .onChange(of: draft) { if $0.count > 40 { draft = String($0.prefix(40)) } }
            if duplicate { Text("Choose a distinct name for this port.").foregroundColor(amber) }
            Text(app.demo ? "Sample labels are temporary." : "Saved in local history on this Mac.")
                .font(.callout).foregroundColor(.secondary)
            HStack {
                if app.journal.labels[port.id] != nil {
                    Button("Remove label") { app.nameThunderboltPort(port, ""); dismiss() }
                        .disabled(!session.canEdit(port))
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    guard canSave else { return }
                    app.nameThunderboltPort(port, value)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(!canSave)
            }
        }.padding(24).frame(width: 410)
    }
}
