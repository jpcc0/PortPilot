import SwiftUI

struct ThunderboltRoom: View {
    @ObservedObject var app: Pilot
    @ObservedObject var session: ThunderboltSession
    @State private var editing: ThunderboltPort?
    @State private var draft = ""

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if app.demo { simulation }
                    if session.busy {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("Checking Thunderbolt ports…")
                        }
                    } else if let error = session.error {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundColor(amber)
                    } else if let report = session.report {
                        if session.baseline != nil || session.match != nil || session.guidance != nil {
                            identification
                        }
                        recommendation(report)
                        if !report.ports.isEmpty { ports(report) }
                    }
                    if let hint = session.hint {
                        Label(hint, systemImage: "macwindow").font(.callout)
                    }
                    notes
                }
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity).padding(22)
                .textSelection(.enabled)
            }.background(panel)
        }
        .sheet(item: $editing) { port in editor(port) }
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
            Label("Thunderbolt", systemImage: "bolt.fill").font(.headline)
            Spacer()
            if session.baseline == nil {
                Button("Find a port") { session.refresh(demo: app.demo, identify: true) }
                    .help("Match a physical port to a new Thunderbolt connection")
            } else {
                Button("Cancel") { session.endIdentification() }
            }
            Button { session.refresh(demo: app.demo) } label: {
                Label("Check again", systemImage: "arrow.clockwise")
            }.buttonStyle(.borderedProminent).keyboardShortcut("r")
        }
        .disabled(session.busy)
        .padding(.horizontal, 18).frame(height: 52).background(surface)
    }

    private var simulation: some View {
        HStack {
            Label("Simulated Mac", systemImage: "play.circle").font(.headline)
            Spacer()
            Button("Show a tie") { session.sampleTie(true) }
            Button("Reset sample") { session.sampleTie(false) }
            Button("Use this Mac") {
                app.live()
                if !app.demo { app.go(.thunderbolt) }
            }
        }
    }

    private var identification: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let match = session.match {
                Label("New connection on \(match.address)", systemImage: "checkmark.circle.fill").font(.headline)
                Text("Is this the only device you just plugged in? Give that socket a name you’ll recognize.")
                HStack {
                    Button("Name this port…") { edit(match) }
                    Button("Dismiss") { session.endIdentification() }
                }
            } else if session.baseline != nil {
                Label("Connect one device", systemImage: "cable.connector").font(.headline)
                Text(app.demo ? "Choose Check again to simulate plugging a Thunderbolt SSD into the rear center port."
                     : "Plug a Thunderbolt device directly into one empty port, then choose Check again. A USB-only device won’t work. Eject mounted drives before unplugging them.")
            }
            if let note = session.guidance { Text(note).foregroundColor(amber) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        .background(surface, in: RoundedRectangle(cornerRadius: 12))
    }

    private func name(_ port: ThunderboltPort) -> String {
        app.journal.labels[port.id] ?? port.title
    }

    private func recommendation(_ report: ThunderboltReport) -> some View {
        let best = report.picks
        return VStack(alignment: .leading, spacing: 8) {
            if let first = best.first {
                Text(best.count > 1 ? "Tied for highest reported limit" : "Highest reported idle limit")
                    .font(.headline).foregroundColor(.blue)
                Text(best.count == 1 ? name(first) : "\(best.count) ports tied").font(.largeTitle.bold())
                Text(first.speed + "   ·   " + (best.count == 1 ? first.address : best.map { app.journal.labels[$0.id] ?? $0.address }.joined(separator: ", ")))
                    .font(.title3.weight(.medium))
                if report.incomplete {
                    Text("Some readings are missing. An unranked port could be just as fast or faster.")
                }
            } else if report.ports.isEmpty {
                Text("No Thunderbolt ports reported").font(.title2.bold())
                Text("Check System Information → Thunderbolt/USB4 for the ports macOS can see.")
            } else if report.idle.isEmpty {
                Text("No idle port reported").font(.title2.bold())
                Text("Connected link speeds can be limited by the cable or accessory. Check again with an empty port to see its rated limit.")
            } else {
                Text("No comparable speed limits").font(.title2.bold())
                Text("macOS didn’t report a limit for any idle port. You can still match a connection and name the port.")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading).padding(18)
        .background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private func ports(_ report: ThunderboltReport) -> some View {
        let best = report.picks
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(report.ports) { port in
                if port.id != report.ports.first?.id { Divider() }
                row(port, best: best.contains(port))
            }
        }
        .background(surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.16)))
    }

    private func row(_ port: ThunderboltPort, best: Bool) -> some View {
        let label = app.journal.labels[port.id]
        return HStack(spacing: 14) {
            Image(systemName: "bolt.fill").font(.caption)
                .frame(width: 34, height: 17)
                .overlay(Capsule().stroke(lineWidth: 1.6))
                .foregroundColor(best ? Color.blue : Color.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(label ?? port.address).font(.headline)
                if label != nil { Text(port.address).font(.caption).foregroundColor(.secondary) }
                Text(port.status).font(.callout).foregroundColor(.secondary)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text(port.speed).font(.body.weight(.semibold)).monospacedDigit()
                if best {
                    Text("Highest reported").foregroundColor(.blue)
                } else {
                    Text(port.state == .idle ? "Idle" : port.state == .connected ? "Connected" : "Unknown")
                        .foregroundColor(.secondary)
                }
            }.font(.caption).fixedSize()
            Button { edit(port) } label: { Image(systemName: "pencil") }
                .help("Name this port").accessibilityLabel("Name \(port.address)")
                .disabled(session.baseline != nil)
        }.padding(14)
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !app.demo, let checked = session.checked {
                Text("System Information · Checked \(app.stamp(checked))")
            }
            Text("Idle means macOS sees no Thunderbolt connection. A USB device may still occupy the port. Only Mac ports are compared. Link rates and limits don’t measure file transfer speed.")
            Text("Choose Find a port to match a socket on your Mac. Check again after changing cables.")
            if let warning = app.warning { Text(warning).foregroundColor(amber) }
        }.font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func edit(_ port: ThunderboltPort) {
        draft = app.journal.labels[port.id] ?? ""
        editing = port
    }

    private func editor(_ port: ThunderboltPort) -> some View {
        let value = clean(draft, limit: 40)
        let duplicate = session.report?.ports.contains {
            $0.id != port.id && name($0).localizedCaseInsensitiveCompare(value) == .orderedSame
        } == true
        return VStack(alignment: .leading, spacing: 14) {
            Text("Name \(port.address)").font(.title2.bold())
            Text("Confirm the physical socket before naming it. Use Find a port if you’re unsure.")
            TextField("For example, Rear center", text: $draft)
                .onChange(of: draft) { if $0.count > 40 { draft = String($0.prefix(40)) } }
            if duplicate { Text("Choose a distinct name for this port.").foregroundColor(amber) }
            Text(app.demo ? "Sample labels are temporary." : "Saved in local history on this Mac.")
                .font(.callout).foregroundColor(.secondary)
            HStack {
                if app.journal.labels[port.id] != nil {
                    Button("Remove label") { app.nameThunderboltPort(port, ""); editing = nil }
                }
                Spacer()
                Button("Cancel") { editing = nil }.keyboardShortcut(.cancelAction)
                Button("Save") { app.nameThunderboltPort(port, value); editing = nil }
                    .keyboardShortcut(.defaultAction).disabled(value.isEmpty || duplicate || session.busy)
            }
        }.padding(24).frame(width: 410)
    }
}
