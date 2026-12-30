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
