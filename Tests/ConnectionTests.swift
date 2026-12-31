import Foundation

func testConnection() throws {
    try testPortEvidence()
    testConnectionGuide()
    testConnectionChecks()
    testConnectionDraft()
    let pilot = Pilot()
    pilot.start(demonstration: true, temporary: true)
    let net = pilot.network
    net.approve("Lab")
    let chosen = net.baseline!
    net.simulate(.dns)
    net.approve("Office")
    net.baselineID = chosen.id
    net.simulate(.normal)
    // Use a fresh history, just as on entering a different environment.
    pilot.book = Casebook()
    pilot.receive(net.current!)
    let wrongDNS = pilot.book.events.contains { $0.title == "DNS servers changed" }
    precondition(!wrongDNS, "The latest en8 baseline overrode the explicit reference")
    pilot.savePlace("Lab", label: "", note: "")
    let lab = pilot.activePlace!
    let first = pilot.network.current!.date
    precondition(pilot.network.current!.date == first)
    net.simulate(.dns)
    pilot.savePlace("Office", label: "", note: "")
    let office = pilot.activePlace!
    precondition(office.groupID != lab.groupID && net.baseline?.link.dns != lab.network?.link.dns)
    pilot.activate(lab)
    precondition(net.current?.infrastructure == nil && net.baseline?.id == lab.network?.id)
    let notice = SwitchNotice(system: "A", port: "07", description: "Fixture")
    net.setNotice(notice, at: net.clock.addingTimeInterval(-901))
    precondition(net.current?.neighbor == nil)
    net.setNotice(notice, at: net.clock)
    precondition(net.current?.neighbor != nil)
    let late = net.current!
    pilot.activate(office)
    let count = pilot.book.events.count
    pilot.receive(late)
    precondition(net.neighbor == nil && net.current?.attachment == nil && pilot.book.events.count == count)
    precondition(pilot.book.history(pilot.journal, in: lab.groupID).allSatisfy { $0.environmentID == lab.groupID })
    let copy = try JSONDecoder().decode(Casebook.self, from: JSONEncoder().encode(pilot.book))
    precondition(copy.context?.version == office.id && copy.context?.environmentID == office.groupID)
    pilot.deletePlace(office)
    precondition(pilot.activePlace == nil && pilot.environments.count == 1)
    pilot.stop()
    print("PASS explicit location and version, stale LLDP, session cancellation and restored context")
}

func testLab() throws {
    LiveAccess.allow(false)
    defer { LiveAccess.allow(true) }
    let pilot = Pilot()
    pilot.start(demonstration: true)
    let network = pilot.network
    pilot.tryLab(changed: false)
    precondition(pilot.readiness(index: nil).map(\.result) == [.passed, .passed, .passed, .passed])
    precondition(pilot.book.context?.associations.count == 4)
    let approved = pilot.activePlace!
    let first = try JSONEncoder().encode(approved)
    let initial = PortFace(pilot.connection!)!
    var cached = pilot.connection!
    let refresh = cached.date.addingTimeInterval(30)
    cached.linkDate = refresh
    precondition(pilot.checked(cached, against: approved.network!, began: refresh) == .unverified)
    var older = cached.infrastructure!
    older.observed = "2026-01-15T12:00:10Z"
    precondition(network.onMap?(older) == false)
    let latest = pilot.book.context?.currentReadings.first { $0.scope == older.scope }
    precondition(latest?.date == cached.infrastructure?.date, "Late pages cannot replace newer observations")
    precondition(initial.mac == "07" && initial.jacks.count == 16 && initial.jacks.filter(\.up).count == 8)
    network.simulate(.slowMove)
    precondition(pilot.readiness(index: nil)[2].result == .changed)
    precondition(pilot.connectionChanges.map(\.field).sorted() == ["Ethernet media", "Reported switch port"])
    precondition(PortFace(pilot.connection!)?.mac == "14" && pilot.connection?.link.media == "100 Mb/s")
    pilot.portFocus = .station("nas")
    pilot.savedView = true
    let saved = PortFace(pilot.connection!)!
    precondition(saved.mac == "07" && saved.jack(for: pilot.portFocus)?.id == "12")
    precondition(pilot.connection?.link.media == "1 Gb/s")
    pilot.checkAgain()
    precondition(pilot.checkStatus == .changed)
    network.simulate(.normal)
    pilot.checkAgain()
    precondition(pilot.checkStatus == .recovered)
    var manualCheck = pilot.connection!
    let later = manualCheck.date.addingTimeInterval(1)
    manualCheck.linkDate = later
    manualCheck.servicesDate = later
    precondition(pilot.checked(manualCheck, against: approved.network!, began: later) == .recovered)
    let preserved = try JSONDecoder().decode(SavedPlace.self, from: first)
    precondition(pilot.activePlace?.id == preserved.id && pilot.activePlace?.network?.infrastructure == preserved.network?.infrastructure)
    var dense = pilot.connection!
    dense.infrastructure?.ports = (1...48).map { .init(device: "access", name: String(format: "%02d", $0)) }
    precondition(PortFace(dense)?.grid == true && PortFace(dense)?.jacks.count == 48)
    dense.infrastructure?.ports = nil
    precondition(PortFace(dense)?.grid == false)
    pilot.book.context?.sources.removeAll { $0.scope == "sample.k3s" }
    precondition(pilot.readiness(index: nil).last?.result == .unknown)
    pilot.activate(pilot.environments.first { $0.groupID == pilot.officeID })
    precondition(pilot.connection?.attachment == nil && pilot.connection?.link.id == "en8")
    precondition(pilot.book.context?.currentReadings.isEmpty == true)
    pilot.checkAgain()
    precondition(pilot.checkStatus == .matching && pilot.connection?.attachment == nil)
    precondition(!pilot.book.events.contains { $0.environmentID == pilot.officeID && $0.evidence.hasPrefix("Bonjour") })
    network.refresh()
    network.readNotice()
    network.openReport()
    network.resume()
    network.setBrowsing(true)
    pilot.settings()
    pilot.refresh()
    pilot.requestNotifications(true)
    precondition(pilot.bookStore == nil && !pilot.notify && network.sample && !network.busy && !network.browsing)
    pilot.stop()
    print("PASS simulated lab, selected station, 48 ports, verified recheck and Office isolation")
}

