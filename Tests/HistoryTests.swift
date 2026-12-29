import Foundation
import CryptoKit

func testHistory() throws {
    let start = DeskDemo.start
    var j = Journal()
    for s in [0, 10] { DeskDemo.advance(&j, to: s) }
    let dock = j.live.first { $0.device.token == "dock" }!.id
    let ssd = j.live.first { $0.device.token == "ssd" }!.id
    let saved = j.revisions[0]
    precondition(j.approved(dock) && j.findings(for: dock).isEmpty)
    j.observe(DeskDemo.devices(0).reversed(), at: DeskDemo.clock(15))
    precondition(j.events.count == 5 && j.live.count == 4)
    var gate = ReviewGate()
    precondition(gate.alerts(j).isEmpty)
    DeskDemo.advance(&j, to: 30)
    let findings = j.findings(for: dock)
    precondition(findings.filter { $0.actionable }.map(\.title) == ["New keyboard interface"])
    precondition(findings.contains { $0.recordID == ssd && $0.category == .performance && $0.before == "5 Gb/s" && $0.after == "480 Mb/s" })
    precondition(gate.alerts(j) == [dock] && gate.alerts(j).isEmpty)
    DeskDemo.advance(&j, to: 42)
    precondition(j.findings(for: dock).contains { $0.title == "Missing accessory" })
    DeskDemo.advance(&j, to: 45)
    precondition(!j.findings(for: dock).contains { $0.title == "Missing accessory" })
    precondition(j.revisions.count == 1 && j.revisions[0].id == saved.id)
    precondition(j.revisions[0].records.map(\.device) == saved.records.map(\.device))
    precondition(!j.approved(dock))
    j.approve(dock, name: "Version two", at: DeskDemo.clock(50))
    precondition(j.revisions.count == 2 && j.approved(dock))
    precondition(j.findings(for: dock, against: saved).contains { $0.title == "New keyboard interface" })
    j.revoke(dock, at: DeskDemo.clock(51))
    precondition(j.baseline(dock) == nil && j.revisions.count == 2)
    j.forget(ssd)
    precondition(!j.revisions.flatMap(\.records).contains { $0.id == ssd })
    precondition(!j.events.contains { $0.recordID == ssd })

    var a = Device(token: "one", path: "1", name: "Adapter", kinds: [.serial], ports: ["/dev/cu.1"])
    var b = a
    b.token = "two"
    b.path = "2"
    j = Journal()
    j.observe([a,b], at: start)
    precondition(j.live.count == 2 && j.live.allSatisfy { $0.confidence == .ambiguous })
    let order = j.live.map(\.id)
    j.observe([b,a], at: start)
    precondition(j.live.map(\.id) == order && j.events.count == 2)
    j.approve(order[0], name: "A", at: start)
    j.observe([], at: start)
    j.observe([a,b], at: start)
    precondition(!j.approved(order[0]))
    j = Journal()
    j.observe([a], at: start)
    let weak = j.live[0].id
    j.approve(weak, name: "", at: start)
    j.gap(at: start, reason: "Sleep")
    j.observe([a], at: start)
    precondition(j.live[0].confidence == .weak && !j.approved(weak))
    precondition(j.events.contains { $0.action == .gap })
    a.serial = "PRIVATE-RAW-SERIAL"
    b.serial = a.serial
    let key = SymmetricKey(size: .bits256)
    j = Journal()
    j.observe([a,b], at: start, key: key)
    precondition(j.live.allSatisfy { $0.confidence == .ambiguous })
    let data = try JSONEncoder().encode(j)
    precondition(!String(decoding: data, as: UTF8.self).contains("PRIVATE-RAW-SERIAL"))
    precondition(a.prepared(key: key).digest != a.prepared(key: SymmetricKey(size: .bits256)).digest)
    j = Journal()
    j.observe([a], at: start, key: key)
    let id = j.live[0].id
    j.approve(id, name: "", at: start)
    a.path = "3"
    a.ports = ["/dev/cu.2"]
    a.token = "moved"
    j.observe([a], at: start, key: key)
    precondition(j.live[0].id == id && j.approved(id) && j.findings(for: id).allSatisfy { $0.category == .path })
    precondition(j.live[0].device.requestMA == nil)
    a.serial = "different"
    j.observe([a], at: start, key: key)
    precondition(j.live[0].id != id && !j.approved(j.live[0].id))
    j = Journal()
    a.kinds = [.storage]
    j.observe([a], at: start, key: key)
    let disk = j.live[0].id
    j.approve(disk, name: "", at: start)
    a.kinds = [.storage, .hid, .network]
    a.volumes = [Volume(name: "Test", mounted: false, removable: true)]
    j.observe([a], at: start, key: key)
    let changes = j.findings(for: disk).map(\.title)
    for title in ["New HID interface", "New network interface", "Storage now has other functions", "Unexpected removable media"] {
        precondition(changes.contains(title))
    }
    precondition(!changes.contains { $0.lowercased().contains("keyboard") })
    for i in 1...4 {
        j.observe([], at: DeskDemo.clock(i*2), key: key)
        j.observe([a], at: DeskDemo.clock(i*2+1), key: key)
    }
    precondition(j.findings(for: disk).contains { $0.title == "Repeated reconnects" })
    precondition(clean("a\u{202e}b\n\t\u{0000}c") == "a b c")
    precondition(clean(String(repeating: "💻", count: 10000)).count == 100)
    print("PASS history, matching, rules, coalescing, gaps and hostile text")
}
