import Foundation

func testConnection() throws {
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
    precondition(pilot.readiness.map(\.result) == [.passed, .passed, .passed, .passed])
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
    precondition(pilot.readiness[2].result == .changed)
    precondition(pilot.connectionChanges.map(\.field).sorted() == ["Ethernet media", "Reported switch port"])
    precondition(PortFace(pilot.connection!)?.mac == "14" && pilot.connection?.link.media == "100 Mb/s")
    pilot.portFocus = "nas"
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
    precondition(pilot.readiness.last?.result == .unknown)
    pilot.activate(pilot.environments.first { $0.groupID == pilot.officeID })
    precondition(pilot.connection?.attachment == nil && pilot.connection?.link.id == "en8")
    precondition(pilot.book.context?.currentReadings.isEmpty == true)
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
