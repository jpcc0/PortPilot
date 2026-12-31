import SwiftUI

struct WorkspaceFooter: View {
    @ObservedObject var app: Pilot
    var body: some View {
        HStack {
            if app.demo {
                Label("Simulated data", systemImage: "play.rectangle.fill").foregroundColor(.blue)
                Spacer()
                ScenarioMenu(app: app)
                Button("Use this Mac") { app.live() }
            } else {
                if let warning = app.warning { Text(warning).lineLimit(1).help(warning).foregroundColor(amber) }
                Spacer()
                Button("Try sample lab") { app.tryLab() }
            }
        }.padding(.horizontal, 16).frame(height: 41).background(surface)
    }
}

private enum HistoryScope: String, CaseIterable {
    case current = "Current environment", all = "All environments", unassigned = "Unassigned"
}

struct IncidentRoom: View {
    @ObservedObject var app: Pilot
    @ObservedObject var network: NetworkReview
    let security: Bool
    @State private var search = ""
    @FocusState private var searching: Bool
    @State private var scope = HistoryScope.current
    @State private var category: Domain?
    @State private var priority: Importance?
    @State private var marked = false
    @State private var pending = false
    @State private var section = "Findings"
    @State private var useRange = false
    @State private var from = Date()
    @State private var through = Date()
    @State private var filtering = false
    @State private var policy = false
    @State private var export: ExportSelection?
    private struct ExportSelection: Identifiable {
        let id = UUID()
        let report: TimelineReport
    }
    private var history: [Incident] {
        switch scope {
        case .all: return app.book.history(app.journal)
        case .current: return app.book.history(app.journal, in: app.book.context?.environmentID)
        case .unassigned: return app.book.history(app.journal, in: nil)
        }
    }

    private var filtered: Bool { marked || pending || useRange || category != nil || priority != nil }

    private func visible(_ row: Incident) -> Bool {
        if security && row.level == .info { return false }
        if let category, category != row.domain { return false }
        if let priority, priority != row.level { return false }
        if marked && app.book.marks[row.id.uuidString]?.bookmark != true { return false }
        if pending && app.book.marks[row.id.uuidString]?.acknowledged == true { return false }
        if useRange && (row.date < from || row.date >= through.addingTimeInterval(60)) { return false }
        let fields = [row.subject, row.title, row.evidence, row.old, row.new, app.book.marks[row.id.uuidString]?.note ?? ""]
        return search.isEmpty || fields.joined(separator: " ").localizedCaseInsensitiveContains(search)
    }