private func testConnectionGuide() {
    LiveAccess.allow(false)
    defer { LiveAccess.allow(true) }
    let pilot = Pilot()
    precondition(pilot.room == .connection)
    pilot.start(demonstration: true, temporary: true)
    defer { pilot.stop() }
    let net = pilot.network
    pilot.simulateHardware(.unplug)
    var wifi = LinkState(id: "en0", kind: "Wi-Fi", addresses: ["192.0.2.12/24"], status: "Active", primary: true)
    let bare = NetworkSnapshot(name: "en0", date: net.clock, link: wifi, sessionID: net.sessionID, linkDate: net.clock)
    let first = ConnectionGuide(pilot, snapshot: bare, routes: [wifi])
    precondition(first.step == .noReference && first.headline == "Using Wi-Fi" && first.route.contains("en0"))
    precondition(!first.showSwitch && !first.reviewNeeded && first.hardware.isEmpty && pilot.currentHardware.isEmpty)
    precondition(Readiness.route([wifi], requireGigabit: false).0 == .changed)
    precondition(Readiness.route([wifi], requireGigabit: true).0 == .unknown)
    wifi.primaryIPv6 = true
    let split = ConnectionGuide(pilot, snapshot: bare, routes: [net.selected!, wifi])
    precondition(split.route.contains("IPv4") && split.route.contains("IPv6"))
    precondition(Readiness.route(split.defaults, requireGigabit: true).0 == .unknown)
    wifi.primary = false
    wifi.primaryIPv6 = nil
    var offline = bare
    offline.link = wifi
    let noRoute = ConnectionGuide(pilot, snapshot: offline, routes: [wifi])
    precondition(noRoute.noRoute && noRoute.headline == "No default route reported" && noRoute.nextCheck.contains("refresh"))
    let inspected = ConnectionGuide(pilot, snapshot: offline, routes: [wifi, net.selected!])
    precondition(inspected.route.contains("en8") && !inspected.route.contains("en0") && inspected.headline == "Inspecting Wi-Fi")
    pilot.checkAgain()
    precondition(pilot.checkStatus == .unverified && net.baseline == nil)
    precondition(ConnectionGuide(pilot, snapshot: net.current!, routes: net.rows).step == .noReference)

    // Exercise the same transitions as --demo --network, counting only actions
    // after launch. The first comparison requires no click or disclosure.
    pilot.tryLab()
    func guide() -> ConnectionGuide { ConnectionGuide(pilot, snapshot: pilot.connection!, routes: net.rows) }
    var actions = 0
    func perform(_ action: () -> Void) { actions += 1; action() }
    let slow = guide()
    var crowded = Journal()
    let other = (0..<8).map { Device(token: "other-\($0)", path: "02 / \($0)", name: "Other \($0)") }
    crowded.observe(other + DeskDemo.devices(0), at: net.clock)
    let featured = ConnectionGuide.featured(crowded.live, interface: "en8")
    precondition(featured.count == 4 && featured.map(\.device.token).prefix(3) == ["lan", "dock", "ssd"])
    precondition(pilot.room == .connection && !pilot.inspectingChange && slow.step == .differences)
    precondition(slow.headline == "Ethernet slowed to 100 Mb/s" && slow.slowdown?.old == "1 Gb/s")
    precondition(slow.portChange == "Lab switch · Port 07 → 14" && slow.nextCheck.contains("port 14"))
    precondition(slow.savedDate == pilot.activePlace?.date && slow.snapshot.linkDate! > slow.savedDate!)
    precondition(slow.changes.map(\.source) == [.local, .report] && slow.reviewNeeded && actions == 0)
    precondition(ConnectionTraffic.source(pilot, snapshot: slow.snapshot, foreground: true) == .sample(slow: true))
    perform { pilot.inspectingChange = true }
    perform { pilot.checkAgain() }
    precondition(actions == 2 && guide().step == .checked(.changed))
    let last = guide().lastCheck!
    perform { net.simulate(.normal) }
    precondition(guide().step == .pending && guide().lastCheck?.id == last.id && pilot.checkStatus == nil)
    perform { pilot.checkAgain() }
    precondition(actions == 4 && guide().step == .checked(.recovered))
    precondition(guide().snapshot.linkDate! > last.date && guide().snapshot.infrastructure!.date! > last.date)
    precondition(guide().lastCheck?.outcome == .recovered)
    net.simulate(.suite)
    let many = guide()
    precondition(many.changes.count > 3 && many.changes.prefix(2).map(\.field) == ["Ethernet media", "Reported switch port"])
    pilot.savedView = true
    let saved = guide()
    precondition(saved.step == .saved && saved.changes.isEmpty && saved.hardware.isEmpty && saved.lastCheck == nil)
    precondition(ConnectionTraffic.source(pilot, snapshot: saved.snapshot, foreground: true) == nil && !pilot.canSaveConnection)
    pilot.savedView = false
    pilot.simulateRefresh(1)
    precondition(net.stale && pilot.connection == nil && pilot.checkStatus == nil && !pilot.canSaveConnection)
    precondition(ConnectionTraffic.source(pilot, snapshot: slow.snapshot, foreground: true) == nil)
    pilot.simulateRefresh(2)
    precondition(guide().step == .differences && guide().snapshot.infrastructure?.reportedSwitch?.name == "14")
    pilot.activate(pilot.environments.first { $0.groupID == pilot.officeID })
    let office = guide()
    precondition(office.snapshot.link.id == slow.snapshot.link.id && office.snapshot.infrastructure == nil)
    precondition(office.showSwitch && office.portChange == nil && office.lastCheck == nil && !office.reviewNeeded)
    pilot.checkAgain()
    // Pending findings can veto a local match. Present the recorded decision.
    let result = pilot.book.events.last!.outcome!
    precondition(guide().step == .checked(result) && result != .recovered && result != .changed)
    pilot.simulateHardware(.withoutDisk)
    precondition(guide().hardware.first?.old == "Studio SSD" && guide().reviewNeeded)
    pilot.problem = "Fixture unavailable"
    precondition(guide().hardware.isEmpty, "Missing inventory cannot remove a device")
    print("PASS Connection launch, Wi-Fi, no route, separate inspected link, Saved, missed check, Office and hardware gaps")
    print("PASS lab actions from launch: 0 to see slowdown and port move, 2 to Still changed, 4 to verified recovery")
}

