import SwiftUI
import ServiceManagement

struct EditView: View {
    @ObservedObject var app: Pilot
    let sheet: Dialog
    var copy: (String, String, String) {
        switch sheet {
        case .eject:
            let name = app.ejectTarget?.volumes.first?.name ?? "Unknown"
            return ("Eject “\(name)”?", "Finish transfers and close files first. macOS will try a standard unmount and eject. If the volume is busy, the request will stop.", "Eject volume")
        case .approve: return ("Save approved connection", "Name this arrangement. This saves the selected accessory and its connected children. Approval is a local preference and cannot verify authenticity or prevent input.", "Approve this version")
        case .alias: return ("Edit alias", "Give this accessory a local name. Clear the field to show its reported name.", "Save")
        case .port: return ("Label observed port", "Confirm the route after reconnecting. Use a label you recognize. The route may change if a hub moves.", "Save label")
        case .clear: return ("Delete all local history?", "This erases observations, labels, approvals, network baselines, environments, bookmarks and notes. Connected devices and interfaces will be rediscovered. Saved controller credentials stay in Keychain.", "Delete history")
        case .revoke: return ("Revoke approval?", "All saved arrangements containing this accessory will be marked revoked. Their snapshots remain in history.", "Revoke")
        default: return ("Forget this accessory?", "Remove its observations, aliases and saved references. If still connected, it will appear again as unfamiliar.", "Forget")
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(copy.0).font(.title2.bold())
            Text(copy.1).fixedSize(horizontal: false, vertical: true)
            if let r = app.selected, sheet != .clear {
                Text(r.name + " · " + r.device.path).fontWeight(.medium).lineLimit(3)
            }
            if [.approve, .alias, .port].contains(sheet) {
                TextField("Local name", text: $app.draft).textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer()
                Button("Cancel") { app.dialog = nil }.keyboardShortcut(.cancelAction)
                if sheet == .eject {
                    Button("Eject volume") { app.confirm(sheet) }.disabled(app.demo || app.selected?.connected != true || app.problem != nil)
                } else if [.clear, .forget, .revoke].contains(sheet) {
                    Button(copy.2, role: .destructive) { app.confirm(sheet) }
                } else {
                    Button(copy.2) { app.confirm(sheet) }.keyboardShortcut(.defaultAction)
                        .disabled(sheet == .approve && (app.problem != nil || app.selected?.connected != true))
                }
            }
        }.padding(24).frame(width: 430)
    }
}

struct SettingsView: View {
    @ObservedObject var app: Pilot
    @State private var login = false
    @State private var error: String?
    var body: some View {
        Form {
            Section("General") {
                Toggle("Open PortPilot at login", isOn: Binding(get: { login }, set: setLogin))
                if !app.demo && SMAppService.mainApp.status == .requiresApproval {
                    Button("Open Login Items Settings") { SMAppService.openSystemSettingsLoginItems() }
                }
                Toggle("Show review count in menu bar", isOn: $app.showCount).onChange(of: app.showCount) { _ in app.settings() }
                Toggle("Include internal accessories", isOn: $app.showInternal).onChange(of: app.showInternal) { _ in app.settings() }
            }
            .disabled(app.demo)
            Section("Review") {
                Toggle("Notify me about changes", isOn: Binding(get: { app.notify }, set: app.requestNotifications))
                Text(app.demo ? "Settings are read-only in the sample. Switch to this Mac to change them." : "Mute a device in its actions menu or set maintenance in Security.").font(.callout).foregroundColor(.secondary)
                if let warning = app.warning { Text(warning).foregroundColor(amber) }
            }
            .disabled(app.demo)
            Section("Local history") {
                Picker("Keep observations", selection: $app.retention) {
                    Text("7 days").tag(7); Text("30 days").tag(30); Text("90 days").tag(90); Text("Until deleted").tag(0)
                }.disabled(app.demo).onChange(of: app.retention) { _ in app.settings() }
                Text("Local history includes names, network addresses and reports used in Topology. Files are plain text on this Mac. Saved versions stay until deleted.").font(.callout).foregroundColor(.secondary)
                Button(app.demo ? "Delete sample history…" : "Delete history…") { app.closeNetwork(); app.showWindow?(); app.present(.clear) }
            }
            if let error = error { Text(error).foregroundColor(amber) }
        }.formStyle(.grouped).frame(width: 490, height: 548)
            .onAppear { if !app.demo { login = SMAppService.mainApp.status == .enabled } }
    }
    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch { self.error = "Login registration failed. Try moving the app to Applications. " + error.localizedDescription }
        login = SMAppService.mainApp.status == .enabled
    }
}