    var body: some View {
        let all = history
        let items = all.filter(visible)
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                WorkspacePicker(app: app)
                if security {
                    Picker("Section", selection: $section) {
                        ForEach(["Findings", "Identities", "Firmware"], id: \.self) { Text($0) }
                    }.labelsHidden().pickerStyle(.segmented).fixedSize()
                }
                Spacer(minLength: 0)
                if section == "Findings" {
                    HStack(spacing: 8) {
                        TextField("Search evidence", text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 226)
                            .focused($searching)
                            .background(Button("") { searching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true))
                        Button { showReport(items) } label: {
                            Label("Report", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
                        }.disabled(items.isEmpty).help("Preview redacted PDF or JSON")
                    }.padding(.horizontal, 8).frame(height: 32).portPilotToolbar()
                }
            }.padding(.horizontal, 18).frame(height: 52).background(surface)
            Divider()
            if section == "Firmware" { firmwareList }
            else if section == "Identities" { identityList }
            else {
                controls(items.count)
                Divider()
                if let item = items.first(where: { $0.id == app.highlightedIncident }) ?? items.first {
                    browser(item, all: all, items: items)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: search.isEmpty && !filtered ? "clock" : "line.3.horizontal.decrease.circle")
                            .font(.largeTitle).foregroundColor(.secondary)
                        Text("No matching observations").font(.headline)
                        if filtered || !search.isEmpty {
                            Button("Clear filters") { clear() }
                        } else {
                            Text("Future changes will appear here. Switch to all environments to see earlier activity.")
                                .foregroundColor(.secondary).multilineTextAlignment(.center)
                        }
                    }.padding().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            WorkspaceFooter(app: app)
        }.background(panel).ignoresSafeArea()
        .sheet(item: $export) { selection in TimelineExport(report: selection.report) }
        .onAppear {
            through = Calendar.current.dateInterval(of: .minute, for: app.bookTime)?.start ?? app.bookTime
            from = through.addingTimeInterval(-86400)
            if let id = app.highlightedIncident, let match = app.book.history(app.journal).first(where: { $0.id == id }),
               match.environmentID != app.book.context?.environmentID { scope = .all }
            requested(app.securitySection)
        }.onChange(of: app.securitySection) { requested($0) }
    }

    private func browser(_ item: Incident, all: [Incident], items: [Incident]) -> some View {
        let groups = IncidentGroup.ordered(all)
        let ids = Set(items.map(\.id))
        let shown = groups.reversed().compactMap { $0.matching(ids) }
        let nearby = groups.first { $0.entries.contains { $0.id == item.id } }?.entries ?? []
        return GeometryReader { size in
            HStack(spacing: 0) {
                ScrollViewReader { proxy in
                    List(selection: Binding(get: { Optional(item.id) }, set: { app.highlightedIncident = $0 })) {
                        ForEach(shown) { group in
                            Section {
                                ForEach(group.entries.reversed()) { entry in
                                    incidentLabel(entry).tag(entry.id).id(entry.id)
                                }
                            } header: {
                                if group.entries.count > 1 {
                                    Text("\(group.entries.count) nearby events")
                                }
                            }
                        }
                    }.listStyle(.inset)
                    .onAppear { proxy.scrollTo(item.id) }
                    .onChange(of: app.highlightedIncident) { id in if let id { proxy.scrollTo(id) } }
                }.frame(width: min(355, max(245, size.size.width * 0.36)))
                Divider()
                EvidenceSheet(app: app, entry: item, nearby: nearby) { row in
                    clear()
                    app.highlightedIncident = row.id
                    if security && row.level == .info { app.go(.timeline) }
                }.id(item.id)
            }
        }
    }

    private func showReport(_ items: [Incident]) {
        export = ExportSelection(report: TimelineReport(entries: items, marks: app.book.marks, simulated: app.demo))
    }
    private func requested(_ value: String?) {
        guard let value else { return }
        section = value == "Report" ? "Findings" : value
        if value == "Report" { showReport(history.filter(visible)) }
        app.securitySection = nil
    }
    private func clear() {
        search = ""
        category = nil
        priority = nil
        useRange = false
        pending = false
        marked = false
    }

    private func controls(_ count: Int) -> some View {
        HStack(spacing: 14) {
            Menu {
                Picker("History", selection: $scope) {
                    ForEach(HistoryScope.allCases, id: \.self) { option in Text(option.rawValue).tag(option) }
                }.labelsHidden()
            } label: {
                Label(scope.rawValue, systemImage: "folder")
            }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("History · " + scope.rawValue)
            Button { filtering.toggle() } label: {
                Label(filtered ? "Filtered" : "Filter", systemImage: filtered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            }.popover(isPresented: $filtering) { filters }
            Text("\(count) events").font(.callout).foregroundColor(.secondary)
            Spacer()
            Button { policy.toggle() } label: {
                if app.book.policy.maintenance(at: app.bookTime) {
                    Label("Maintenance", systemImage: "wrench.and.screwdriver")
                } else {
                    Label("Alerts", systemImage: app.book.policy.notifications ? "bell" : "bell.slash")
                }
            }.popover(isPresented: $policy) { CasePolicyView(app: app) }
        }.padding(.horizontal, 15).frame(height: 42)
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Filter observations").font(.headline)
            Picker("Source", selection: $category) {
                Text("All sources").tag(nil as Domain?)
                ForEach(Domain.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }
            Picker("Priority", selection: $priority) {
                Text("All priorities").tag(nil as Importance?)
                ForEach(Importance.allCases.filter { !security || $0 != .info }, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
            }
            Toggle("Unacknowledged", isOn: $pending)
            Toggle("Bookmarks", isOn: $marked)
            Toggle("Time range", isOn: $useRange)
            if useRange {
                DatePicker("From", selection: $from, displayedComponents: [.date,.hourAndMinute])
                DatePicker("Through", selection: $through, displayedComponents: [.date,.hourAndMinute])
                if through < from { Text("Choose an end after the start.").foregroundColor(amber) }
            }
            HStack {
                Button("Reset") { clear() }
                Spacer()
                Button("Done") { filtering = false }.keyboardShortcut(.defaultAction)
            }
        }.padding(16).frame(width: 322)
    }

    private func environment(_ id: UUID?) -> String {
        guard let id else { return "Unassigned" }
        return app.book.places.last(where: { $0.groupID == id })?.name ?? "Former environment"
    }

    private func incidentLabel(_ item: Incident) -> some View {
        let flag = app.book.marks[item.id.uuidString] ?? Mark()
        let summary = scope == .all ? environment(item.environmentID) : item.level.rawValue
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: item.domain.icon).font(.title3).frame(width: 21)
                .foregroundColor(item.level == .review && !flag.acknowledged ? amber : .secondary)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(item.title).fontWeight(.semibold).lineLimit(2)
                    Spacer(minLength: 0)
                    if flag.bookmark { Image(systemName: "bookmark.fill").accessibilityLabel("Bookmarked") }
                    if flag.acknowledged { Image(systemName: "checkmark.circle").accessibilityLabel("Acknowledged") }
                }
                Text(item.subject + "  ·  " + summary).lineLimit(1)
                Text(app.stamp(item.date)).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
        }.padding(.vertical, 5).accessibilityElement(children: .combine)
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