private func testConnectionChecks() {
    LiveAccess.allow(false)
    defer { LiveAccess.allow(true) }
    let pilot = Pilot()
    pilot.start(demonstration: true, temporary: true)
    defer { pilot.stop() }
    pilot.tryLab(changed: false)
    let net = pilot.network
    pilot.checkAgain()
    precondition(ConnectionGuide(pilot, snapshot: net.current!, routes: net.rows).step == .checked(.matching))
    let base = net.baseline!
    let normal = net.current!
    net.simulate(.port)
    let changed = net.current!
    let began = net.clock.addingTimeInterval(1)
    var local = changed
    local.linkDate = began
    local.date = began
    local.servicesDate = began
    precondition(pilot.checked(local, against: base, began: began, previous: changed) == .unverified)
    var renamed = base
    renamed.infrastructure?.provider = "macOS"
    local.infrastructure?.provider = "macOS"
    precondition(pilot.checked(local, against: renamed, began: began) == .unverified, "A provider name cannot certify a local recheck")
    local.infrastructure = normal.infrastructure
    local.attachment = normal.attachment
    precondition(pilot.checked(local, against: base, began: began) == .unverified, "An old matching port cannot prove a repair")
    local.infrastructure?.observed = ISO8601DateFormatter().string(from: began)
    var cached = local
    cached.linkDate = changed.linkDate
    precondition(pilot.checked(local, against: base, began: began, previous: cached) == .unverified,
                 "Even a report dated at check time must be independently refreshed")
    local.infrastructure?.scope = "other"
    precondition(pilot.checked(local, against: base, began: began) == .unverified)
    local.infrastructure = normal.infrastructure
    local.date = normal.date.addingTimeInterval(901)
    local.linkDate = local.date
    local.servicesDate = local.date
    let expired = ConnectionGuide(pilot, snapshot: local, routes: net.rows)
    precondition(expired.expired && !expired.missing.isEmpty && expired.step == .incomplete && PortFace(local) == nil)
    precondition(expired.sourceNeeded == .report)
    precondition(pilot.checked(local, against: base, began: local.date) == .unverified)
    local.link.id = "en0"
    precondition(ConnectionGuide(pilot, snapshot: local, routes: net.rows).step == .otherInterface)

    net.simulate(.normal)
    net.simulate(.port)
    let laterMove = net.current!
    var rechecked = laterMove
    rechecked.date = net.clock.addingTimeInterval(1)
    rechecked.linkDate = rechecked.date
    rechecked.servicesDate = rechecked.date
    precondition(pilot.checked(rechecked, against: base, began: rechecked.date, previous: laterMove) == .unverified,
                 "A previous restoration is not a fresh observation of another move")

    let callback = pilot.connectionCheck()
    net.afterRefresh = callback
    precondition(ConnectionGuide(pilot, snapshot: laterMove, routes: net.rows).step == .checking)
    net.approve("New selected network")
    net.afterRefresh = nil
    let events = pilot.book.events.count
    callback()
    precondition(pilot.book.events.count == events && pilot.checkStatus == nil, "Reference switched in flight")
    let late = pilot.connectionCheck()
    pilot.activate(pilot.environments.first { $0.groupID == pilot.officeID })
    let office = pilot.book.events.count
    late()
    precondition(pilot.book.events.count == office && pilot.checkStatus == nil, "Session switched in flight")
    print("PASS pending, incomplete, expired, cached and cross-scope reports, delayed reference and session changes")
}

