import SwiftUI
import UniformTypeIdentifiers

enum NetworkPage: String, CaseIterable {
    case map = "Topology", overview = "Interface", traffic = "Activity", services = "Services", providers = "Sources", changes = "Compare"
}

final class NetworkReview: ObservableObject {
    @Published var page: NetworkPage = .map
    @Published private(set) var sample = false
    @Published private(set) var changed = false
    @Published private(set) var rows: [LinkState] = []
    @Published private(set) var selection = ""
    @Published private(set) var inventory: PortMap?
    @Published var focus = ""
    @Published var collapsedNodes = Set<String>()
    @Published var logicalTopology = false
    @Published var atlasExpanded = false
    @Published private var notice: SwitchNotice?
    @Published private(set) var noticeDate: Date?
    @Published private(set) var servicesDate: Date?
    @Published private(set) var sessionID = UUID()
    @Published private(set) var environmentID: UUID?
    @Published private(set) var reference: NetworkSnapshot?
    var onReference: ((UUID?) -> Void)?
    var onSession: ((UUID) -> Void)?
    var onMap: ((PortMap) -> Bool)?
    var neighbor: SwitchNotice? {
        guard let date = noticeDate, (0...900).contains(clock.timeIntervalSince(date)) else { return nil }
        return notice
    }
    func setNotice(_ value: SwitchNotice?, at date: Date) {
        notice = value
        noticeDate = value == nil ? nil : date
    }
    func configure(_ context: ReviewContext, reference: NetworkSnapshot?, invalidate: Bool) {
        if invalidate {
            afterRefresh = nil
            session = UUID()
            busy = false
            refreshAgain = false
            resetSources()
        }
        sessionID = context.sessionID
        environmentID = context.environmentID
        baselineID = context.approved
        self.reference = reference
    }
    func chooseReference(_ id: UUID?) {
        baselineID = id
        onReference?(id)
    }
    func endSession() {
        resetSources()
        sessionID = UUID()
        onSession?(sessionID)
    }
    @Published private(set) var ads = [LocalAd]()
    @Published private(set) var adText = ""
    @Published private(set) var browsing = false
    @Published private(set) var comparable = false
    @Published private(set) var baselines = [NetworkSnapshot]()
    @Published var baselineID: UUID?
    @Published var issue: String?
    @Published private(set) var busy = false
    @Published private(set) var observed: Date?
    @Published private(set) var stale = false
    private let watch = NetworkWatch()
    private var refreshAgain = false
    private var sampleSecond = 10
    var room = SampleRoom.desk
    var scenario = Scenario.normal
    var afterRefresh: (() -> Void)?
    private var preferredRoute = true
    private let browser = LocalAds()
    private enum BaselineStorage { case temporary, file(URL), unreadable }
    private var storage: BaselineStorage = .temporary
    private var noticeRequest: UUID?
    private var paused = false
    private var lastExpiryCheck: Date?
    var servicesFresh: Bool {
        comparable && servicesDate.map { (0...900).contains(clock.timeIntervalSince($0)) } == true
    }
    private var session = UUID()
    private var generation = UUID()
    private var active = false
    private var desired: String?
    private var loadedURL: URL?

    deinit {
        watch.stop()
        browser.stop()
    }

    #if TESTING
    // Enable counter lifecycle tests without starting the network watcher.
    func setFixtureLinks(_ links: [LinkState]) {
        precondition(!active)
        rows = links
    }
    #endif

    var selected: LinkState? { rows.first { $0.id == selection } }
    var scopedBaselines: [NetworkSnapshot] { baselines.filter { $0.environmentID == environmentID } }
    var baseline: NetworkSnapshot? {
        scopedBaselines.first { $0.id == baselineID } ?? reference
    }
    var clock: Date { sample ? DeskDemo.clock(sampleSecond) : Date() }
    var canReload: Bool { loadedURL != nil }
    var mapOld: Bool { inventory?.isOld(at: clock) ?? false }
    var current: NetworkSnapshot? {
        guard active, !paused, let link = selected, !stale else { return nil }
        let map = inventory.flatMap { !$0.isOld(at: clock) && $0.matches(link) ? $0 : nil }
        let freshAds = servicesFresh
        let dates = [observed, map?.date, neighbor == nil ? nil : noticeDate, freshAds ? servicesDate : nil]
        guard let date = dates.compactMap({ $0 }).max() else { return nil }
        return NetworkSnapshot(name: link.id, date: date, link: link, neighbor: neighbor?.summary,
                               attachment: map?.attachment,
                               services: freshAds ? ads.map(\.id).sorted() : nil,
                               infrastructure: map,
                               interfaces: rows.filter { !$0.addresses.isEmpty }.map(\.id).sorted(),
                               environmentID: environmentID, sessionID: sessionID, neighborDate: neighbor == nil ? nil : noticeDate,
                               servicesDate: freshAds ? servicesDate : nil, linkDate: observed)
    }
    var differences: [NetworkSnapshot.Change] {
        guard let baseline = baseline, let snapshot = current else { return [] }
        return snapshot.changes(from: baseline)
    }
    func enter(demo: Bool, preferred: String?, persist: Bool) {
        leave()
        active = true
        room = .desk
        preferredRoute = preferred == nil
        sample = demo
        changed = false
        page = .map
        issue = nil
        desired = preferred
        if demo {
            sampleSecond = 10
            simulate(.normal, initial: true)
            return
        }
        if persist {
            let directory = try? LocalStore.userStore().url.deletingLastPathComponent()
            restoreBaselines(at: directory?.appendingPathComponent("networks-v1.json"))
        }
        resume()
    }