private struct CasePolicyView: View {
    @ObservedObject var app: Pilot
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Alerts · " + app.environmentName).font(.headline).lineLimit(2)
            Toggle("Allow alerts for this environment", isOn: Binding(
                get: { app.book.policy.notifications },
                set: { app.book.policy.notifications = $0; app.persistBook() }
            ))
            if app.demo { Text("Notifications are never sent from a sample.") }
            else if !app.notify { Text("Notifications are off for the app. Enable them in PortPilot Settings.") }
            Divider()
            Text("Expected maintenance").fontWeight(.medium)
            Text("Record changes and silence alerts here while you work. Approvals stay unchanged.")
                .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            if let until = app.book.policy.maintenanceUntil, until > app.bookTime {
                Text("Until " + app.stamp(until)).monospacedDigit()
                Button("End maintenance") { maintenance(nil) }
            } else {
                HStack {
                    Button("15 minutes") { maintenance(900) }
                    Button("1 hour") { maintenance(3600) }
                    Button("4 hours") { maintenance(14400) }
                }
            }
        }.padding(16).frame(width: 314)
    }

    private func maintenance(_ duration: TimeInterval?) {
        app.book.policy.maintenanceUntil = duration.map { app.bookTime.addingTimeInterval($0) }
        app.persistBook()
    }
}