private func testConnectionDraft() {
    LiveAccess.allow(false)
    defer { LiveAccess.allow(true) }
    let pilot = Pilot()
    pilot.start(demonstration: true, temporary: true)
    defer { pilot.stop() }
    pilot.tryLab(changed: false)
    let net = pilot.network
    let draft = ConnectionDraft(pilot)
    precondition(draft.matches(pilot))
    pilot.select(pilot.journal.live.last)
    precondition(!draft.matches(pilot))
    let selected = ConnectionDraft(pilot)
    pilot.simulateHardware(.withoutDisk)
    precondition(!selected.matches(pilot))
    let afterDevice = ConnectionDraft(pilot)
    net.approve("Other network")
    precondition(!afterDevice.matches(pilot))
    let other = ConnectionDraft(pilot)
    net.select("en0")
    precondition(!other.matches(pilot))
    net.simulate(.normal)
    let before = ConnectionDraft(pilot)
    net.simulate(.speed)
    precondition(!before.matches(pilot))
    let place = pilot.activePlace!
    pilot.savePlace(place.name, label: place.label, note: place.note, versionOf: place.groupID)
    precondition(pilot.activePlace?.id != place.id && pilot.activePlace?.groupID == place.groupID)
    let version = ConnectionDraft(pilot)
    pilot.activate(place)
    precondition(!version.matches(pilot) && net.baseline?.id == place.network?.id)
    precondition(net.baseline?.link.media == "1 Gb/s" && net.current?.link.media == "100 Mb/s")
    print("PASS setup naming guards and reverting to the earlier version")
}

