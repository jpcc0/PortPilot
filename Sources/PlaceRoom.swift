import SwiftUI

struct PlaceRoom: View {
    @ObservedObject var app: Pilot
    @ObservedObject var network: NetworkReview
    @State private var group: UUID?
    @State private var editing = false
    @State private var remove = false
    @State private var name = ""
    @State private var label = ""
    @State private var note = ""
    @State private var tab = "Compare"
    @State private var expectedNetwork: NetworkSnapshot?
    @State private var expectedHardware: [Device] = []
    @State private var changed = false

    var suggested: SavedPlace? { app.book.suggestion(current: network.current, hardware: app.currentHardware) }
    var current: SavedPlace? {
        app.book.places.first { $0.id == app.highlightedProfile } ?? suggested ?? app.book.places.last
    }
    func prepare(_ existing: SavedPlace? = nil) {
        group = existing?.groupID
        name = existing?.name ?? ""
        label = existing?.label ?? ""
        note = existing?.note ?? ""
        expectedHardware = app.journal.live.map(\.device)
        expectedNetwork = network.current
        changed = false
        editing = true
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                WorkspacePicker(app: app)
                Spacer()
                HStack(spacing: 10) {
                    Text(network.selected?.id ?? "Hardware only").monospaced().foregroundColor(.secondary)
                    Button { prepare() } label: { Label("Save environment", systemImage: "plus") }.keyboardShortcut("s")
                }.padding(.horizontal, 8).frame(height: 32).portPilotToolbar()
            }.padding(.leading, 18).padding(.trailing, 18).frame(height: 52).background(surface)
            Divider()
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Saved versions").sectionHeading().padding(.top, 8)
                    List(Array(app.book.places.reversed()), selection: Binding(get: { current?.id }, set: { app.highlightedProfile = $0 })) { place in
                        VStack(alignment: .leading, spacing: 4) {
                            Label(place.name, systemImage: "bookmark").fontWeight(.medium).lineLimit(1)
                            Text(app.stamp(place.date)).font(.caption).foregroundColor(.secondary)
                        }.padding(.vertical, 5).tag(place.id)
                    }.listStyle(.sidebar)
                }.frame(width: 184).background(surface)
                Divider()
                if let item = current {
                    ScrollView { detail(item).padding(23).frame(maxWidth: .infinity, alignment: .leading) }
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "bookmark").font(.system(size: 36)).foregroundColor(.blue)
                        Text("Remember this setup").font(.title2.bold())
                        Text("Save the current accessories and selected network together. Compare your home, office or field setup when you return.")
                            .multilineTextAlignment(.center).foregroundColor(.secondary)
                        Button("Save environment…") { prepare() }.buttonStyle(.borderedProminent)
                    }.frame(maxWidth: 350).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            WorkspaceFooter(app: app)
        }.background(panel).ignoresSafeArea()
        .sheet(isPresented: $editing) { editor }
        .alert("Delete this saved version?", isPresented: $remove) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                if let current { app.deletePlace(current) }
            }
        } message: { Text("Other versions, hardware approvals and network baselines will be retained.") }
    }

    var editor: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Save current environment").font(.title2.bold())
            TextField("Home, Office or Home Lab", text: $name)
            TextField("Label for this location or route", text: $label)
            TextField("Private notes", text: $note)
            Text("\(expectedHardware.count) accessories  ·  \(expectedNetwork?.link.id ?? "No network")  ·  \(expectedNetwork?.infrastructure?.nodes.count ?? 0) mapped stations")
            Text("This stores the observed configuration locally, including names and addresses. Existing device approvals stay unchanged.").foregroundColor(.secondary)
            if changed { Text("The connection changed. Cancel and review it again.").foregroundColor(amber) }
            HStack {
                Spacer()
                Button("Cancel") { editing = false }.keyboardShortcut(.cancelAction)
                Button("Save version") {
                    guard expectedHardware == app.journal.live.map(\.device),
                          expectedNetwork?.link == network.current?.link,
                          expectedNetwork?.infrastructure == network.current?.infrastructure,
                          expectedNetwork?.services == network.current?.services else { changed = true; return }
                    app.savePlace(name, label: label, note: note, versionOf: group)
                    editing = false
                }.disabled(clean(name).isEmpty || app.problem != nil || app.loading || network.stale || changed)
                .keyboardShortcut(.defaultAction)
            }
        }.textFieldStyle(.roundedBorder).padding(22).frame(width: 455)
    }

    func detail(_ item: SavedPlace) -> some View {
        let changes = item.compare(network.current, journal: app.journal, hardwareAvailable: !app.loading && app.problem == nil)
        let match = item.reasons(network.current, live: app.currentHardware)
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(item.name).font(.headline).lineLimit(2)
                Spacer()
                if item.id != app.activePlace?.id || network.baselineID != nil {
                    Button("Use this version") { app.activate(item) }
                }
                Button("Save new version…") { prepare(item) }
                Button("Delete…") { remove = true }
            }
            if !item.label.isEmpty { Text(item.label).fontWeight(.medium) }
            if !item.note.isEmpty { Text(item.note).foregroundColor(.secondary).textSelection(.enabled) }
            if let likely = suggested {
                if likely.id == item.id {
                    Label("Possible match · " + match.joined(separator: ", "), systemImage: "link").foregroundColor(.blue)
                } else {
                    Button("Compare possible match · " + likely.name) { app.highlightedProfile = likely.id }.buttonStyle(.link)
                }
            }
            Text("Similar settings can be shared. A suggestion never approves a connection.").foregroundColor(.secondary)
            Picker("Environment section", selection: $tab) {
                ForEach(["Compare","Saved setup","Timeline"], id: \.self) { Text($0) }
            }.pickerStyle(.segmented).labelsHidden()
            if tab == "Compare" {
                if changes.isEmpty { Label("No differences observed", systemImage: "checkmark.circle") }
                ForEach(Array(changes.enumerated()), id: \.offset) { _, delta in
                    Text(delta.field).font(.headline)
                    Difference(old: delta.old, new: delta.new)
                }
            } else if tab == "Saved setup" {
                savedDetails(item)
            } else {
                savedHistory(item)
            }
        }
    }

    @ViewBuilder private func savedDetails(_ item: SavedPlace) -> some View {
                ForEach(item.records) { r in
                    let title = [r.name, r.device.functions, r.device.link ?? "Unavailable"].joined(separator: " · ")
                    Label(title, systemImage: r.device.symbol)
                }
                if let snapshot = item.network {
                    Divider()
                    Text(snapshot.link.kind + " · " + snapshot.link.id + " · " + snapshot.link.media).font(.headline)
                    Text("Gateway · " + snapshot.link.gateways.joined(separator: ", "))
                    Text("DNS · " + snapshot.link.dns.joined(separator: ", "))
                    ForEach(snapshot.infrastructure?.nodes ?? []) { station in
                        Text([station.name, station.role, station.availability ?? "Status unavailable"].joined(separator: " · "))
                    }
                }
    }

    @ViewBuilder private func savedHistory(_ item: SavedPlace) -> some View {
                Text("Observed since this version was saved").font(.headline)
                ForEach(app.book.history(app.journal, in: item.groupID).filter { $0.date >= item.date }) { event in
                    Button {
                        app.highlightedIncident = event.id
                        app.go(.timeline)
                    } label: {
                        HStack {
                            Label(event.title, systemImage: event.domain.icon)
                            Text(event.subject).foregroundColor(.secondary).lineLimit(1)
                            Spacer()
                            Text(app.stamp(event.date)).font(.caption)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
    }
}