private struct EvidenceSheet: View {
    @ObservedObject var app: Pilot
    let entry: Incident
    let nearby: [Incident]
    let inspect: (Incident) -> Void
    @State private var note = ""
    @State private var report = false
    private var mark: Mark { app.book.marks[entry.id.uuidString] ?? Mark() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Label(entry.domain.rawValue, systemImage: entry.domain.icon).foregroundColor(.secondary)
                    Text("·")
                    Text(entry.level.rawValue).fontWeight(.medium).foregroundColor(entry.level == .review ? amber : .secondary)
                    Spacer()
                    if entry.level != .info { snoozeMenu }
                    Button { app.mark(entry.id) { $0.bookmark.toggle() } } label: {
                        Image(systemName: mark.bookmark ? "bookmark.fill" : "bookmark")
                    }.accessibilityLabel(mark.bookmark ? "Remove bookmark" : "Bookmark event")
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.title).font(.title3.bold())
                    Text(entry.subject + "  ·  " + app.stamp(entry.date)).foregroundColor(.secondary)
                    if entry.maintenance == true {
                        Label("During expected maintenance", systemImage: "wrench.and.screwdriver")
                    }
                    if let until = app.book.snoozedUntil(entry, at: app.bookTime) {
                        Label("Snoozed until " + app.stamp(until), systemImage: "bell.slash")
                    }
                }
                Difference(old: entry.old, new: entry.new)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Why it matters").font(.headline)
                    Text(entry.impact)
                    Text("Next step").font(.headline).padding(.top, 6)
                    Text(entry.advice)
                }
                HStack(spacing: 10) {
                    if let record = app.journal.record(entry.recordID) {
                        Button("Review accessory") { app.navigate(record.id, to: record.connected ? .changes : .history) }
                    } else if (entry.domain == .network || entry.domain == .infrastructure) &&
                                entry.environmentID == app.book.context?.environmentID {
                        Button("Compare network") { app.go(.network); app.network.page = .changes }
                    }
                    Spacer(minLength: 0)
                    Button(mark.acknowledged ? "Reopen" : "Acknowledge") { app.mark(entry.id) { $0.acknowledged.toggle() } }
                        .buttonStyle(.borderedProminent)
                }
                Text("Acknowledging leaves approvals unchanged.").font(.caption).foregroundColor(.secondary)
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    Text("Supporting evidence").font(.headline)
                    Text((app.demo && !entry.evidence.hasPrefix("Simulation") ? "Simulated · " : "") + entry.evidence).textSelection(.enabled)
                    Text("Confidence · " + entry.confidence).foregroundColor(.secondary)
                    if let date = entry.sourceDate {
                        Text("Observed " + app.stamp(date)).foregroundColor(.secondary)
                    }
                }
                if nearby.count > 1 { chronology }
                VStack(alignment: .leading, spacing: 11) {
                    Divider()
                    HStack {
                        TextField("Private note", text: $note).textFieldStyle(.roundedBorder)
                        Button("Save note") { app.mark(entry.id) { $0.note = clean(note, limit: 500); note = $0.note } }
                            .disabled(note == mark.note)
                    }
                    Button { report = true } label: {
                        Label("Report this incident…", systemImage: "square.and.arrow.up")
                    }
                }
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
        }.onAppear { note = mark.note }
        .sheet(isPresented: $report) {
            TimelineExport(report: TimelineReport(entries: Array(nearby.reversed()), marks: app.book.marks, simulated: app.demo))
        }
    }

    private var chronology: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Incident timeline").font(.headline)
            Text("Nearby readings from this session. Timing alone cannot establish a cause.")
                .font(.callout).foregroundColor(.secondary)
            ForEach(nearby) { row in
                Button { inspect(row) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(clock(row.date)).monospacedDigit().foregroundColor(.secondary)
                        Image(systemName: row.domain.icon).frame(width: 18)
                        Text(row.title).fontWeight(row.id == entry.id ? .semibold : .regular).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundColor(row.id == entry.id ? .primary : .blue)
                    .disabled(row.id == entry.id)
                    .accessibilityLabel(app.stamp(row.date) + " " + row.subject + " " + row.title)
            }
        }
    }

    private func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        if app.demo { formatter.timeZone = TimeZone(secondsFromGMT: 0) }
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    private var snoozeMenu: some View {
        Menu {
            Button("15 minutes") { snooze(900) }
            Button("1 hour") { snooze(3600) }
            Button("24 hours") { snooze(86400) }
            if app.book.snoozedUntil(entry, at: app.bookTime) != nil {
                Divider()
                Button("Resume alerts") { snooze(nil) }
            }
        } label: {
            Label("Snooze", systemImage: "bell.slash")
        }.fixedSize().help("Silence this finding in its environment")
    }
    private func snooze(_ duration: TimeInterval?) {
        let until = duration.map { app.bookTime.addingTimeInterval($0) }
        app.book.snooze(entry, until: until)
        app.persistBook()
    }
}
