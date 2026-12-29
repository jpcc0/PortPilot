import SwiftUI
import UniformTypeIdentifiers

enum NetworkPage: String, CaseIterable {
    case map = "Topology", services = "Services", changes = "Compare"
}

final class NetworkReview: ObservableObject {
    @Published var page: NetworkPage = .map
    @Published private(set) var sample = false
    @Published private(set) var changed = false
    @Published private(set) var rows: [LinkState] = []
    @Published private(set) var selection = ""
    @Published private(set) var inventory: PortMap?
    @Published var focus = ""
    @Published private(set) var neighbor: SwitchNotice?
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
    private let browser = LocalAds()
    private var baselineFile: URL?
    private var timer: Timer?
    private var session = UUID()
    private var generation = UUID()
    private var active = false
    private var desired: String?
    private var loadedURL: URL?

    var selected: LinkState? { rows.first { $0.id == selection } }
    var baseline: NetworkSnapshot? { baselines.first { $0.id == baselineID } }
    var clock: Date { sample ? DeskDemo.clock(changed ? 30 : 10) : Date() }
    var mapOld: Bool { inventory?.isOld(at: clock) ?? false }
    var current: NetworkSnapshot? {
        guard let link = selected, !stale else { return nil }
        return NetworkSnapshot(name: link.id, date: clock, link: link, neighbor: neighbor?.summary,
                               attachment: mapOld ? nil : inventory?.attachment,
                               services: comparable ? ads.map(\.id).sorted() : nil)
    }
    var differences: [NetworkSnapshot.Change] {
        guard let baseline = baseline, let snapshot = current else { return [] }
        return snapshot.changes(from: baseline)
    }
    func enter(demo: Bool, preferred: String?, persist: Bool) {
        leave()
        active = true
        sample = demo
        changed = false
        page = .map
        issue = nil
        desired = preferred
        if demo { example(false); return }
        if persist {
            do {
                let file = try LocalStore.userStore().url.deletingLastPathComponent().appendingPathComponent("networks-v1.json")
                if FileManager.default.fileExists(atPath: file.path) {
                    baselines = try JSONDecoder().decode([NetworkSnapshot].self, from: Data(contentsOf: file))
                }
                baselineFile = file
            } catch { issue = "Saved networks unavailable. Original preserved. New baselines are temporary." }
        }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            if NSApp.isActive { self?.refresh() }
        }
    }
    func leave() {
        session = UUID()
        timer?.invalidate()
        timer = nil
        active = false
        busy = false
        stale = false
        observed = nil
        resetSources()
        rows = []
        selection = ""
        baselines = []
        baselineID = nil
        baselineFile = nil
    }
    func resetSources() {
        generation = UUID()
        inventory = nil
        neighbor = nil
        focus = ""
        loadedURL = nil
        setBrowsing(false)
    }
    func select(_ name: String) {
        if selection != name {
            resetSources()
            selection = name
        }
    }
    func refresh() {
        guard active, !busy, !sample else { return }
        let token = session
        busy = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let snapshot = try? LocalLinks.snapshot()
            DispatchQueue.main.async {
                guard let self = self, self.session == token else { return }
                self.busy = false
                guard let list = snapshot else {
                    self.stale = true
                    self.resetSources()
                    self.issue = "Could not refresh. The previous values may be stale."
                    return
                }
                self.stale = false
                let old = self.selected
                self.rows = list
                if let desired = self.desired, list.contains(where: { $0.id == desired }) {
                    self.select(desired)
                } else if self.selected == nil {
                    self.select(list.first?.id ?? "")
                }
                self.desired = nil
                if let old = old, let new = self.selected,
                   old.anchor != new.anchor || old.status != new.status {
                    self.resetSources()
                    self.issue = "Connection changed. Reopen network sources for the current link."
                }
                self.observed = Date()
            }
        }
    }
    func example(_ change: Bool) {
        guard sample else { return }
        changed = change
        rows = [SampleNetwork.link(change)]
        selection = "en8"
        inventory = SampleNetwork.map(change)
        focus = "access"
        ads = [LocalAd(name: "Archive NAS", kind: "File sharing", ip: "192.0.2.100")]
        if !change { ads.append(LocalAd(name: "Print station", kind: "Printer", ip: "192.0.2.50")) }
        adText = "Simulated advertisements"
        comparable = true
        observed = clock
    }
    func setBrowsing(_ on: Bool) {
        browser.stop()
        browsing = on
        ads = []
        comparable = false
        adText = "Browsing is off"
        guard on, active, !sample else { return }
        browser.start { [weak self] list, state, ready in
            self?.ads = list
            self?.adText = state
            self?.comparable = ready
        }
    }
    func readNotice() {
        guard !sample, !stale, let name = selected?.id else { return }
        let token = generation
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let value = LocalLinks.notice(for: name)
            DispatchQueue.main.async {
                guard let self = self, token == self.generation else { return }
                self.neighbor = value
                if value == nil { self.issue = "No unambiguous LLDP report. This requires an existing local lldpd service, lldpcli and an advertising neighbor." }
            }
        }
    }
    func openReport(reload: Bool = false) {
        guard !sample, !stale, selected != nil else { return }
        var report = loadedURL
        if !reload {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.json]
            panel.allowsMultipleSelection = false
            panel.message = "Select a PortPilot map exported by your network administrator."
            guard panel.runModal() == .OK else { return }
            report = panel.url
        }
        guard let url = report, url.isFileURL else { return }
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
                self.inventory = nil
                self.loadedURL = nil
                guard let map = value else {
                    self.issue = "Cannot read map. Use a valid PortPilot v1 JSON file under 1 MiB."
                    return
                }
                guard map.matches(selected) else {
                    self.issue = "Map belongs to another interface or address. Choose the matching link and a current report."
                    return
                }
                self.inventory = map
                self.focus = map.entry
                self.loadedURL = url
                self.issue = nil
            }
        }
    }
    func approve(_ name: String) {
        guard var snapshot = current else { return }
        let title = clean(name, limit: 60)
        snapshot.name = title.isEmpty ? snapshot.link.id : title
        if store(baselines + [snapshot]) {
            baselineID = snapshot.id
            page = .changes
        }
    }
    func forget() {
        if store(baselines.filter { $0.id != baselineID }) { baselineID = nil }
    }
    private func store(_ revised: [NetworkSnapshot]) -> Bool {
        if let file = baselineFile, !sample {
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
