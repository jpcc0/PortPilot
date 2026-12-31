import SwiftUI

struct NavigationRail: View {
    @ObservedObject var app: Pilot
    @ObservedObject var net: NetworkReview
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(nsImage: portGlyph()).foregroundColor(.blue)
                Text("PortPilot").font(.headline)
            }.padding(.leading, 82).frame(height: 52)
            VStack(alignment: .leading, spacing: 2) {
                ForEach([Workspace.connection, .devices, .thunderbolt, .changes, .directory], id: \.self) { room in
                    row(room.rawValue, room.symbol, app.room == room) { app.go(room) }
                }
            }.padding(.horizontal, 9)
            if app.room == .devices {
                Sidebar(app: app).frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Environments").sectionHeading()
                        ForEach(app.environments) { place in
                            row(place.name, app.activePlace?.id == place.id ? "checkmark.circle" : "circle", false) {
                                app.activate(place)
                                app.go(.connection)
                            }
                        }
                        row("Saved versions", "bookmark", app.room == .places) { app.go(.places) }
                        Text("Explore").sectionHeading()
                        ForEach([NetworkPage.map, .traffic, .providers], id: \.self) { page in
                            let title = page == .providers ? "Sources" : page.rawValue
                            let icon = page == .providers ? "externaldrive.connected.to.line.below" : page == .traffic ? "waveform.path.ecg" : "network"
                            row(title, icon, app.room == .network && net.page == page) { app.openPage(page) }
                        }
                        ForEach([Workspace.security, .timeline]) { room in
                            row(room.rawValue, room.symbol, app.room == room) { app.go(room) }
                        }
                    }.padding(.horizontal, 9)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                MonitoringControl(app: app, net: net)
                Button { app.go(.places) } label: {
                    Label(app.environmentName, systemImage: "location").fontWeight(.medium).lineLimit(1)
                }.buttonStyle(.plain)
                if let reference = net.baseline?.date ?? app.activePlace?.date {
                    Text("Reference · " + app.stamp(reference)).font(.caption).foregroundColor(.secondary).lineLimit(2)
                } else {
                    Text("No reference selected").font(.caption).foregroundColor(.secondary)
                }
            }.padding(14)
        }.background(surface).ignoresSafeArea()
    }
    func row(_ title: String, _ icon: String, _ active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon).frame(width: 18).foregroundColor(.blue)
                Text(title).lineLimit(1).fontWeight(active ? .semibold : .regular)
                Spacer(minLength: 0)
            }.padding(.horizontal, 10).frame(height: 30)
                .background(active ? Color.blue.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : []).help(title)
    }
}
