import SwiftUI

struct NetworkWorkspace: View {
    @ObservedObject var app: Pilot
    @ObservedObject var state: NetworkReview
    @StateObject private var controllerPreview = ProviderPreviewStore()
    @State private var naming = false
    @State private var removing = false
    @State private var draft = ""
    @State private var expected: NetworkSnapshot?

    @State private var assigning = false
    @State private var manualName = ""
    @State private var manualPort = ""
    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if let issue = state.issue {
                HStack {
                    Label(issue, systemImage: "info.circle").fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Dismiss") { state.issue = nil }
                }.padding(10).background(amber.opacity(0.08))
            }
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if state.selected != nil || (state.page == .traffic && app.replay.track != nil) {
                        if state.page == .map {
                            if !state.sample && !state.stale && state.inventory == nil && state.neighbor == nil {
                                sourceGuide
                                Divider()
                            }
                            AtlasView(app: app, network: state)
                        } else {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 16) {
                                    switch state.page {
                                    case .overview:
                                        InterfaceInspector(app: app, network: state)
                                        if let ad = state.neighbor {
                                            Divider()
                                            Label("LLDP · " + ad.summary, systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
                                            Text(ad.description).foregroundColor(.secondary)
                                        }
                                    case .traffic: TelemetryView(app: app, network: state)
                                    case .services: services
                                    case .providers: ProviderView(network: state, preview: controllerPreview)
                                    case .changes: changes
                                    case .map: EmptyView()
                                    }
                                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                            }.id(state.page)
                        }
                    } else {
                        Spacer()
                        Image(systemName: "network").font(.largeTitle).foregroundColor(.secondary)
                        Text(state.busy ? "Reading network configuration…" : "No link available").font(.headline).padding(10)
                        Text("Connect Ethernet or enable Wi-Fi and refresh.").foregroundColor(.secondary)
                        Spacer()
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            footer
        }.background(panel).ignoresSafeArea()
        .onChange(of: state.selected?.anchor) { _ in controllerPreview.clear() }
        .onChange(of: state.selected?.status) { _ in controllerPreview.clear() }
        .onChange(of: state.sample) { _ in controllerPreview.clear() }
        .onChange(of: state.stale) { if $0 { controllerPreview.clear() } }
        .onDisappear { controllerPreview.clear() }
        .alert("Identify an unmanaged switch", isPresented: $assigning) {
            TextField("Switch label", text: $manualName)
            TextField("Port, if known", text: $manualPort)
            Button("Cancel", role: .cancel) {}
            Button("Use manual map") {
                state.assignManualSwitch(name: manualName, port: manualPort)
                state.page = .map
            }.disabled(clean(manualName).isEmpty)
        } message: { Text("This replaces the displayed map with your own description. Manual edges stay separate from reported paths.") }
        .alert("Save network baseline", isPresented: $naming) {
            TextField("Desk network", text: $draft)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                guard let before = expected, let now = state.current,
                      before.link == now.link, before.services == now.services,
                      before.neighbor == now.neighbor, before.attachment == now.attachment, before.infrastructure == now.infrastructure, before.interfaces == now.interfaces else {
                    state.issue = "Connection changed while saving. Review the current details first."
                    return
                }
                state.approve(draft)
            }
        } message: {
            Text(state.sample ? "Simulated data stays in memory." : "The selected configuration, available infrastructure and advertised service names will be saved locally in plain text.")
        }
        .alert("Delete the selected network baseline?", isPresented: $removing) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { state.forget() }
        }
    }
    private var toolbar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                Menu {
                    Button("Follow default route") { state.followDefault() }
                    Section("Interfaces") {
                        ForEach(state.rows) { row in
                            Button(row.id + " · " + row.kind + (row.primary ? " · Default" : "")) { state.select(row.id) }
                        }
                    }
                    Section("Saved networks") {
                        ForEach(state.scopedBaselines.reversed()) { entry in
                            Button(entry.name + " · " + app.stamp(entry.date)) { state.chooseReference(entry.id); state.page = .changes }
                        }
                        if app.activePlace != nil { Button("Environment reference") { state.chooseReference(nil) } }
                    }
                } label: { Text(state.selected?.id ?? "Interface").monospaced() }
                .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Interfaces and saved networks")
                Button { state.atlasExpanded.toggle() } label: { Image(systemName: "sidebar.left").frame(width: 22, height: 28).contentShape(Rectangle()) }.buttonStyle(.plain)
                    .accessibilityLabel("Toggle sidebar")
            }.padding(.horizontal, 10).frame(height: 30).portPilotToolbar()
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                Picker("Section", selection: $state.page) {
                    ForEach(NetworkPage.allCases, id: \.rawValue) { p in Text(p.rawValue).tag(p) }
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                Picker("Section", selection: $state.page) {
                    ForEach(NetworkPage.allCases, id: \.rawValue) { p in Text(p.rawValue).tag(p) }
                }.labelsHidden().fixedSize()
            }
            Spacer(minLength: 0)
            if !state.sample {
                Menu { sourceItems } label: { Image(systemName: "square.and.arrow.down") }
                .accessibilityLabel("Network sources").help("Import a map or read a local LLDP report")
                .menuStyle(.borderlessButton).fixedSize().disabled(state.stale || state.selected == nil)
            }
            Button {
                expected = state.current
                draft = state.sample ? "Studio network" : ""
                naming = true
            } label: { Image(systemName: "bookmark") }.help("Save baseline (⌘S)").accessibilityLabel("Save network baseline")
                .disabled(state.current == nil).keyboardShortcut("s")
        }.padding(.leading, state.atlasExpanded ? 82 : 18).padding(.trailing, 18).frame(height: 52).background(surface)
    }
    @ViewBuilder private var sourceItems: some View {
        Text("Reports enter local history")
        Button("Read controller inventory…") { state.page = .providers }
        Button("Import switch map…") { state.openReport(); state.page = .map }
        if state.canReload { Button("Reload map") { state.openReport(reload: true) } }
        Button("Read local LLDP") { state.readNotice(); state.page = .map }
        Button("Identify unmanaged switch…") { assigning = true }.disabled(state.selected?.addresses.isEmpty != false)
        Divider()
        Button("Close network sources") { state.resetSources(); controllerPreview.clear() }
    }

    private var sourceGuide: some View {
        HStack(spacing: 12) {
            Image(systemName: "info.circle").foregroundColor(.secondary)
            Text(state.logicalTopology ? "Routes describe where traffic goes. Switch ports need a separate source." :
                    "Only local connections are known. Add a source to see the switch and its clients.")
                .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if !state.logicalTopology && state.selected?.gateways.isEmpty == false {
                Button("Show gateway") { state.logicalTopology = true; state.focus = "\u{1f}route/0" }.buttonStyle(.link)
            }
            Menu("Add source") { sourceItems }.fixedSize()
        }.padding(.horizontal, 14).padding(.vertical, 9)
    }

    private var services: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Advertised services").font(.title2.bold())
                Spacer()
                if !state.sample {
                    Button(state.browsing ? "Stop browsing" : "Browse with Bonjour") { state.setBrowsing(!state.browsing) }
                        .disabled(state.stale)
                }
            }
            Text("Printers and file shares advertised on active local interfaces. A service can appear more than once or share a device with other services. These results do not establish physical connections.")
                .foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Text(state.adText).font(.callout.weight(.medium))
            if state.servicesDate != nil && !state.servicesFresh {
                Text("Advertisements expired. Restart browsing to check again.").foregroundColor(amber)
            }
            ForEach(state.servicesFresh ? state.ads : []) { ad in
                Divider()
                HStack(spacing: 10) {
                    Image(systemName: ad.kind == "Printer" ? "printer" : "externaldrive.connected.to.line.below")
                        .foregroundColor(.blue).frame(width: 28)
                    VStack(alignment: .leading) {
                        Text(ad.name).fontWeight(.medium)
                        Text(ad.kind).font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(ad.ip.isEmpty ? "Address unavailable" : ad.ip)
                        .font(.system(.body, design: .monospaced)).textSelection(.enabled)
                }
            }
            if !state.sample { Text("Browsing is optional and can request Local Network access. Only use it on a network you are allowed to review.").font(.callout).foregroundColor(.secondary) }
        }
    }
    private var changes: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Compare connections").font(.title2.bold())
            if let now = state.current, let old = app.referenceFor(now) {
                HStack {
                    Text(old.name + " · " + old.link.id).font(.headline)
                    Spacer()
                    if state.baselineID != nil { Button("Delete baseline…") { removing = true } }
                }
                let missing = now.unavailable(from: old)
                if !missing.isEmpty {
                    Text("Not comparable in this observation — " + missing.joined(separator: ", "))
                        .foregroundColor(amber).fixedSize(horizontal: false, vertical: true)
                }
                let fields = now.changes(from: old)
                if fields.isEmpty { Label("No differences in comparable fields", systemImage: "equal.circle") }
                else {
                    HStack {
                        Text("Property").frame(width: 147, alignment: .leading)
                        Text("Saved").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Current").frame(maxWidth: .infinity, alignment: .leading)
                    }.font(.caption.weight(.semibold)).foregroundColor(.secondary)
                    ForEach(Array(fields.enumerated()), id: \.offset) { _, change in
                        Divider()
                        HStack(alignment: .firstTextBaseline) {
                            Text(change.field).frame(width: 147, alignment: .leading)
                            Text(change.old).foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                            Text(change.new).fontWeight(.medium).foregroundColor(amber).frame(maxWidth: .infinity, alignment: .leading)
                        }.fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                }
                Divider()
                Text("A changed address may come from DHCP or a VPN. A missing advertisement may reflect sleep or permission settings. Confirm unexpected changes before saving a new baseline.")
                    .foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Select a reference from the interface menu or save an initial baseline. Your USB approvals are independent.").foregroundColor(.secondary)
            }
        }
    }
    private var footer: some View {
        HStack(spacing: 12) {
            if state.sample {
                Label("Simulated network", systemImage: "play.rectangle.fill").foregroundColor(.blue)
                Spacer()
                ScenarioMenu(app: app)
                Button("Use this Mac") { app.live() }
                if state.baseline == nil {
                    Button("Save sample baseline") { state.approve("Studio network") }.buttonStyle(.borderedProminent)
                } else {
                    Button(state.changed ? "Restore sample" : "Simulate changes") { state.example(!state.changed); state.page = .changes }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                Button { app.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Refresh Mac settings").accessibilityLabel("Refresh Mac settings").keyboardShortcut("r").disabled(state.busy)
                if let time = state.observed {
                    Text((state.stale ? "Last known · " : "Mac updated · ") + time.formatted(date: .omitted, time: .standard))
                        .foregroundColor(.secondary)
                }
                Spacer()
                if state.inventory != nil { Button("Show map") { state.page = .map } }
                Button("Try sample network") { app.sample(); app.openNetwork() }
            }
        }.padding(.horizontal, 16).frame(height: 43).background(surface)
    }
}
