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
    @State private var login = LoginItem.State.sample
    @State private var registrationFailed = false
    @State private var copyResult: String?

    private var readOnly: Bool { app.demo || app.transient }
    private var status: LoginItem.State { readOnly ? .sample : login }

    var body: some View {
        Form {
            AppearanceSection(preferences: app.appearance)
            Section("Startup and monitoring") {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Open PortPilot at login")
                        Spacer()
                        if !readOnly {
                            Button("Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                                .help("Open Login Items in System Settings")
                        }
                        Toggle("Open PortPilot at login", isOn: Binding(
                            get: { status == .enabled }, set: setLogin
                        )).labelsHidden().toggleStyle(.switch)
                            .disabled(![.disabled, .enabled, .unavailable].contains(status))
                    }
                    Text(registrationFailed && !readOnly ? LoginItem.State.failed.message : status.message)
                        .font(.callout).foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    if status == .needsInstall {
                        Button(copyResult ?? "Copy install command") {
                            let pasteboard = NSPasteboard.general
                            pasteboard.clearContents()
                            copyResult = pasteboard.setString(LoginItem.installCommand, forType: .string)
                                ? "Command copied" : "Copy failed. Try again"
                            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { copyResult = nil }
                        }.buttonStyle(.link)
                    }
                    if status == .needsApproval {
                        Button("Remove login request") { setLogin(false) }.buttonStyle(.link)
                    }
                }
                MonitoringPreferences(app: app).disabled(readOnly)
            }
            Section("Menu bar and review") {
                Toggle("Show review count in menu bar", isOn: preference(\.showCount, sample: true))
                Toggle("Include internal accessories", isOn: preference(\.showInternal, sample: false))
                Toggle("Notify me about changes", isOn: Binding(
                    get: { !readOnly && app.notify }, set: app.requestNotifications
                ))
                if !readOnly, let warning = app.warning { Text(warning).foregroundColor(amber) }
            }.disabled(readOnly)
            Section("Local history") {
                Picker("Keep observations", selection: preference(\.retention, sample: 90)) {
                    Text("7 days").tag(7); Text("30 days").tag(30); Text("90 days").tag(90); Text("Until deleted").tag(0)
                }.disabled(readOnly)
                Text("Names, addresses and reports stay in plain text on this Mac. Saved versions remain until you delete them.")
                    .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Delete history…", role: .destructive) {
                    app.closeNetwork(); app.showWindow?(); app.present(.clear)
                }.disabled(readOnly)
            }
        }.formStyle(.grouped).frame(width: 530, height: 604)
            .portPilotAppearance(app.appearance)
            .onAppear(perform: readLogin)
            .onChange(of: app.demo) { _ in readLogin() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in readLogin() }
    }

    private func preference<T>(_ key: ReferenceWritableKeyPath<Pilot, T>, sample: T) -> Binding<T> {
        Binding(get: { readOnly ? sample : app[keyPath: key] }, set: { value in
            guard !readOnly else { return }
            app[keyPath: key] = value
            app.settings()
        })
    }
    private func readLogin() {
        login = readOnly ? .sample : LoginItem.read()
        registrationFailed = false
    }
    private func setLogin(_ enabled: Bool) {
        guard !readOnly else { return }
        let result = LoginItem.set(enabled)
        registrationFailed = result == .failed
        login = registrationFailed ? LoginItem.read() : result
    }
}

struct QuickView: View {
    @ObservedObject var app: Pilot
    @ObservedObject var net: NetworkReview
    @ObservedObject var replay: ReplayBuffer
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var expanded = true
    init(app: Pilot) { self.app = app; self.net = app.network; self.replay = app.replay }

    private var secondary: Color { contrast == .increased ? .primary : .secondary }

