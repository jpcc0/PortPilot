import Foundation
import PDFKit

func testIncidents() throws {
    let model = Pilot()
    model.start(demonstration: true, temporary: true)
    model.advance()
    model.openNetwork()
    let network = model.network
    network.approve("Studio network")
    let expected = network.current!
    precondition(expected.infrastructure?.nodes.count == 14)
    let complete = AtlasGraph(link: expected.link, records: model.journal.records, map: expected.infrastructure, includeAccessories: true)
    for role in [AtlasGraph.Role.drive, .serial] {
        let endpoint = complete.nodes.values.first { $0.role == role }!
        let path = AtlasLayout(complete, focus: endpoint.id)
        precondition(path.path.compactMap { complete.nodes[$0]?.role } == [.computer, .dock, role])
        precondition(endpoint.recordID != nil)
    }
    let layout = AtlasLayout(complete, focus: "gw")
    precondition(layout.path.compactMap { complete.nodes[$0]?.role } == [.computer, .dock, .ethernet, .switch, .switch, .router])
    for (id, point) in layout.positions {
        precondition(!layout.positions.contains { $0.key != id && abs($0.value.x - point.x) < AtlasLayout.card.width && abs($0.value.y - point.y) < AtlasLayout.card.height })
    }
    model.savePlace("Office", label: "Lab 1", note: "Private instructions")
    let saved = model.book.places[0]
    precondition(saved.compare(network.current, journal: model.journal).isEmpty)
    precondition(model.book.suggestion(current: expected, hardware: model.journal.live)?.id == saved.id)
    var weak = expected
    weak.link.dns = []
    weak.attachment = nil
    precondition(model.book.suggestion(current: weak, hardware: []) == nil)
    model.savePlace("Another office", label: "Lab 2", note: "")
    precondition(model.book.suggestion(current: expected, hardware: model.journal.live) == nil)
    precondition(model.journal.revisions.count == 1 && network.baselines.count == 1)

    for (option, field) in [(Scenario.gateway,"Gateway"),(.dns,"DNS servers"),(.speed,"Ethernet media"),
                             (.port,"Reported switch port"),(.vlan,"VLAN"),(.offline,"Availability"),
                             (.service,"Service no longer seen")] {
        network.simulate(option)
        precondition(network.differences.contains { $0.field.hasPrefix(field) }, field)
        let count = model.book.events.count
        network.publish()
        precondition(model.book.events.count == count)
        network.simulate(.normal)
        precondition(network.differences.isEmpty)
    }
    var changed = expected
    changed.link.firewall = "Off"
    changed.link.wifiSecurity = "Open"
    var baseline = expected
    baseline.link.wifiSecurity = "WPA2"
    let labels = changed.changes(from: baseline).map(\.field)
    precondition(labels.contains("Firewall") && labels.contains("Wi-Fi security"))
    model.simulateHardware(.keyboard)
    let incident = model.book.events.first { $0.title == "New keyboard interface" }!
    model.mark(incident.id) {
        $0.acknowledged = true
        $0.bookmark = true
        $0.note = "/Users/PrivateName"
    }
    precondition(model.journal.revisions.count == 1)
    precondition(!model.journal.revisions[0].records.contains { $0.device.keyboard })
    precondition(!saved.compare(network.current, journal: model.journal).isEmpty)
    model.simulateHardware(.withoutDisk)
    precondition(model.book.events.contains { $0.title == "Missing accessory" })
    let withoutDisk = AtlasGraph(link: expected.link, records: model.journal.records, map: nil, includeAccessories: true)
    precondition(!withoutDisk.nodes.values.contains { $0.role == .drive })
    model.simulateHardware(.unplug)
    precondition(model.journal.live.isEmpty)
    precondition(model.book.events.contains { $0.title == "Approved accessory absent" })
    model.simulateHardware(.normal)
    precondition(model.journal.live.count == 4)
    let stream = model.book.history(model.journal)
    precondition(stream.map(\.date) == stream.map(\.date).sorted(by: >))
    precondition(Set(stream.map(\.id)).count == stream.count)
    precondition(Set(stream.map(\.domain)).count == 4)
    let report = TimelineReport(entries: stream, marks: model.book.marks, simulated: true)
    let json = try report.json()
    let pdf = try report.pdf()
    let document = PDFDocument(data: pdf)!
    for text in [String(decoding: json, as: UTF8.self), document.string!] {
        for secret in ["PrivateName", "Office", "192.0.2.", "Studio", "en8", "Desk dock", "2001:db8", "Private instructions"] {
            precondition(!text.contains(secret), secret)
        }
        precondition(text.contains("New keyboard interface"))
    }
    precondition(report.rows.contains { $0.acknowledged && $0.bookmarked })
    let url = URL(fileURLWithPath: ".build").appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = IncidentStore(url: url)
    try store.save(model.book)
    let copy = try store.read()
    precondition(copy.places.count == 2 && copy.marks[incident.id.uuidString]?.bookmark == true)
    precondition(copy.prior["en8"]?.link.maskedMAC == nil && copy.prior["en8"]?.link.lease == nil)
    model.closeNetwork()
    model.openNetwork()
    precondition(network.baselines.count == 1 && !network.rows.isEmpty)
    model.sample()
    precondition(model.book.places.isEmpty && model.book.marks.isEmpty && network.baselines.isEmpty)
    precondition(!network.acceptController(SampleNetwork.map(false), anchor: "not-the-current-link"))
    model.stop()
    precondition(network.rows.isEmpty && !network.browsing)
    print("PASS saved environments, unified chronology, network changes, security evidence, acknowledgement, redacted timeline and simulation isolation")
}

func testNetworkWatch() throws {
    let watch = NetworkWatch()
    var updates = 0
    watch.start { updates += 1 }
    precondition(watch.active)
    for _ in 0..<10 { watch.schedule() }
    RunLoop.main.run(until: Date().addingTimeInterval(1.1))
    precondition(updates == 1)
    watch.schedule()
    watch.stop()
    RunLoop.main.run(until: Date().addingTimeInterval(1))
    precondition(updates == 1 && !watch.active)
    let net = NetworkReview()
    net.enter(demo: false, preferred: nil, persist: false)
    net.pause()
    precondition(net.stale && !net.browsing && net.current == nil)
    net.resume()
    let deadline = Date().addingTimeInterval(12)
    while net.busy && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    precondition(net.observed != nil && !net.stale && !net.browsing)
    net.leave()
    precondition(net.current == nil && !net.busy)
    print("PASS live network change observer, debounce, cancellation and controlled sleep/wake refresh")
}
