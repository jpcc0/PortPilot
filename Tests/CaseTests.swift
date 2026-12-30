import Foundation
import PDFKit

private struct CaseRegression: Error, CustomStringConvertible {
    let description: String
}

// Exercise the production reducer and file format with UTC, synthetic connections.
func testCases() throws {
    var failures: [String] = []
    func check(_ accepted: Bool, _ name: String) {
        if !accepted { failures.append(name) }
    }
    let root = URL(fileURLWithPath: ".build", isDirectory: true)
        .appendingPathComponent("case-tests-" + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = IncidentStore(url: root.appendingPathComponent("incidents-v1.json"))
    let time = DeskDemo.clock(10)
    let good = NetworkSnapshot(name: "Lab", date: time, link: SampleNetwork.link(false))
    var changed = good
    changed.date = time.addingTimeInterval(2)
    changed.link.dns = ["192.0.2.99"]
    var gap = changed
    gap.date = time.addingTimeInterval(3)
    gap.link.dns = []
    var after = good
    after.date = time.addingTimeInterval(4)
    var book = Casebook()
    book.observeNetwork(good, baseline: good)
    let incident = book.observeNetwork(changed, baseline: good)
    check(incident.filter { $0.title == "DNS servers changed" }.count == 1, "One DNS change")
    check(book.observeNetwork(changed, baseline: good).isEmpty, "Repeated update")
    let absent = book.observeNetwork(gap, baseline: good)
    check(!absent.contains { $0.title.hasPrefix("Restored") }, "No recovery while unavailable")
    try store.save(book)
    var restarted = try store.read()
    let returned = restarted.observeNetwork(after, baseline: good)
    check(returned.filter { $0.title.hasPrefix("Restored") && $0.old == "192.0.2.99" && $0.new == good.link.dns[0] }.count == 1,
          "Recover against approved DNS after observation gap and relaunch")
    check(restarted.observeNetwork(after, baseline: good).isEmpty, "Restoration emitted once")
    var sameChange = changed
    sameChange.date = after.date
    check(!book.observeNetwork(sameChange, baseline: good).contains { $0.title == "DNS servers changed" }, "Deduplicate across gap")
    var unsaved = Casebook()
    unsaved.observeNetwork(good, baseline: gap)
    check(!unsaved.observeNetwork(changed, baseline: gap).contains { $0.title.hasPrefix("Restored") },
          "Unobserved approved DNS cannot prove restoration")

    var reportA = good
    reportA.infrastructure = SampleNetwork.map(false)
    var reportB = good
    reportB.infrastructure = PortMap(version: 1, observed: reportA.infrastructure!.observed, interface: "en8",
        nodes: [.init(id: "mac", name: "Mac", role: "computer", ip: "192.0.2.42"),
                .init(id: "host", name: "Host", role: "proxmox")], links: [])
    var inventory = Casebook()
    inventory.observeNetwork(reportA, baseline: reportA)
    let unrelated = inventory.observeNetwork(reportB, baseline: reportA)
    check(!unrelated.contains { $0.title.contains("Missing from inventory") }, "Unknown scopes do not imply inventory loss")

    // Frozen, pre-upgrade Casebook. A freshly encoded test instance would hide migration bugs.
    let legacy = Data(#"{"events":[],"marks":{},"places":[{"id":"d88c295e-ce6a-4288-82c2-4092e5b03276","name":"Before upgrade","label":"","note":"","date":123,"records":[]}],"prior":{},"activeHardware":[],"activeNetwork":{},"activeInterfaces":[]}"#.utf8)
    try legacy.write(to: store.url, options: .atomic)
    let migrated = try store.read()
    check(migrated.places.first?.name == "Before upgrade", "Read v1")
    check(try Data(contentsOf: store.url) == legacy, "Migration must be read-only until a save")
    try store.save(migrated)
    let document = try JSONSerialization.jsonObject(with: Data(contentsOf: store.url)) as? [String: Any]
    check(document?["version"] as? Int == 2, "Versioned storage")
    let partial = Data("{\"version\":2,".utf8)
    try partial.write(to: root.appendingPathComponent(".interrupted-write"))
    check(try store.read().places.first?.id == migrated.places.first?.id, "Ignore interrupted staging file")
    try partial.write(to: store.url, options: .atomic)
    let recovery = try? store.read()
    check(recovery?.places.first?.name == "Before upgrade", "Recover latest valid copy")
    check(try Data(contentsOf: store.url) == partial, "Preserve corrupted original during read")
    let future = Data(#"{"version":99}"#.utf8)
    try future.write(to: store.url, options: .atomic)
    do { _ = try store.read(); check(false, "Unknown version must never fall back to recovery copy") }
    catch IncidentStore.StorageError.unsupportedVersion {}
    try store.delete()
    try store.delete()
    check(try store.read().places.isEmpty, "Deleted history is never restored")
    check(try FileManager.default.contentsOfDirectory(atPath: root.path) == [".interrupted-write"], "Removed both history copies")
    try partial.write(to: store.url, options: .atomic)
    do { _ = try store.read(); check(false, "No valid recovery file") } catch {}
    check(try Data(contentsOf: store.url) == partial, "Unrecoverable document remains untouched")

    var journal = Journal()
    let lab = UUID(), office = UUID()
    journal.gap(at: time, reason: "Legacy observation")
    var scoped = Casebook()
    scoped.registerJournal(journal)
    scoped.context = ReviewContext()
    scoped.context?.begin(lab)
    var homeGood = good
    homeGood.environmentID = lab
    var homeBad = changed
    homeBad.environmentID = lab
    homeBad.sessionID = scoped.context?.sessionID
    scoped.observeNetwork(homeGood, baseline: homeGood)
    let first = scoped.observeNetwork(homeBad, baseline: homeGood).first { $0.title == "DNS servers changed" }
    guard let first else { throw CaseRegression(description: "Missing scoped difference") }
    check(scoped.canAlert(first, at: changed.date), "Context is eligible for alerts")
    scoped.marks[first.id.uuidString] = Mark(snoozedUntil: changed.date.addingTimeInterval(10))
    check(!scoped.canAlert(first, at: after.date), "Snooze suppresses notification")
    check(scoped.canAlert(first, at: changed.date.addingTimeInterval(11)), "Snooze expires")
    scoped.policy.maintenanceUntil = changed.date.addingTimeInterval(60)
    check(!scoped.permitsNotifications(at: after.date), "Mute during expected maintenance")
    journal.observe(DeskDemo.devices(0), at: changed.date)
    scoped.observeHardware(journal, at: changed.date)
    scoped.context?.begin(office)
    check(scoped.previous(on: good.link.id) == nil && scoped.permitsNotifications(at: after.date), "Same adapter, independent environment")
    var other = after
    other.environmentID = office
    check(!scoped.observeNetwork(other, baseline: homeGood).contains { $0.title.hasPrefix("Restored") }, "Different environment cannot restore")
    check(scoped.observeNetwork(homeBad, baseline: homeGood).isEmpty, "Canceled session cannot report")
    var otherBad = other
    otherBad.link.dns = changed.link.dns
    let second = scoped.observeNetwork(otherBad, baseline: other)
    check(second.contains { $0.title == first.title && scoped.canAlert($0, at: after.date) }, "Snooze and notifications scoped")
    scoped.policy.notifications = false
    journal.observe([], at: after.date)
    scoped.observeHardware(journal, at: after.date)
    check(scoped.history(journal, in: nil).count == 1, "Legacy unassigned history remains separate")
    check(scoped.history(journal, in: lab).contains { $0.title == "Connected" && $0.maintenance == true }, "Maintenance recorded without hiding evidence")
    check(!scoped.history(journal, in: office).contains { $0.title == "Connected" }, "Environment assignment persists across observer calls")
    try store.save(scoped)
    var resumed = try store.read()
    check(resumed.context?.sessionID == scoped.context?.sessionID && !resumed.policy.notifications, "Session and policy survive relaunch")
    resumed.context?.begin(lab)
    check(resumed.policy.notifications && resumed.previous(on: good.link.id)?.link.dns == changed.link.dns, "Resume prior readings for this environment")
    check(resumed.observeNetwork(homeBad, baseline: homeGood).isEmpty, "Ignore late completion from earlier session")
    var homeNow = homeGood
    homeNow.date = after.date
    homeNow.sessionID = resumed.context?.sessionID
    let restored = resumed.observeNetwork(homeNow, baseline: homeGood)
    check(restored.filter { $0.restoredID == first.id }.count == 1, "One matching environment and reference restores the scoped event")
    resumed.trim(before: time.addingTimeInterval(20), hardware: Journal())
    check(resumed.events.isEmpty && resumed.marks.isEmpty && resumed.prior.isEmpty, "Trim incident data with history")
    try store.save(resumed)
    try partial.write(to: store.url)
    check(try store.read().events.isEmpty, "Mirror cannot recover removed events")

    var switchHistory = Casebook()
    var normal = reportA
    normal.attachment = normal.infrastructure?.attachment
    var moved = normal
    moved.date = DeskDemo.clock(30)
    moved.infrastructure = SampleNetwork.map(true)
    moved.attachment = moved.infrastructure?.attachment
    switchHistory.observeNetwork(normal, baseline: normal)
    let moves = switchHistory.observeNetwork(moved, baseline: normal)
    let port = moves.first { $0.title == "Reported switch port changed" }
    check(port != nil, "Reported move")
    var inaccessible = moved
    inaccessible.date = DeskDemo.clock(31)
    inaccessible.infrastructure = nil
    inaccessible.attachment = nil
    check(switchHistory.observeNetwork(inaccessible, baseline: normal).isEmpty, "Inaccessible map cannot restore")
    moved.date = DeskDemo.clock(32)
    check(switchHistory.observeNetwork(moved, baseline: normal).isEmpty, "Same provider observation deduplicated across failure")
    var earlierReading = normal
    earlierReading.date = DeskDemo.clock(33)
    check(!switchHistory.observeNetwork(earlierReading, baseline: normal).contains { $0.restoredID != nil }, "Previous report cannot prove a new recovery")
    earlierReading.date = DeskDemo.clock(34)
    earlierReading.infrastructure?.observed = "2026-01-15T12:00:34Z"
    check(switchHistory.observeNetwork(earlierReading, baseline: normal).contains { $0.restoredID == port?.id }, "Fresh source can verify restoration")
    // Correlate readings inside a bounded session, including hardware, without
    // asserting a common cause or letting the next environment join.
    var trail = Casebook()
    trail.context = ReviewContext()
    trail.context?.begin(lab)
    homeBad.sessionID = trail.context?.sessionID
    homeNow.sessionID = trail.context?.sessionID
    var drive = Journal()
    drive.observe(DeskDemo.devices(0), at: time)
    trail.observeHardware(drive, at: time)
    trail.observeNetwork(homeGood, baseline: homeGood)
    trail.observeNetwork(homeBad, baseline: homeGood)
    trail.recordCheck("Recovered", at: changed.date, reference: homeGood.id, interface: homeGood.link.id)
    check(trail.events.last?.outcome == .unverified, "Unresolved observations cannot be marked recovered")
    trail.observeNetwork(homeNow, baseline: homeGood)
    trail.recordCheck("Recovered", at: after.date, reference: homeGood.id, interface: homeGood.link.id)
    check(trail.events.last?.outcome == .recovered, "Verified recheck recorded")
    let count = trail.events.count
    trail.recordCheck("Recovered", at: after.date, reference: homeGood.id, interface: homeGood.link.id)
    check(trail.events.count == count, "Repeated recheck callback coalesces")
    let active = IncidentGroup.ordered(trail.history(drive))
    check(active.count == 1 && Set(active[0].entries.map(\.domain)).isSuperset(of: [.network, .hardware]), "Correlate related domains")
    trail.recordCheck("Matches reference", at: time.addingTimeInterval(95), reference: homeGood.id, interface: homeGood.link.id)
    let device = drive.live.first!
    trail.policy.deviceMutes[device.id.uuidString] = time.addingTimeInterval(3600)
    check(trail.muted(device, at: after.date), "Device mute active")
    let finding = Finding(recordID: device.id, category: .capability, title: "New keyboard interface",
        before: "No keyboard", after: "Keyboard", why: "An input interface appeared.", next: "Check the dock.", actionable: true)
    var hardware = Incident.finding(finding, record: device, date: after.date)
    hardware.environmentID = lab
    hardware.sessionID = trail.context?.sessionID
    trail.events.append(hardware)
    trail.snooze(hardware, until: after.date.addingTimeInterval(900))
    check(!trail.permitsFinding(finding, in: drive, at: after.date), "One hardware finding snoozed")
    trail.context?.begin(office)
    check(!trail.muted(device, at: after.date) && trail.permitsFinding(finding, in: drive, at: after.date), "Hardware mute follows environment")
    other.date = time.addingTimeInterval(96)
    trail.observeNetwork(other, baseline: other)
    check(IncidentGroup.ordered(trail.history(drive)).count == 3, "Split by elapsed time and session")
    let savedPlace = SavedPlace(name: "Private label", label: "", note: "", date: time,
                                network: homeGood, records: [], environmentID: lab)
    check(savedPlace.compare(other, journal: Journal()).contains { $0.new.hasPrefix("Unavailable") }, "Cross-environment place comparison unavailable")
    let privateName = "DO-NOT-SHARE\u{202E}/Users/Synthetic/Secret"
    var unsafe = first
    unsafe.title = privateName
    unsafe.subject = privateName
    unsafe.confidence = privateName
    unsafe.evidence = privateName
    unsafe.old = privateName
    unsafe.new = privateName
    unsafe.interfaceID = privateName
    unsafe.sourceScope = privateName
    unsafe.field = privateName
    let report = TimelineReport(entries: trail.history(drive) + [unsafe],
        marks: [unsafe.id.uuidString: Mark(note: privateName)], simulated: true)
    let pdf = try report.pdf()
    let output = String(decoding: try report.json(), as: UTF8.self)
    check(report.format == "portpilot.incident.v3" && report.simulated, "Versioned timeline report")
    check(report.rows.contains { $0.recheck == .recovered && $0.observedUTC != nil }, "Dated recheck appears in report")
    guard let text = PDFDocument(data: pdf)?.string else { throw CaseRegression(description: "Unreadable redacted PDF") }
    for serialized in [output, text] {
        check(serialized.contains("Recovered") && serialized.contains("DNS servers changed"), "Preserve safe labels")
        for secret in ["DO-NOT-SHARE", "Synthetic", lab.uuidString, "192.0.2.", "en8", "Desk dock"] {
            check(!serialized.contains(secret), "No raw device or environment metadata in incident report")
        }
    }
    var visibleDevice = good
    visibleDevice.infrastructure = reportA.infrastructure
    visibleDevice.infrastructure?.provider = "Home Assistant"
    let visibility = Incident.network(.init(field: "Newly observed device", old: "Not in previous report", new: "Lamp"),
                                      state: visibleDevice, source: "Previous observation")
    check(visibility.domain == .infrastructure && visibility.subject == "Lamp" &&
          visibility.impact.contains("bridge"), "IoT visibility has a limited physical interpretation")

    // In-flight writes cannot overtake a later delete or revive old records.
    let destination = root.appendingPathComponent("ordered.json")
    let ordered = IncidentStore(url: destination)
    var queued = migrated
    for n in 1...80 {
        queued.places[0].name = "Revision \(n)"
        ordered.enqueue(queued)
    }
    queued.places[0].name = "Unsaved revision"
    try ordered.flush()
    check(try ordered.read().places.first?.name == "Revision 80", "Snapshots are immutable and ordered")
    let mirror = destination.appendingPathExtension("recovery")
    let primaryData = try Data(contentsOf: destination)
    check(try Data(contentsOf: mirror) == primaryData, "Recovery snapshot matches latest primary")
    for file in [destination, mirror] {
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        check((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600, "Private file permissions")
    }
    ordered.enqueue(trail)
    try ordered.delete()
    try ordered.flush()
    check(!FileManager.default.fileExists(atPath: destination.path), "Deletion ordered after pending write")
    check(!FileManager.default.fileExists(atPath: mirror.path), "Delete recovery too")
    try primaryData.write(to: mirror, options: .atomic)
    check(try ordered.read().places.isEmpty, "Orphan mirror cannot undo primary deletion")
    try ordered.delete()

    let blocked = root.appendingPathComponent("missing-folder", isDirectory: true)
    let blockedStore = IncidentStore(url: blocked.appendingPathComponent("cases"))
    var failuresReported = 0
    blockedStore.enqueue(migrated) {
        if Thread.isMainThread { failuresReported += 1 }
    }
    do { try blockedStore.flush(); check(false, "Write failure reaches flush") } catch {}
    RunLoop.main.run(until: Date().addingTimeInterval(0.025))
    check(failuresReported == 1, "Report latest failed write on main")
    blockedStore.enqueue(migrated) { failuresReported += 1 }
    do { try blockedStore.flush(); check(false, "Second simulated storage failure") } catch {}
    try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: false)
    blockedStore.enqueue(migrated)
    try blockedStore.flush()
    RunLoop.main.run(until: Date().addingTimeInterval(0.025))
    check(failuresReported == 1, "Ignore superseded failure after recovery")
    check(try blockedStore.read().places.first?.name == "Before upgrade", "Retry succeeded")
    try blockedStore.delete()
    let unexpected = IncidentStore(url: blocked)
    do { try unexpected.delete(); check(false, "Never remove a directory at the history path") }
    catch IncidentStore.StorageError.unexpectedFileType {}
    try verifyPilotWriter(parent: root, live: migrated)
    if !failures.isEmpty { throw CaseRegression(description: failures.joined(separator: " / ")) }
    print("PASS scoped incidents, notification controls, DNS recovery, redacted rechecks, upgrade, serialized writes, deletion and sample isolation")
}

// Exercise sample and shutdown boundaries without starting hardware, network or
// Keychain access. Both writers are confined to the isolated test directory.
private func verifyPilotWriter(parent: URL, live: Casebook) throws {
    let pilot = Pilot()
    let folder = parent.appendingPathComponent("switch-test", isDirectory: true)
    let file = IncidentStore(url: folder.appendingPathComponent("cases"))
    pilot.book = live
    pilot.bookStore = file
    pilot.persistBook()
    pilot.sample()
    guard !pilot.demo, pilot.warning != nil, pilot.book.places.first?.id == live.places.first?.id else {
        throw CaseRegression(description: "Preserve unsaved history after a failed flush")
    }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    pilot.sample()
    guard pilot.demo, pilot.bookStore == nil, pilot.book.places.isEmpty,
          try file.read().places.first?.id == live.places.first?.id else {
        throw CaseRegression(description: "Switch after a successful retry and flush")
    }
    let frozen = try Data(contentsOf: file.url)
    pilot.bookStore = file // Even an accidentally retained handle must not receive sample writes.
    LiveAccess.allow(false)
    pilot.advance()
    pilot.persistBook()
    pilot.confirm(.clear)
    pilot.stop()
    LiveAccess.allow(true)
    RunLoop.main.run(until: Date().addingTimeInterval(0.025))
    guard try Data(contentsOf: file.url) == frozen, pilot.warning == nil else {
        throw CaseRegression(description: "Late failures and demo activity cannot mutate another session")
    }
    let closing = Pilot()
    closing.bookStore = file
    closing.book = live
    closing.book.places[0].name = "Closing"
    closing.persistBook()
    closing.stop()
    let opened = try IncidentStore(url: file.url).read()
    guard opened.places.first?.name == "Closing" else {
        throw CaseRegression(description: "Termination flushes the latest live revision")
    }
}