private func testPortEvidence() throws {
    LiveAccess.allow(false)
    defer { LiveAccess.allow(true) }
    let pilot = Pilot()
    pilot.start(demonstration: true, temporary: true)
    defer { pilot.stop() }
    pilot.tryLab(changed: false)
    let net = pilot.network
    let base = net.baseline!
    var failures = [String]()
    func check(_ condition: Bool, _ message: String) {
        if !condition { failures.append(message) }
    }
    func contradict(_ current: NetworkSnapshot) throws -> NetworkSnapshot {
        var snapshot = current
        var map = snapshot.infrastructure!
        map.ports?[6].state = "Down"
        let report = try PortMap.decode(JSONEncoder().encode(map))
        snapshot.infrastructure = report
        snapshot.attachment = report.attachment
        return snapshot
    }

    let good = net.current!
    let down = try contradict(good)
    check(PortFace(down) == nil && down.attachment == nil, "Offline port highlighted")
    check(down.infrastructure!.path(to: "access").isEmpty, "Offline socket used in a path")
    check(down.infrastructure!.offlineAttachment, "Missing explanation for contradictory report")
    var disabled = good
    disabled.infrastructure?.nodes[1].availability = "DISABLED"
    check(PortFace(disabled) == nil && disabled.infrastructure?.offlineAttachment == true, "Disabled switch verified")
    var unnamed = good
    unnamed.infrastructure?.links[0].portA = "?"
    check(PortFace(unnamed) == nil && !unnamed.unavailable(from: base).isEmpty, "Unknown port verified")
    let graph = AtlasGraph(link: down.link, records: [], map: down.infrastructure)
    check(AtlasLayout(graph, focus: "access").pathLabel.contains("Offline"), "Map omitted offline status")
    check(pilot.checked(down, against: base, began: down.linkDate!) == .unverified, "False match")
    let guide = ConnectionGuide(pilot, snapshot: down, routes: net.rows)
    check(guide.step == .incomplete && guide.sourceNeeded == .report && guide.missing.contains { $0.contains("offline") }, "Contradiction not explained")

    var two = good
    two.infrastructure?.ports?[12].state = "Up"
    two.infrastructure?.links.append(.init(a: "pi2", portA: "eth1", b: "access", portB: "13",
                                             evidence: "controller", speed: "100 Mb/s", vlan: "40"))
    let face = PortFace(two)!
    let clicked = face.jacks.first { $0.id == "13" }!
    check(face.jack(for: .station("pi2")) == nil, "Ambiguous station selected a port")
    let chosen = PortFace(two, focus: clicked.focus)?.jack(for: clicked.focus)
    check(chosen?.id == "13" && chosen?.speed == "100 Mb/s" && chosen?.vlan == "40", "Second interface selected first port")

    let remote = PortFace(two, focus: .station("proxmox"))!
    let other02 = remote.jack(for: .station("proxmox"))!
    let remoteSelection = PortFace(two, focus: other02.focus)!.jack(for: other02.focus)
    check(remoteSelection?.socket == PortMap.Socket(device: "core", name: "02"), "Switched to same number on another switch")
    for role in ["managed switch", "unmanaged switch"] {
        var labeled = good
        let core = labeled.infrastructure!.nodes.firstIndex { $0.id == "core" }!
        labeled.infrastructure!.nodes[core].role = role
        let focus = PortFace.Focus.station("proxmox")
        let located = PortFace(labeled, focus: focus)?.jack(for: focus)
        check(located?.socket == other02.socket, "Locate port lost the remote " + role)
    }

    var shared = good
    shared.infrastructure?.ports?[1].speed = nil
    shared.infrastructure?.ports?[1].vlan = nil
    shared.infrastructure?.links.append(.init(a: "pi4", portA: "eth1", b: "access", portB: "02",
                                               evidence: "controller", speed: "100 Mb/s", vlan: "40"))
    let jack = PortFace(shared)!.jacks[1]
    check(jack.title == "Multiple reports" && jack.speed == nil && jack.vlan == nil &&
          jack.client == nil, "Shared port borrowed first client evidence")
    shared.infrastructure?.ports?[1].vlan = "30"
    check(PortFace(shared)!.jacks[1].vlan == "30", "Independent socket metadata lost")

    net.simulate(.port)
    let moved = net.current!
    let key = moved.changes(from: base).first { $0.field == "Reported switch port" }!.key!
    net.simulate(.normal)
    let recovery = try contradict(net.current!)
    check(!recovery.confirmedFields(from: base).contains(key), "Offline port confirmed restoration")
    check(pilot.checked(recovery, against: base, began: recovery.linkDate!, previous: moved) == .unverified, "False recovery")
    check(pilot.checked(net.current!, against: base, began: recovery.linkDate!, previous: moved) == .recovered, "Valid recovery blocked")

    net.simulate(.slowMove)
    pilot.savedView = true
    pilot.go(.changes)
    check(!pilot.showingSaved && pilot.connection?.link.media == "100 Mb/s", "Sidebar Changes kept Saved")
    precondition(failures.isEmpty, failures.joined(separator: ", "))
    print("PASS offline assignment, recheck, shared and multi-interface ports, Saved to Changes")
}