struct QuickView: View {
    @ObservedObject var net: NetworkReview
    @ObservedObject var replay: ReplayBuffer
    init(app: Pilot) { self.app = app; self.net = app.network; self.replay = app.replay }
    @ObservedObject var app: Pilot
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(nsImage: portGlyph()).foregroundColor(.blue)
                Text("PortPilot").font(.headline)
                Spacer()
                if app.demo { Text("Simulated data").font(.callout).foregroundColor(.blue) }
            }
            Button {
                net.followDefault()
                app.savedView = false
                app.portFocus = "mac"
                app.go(.connection)
                app.showWindow?()
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(app.environmentName).fontWeight(.semibold).lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    if let link = net.rows.first(where: { $0.primary }), !net.stale {
                        Text("Default · " + link.id + "   " + link.address).monospacedDigit()
                        if !link.media.isEmpty { Text(link.kind + " link · " + link.media) }
                    } else { Text("Default route unavailable").foregroundColor(.secondary) }
                    if let item = app.connectionChanges.first {
                        Text(item.field + " · " + item.old + " → " + item.new).foregroundColor(amber).lineLimit(2)
                    } else if let event = app.book.events.last(where: { $0.environmentID == net.environmentID && $0.level != .info }) {
                        Text("Latest · " + event.title).foregroundColor(.secondary).lineLimit(1)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if replay.track != nil {
                if !app.demo { Toggle("Menu bar rates", isOn: $replay.showRates) }
                Button("Stop and clear replay") { replay.reset() }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    if let problem = app.problem { Text(problem).foregroundColor(amber) }
                    if app.journal.live.isEmpty { Text(app.loading ? "Reading connections…" : "No external devices") }
                    ForEach(app.journal.live.filter { $0.parent == nil }) { r in
                        group(r, depth: 0)
                    }
                    Divider().padding(.vertical, 5)
                    HStack {
                        Button { app.openNetwork(); app.showWindow?() } label: {
                            Label("Network topology", systemImage: "network")
                        }
                        Spacer()
                        Button { app.go(.security); app.showWindow?() } label: {
                            Label("Security", systemImage: "shield")
                        }
                    }.buttonStyle(.link)
                    Text("Recent changes").font(.callout.weight(.semibold)).foregroundColor(.secondary)
                    ForEach(recent) { event in
                        Button { app.navigate(event.recordID, to: .changes) } label: {
                            HStack {
                                Image(systemName: event.action == .interfaces_changed ? "exclamationmark.circle" : "arrow.left.arrow.right")
                                    .foregroundColor(event.action == .interfaces_changed ? amber : .secondary)
                                Text(app.journal.record(event.recordID)?.name ?? "Accessory").lineLimit(1)
                                Spacer()
                                Text(event.action.title).font(.callout).foregroundColor(.secondary)
                            }.contentShape(Rectangle()).frame(height: 22)
                        }.buttonStyle(.plain)
                    }
                    if recent.isEmpty { Text("No changes observed").foregroundColor(.secondary) }
                }
            }
            Divider()
            HStack {
                Button("Open PortPilot") { app.showWindow?() }
                Spacer()
                Button("Settings…") { app.openSettings?() }
                Button("Quit") { NSApp.terminate(nil) }
            }
        }.padding(16).frame(width: 350, height: 510).background(surface)
    }
    var recent: [Event] {
        Array(app.journal.events.reversed().filter { [.interfaces_changed, .link, .disconnected, .connected].contains($0.action) }.prefix(3))
    }
    func group(_ r: Record, depth: Int) -> AnyView {
        let children = app.journal.live.filter { $0.parent == r.id }
        let review = app.journal.findings(for: r.id).contains { $0.actionable && $0.recordID == r.id }
        return AnyView(VStack(spacing: 7) {
            Button { app.navigate(r.id, to: review ? .changes : .overview) } label: {
                HStack {
                    Image(systemName: r.device.symbol).frame(width: 20).foregroundColor(.blue)
                    Text(r.name).fontWeight(depth == 0 ? .semibold : .regular).lineLimit(1)
                    Spacer()
                    if review { Text("Review").foregroundColor(amber) }
                    else { Text(r.device.link.map { (r.device.transport.hasPrefix("USB") ? "USB " : "") + $0 } ?? r.device.functions).lineLimit(1).foregroundColor(.secondary) }
                }.padding(.leading, CGFloat(min(depth, 4))*18).frame(height: 23).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if depth < 32 { ForEach(children) { group($0, depth: depth+1) } }
        })
    }
}

func portGlyph() -> NSImage {
    let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
        NSColor.black.setStroke()
        let path = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 6, width: 17, height: 9), xRadius: 4, yRadius: 4)
        path.lineWidth = 1.6
        path.move(to: NSPoint(x: 6, y: 10.5)); path.line(to: NSPoint(x: 14, y: 10.5))
        path.move(to: NSPoint(x: 10, y: 6)); path.line(to: NSPoint(x: 10, y: 4))
        path.curve(to: NSPoint(x: 14, y: 1.5), controlPoint1: NSPoint(x: 10, y: 1.5), controlPoint2: NSPoint(x: 12, y: 1.5))
        path.line(to: NSPoint(x: 17, y: 1.5))
        path.lineCapStyle = .round; path.stroke()
        return true
    }
    image.isTemplate = true
    return image
}