    func restoreBaselines(at file: URL?) {
        #if TESTING
        LiveAccess.check()
        #endif
        do {
            guard let file = file else { throw CocoaError(.fileReadUnknown) }
            let stored: [NetworkSnapshot]
            do {
                stored = try JSONDecoder().decode([NetworkSnapshot].self, from: Data(contentsOf: file))
            } catch CocoaError.fileReadNoSuchFile {
                stored = []
            }
            guard Set(stored.map(\.id)).count == stored.count else { throw CocoaError(.fileReadCorruptFile) }
            baselines = stored
            storage = .file(file)
            baselineID = baselines.last?.id
        } catch {
            storage = .unreadable
            issue = "Saved networks unavailable. Original preserved. New baselines are temporary."
        }
    }

    func leave() {
        watch.stop()
        pausedSample = nil
        refreshAgain = false
        session = UUID()
        lastExpiryCheck = nil
        afterRefresh = nil
        active = false
        paused = false
        busy = false
        stale = false
        observed = nil
        resetSources()
        rows = []
        selection = ""
        baselines = []
        baselineID = nil
        reference = nil
        environmentID = nil
        sessionID = UUID()
        storage = .temporary
        atlasExpanded = false
    }
    func resetSources() {
        generation = UUID()
        noticeRequest = nil
        inventory = nil
        setNotice(nil, at: clock)
        focus = ""
        loadedURL = nil
        collapsedNodes = []
        logicalTopology = false
        setBrowsing(false)
    }
    func pause() {
        guard active, !sample, !paused else { return }
        afterRefresh = nil
        paused = true
        session = UUID()
        busy = false
        refreshAgain = false
        stale = true
        endSession()
        watch.stop()
    }
    func resume() {
        guard active, !sample else { return }
        paused = false
        if !watch.active { watch.start { [weak self] in self?.refresh() } }
        refresh()
    }

    // Keep last-known local values for inspection. Never use them as live
    // observations or carry controller evidence across a gap.
    func missedReading() {
        guard active, !paused else { return }
        if !stale { endSession() }
        stale = true
        issue = "Local network check missed. The next check will retry automatically."
        if sample { issue = "Simulated interruption. The last reading is no longer current." }
    }

    func expire(at now: Date, cadence: RefreshCadence, since first: Date?, reports: [Date]) {
        guard active, !sample, !paused else { return }
        if !stale, cadence.expired(observed ?? first, now: now) { missedReading() }
        // Let open views retire optional evidence even between local checks.
        let previous = lastExpiryCheck
        lastExpiryCheck = now
        if let previous = previous ?? first {
            let dates = reports + [inventory?.date, noticeDate, servicesDate].compactMap { $0 }
            let crossed = dates.contains {
                previous.timeIntervalSince($0) <= 900 && now.timeIntervalSince($0) > 900
            }
            if crossed { objectWillChange.send(); publish() }
        }
    }
    func followDefault() {
        preferredRoute = true
        if let route = rows.first(where: { $0.primary }) { select(route.id, explicit: false) }
    }
    func select(_ name: String, explicit: Bool = true) {
        if explicit { preferredRoute = false }
        if selection != name {
            if explicit { afterRefresh = nil }
            resetSources()
            selection = name
        }
    }
    static func sourceChanged(from old: LinkState, to new: LinkState, map: PortMap?) -> Bool {
        old.anchor != new.anchor || old.media != new.media || map?.matches(new) == false
    }

