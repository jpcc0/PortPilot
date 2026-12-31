import SwiftUI
import UserNotifications

enum Workspace: String, CaseIterable, Identifiable {
    case devices = "Devices", network = "Network", security = "Security", places = "Environments", timeline = "Timeline"
    case connection = "Connection", changes = "Changes", directory = "Inventory"
    case thunderbolt = "Thunderbolt"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .thunderbolt: return "bolt.fill"
        case .directory: return "list.bullet.rectangle"
        case .connection: return "point.3.connected.trianglepath.dotted"
        case .changes: return "arrow.left.arrow.right"
        case .devices: return "laptopcomputer"
        case .network: return "network"
        case .security: return "shield.lefthalf.filled"
        case .places: return "bookmark"
        case .timeline: return "clock"
        }
    }
}

struct WorkspacePicker: View {
    @ObservedObject var app: Pilot
    var body: some View {
        Text(app.room.rawValue).font(.headline)
    }
}

extension Pilot {
    var bookTime: Date { demo ? max(time, network.clock, book.events.last?.date ?? .distantPast) : Date() }
    func persistBook() {
        book.registerJournal(journal)
        guard !demo, !transient, let store = bookStore else { return }
        let cutoff = retention > 0 ? Date().addingTimeInterval(-Double(retention)*86400) : .distantPast
        book.context?.prune(cutoff)
        book.trim(before: cutoff, hardware: journal)
        store.enqueue(book) { [weak self, weak store] in
            guard let self, let store, self.bookStore === store, !self.demo else { return }
            self.warning = "Unable to save incident history. Check disk space and permissions."
        }
    }
    func receiveLinks(_ rows: [LinkState]) {
        // Reconcile a batch before writing or notifying. A route switch may
        // update several interfaces and the primary DNS setting together.
        let before = book.events.count
        let date = network.clock
        book.observeLinks(rows, at: date)
        var changed = before != book.events.count
        for row in rows where row.id != network.selection && (row.primary || !row.addresses.isEmpty || book.previous(on: row.id) != nil) {
            let value = NetworkSnapshot(name: row.id, date: date, link: row, interfaces: book.activeInterfaces,
                                        environmentID: network.environmentID, sessionID: network.sessionID, linkDate: date)
            if recordSnapshot(value) { changed = true }
        }
        if let current = network.current, recordSnapshot(current) { changed = true }
        if changed { publishNetworkFindings(from: before) }
    }
    func receive(_ snapshot: NetworkSnapshot) {
        let before = book.events.count
        if recordSnapshot(snapshot) { publishNetworkFindings(from: before) }
    }
    private func recordSnapshot(_ snapshot: NetworkSnapshot) -> Bool {
        guard snapshot.environmentID == network.environmentID, snapshot.sessionID == network.sessionID else { return false }
        if book.context == nil { book.context = ReviewContext(environmentID: network.environmentID, sessionID: network.sessionID) }
        let previous = book.previous(on: snapshot.link.id)
        let baseline = referenceFor(snapshot)
        if let map = snapshot.infrastructure { book.context?.retain(map) }
        if let last = previous, last.sessionID == snapshot.sessionID, last.link == snapshot.link, last.attachment == snapshot.attachment,
           last.infrastructure == snapshot.infrastructure, last.interfaces == snapshot.interfaces,
           last.neighborDate == snapshot.neighborDate, last.neighbor == snapshot.neighbor, last.services == snapshot.services { return false }
        if snapshot.link.id == network.selection { checkStatus = nil }
        book.observeNetwork(snapshot, baseline: baseline)
        return true
    }
    private func publishNetworkFindings(from start: Int) {
        let first = book.events.dropFirst(start).first { $0.level == .review && book.canAlert($0, at: bookTime) }
        persistBook()
        statusUpdate?()
        if notify && !demo && !transient, let first = first {
            let content = UNMutableNotificationContent()
            content.title = "Network configuration changed"
            content.body = "Review the evidence in PortPilot."
            content.userInfo = ["incident": first.id.uuidString]
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "PortPilot.network", content: content, trigger: nil))
        }
    }
    func savePlace(_ name: String, label: String, note: String, versionOf: UUID? = nil) {
        let title = clean(name, limit: 60)
        guard !title.isEmpty, problem == nil, !loading, !network.stale else { return }
        let records = journal.live.map { item -> Record in
            var saved = item
            saved.device = item.device.archived
            return saved
        }
        book.registerJournal(journal)
        var context = book.context ?? ReviewContext()
        let group = versionOf ?? UUID()
        let available = context.currentReadings.filter { !$0.map.isOld(at: network.clock) }
        if context.environmentID != group {
            context.begin(group)
            for reading in available { context.retain(reading.map) }
        }
        var snapshot = network.current
        snapshot?.environmentID = group
        snapshot?.sessionID = context.sessionID
        if let map = snapshot?.infrastructure { context.retain(map) }
        let item = SavedPlace(name: title, label: clean(label, limit: 80), note: clean(note, limit: 500),
                              date: bookTime, network: snapshot, records: records,
                              environmentID: group, sessionID: context.sessionID)
        context.sourceReferences[item.id.uuidString] = context.currentReadings.filter { !$0.map.isOld(at: network.clock) }.map(\.id)
        context.versions[context.key] = item.id
        context.networks[context.key] = nil
        book.context = context
        network.configure(context, reference: item.network, invalidate: false)
        book.places.append(item)
        book.events.append(Incident(date: item.date, domain: .profile, level: .info, title: "Environment saved",
            subject: title, old: "Previous versions retained", new: "\(records.count) accessories · \(item.network?.link.id ?? "No interface")",
            evidence: "Explicit local action", confidence: "User reference", impact: "A comparison point has been recorded.",
            advice: "Review future changes. A matching profile does not approve a device.", profileID: item.id,
            environmentID: group, sessionID: context.sessionID))
        highlightedProfile = item.id
        persistBook()
    }
    func mark(_ id: UUID, _ update: (inout Mark) -> Void) {
        var value = book.marks[id.uuidString] ?? Mark()
        update(&value)
        book.marks[id.uuidString] = value
        persistBook()
    }
    func simulateHardware(_ mode: HardwareScenario) {
        guard demo else { return }
        // Free-form hardware changes have a separate timeline from the fixed v1 handoff.
        step = 46
        let date = bookTime.addingTimeInterval(1)
        var devices = DeskDemo.devices(0)
        switch mode {
        case .keyboard:
            let changed = DeskDemo.devices(30)[0]
            devices[0] = changed
        case .unplug: devices = []
        case .withoutDisk: devices.removeAll { $0.token == "ssd" }
        case .normal: break
        }
        journal.observe(devices, at: date)
        book.observeHardware(journal, at: date)
        if let first = journal.live.first { select(first) }
        statusUpdate?()
    }
}

enum HardwareScenario: String, CaseIterable {
    case keyboard = "Add keyboard interface", withoutDisk = "Disconnect SSD", unplug = "Disconnect dock", normal = "Reconnect original dock"
}

struct ScenarioMenu: View {
    @ObservedObject var app: Pilot
    var body: some View {
        Menu {
            Section("Hardware") {
                ForEach(HardwareScenario.allCases, id: \.self) { option in
                    Button(option.rawValue) { app.simulateHardware(option) }
                }
            }
            Section("Network") {
                if app.network.room == .lab {
                    Button("Miss a network check") { app.go(.connection); app.simulateRefresh(1) }
                }
                ForEach(Scenario.allCases, id: \.self) { choice in
                    Button(choice.rawValue) { app.network.reopenSample(); app.network.simulate(choice) }
                }
            }
        } label: {
            Text("Simulate").foregroundColor(.primary)
        }.menuStyle(.borderlessButton).fixedSize()
    }
}
