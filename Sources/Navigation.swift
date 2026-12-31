import SwiftUI

/// A menu-bar reading follows the same first primary as NetworkReview.followDefault().
/// Looking at the menu must not select that link or borrow the inspector's source evidence.
struct QuickRoute {
    enum State { case waiting, missing, missed, current }
    let state: State
    let link: LinkState?
    let observed: Date?
    private(set) var change: NetworkSnapshot.Change?
    private(set) var historical: Incident?

    init(_ app: Pilot) {
        let net = app.network
        self.init(rows: net.rows, observed: net.observed, missed: net.stale, inspected: net.current,
                  environmentID: net.environmentID, events: app.book.events, referenceFor: app.referenceFor)
    }

    init(rows: [LinkState], observed: Date?, missed: Bool, inspected: NetworkSnapshot?,
         environmentID: UUID?, events: [Incident], referenceFor: (NetworkSnapshot) -> NetworkSnapshot?) {
        self.observed = observed
        link = observed == nil ? nil : rows.first(where: \.primary)
        if missed { state = .missed; return }
        guard let observed else { state = .waiting; return }
        guard let link else { state = .missing; return }
        state = .current

        let reading: NetworkSnapshot
        if let inspected, inspected.link == link, inspected.environmentID == environmentID {
            reading = inspected
        } else {
            reading = NetworkSnapshot(name: link.id, date: observed, link: link,
                                      environmentID: environmentID, linkDate: observed)
        }
        // Bonjour and the active interface list describe the Mac as a whole.
        if let saved = referenceFor(reading), saved.link.id == link.id, saved.environmentID == environmentID {
            change = reading.changes(from: saved).first {
                $0.field != "Active interfaces" && $0.key?.hasPrefix("Bonjour\u{1f}") != true
            }
        }
        if change == nil {
            historical = events.last {
                $0.environmentID == environmentID && $0.interfaceID == link.id && $0.level != .info &&
                ($0.domain == .network || $0.domain == .infrastructure) &&
                $0.field != "Active interfaces" && $0.field?.hasPrefix("Bonjour\u{1f}") != true
            }
        }
    }
}

struct NavigationRail: View {
    @ObservedObject var app: Pilot
    @ObservedObject var net: NetworkReview
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(nsImage: portGlyph()).foregroundColor(.blue).accessibilityHidden(true)
                Text("PortPilot").font(.headline)
            }.padding(.leading, 82).frame(height: 52)
            Button {
                NSApp.sendAction(#selector(PilotDelegate.goTo), to: NSApp.delegate, from: nil)
            } label: {
                HStack {
                    Label("Go to…", systemImage: "magnifyingglass")
                    Spacer()
                    Text("⇧⌘P").foregroundColor(.secondary).accessibilityHidden(true)
                }.frame(maxWidth: .infinity)
            }.buttonStyle(.bordered).help("Go to a destination (⇧⌘P)")
                .padding(.horizontal, 12).padding(.bottom, 10)
            VStack(alignment: .leading, spacing: 2) {
                ForEach([Workspace.connection, .changes, .devices, .thunderbolt, .directory], id: \.self) { room in
                    row(room.rawValue, room.symbol, app.room == room) { app.go(room) }
                }
            }.padding(.horizontal, 9)
            Divider().padding(.top, 9)
            if app.room == .devices {
                Sidebar(app: app).frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Explore").sectionHeading()
                        ForEach([NetworkPage.map, .traffic, .providers], id: \.self) { page in
                            let title = page == .providers ? "Sources" : page.rawValue
                            let icon = page == .providers ? "externaldrive.connected.to.line.below" : page == .traffic ? "waveform.path.ecg" : "network"
                            row(title, icon, app.room == .network && net.page == page) { app.openPage(page) }
                        }
                        ForEach([Workspace.security, .timeline]) { room in
                            row(room.rawValue, room.symbol, app.room == room) { app.go(room) }
                        }
                        Text("Environments").sectionHeading().padding(.top, 6)
                        row("Saved versions", "bookmark", app.room == .places) { app.go(.places) }
                        ForEach(app.environments) { place in
                            row(place.name, app.activePlace?.id == place.id ? "checkmark.circle" : "circle", false) {
                                app.activate(place)
                                app.go(.connection)
                            }
                        }
                    }.padding(.horizontal, 9)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Button { app.go(.places) } label: {
                        Label(app.environmentName, systemImage: "location").fontWeight(.medium).lineLimit(1)
                    }.buttonStyle(.plain).help("Show saved environments")
                    Spacer(minLength: 4)
                    Button { app.openSettings?() } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings").help("Settings (⌘,)")
                }
                if let reference = net.baseline?.date ?? app.activePlace?.date {
                    Text("Reference · " + app.stamp(reference)).font(.caption).foregroundColor(.secondary).lineLimit(2)
                } else {
                    Text("No reference selected").font(.caption).foregroundColor(.secondary)
                }
                MonitoringControl(app: app, net: net).padding(.top, 3)
            }.padding(14)
        }.background(surface).ignoresSafeArea()
    }
    func row(_ title: String, _ icon: String, _ active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon).frame(width: 18).foregroundColor(active ? .blue : .secondary)
                Text(title).lineLimit(1).fontWeight(active ? .semibold : .regular)
                Spacer(minLength: 0)
            }.padding(.horizontal, 10).frame(height: 30)
                .background(active ? Color.blue.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .overlay {
                    if active && contrast == .increased { RoundedRectangle(cornerRadius: 6).stroke(.primary) }
                }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : []).help(title)
    }
}