    var body: some View {
        let route = QuickRoute(app)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(nsImage: portGlyph()).foregroundColor(.blue).accessibilityHidden(true)
                Text("PortPilot").font(.headline)
                Spacer()
                if app.demo {
                    Label("Simulated data", systemImage: "play.rectangle.fill")
                        .fontWeight(.semibold).foregroundColor(.blue)
                } else {
                    Label(app.monitoringTitle, systemImage: "clock.arrow.2.circlepath")
                        .foregroundColor(net.stale || app.problem != nil ? amber : secondary)
                }
            }
            Divider()
            summary(route)
            actions(route)
            Divider()
            navigation
            details(route)
        }.padding(16).frame(width: 382, height: 555).background(surface)
            .portPilotAppearance(app.appearance)
    }

    private var navigation: some View {
        VStack(spacing: 10) {
            VStack(spacing: 8) {
                HStack {
                    Button { app.openThunderbolt() } label: {
                        Label("Compare Thunderbolt ports", systemImage: Workspace.thunderbolt.symbol)
                    }
                    Spacer()
                    Button("Go to…") {
                        NSApp.sendAction(#selector(PilotDelegate.goTo), to: NSApp.delegate, from: nil)
                    }.help("Go to a destination (⇧⌘P)")
                }
                HStack {
                    Button { app.showDestination(.page(.map)) } label: {
                        Label("Network topology", systemImage: "network")
                    }
                    Spacer()
                    Button { app.showDestination(.room(.security)) } label: {
                        Label("Security", systemImage: Workspace.security.symbol)
                    }
                }.buttonStyle(.link)
            }.padding(6).portPilotToolbar()
            if let track = replay.track {
                Divider()
                replayControls(track)
            }
        }
    }

    private func details(_ route: QuickRoute) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let link = route.link, route.state == .current {
                        DisclosureGroup("Route details") {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(net.rows.filter(\.primary)) { row in
                                    Text([row.id, row.primaryRoute, row.address].compactMap { $0 }.joined(separator: " · "))
                                    if row.id != link.id { Text(negotiated(row)) }
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                                .font(.callout).foregroundColor(secondary).monospacedDigit()
                        }
                    }
                    accessories
                    history
                }.padding(.trailing, 6)
            }
            Divider()
            HStack {
                Button("Open PortPilot") { app.showWindow?() }
                Spacer()
                Button("Settings…") { app.openSettings?() }
                Button("Quit") { NSApp.terminate(nil) }
            }
            HStack {
                Text(app.demo ? "Live monitoring is off in the sample." : "Closing the window keeps monitoring running. Quit stops it.")
                    .font(.caption).foregroundColor(secondary)
                if app.demo {
                    Spacer()
                    Button("Use this Mac") { app.live() }.buttonStyle(.link)
                }
            }
        }
    }

    private func negotiated(_ link: LinkState) -> String {
        link.media.isEmpty ? "Negotiated link unavailable" : "Negotiated · " + link.media
    }

    private func summary(_ route: QuickRoute) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if route.state == .missed {
                Label("Network check missed", systemImage: "clock.badge.exclamationmark")
                    .font(.headline).foregroundColor(amber)
            }
            if let link = route.link {
                let title = route.state == .missed ? "Last known default" : "Default route"
                let family = net.rows.filter(\.primary).count > 1 ? link.primaryRoute : nil
                Text([title, family, app.environmentName].compactMap { $0 }.joined(separator: " · "))
                    .font(.callout).foregroundColor(secondary).lineLimit(1)
                HStack(alignment: .firstTextBaseline) {
                    Text(link.kind + " · " + link.id).font(.title3.weight(.semibold))
                    Spacer(minLength: 4)
                    Text(negotiated(link)).fontWeight(.medium).monospacedDigit()
                }.accessibilityElement(children: .combine)
            } else if route.state != .missed {
                Text(route.state == .waiting ? "Waiting for a network check" : "No default route reported")
                    .font(.headline)
            }
            if let date = route.observed {
                Text((route.state == .missed ? "Last successful check · " : "Observed · ") + app.stamp(date))
                    .font(.callout).foregroundColor(secondary).monospacedDigit()
            } else if route.state == .missed {
                Text("No successful reading yet.").foregroundColor(secondary)
            }
            if let change = route.change {
                let text = "Since saved · \(change.field) · \(change.old) → \(change.new)"
                Label(text, systemImage: "arrow.left.arrow.right")
                    .fontWeight(.medium).foregroundColor(amber).lineLimit(2).help(text)
            } else if let event = route.historical {
                let subject = event.subject == route.link?.id ? "" : event.subject + " · "
                Button {
                    app.highlightedIncident = event.id
                    app.showDestination(.room(.timeline))
                } label: {
                    Label("Historical · " + subject + event.title + " · " + app.stamp(event.date), systemImage: "clock")
                        .font(.callout).foregroundColor(secondary).lineLimit(2)
                }.buttonStyle(.plain).accessibilityHint("Open this event in Timeline")
            }
            if app.problem != nil {
                Label("Device check missed", systemImage: "exclamationmark.triangle")
                    .fontWeight(.medium).foregroundColor(amber)
            }
        }
    }

    private func actions(_ route: QuickRoute) -> some View {
        let retry = app.demo ? route.state == .missed && net.room == .lab : route.state == .missed || app.problem != nil
        let showRoute = route.state == .current ? "Show route" : "Open Connection"
        return HStack {
            if retry {
                Button(app.demo ? "Retry sample check" : "Retry now") {
                    if app.demo { app.simulateRefresh(2) } else { app.refresh() }
                }.buttonStyle(.borderedProminent).fontWeight(.semibold).disabled(net.busy)
                Button("Route") { app.showDefaultRoute() }.accessibilityLabel("Open Connection")
                Button("Changes") { app.showDefaultRoute(changes: true) }
            } else if route.change != nil {
                Button("Review changes") { app.showDefaultRoute(changes: true) }.buttonStyle(.borderedProminent).fontWeight(.semibold)
                Button(showRoute) { app.showDefaultRoute() }
            } else {
                Button(showRoute) { app.showDefaultRoute() }.buttonStyle(.borderedProminent).fontWeight(.semibold)
                Button("Changes") { app.showDefaultRoute(changes: true) }
            }
            Spacer(minLength: 0)
            if !app.demo && !retry {
                Button("Refresh now") { app.refresh() }.buttonStyle(.link).disabled(net.busy)
            }
        }
    }

    private func replayControls(_ track: ReplayTrack) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Button { app.showDestination(.page(.traffic)) } label: {
                    Label("Replay · " + track.interface, systemImage: "clock.arrow.circlepath")
                }.buttonStyle(.link).lineLimit(1).accessibilityHint("Open Activity")
                Spacer()
                if !app.demo {
                    Button(replay.paused ? "Resume" : "Pause") { replay.togglePause() }
                }
                Button("Stop and clear replay") { replay.reset() }
            }
            if !app.demo { Toggle("Menu bar rates", isOn: $replay.showRates) }
        }
    }

    @ViewBuilder private var accessories: some View {
        if let problem = app.problem { Text(problem).foregroundColor(amber) }
        else if app.currentHardware.isEmpty {
            Text(app.loading ? "Reading connections…" : "No external devices").foregroundColor(secondary)
        } else {
            DisclosureGroup("Devices (\(app.currentHardware.count))", isExpanded: $expanded) {
                ForEach(app.currentHardware.filter { $0.parent == nil }) { r in group(r, depth: 0) }
            }
        }
    }

    private var history: some View {
        let recent = app.journal.events.reversed().lazy.filter {
            [.interfaces_changed, .link, .disconnected, .connected].contains($0.action)
        }.prefix(3)
        return VStack(alignment: .leading, spacing: 7) {
            Text("Device history").font(.callout.weight(.semibold)).foregroundColor(secondary)
            ForEach(Array(recent)) { event in
                Button { app.navigate(event.recordID, to: .changes) } label: {
                    HStack {
                        Image(systemName: event.action == .interfaces_changed ? "exclamationmark.circle" : "clock")
                            .foregroundColor(event.action == .interfaces_changed ? amber : secondary)
                        Text(app.journal.record(event.recordID)?.name ?? "Accessory").lineLimit(1)
                        Spacer()
                        Text(event.action.title).font(.callout).foregroundColor(secondary)
                    }.contentShape(Rectangle()).frame(height: 22)
                }.buttonStyle(.plain).help(app.stamp(event.utc)).accessibilityValue(app.stamp(event.utc))
            }
            if recent.isEmpty { Text("No changes observed").foregroundColor(secondary) }
        }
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