    func refresh() {
        guard active, !sample, !paused else { return }
        if busy { refreshAgain = true; return }
        let token = session
        let began = Date()
        busy = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let snapshot = try? LocalLinks.snapshot()
            DispatchQueue.main.async {
                guard let self = self, self.session == token else { return }
                self.busy = false
                defer {
                    let callback = self.afterRefresh
                    self.afterRefresh = nil
                    callback?()
                    if self.refreshAgain {
                        self.refreshAgain = false
                        self.refresh()
                    }
                }
                guard let list = snapshot, (0...10).contains(Date().timeIntervalSince(began)) else {
                    self.missedReading()
                    return
                }
                if self.stale { self.issue = nil }
                self.stale = false
                let old = self.selected
                self.rows = list
                self.observed = began
                if let desired = self.desired, list.contains(where: { $0.id == desired }) {
                    self.select(desired, explicit: false)
                } else if self.selected == nil || self.preferredRoute {
                    self.select(list.first(where: { $0.primary })?.id ?? list.first?.id ?? "", explicit: false)
                }
                self.desired = nil
                if let old = old, self.selected.map({ Self.sourceChanged(from: old, to: $0, map: self.inventory) }) ?? true {
                    self.endSession()
                    self.issue = "Connection changed. Reopen network sources for the current link."
                }
                self.onLinks?(list)
                self.publish()
            }
        }
    }
    func example(_ change: Bool) { simulate(change ? .suite : .normal) }
    func simulate(_ choice: Scenario, initial: Bool = false) {
        guard active, sample else { return }
        pausedSample = nil
        if stale { stale = false; issue = nil }
        if !initial { sampleSecond = max(30, sampleSecond + 5) }
        scenario = choice
        changed = choice != .normal
        let all = choice == .suite
        var link = SampleNetwork.link(false)
        let other = SampleNetwork.link(true)
        if all || choice == .dns { link.dns = other.dns }
        if all || choice == .gateway { link.gateways = other.gateways }
        if all || choice == .speed || choice == .slowMove { link.media = other.media }
        rows = [TelemetrySample.decorate(link)]
        selection = "en8"
        var map = SampleNetwork.map(all || choice == .port || choice == .slowMove)
        map.observed = ISO8601DateFormatter().string(from: clock)
        if let i = map.nodes.firstIndex(where: { $0.id == "gw" }) { map.nodes[i].ip = link.gateways.first }
        if choice == .vlan { map.links[0].vlan = "30" }
        if choice == .offline, let i = map.nodes.firstIndex(where: { $0.id == "ap" }) { map.nodes[i].availability = "Offline" }
        if room == .lab { map.prepareLab(speed: link.media) }
        inventory = room == .office ? nil : map
        focus = choice == .offline ? "ap" : "access"
        ads = [LocalAd(name: "Archive NAS", kind: "File sharing", ip: "192.0.2.100")]
        if !all && choice != .service { ads.append(LocalAd(name: "Print station", kind: "Printer", ip: "192.0.2.50")) }
        if room == .office { ads = [] }
        adText = "Simulated advertisements"
        servicesDate = clock
        comparable = true
        observed = clock
        onLinks?(rows)
        publish()
    }

    private var pausedSample: ([LinkState], [LocalAd])?
    func dismissWorkspace() {
        if sample && !rows.isEmpty {
            pausedSample = (rows, ads)
            rows = []
            ads = []
        }
        if browsing { setBrowsing(false) }
    }
    func reopenSample() {
        if sample, let saved = pausedSample {
            rows = saved.0
            ads = saved.1
            pausedSample = nil
        }
    }
    func assignManualSwitch(name: String, port: String) {
        guard !sample, let local = selected, !stale,
              let ip = local.addresses.first?.components(separatedBy: "/").first else { return }
        let station = clean(name, limit: 64)
        let jack = clean(port, limit: 24)
        guard !station.isEmpty else { return }
        var map = PortMap(version: 1, observed: ISO8601DateFormatter().string(from: clock), interface: local.id,
                          nodes: [.init(id: "mac", name: "This Mac", role: "computer", ip: ip),
                                  .init(id: "manual", name: station, role: "unmanaged")], links: [],
                          scope: "manual." + UUID().uuidString, provider: "Your label")
        map.links.append(.init(a: "mac", portA: local.id, b: "manual", portB: jack.isEmpty ? "Unknown" : jack, evidence: "manual"))
        if acceptController(map, anchor: local.anchor) { focus = "manual" }
    }
    func setBrowsing(_ on: Bool) {
        browser.stop()
        browsing = on && active && !stale && !sample && selected != nil
        ads = []
        servicesDate = nil
        comparable = false
        adText = "Browsing is off"
        guard browsing else { return }
        browser.start { [weak self] list, state, ready in
            self?.ads = list
            self?.adText = state
            self?.servicesDate = ready ? Date() : nil
            self?.comparable = ready
            if ready { self?.publish() }
        }
    }
    func readNotice() {
        guard active, !sample, !stale, noticeRequest == nil, let name = selected?.id else { return }
        let token = UUID()
        noticeRequest = token
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let value = LocalLinks.notice(for: name)
            DispatchQueue.main.async {
                guard let self = self, token == self.noticeRequest else { return }
                self.noticeRequest = nil
                self.setNotice(value, at: Date())
                self.publish()
                if value == nil { self.issue = "No unambiguous LLDP report. This requires an existing local lldpd service, lldpcli and an advertising neighbor." }
            }
        }
    }
    func display(_ reading: SourceReading, station: String) {
        guard reading.environmentID == environmentID, reading.sessionID == sessionID,
              let local = selected, reading.map.matches(local), !reading.map.isOld(at: clock), !stale else { return }
        generation = UUID()
        inventory = reading.map
        focus = station
        loadedURL = nil
        collapsedNodes = []
        logicalTopology = reading.map.links(at: station).contains { $0.evidence == "logical" }
    }
    func openReport(reload: Bool = false) {
        guard active, !sample, !stale, selected != nil else { return }
        let original = generation
        var report = loadedURL
        if !reload {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            panel.allowsMultipleSelection = false
            panel.message = "Select a PortPilot map exported by your network administrator."
            guard panel.runModal() == .OK else { return }
            report = panel.url
        }
        guard generation == original, let url = report, url.isFileURL else { return }
        generation = UUID()
        let token = generation
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let value: PortMap?
            do {
                let details = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard details.isRegularFile == true, let size = details.fileSize, size <= 1_048_576 else { throw PortMap.Invalid.malformed }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                value = try PortMap.decode(handle.read(upToCount: 1_048_577) ?? Data())
            } catch { value = nil }
            DispatchQueue.main.async {
                guard let self = self, self.generation == token, let selected = self.selected else { return }
                guard var map = value else {
                    self.issue = "Cannot read map. Use a valid PortPilot v1 JSON file under 1 MiB."
                    return
                }
                guard map.matches(selected) else {
                    self.issue = "Map belongs to another interface or address. Choose the matching link and a current report."
                    return
                }
                map.scope = "file." + (map.scope ?? UUID().uuidString)
                map.provider = "Imported report"
                if self.acceptController(map, anchor: selected.anchor) { self.loadedURL = url }
            }
        }
    }
    @discardableResult
    func acceptController(_ map: PortMap, anchor: String) -> Bool {
        guard active, !sample, !stale, let local = selected, local.anchor == anchor, map.matches(local) else { return false }
        guard onMap?(map) != false else {
            issue = "A newer reading is already open. The earlier report is in Inventory → History."
            return false
        }
        let valid = map
        generation = UUID()
        let previousFocus = focus
        let preserve = valid.scope != nil && valid.scope == inventory?.scope && valid.node(previousFocus) != nil
        inventory = valid
        if !preserve {
            logicalTopology = valid.links.contains { $0.evidence == "logical" }
            focus = valid.entry
            collapsedNodes = []
        }
        loadedURL = nil
        issue = nil
        publish()
        return true
    }

    @discardableResult
    func deleteAll() -> Bool {
        guard store([]) else { return false }
        baselineID = nil
        if case .unreadable = storage {
            issue = "The original network history could not be loaded or cleared. Its file was preserved."
            return false
        }
        return true
    }
    var onLinks: (([LinkState]) -> Void)?
    var onObservation: ((NetworkSnapshot) -> Void)?
    func publish() { if let snapshot = current { onObservation?(snapshot) } }

    func approve(_ name: String) {
        guard var snapshot = current else { return }
        let title = clean(name, limit: 60)
        snapshot.name = title.isEmpty ? snapshot.link.id : title
        if store(baselines + [snapshot]) {
            chooseReference(snapshot.id)
            page = .changes
        }
    }
    func forget() {
        if baselineID != nil && store(baselines.filter { $0.id != baselineID }) { chooseReference(nil) }
    }
    private func store(_ revised: [NetworkSnapshot]) -> Bool {
        if case .file(let file) = storage, !sample {
            do {
                try JSONEncoder().encode(revised).write(to: file, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            } catch {
                issue = "Could not save the network revisions. Check available storage."
                return false
            }
        }
        baselines = revised
        return true
    }
}
