import SwiftUI
import CryptoKit
import UserNotifications

enum Pane: String, CaseIterable { case overview = "Overview", changes = "Changes", check = "Port check", history = "History" }
enum Dialog: String, Identifiable {
    case approve, alias, port, report, blackbox, clear, forget, revoke, eject
    var id: String { rawValue }
}

final class Pilot: ObservableObject {
    @Published var journal = Journal()
    @Published var room: Workspace = .connection
    @Published var highlightedDevice: String?
    @Published var securitySection: String?
    @Published var savedView = false
    @Published var portFocus = PortFace.Focus.station("mac")
    @Published var checkStatus: CheckOutcome?
    @Published var inspectingChange = false
    var labID: UUID?
    var officeID: UUID?
    @Published var book = Casebook()
    @Published var highlightedIncident: UUID?
    @Published var highlightedProfile: UUID?
    var showingNetwork: Bool { room == .network }
    var bookStore: IncidentStore?
    let network = NetworkReview()
    let replay = ReplayBuffer()
    let thunderbolt = ThunderboltSession()

    func go(_ workspace: Workspace) {
        if workspace != .network && network.browsing { network.setBrowsing(false) }
        if workspace != .devices { network.reopenSample() }
        if workspace == .changes { savedView = false }
        room = workspace
    }
    func openPage(_ page: NetworkPage) {
        go(.network)
        network.page = page
    }
    func openNetwork() {
        go(.network)
        if let name = selected?.device.networks.first, network.rows.contains(where: { $0.id == name }),
           network.inventory == nil { network.select(name) }
    }
    func closeNetwork() {
        go(.devices)
        network.dismissWorkspace()
    }
    @Published var selection: UUID? { didSet {
        if oldValue != selection { chosen = nil; reveal = false; pane = .overview }
    }}
    @Published var demo = false
    @Published var step = 0
    @Published var pane: Pane = .overview
    @Published var inspector = true
    @Published var table = false
    @Published var search = ""
    @Published var chosen: UUID?
    @Published var dialog: Dialog?
    @Published var reveal = false
    @Published var message: String?
    @Published var problem: String?
    @Published var warning: String?
    @Published var loading = false
    @Published var draft = ""
    @Published var ejecting = false
    private(set) var ejectTarget: Device?
    private var approving: [Device] = []
    weak var seeChangesButton: NSButton?
    @Published var reference: Revision?
    @Published var unplugged = false
    @Published var replugged: UUID?
    @Published var showInternal = false
    @Published var showCount = true
    @Published var retention = 90
    @Published var notify = false
    @Published var rootsClosed = Set<String>()
    @Published var expanded = Set<UUID>()
    @Published var closed = Set<UUID>()
    private var serials = [String: String]()
    @Published var cadence = RefreshCadence.regular
    @Published var lastHardware: Date?
    @Published var showingWindow = false
    var schedule = RefreshSchedule()
    var watchTimer: Timer?
    var firstAttempt: Date?
    var returnCheck: Date?
    private var checkpoint: Date?
    private var monitor: Inventory?
    private var key: SymmetricKey?
    private var store: LocalStore?
    private var lease: HistoryLease?
    var openExisting: (() -> Void)?
    var ownsHistory: Bool { lease != nil }
    private var gate = ReviewGate()
    private(set) var transient = false
    private var lastDevices = [Device]()
    private var previousSelection: UUID?
    private var timer: Timer?
    var statusUpdate: (() -> Void)?
    var openSettings: (() -> Void)?
    var showWindow: (() -> Void)?
    var selected: Record? { journal.record(selection) }
    var revision: Revision? {
        guard let id = selection else { return nil }
        return journal.revisions.first { $0.id == chosen } ?? journal.baseline(id)
    }
    var changes: [Finding] {
        guard let id = selection else { return [] }
        return journal.findings(for: id, against: chosen == nil ? nil : revision)
    }
    var reviewRoots: [Record] {
        guard problem == nil && !loading else { return [] }
        return journal.live.filter { r in r.parent == nil && journal.findings(for: r.id).contains(where: { $0.actionable }) }
    }
    var time: Date { demo ? journal.now : Date() }
    var serial: String? { selected.flatMap { serials[$0.device.token] } }
    var path: [UUID] {
        var result: [UUID] = []
        var current = selected
        while let r = current, !result.contains(r.id) {
            result.insert(r.id, at: 0)
            current = journal.record(r.parent)
        }
        return result
    }
    var filtered: [Record] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return journal.live }
        return journal.live.filter { r in
            let d = r.device
            let fields = [r.name, d.name, d.vendor, d.path, d.functions, d.transport, d.controller,
                          journal.labels[d.path] ?? "", d.hexIDs] + d.ports + d.interfaces + d.networks + d.kinds.map(\.rawValue)
            return fields.joined(separator: " ").localizedCaseInsensitiveContains(q)
        }
    }

    func start(demonstration: Bool, temporary: Bool = false) {
        transient = temporary
        replay.onRate = { [weak self] in self?.statusUpdate?() }
        network.onReference = { [weak self] id in
            guard let self, let key = self.book.context?.key else { return }
            self.checkStatus = nil
            self.savedView = false
            self.book.context?.networks[key] = id
            self.persistBook()
        }
        network.onSession = { [weak self] id in
            self?.checkStatus = nil
            self?.book.context?.sessionID = id
            self?.persistBook()
        }
        network.onMap = { [weak self] map in
            guard let self, let date = map.date else { return false }
            let newer = self.book.context?.currentReadings.contains { $0.map.sharesScope(with: map) && $0.date > date } == true
            self.book.context?.retain(map)
            self.persistBook()
            return !newer
        }
        network.onObservation = { [weak self] snapshot in self?.receive(snapshot) }
        network.onLinks = { [weak self] rows in self?.receiveLinks(rows) }
        if demonstration { sample() } else { live() }
    }
    func settings() {
        guard !transient, !demo else { return }
        let prefs = UserDefaults.standard
        prefs.set(showInternal, forKey: "internal")
        prefs.set(showCount, forKey: "count")
        prefs.set(retention, forKey: "retention")
        prefs.set(notify, forKey: "notifications")
        statusUpdate?()
        if !loading { monitor?.refresh() }
    }
    func requestNotifications(_ enabled: Bool) {
        guard !demo && !transient else { return }
        if !enabled { notify = false; settings(); return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] allowed, _ in
            DispatchQueue.main.async {
                guard let self, !self.demo, !self.transient else { return }
                self.notify = allowed
                self.settings()
                if !allowed { self.warning = "Notifications denied. Allow PortPilot in System Settings → Notifications." }
            }
        }
    }
    func live() {
        #if TESTING
        LiveAccess.check()
        #endif
        var acquired = lease
        if !transient && acquired == nil {
            do {
                let directory = try LocalStore.userStore().url.deletingLastPathComponent()
                acquired = try HistoryLease(directory: directory)
            } catch HistoryLease.Failure.busy {
                openExisting?()
                return
            } catch {
                // A read-only home directory must not prevent live monitoring.
            }
        }
        reset()
        lease = acquired
        demo = false
        room = .connection
        if !transient {
            let prefs = UserDefaults.standard
            prefs.register(defaults: ["count": true, "retention": 90])
            showInternal = prefs.bool(forKey: "internal")
            showCount = prefs.bool(forKey: "count")
            retention = prefs.integer(forKey: "retention")
            notify = prefs.bool(forKey: "notifications")
            cadence = .stored(prefs.integer(forKey: "localRefreshSeconds"))
        }
        loading = true
        if !transient && !ownsHistory { warning = "History is unavailable. Monitoring in memory only." }
        if ownsHistory {
            do {
                let destination = try LocalStore.userStore()
                journal = try destination.read()
                store = destination
                if !journal.records.isEmpty { journal.gap(at: Date(), reason: "Monitoring resumed after time away") }
            } catch { warning = "History could not be loaded. Original preserved. Using memory only." }
            key = LocalStore.installKey()
            if key == nil { warning = "Keychain unavailable. Serial matching is off. Unlock your keychain and relaunch." }
        }
        if let store = store {
            let file = IncidentStore(url: store.url.deletingLastPathComponent().appendingPathComponent("incidents-v1.json"))
            do { book = try file.read(); bookStore = file }
            catch { warning = "Incident history could not be loaded. Original preserved. New observations are temporary." }
        }
        firstAttempt = Date()
        network.enter(demo: false, preferred: nil, persist: ownsHistory)
        startContext()
        startMonitoring()
        monitor = Inventory()
        monitor?.start { [weak self] result in
            guard let self = self else { return }
            self.loading = false
            switch result {
            case .success(let devices):
                guard let observed = self.monitor?.observed else { return }
                guard !self.cadence.expired(observed, now: Date()) else {
                    self.missedHardware("Hardware check overdue. Showing the last known devices.")
                    return
                }
                let same = self.lastHardware != nil && self.problem == nil && self.lastDevices == devices &&
                    self.journal.live.count == devices.filter { self.showInternal || !$0.internalDevice }.count
                self.problem = nil
                self.lastHardware = observed
                self.lastDevices = devices
                if same {
                    // A heartbeat can advance last seen without rewriting unchanged history or issuing alerts.
                    var state = self.journal
                    for i in state.records.indices where state.records[i].connected { state.records[i].last = observed }
                    self.journal = state
                    if observed.timeIntervalSince(self.checkpoint ?? .distantPast) >= 300 { self.save() }
                } else {
                    self.reconcile(devices, at: observed)
                }
            case .failure(let error):
                self.missedHardware(error.localizedDescription)
            }
        }
    }
    func missedHardware(_ reason: String) {
        guard !demo else { return }
        let firstMiss = problem == nil
        problem = reason
        loading = false
        if firstMiss { gap("Inventory unavailable") }
    }
    func stop() {
        thunderbolt.reset()
        if monitoring && !demo && !transient && lastHardware != nil { save() }
        stopMonitoring()
        go(.devices)
        replay.reset()
        network.leave()
        monitor?.stop()
        monitor = nil
        timer?.invalidate()
        do { try bookStore?.flush() }
        catch { warning = "Unable to save incident history. Check disk space and permissions." }
        lease = nil
    }
    func gap(_ reason: String) {
        guard !demo else { return }
        if reason == "Mac went to sleep" {
            thunderbolt.reset()
            guard monitoring else { return }
            stopMonitoring()
            replay.gap()
            network.pause()
            monitor?.pause()
            problem = "Waiting for a hardware check after sleep."
            loading = false
        }
        journal.gap(at: Date(), reason: reason)
        save()
    }
    func wake() {
        guard !demo, monitor != nil else { return }
        if room == .thunderbolt && showingWindow { thunderbolt.refresh(demo: false) }
        firstAttempt = Date()
        returnCheck = firstAttempt
        startMonitoring()
        network.resume()
        monitor?.resume()
    }
    func refresh() {
        guard !demo, monitoring else { return }
        network.refresh()
        monitor?.refresh()
    }
    private func reconcile(_ devices: [Device], at observed: Date) {
        let visible = devices.filter { showInternal || !$0.internalDevice }
        serials = [:]
        for d in visible { if let value = d.serial { serials[d.token] = clean(value) } }
        journal.observe(visible, at: observed, key: key)
        if selected == nil {
            let previous = previousSelection.flatMap { journal.record($0) }
            select(previous?.connected == true ? previous : journal.live.first { $0.parent == nil })
        }
        updated()
    }
    private func updated() {
        if let base = reference, let first = base.records.first(where: { $0.id == base.root }) {
            if journal.record(first.id)?.connected != true ||
                journal.events.contains(where: { $0.recordID == first.id && $0.action == .disconnected && $0.utc > base.date }) {
                unplugged = true
            }
            if unplugged {
                let candidates = journal.live.filter { $0.device.fingerprint == first.device.fingerprint && $0.device.digest == first.device.digest }
                replugged = candidates.count == 1 ? candidates[0].id : nil
            }
        }
        book.observeHardware(journal, at: time)
        let alerts = gate.alerts(journal, mutedAt: book.muted) { [book, journal, time] change in
            book.permitsFinding(change, in: journal, at: time)
        }
        if !demo && !transient && notify && book.permitsNotifications(at: time) {
            for id in alerts {
                let content = UNMutableNotificationContent()
                content.title = "Review an accessory"
                content.body = "Open PortPilot to check the observed connection."
                content.userInfo = ["record": id.uuidString]
                UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id.uuidString, content: content, trigger: nil))
            }
        }
        save()
    }
    private func reset() {
        stop()
        // A sample entered from a live window must match a fresh sample
        // launch. A persistent live session reloads its own defaults in live().
        showCount = true
        showInternal = false
        notify = false
        retention = 90
        draft = ""
        dialog = nil
        securitySection = nil
        highlightedDevice = nil
        labID = nil
        officeID = nil
        checkStatus = nil
        savedView = false
        portFocus = .station("mac")
        inspectingChange = false
        lastHardware = nil
        firstAttempt = nil
        returnCheck = nil
        checkpoint = nil
        cadence = .regular
        store = nil
        bookStore = nil
        book = Casebook()
        highlightedIncident = nil
        highlightedProfile = nil
        key = nil
        lastDevices = []
        serials = [:]
        journal = Journal()
        reference = nil
        selectedReset()
        message = nil; problem = nil; warning = nil; loading = false
        gate = ReviewGate()
        search = ""; table = false; closed = []; expanded = []; rootsClosed = []
    }
    func selectedReset() {
        selection = nil
        pane = .overview
        chosen = nil
        unplugged = false; replugged = nil
    }
    func sample() {
        if !demo, let store = bookStore {
            // Don't discard the only in-memory copy when the previous write
            // failed. Retry once so correcting disk space and trying again works.
            do { try store.flush() }
            catch {
                persistBook()
                do { try store.flush() }
                catch {
                    warning = "Couldn’t save incident history. Check disk space and permissions before switching to the sample."
                    return
                }
            }
        }
        if !demo { previousSelection = selection }
        ejectTarget = nil; approving = []
        reset()
        demo = true
        step = 0
        DeskDemo.advance(&journal, to: 0)
        for (port, label) in zip(ThunderboltReport.sample().ports, ["Rear left", "Rear center", "Rear right"]) {
            journal.labels[port.id] = label
        }
        select(journal.live.first)
        book.observeHardware(journal, at: time)
        network.enter(demo: true, preferred: nil, persist: false)
        startContext()
        statusUpdate?()
    }
    var nextTitle: String {
        switch step {
        case 0: return "Save baseline"
        case 10: return "Simulate changes"
        case 30: return "Disconnect serial"
        case 42: return "Reconnect serial"
        default: return "Restart sample"
        }
    }
    func advance() {
        switch step {
        case 0: step = 10
        case 10: step = 30
        case 30: step = 42
        case 42: step = 45
        default: sample(); return
        }
        DeskDemo.advance(&journal, to: step)
        if step <= 30 { select(journal.live.first { $0.parent == nil }); pane = .overview }
        updated()
    }
    func select(_ record: Record?) {
        selection = record?.id
        if let r = record {
            rootsClosed.remove(r.device.controller)
            for id in path.dropLast() { closed.remove(id) }
        }
    }
    func navigate(_ id: UUID?, to destination: Pane = .overview) {
        closeNetwork()
        showWindow?()
        table = false
        search = ""
        if let r = journal.record(id) { select(r) }
        pane = destination
    }
    func save() {
        if !demo {
            if retention > 0 { journal.trim(before: Date().addingTimeInterval(-Double(retention)*86400)) }
            do { try store?.write(journal); checkpoint = Date() }
            catch { warning = "Could not save history. Check available space and folder permissions." }
        }
        persistBook()
        statusUpdate?()
    }
    func toast(_ text: String) {
        timer?.invalidate()
        message = text
        timer = .scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in self?.message = nil }
    }
    func copy(_ port: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(port, forType: .string)
        toast("Serial path copied")
    }
    func toggleTravel() {
        if let start = journal.travel {
            let events = journal.events.filter { $0.utc >= start }
            let new = journal.records.filter { $0.first > start }.count
            journal.travel = nil
            message = "Travel summary · \(new) first seen · \(events.filter { $0.action == .interfaces_changed }.count) interface changes"
        } else { journal.travel = time }
        updated()
    }
    func beginCheck() {
        guard let r = selected else { return }
        reference = Revision(name: "Test A", date: time, root: r.id, records: journal.branch(r.id))
        unplugged = false; replugged = nil
        pane = .check
    }
    func reviewLater() {
        guard let index = journal.records.firstIndex(where: { $0.id == selection }) else { return }
        journal.records[index].review = true
        journal.events.append(Event(utc: time, action: .review, recordID: selection))
        toast("Kept under review. The approved version is unchanged.")
        save()
    }
    func mute() {
        guard let i = journal.records.firstIndex(where: { $0.id == selection }) else { return }
        let record = journal.records[i]
        let until = book.muted(record, at: time) ? nil : time.addingTimeInterval(3600)
        if book.context?.environmentID == nil { journal.records[i].mutedUntil = until }
        else { book.policy.deviceMutes[record.id.uuidString] = until }
        save()
    }
    func present(_ sheet: Dialog) {
        guard let record = selected else { if sheet == .clear || sheet == .report || sheet == .blackbox { dialog = sheet }; return }
        switch sheet {
        case .eject:
            guard !demo, !ejecting, problem == nil, record.connected, Eject.eligible(record.device) else { return }
            ejectTarget = record.device
        case .approve:
            approving = journal.branch(record.id).map(\.device)
            draft = journal.baseline(record.id)?.name ?? record.name
        case .alias: draft = record.alias
        case .port: draft = journal.labels[record.device.path] ?? ""
        default: draft = ""
        }
        dialog = sheet
    }
    func confirm(_ action: Dialog) {
        dialog = nil
        let label = clean(draft, limit: 60)
        if action == .clear {
            thunderbolt.reset()
            journal = Journal()
            book = Casebook()
            let clearedNetworks = network.deleteAll()
            if !demo && !transient && (!clearedNetworks || bookStore == nil || store == nil) {
                warning = "Some saved history was unreadable or could not be cleared. Check Application Support/PortPilot."
            }
            if !demo && !transient {
                do { try bookStore?.delete() }
                catch { warning = "Unable to remove incident history. Check storage permissions." }
            }
            network.resetSources()
            startContext()
            // Commit the deletion before a failed or delayed read can interrupt rediscovery.
            save()
            selectedReset()
            if demo { sample() } else { lastHardware = nil; loading = true; refresh() }
            return
        }
        guard let r = selected else { return }
        switch action {
        case .eject:
            guard !demo, !ejecting, problem == nil, r.connected, let target = ejectTarget,
                  r.device.token == target.token else { toast("Connection changed. Check the volume again."); return }
            ejectTarget = nil
            ejecting = true
            Eject.perform(device: target) { [weak self] result in
                guard let self = self else { return }
                self.ejecting = false
                if self.demo { return }
                switch result {
                case .success: self.toast("Volume ejected")
                case .failure(let error): self.warning = error.localizedDescription
                }
                self.refresh()
            }
            return
        case .approve:
            guard problem == nil, r.connected, approving == journal.branch(r.id).map(\.device) else {
                toast("Connection changed. Check the current functions before approving.")
                return
            }
            if demo && step == 0 && r.parent == nil { step = 10 }
            journal.approve(r.id, name: label, at: demo ? max(time, DeskDemo.clock(step)) : time)
            book.observeHardware(journal, at: time)
            chosen = nil
            pane = .overview
        case .alias:
            if let i = journal.records.firstIndex(where: { $0.id == selection }) { journal.records[i].alias = label }
        case .port:
            journal.labels[r.device.path] = label.isEmpty ? nil : label
            reference = nil
        case .forget:
            journal.forget(r.id)
            book.events.removeAll { $0.recordID == r.id }
            for index in book.places.indices { book.places[index].records.removeAll { $0.id == r.id } }
            book.activeHardware.removeAll()
            selection = nil
            if demo { journal.observe(DeskDemo.devices(step), at: time); select(journal.live.first) }
            else { lastHardware = nil; loading = true; refresh() }
        case .revoke: journal.revoke(r.id, at: time); chosen = nil
        default: break
        }
        save()
    }
}

extension Device {
    var hexIDs: String {
        [vid, pid].map { $0.map { String(format: "0x%04X", $0) } ?? "—" }.joined(separator: " / ")
    }
    var symbol: String {
        if kinds.contains(.hub) { return "rectangle.connected.to.line.below" }
        if kinds.contains(.storage) { return "externaldrive" }
        if keyboard { return "keyboard" }
        if kinds.contains(.network) { return "network" }
        if kinds.contains(.serial) { return "terminal" }
        if kinds.contains(.camera) { return "video" }
        if kinds.contains(.audio) { return "hifispeaker" }
        if kinds.contains(.hid) { return "computermouse" }
        return "cable.connector"
    }
}

#if TESTING
/// The sample regression enables this before starting an ordinary, non-temporary
/// demo. Fail at the boundary, before any side effect can reach the user's Mac.
enum LiveAccess {
    private static let lock = NSLock()
    private static var permitted = true
    static func allow(_ enabled: Bool) {
        lock.lock()
        permitted = enabled
        lock.unlock()
    }
    static func check(file: StaticString = #fileID, line: UInt = #line) {
        lock.lock()
        defer { lock.unlock() }
        precondition(permitted, "Live access in sample mode", file: file, line: line)
    }
}
#endif
