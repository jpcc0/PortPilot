import SwiftUI

struct WorkspaceFooter: View {
    @ObservedObject var app: Pilot
    var body: some View {
        HStack {
            Button { app.closeNetwork() } label: { Label("Devices", systemImage: "chevron.left") }
            Button("Network") { app.openNetwork() }
            Spacer()
            if app.demo {
                Label("Simulated data", systemImage: "play.rectangle.fill").foregroundColor(.blue)
                ScenarioMenu(app: app)
                Button("Exit sample") { app.live() }
            } else {
                if let warning = app.warning { Text(warning).lineLimit(1).help(warning).foregroundColor(amber) }
                Button("Try sample") { let room = app.room; app.sample(); app.go(room) }
            }
        }.padding(.horizontal, 16).frame(height: 43).background(surface)
    }
}

struct IncidentRoom: View {
    @ObservedObject var app: Pilot
    @ObservedObject var network: NetworkReview
    let security: Bool
    @State private var search = ""
    @FocusState private var searching: Bool
    @State private var category: Domain?
    @State private var priority: Importance?
    @State private var marked = false
    @State private var pending = false
    @State private var section = "Findings"
    @State private var useRange = false
    @State private var from = Date()
    @State private var through = Date()
    @State private var export: ExportSelection?
    private struct ExportSelection: Identifiable {
        let id = UUID()
        let report: TimelineReport
    }
    private var rows: [Incident] {
        app.book.history(app.journal).filter { row in
            if security && row.level == .info { return false }
            if let category = category, category != row.domain { return false }
            if let priority = priority, priority != row.level { return false }
            if marked && app.book.marks[row.id.uuidString]?.bookmark != true { return false }
            if pending && app.book.marks[row.id.uuidString]?.acknowledged == true { return false }
            if useRange && (row.date < from || row.date >= through.addingTimeInterval(60)) { return false }
            let fields = [row.subject, row.title, row.evidence, row.old, row.new, app.book.marks[row.id.uuidString]?.note ?? ""]
            return search.isEmpty || fields.joined(separator: " ").localizedCaseInsensitiveContains(search)
        }
    }
    var body: some View {
        let items = rows
        let current = items.first { $0.id == app.highlightedIncident } ?? items.first
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                WorkspacePicker(app: app)
                if security {
                    Picker("Section", selection: $section) {
                        ForEach(["Findings", "Identities", "Firmware"], id: \.self) { Text($0) }
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 256)
                } else {
                    Toggle("Time range", isOn: $useRange)
                }
                Spacer()
                if section == "Findings" {
                    TextField("Search evidence", text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 210)
                        .focused($searching)
                        .background(Button("") { searching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true))
                    Button {
                        export = ExportSelection(report: TimelineReport(entries: items, marks: app.book.marks, simulated: app.demo))
                    } label: { Label("Report", systemImage: "square.and.arrow.up") }.disabled(items.isEmpty)
                }
            }.padding(.leading, 82).padding(.trailing, 18).frame(height: 52).background(surface)
            Divider()
            if section == "Firmware" { firmwareList }
            else if section == "Identities" { identityList }
            else {
                controls
                if !security && useRange {
                    HStack {
                        DatePicker("From", selection: $from, displayedComponents: [.date,.hourAndMinute])
                        DatePicker("Through", selection: $through, displayedComponents: [.date,.hourAndMinute])
                        Spacer()
                    }.padding(.horizontal, 16).padding(.bottom, 10)
                }
                Divider()
                if let item = current {
                    GeometryReader { size in
                        HStack(spacing: 0) {
                            ScrollViewReader { proxy in
                                List(items, selection: Binding(get: { Optional(item.id) }, set: { app.highlightedIncident = $0 })) { entry in
                                    incidentLabel(entry).tag(entry.id).id(entry.id)
                                }.listStyle(.inset)
                                .onAppear { proxy.scrollTo(item.id) }
                                .onChange(of: app.highlightedIncident) { id in if let id = id { proxy.scrollTo(id) } }
                            }.frame(width: min(385, max(292, size.size.width * 0.35)))
                            Divider()
                            EvidenceSheet(app: app, entry: item).id(item.id)
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.circle").font(.largeTitle).foregroundColor(.secondary)
                        Text("No matching observations").font(.headline)
                        Text("Check your filters or return after a connection changes.").foregroundColor(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            WorkspaceFooter(app: app)
        }.background(panel).ignoresSafeArea()
        .sheet(item: $export) { selection in TimelineExport(report: selection.report) }
        .onAppear {
            through = Calendar.current.dateInterval(of: .minute, for: app.bookTime)?.start ?? app.bookTime
            from = through.addingTimeInterval(-86400)
        }
    }

    var controls: some View {
        HStack(spacing: 14) {
            Picker("Source", selection: $category) {
                Text("All sources").tag(nil as Domain?)
                ForEach(Domain.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }.labelsHidden().frame(width: 155)
            Picker("Priority", selection: $priority) {
                Text("All priorities").tag(nil as Importance?)
                ForEach(Importance.allCases.filter { !security || $0 != .info }, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }.labelsHidden().frame(width: 130)
            Toggle("Unacknowledged", isOn: $pending)
            Toggle("Bookmarks", isOn: $marked)
            Spacer()
            Button(security ? "Open timeline" : "Open security") { app.go(security ? .timeline : .security) }.buttonStyle(.link)
        }.padding(.horizontal, 16).frame(height: 44)
    }

    func incidentLabel(_ item: Incident) -> some View {
        let flag = app.book.marks[item.id.uuidString] ?? Mark()
        return HStack(alignment: .top, spacing: 9) {
            Image(systemName: item.domain.icon).font(.title3).frame(width: 22)
                .foregroundColor(item.level == .review && !flag.acknowledged ? amber : .blue)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(item.title).fontWeight(.semibold).lineLimit(1)
                    Spacer()
                    if flag.bookmark { Image(systemName: "bookmark.fill").accessibilityLabel("Bookmarked") }
                    if flag.acknowledged { Image(systemName: "checkmark.circle").accessibilityLabel("Acknowledged") }
                }
                Text(item.subject + "  ·  " + item.level.rawValue).lineLimit(1)
                Text(app.stamp(item.date)).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
        }.padding(.vertical, 6)
    }

    private var identityList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                Text("Accessory identities").font(.title2.bold())
                Text("Approval records a local preference. Descriptors can be copied. Check the connection and functions before approving a version.")
                    .foregroundColor(.secondary)
                if app.journal.records.isEmpty {
                    Label("No accessory history yet", systemImage: "cable.connector")
                }
                ForEach(app.journal.records.sorted { $0.last > $1.last }) { record in
                    Divider()
                    HStack(spacing: 14) {
                        Image(systemName: record.device.symbol).font(.title2).frame(width: 32)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(record.name).fontWeight(.semibold).lineLimit(2)
                            Text([record.connected ? "Connected" : "Disconnected", record.confidence.rawValue, record.device.functions].joined(separator: "  ·  "))
                            Text("Last seen " + app.stamp(record.last)).font(.callout).foregroundColor(.secondary)
                        }
                        Spacer()
                        if let saved = app.journal.baseline(record.id) {
                            VStack(alignment: .trailing, spacing: 4) {
                                Text(saved.name).lineLimit(1)
                                Text(record.connected && app.journal.approved(record.id) ? "Approved" : "Saved version")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                        Button("History") { app.navigate(record.id, to: .history) }
                        if record.connected {
                            Button("Review") { app.navigate(record.id, to: .changes) }
                        }
                    }
                }
            }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    var firmwareList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                Text("Reported versions").font(.title2.bold())
                Text("A USB revision may describe hardware. Check the vendor’s release notes before treating it as firmware.").foregroundColor(.secondary)
                ForEach(app.journal.live) { record in
                    Divider()
                    HStack {
                        Label(record.name, systemImage: record.device.symbol)
                        Spacer()
                        Text("USB revision").foregroundColor(.secondary)
                        Text(record.device.revision ?? "Unavailable").monospaced()
                        Button("History") { app.navigate(record.id, to: .history) }
                    }
                }
                if let map = network.inventory {
                    Text(network.mapOld ? "Historical network inventory" : "Infrastructure").font(.headline)
                    ForEach(map.nodes.filter { $0.id != "mac" }) { station in
                        Divider()
                        HStack {
                            Text(station.name)
                            Spacer()
                            Text(station.vendor ?? "Unknown vendor").foregroundColor(.secondary)
                            Text(station.firmware ?? "Unavailable").monospaced()
                            if let link = Advisory.url(station.vendor) { Link("Advisories", destination: link) }
                        }
                    }
                }
            }.padding(22)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Only built-in vendor pages are clickable, never a URL supplied by a device.
enum Advisory {
    static func url(_ vendor: String?) -> URL? {
        let sites = ["cisco":"https://sec.cloudapps.cisco.com/security/center/publicationListing.x",
                     "meraki":"https://sec.cloudapps.cisco.com/security/center/publicationListing.x",
                     "tailscale":"https://tailscale.com/security-bulletins",
                     "mikrotik":"https://mikrotik.com/supportsec",
                     "tp-link":"https://www.tp-link.com/us/press/security-advisory/"]
        return sites[vendor?.lowercased() ?? ""].flatMap(URL.init(string:))
    }
}

struct EvidenceSheet: View {
    @ObservedObject var app: Pilot
    let entry: Incident
    @State private var note = ""
    var mark: Mark { app.book.marks[entry.id.uuidString] ?? Mark() }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label(entry.domain.rawValue, systemImage: entry.domain.icon).foregroundColor(.blue)
                    Text("·")
                    Text(entry.level.rawValue).fontWeight(.medium).foregroundColor(entry.level == .review ? amber : .secondary)
                    Spacer()
                    Button { app.mark(entry.id) { $0.bookmark.toggle() } } label: {
                        Image(systemName: mark.bookmark ? "bookmark.fill" : "bookmark")
                    }.accessibilityLabel(mark.bookmark ? "Remove bookmark" : "Bookmark event")
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.title).font(.title2.bold())
                    Text(entry.subject + "  ·  " + app.stamp(entry.date)).foregroundColor(.secondary)
                }
                Difference(old: entry.old, new: entry.new)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Supporting evidence").font(.headline)
                    Text((app.demo && !entry.evidence.hasPrefix("Simulation") ? "Simulated · " : "") + entry.evidence).textSelection(.enabled)
                    Text("Confidence · " + entry.confidence).foregroundColor(.secondary)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Why it matters").font(.headline)
                    Text(entry.impact)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Next step").font(.headline)
                    Text(entry.advice)
                }
                Divider()
                HStack {
                    TextField("Private note", text: $note).textFieldStyle(.roundedBorder)
                    Button("Save note") { app.mark(entry.id) { $0.note = clean(note, limit: 500); note = $0.note } }.disabled(note == mark.note)
                }
                HStack {
                    if let record = app.journal.record(entry.recordID) {
                        Button("Review accessory") { app.navigate(record.id, to: record.connected ? .changes : .history) }
                    } else if entry.domain == .network || entry.domain == .infrastructure {
                        Button("Compare network") { app.go(.network); app.network.page = .changes }
                    }
                    Spacer()
                    Button(mark.acknowledged ? "Reopen" : "Acknowledge") { app.mark(entry.id) { $0.acknowledged.toggle() } }
                        .buttonStyle(.borderedProminent)
                }
                Text("Acknowledging a finding leaves approvals unchanged.").font(.caption).foregroundColor(.secondary)
            }.padding(23).frame(maxWidth: .infinity, alignment: .leading)
        }.onAppear { note = mark.note }
    }
}
