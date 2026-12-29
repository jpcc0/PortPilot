import Foundation
import CryptoKit

func testHistory() throws {
    testUpstreamChangeAndSpoofableIDs()
    testRapidReplacement()
    testNotificationScope()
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

private func testRapidReplacement() {
    var j = Journal()
    var device = Device(token: "r1", path: "1", name: "Adapter", kinds: [.serial])
    j.observe([device], at: DeskDemo.start)
    let id = j.live[0].id
    j.approve(id, name: "Adapter", at: DeskDemo.clock(1))

    device.token = "r2"
    device.kinds = [.network]
    j.observe([device], at: DeskDemo.clock(2))
    let transition = j.events.suffix(3)
    precondition(transition.map(\.action) == [.disconnected, .connected, .interfaces_changed])
    precondition(transition.first?.device?.kinds == [.serial] && transition.last?.device?.kinds == [.network])
    precondition(transition.allSatisfy { $0.recordID == id })
    precondition(!j.approved(id) && j.revisions[0].records[0].device.kinds == [.serial])

    device.token = "r3"
    j.observe([device], at: DeskDemo.clock(3))
    precondition(j.findings(for: id).contains { $0.title == "Repeated reconnects" })
    j.gap(at: DeskDemo.clock(4), reason: "Sleep")
    let count = j.events.count
    device.token = "wake"
    j.observe([device], at: DeskDemo.clock(5))
    precondition(j.events.count == count && j.live.first?.id == id)
    precondition(!j.findings(for: id).contains { $0.title == "Repeated reconnects" })
}

private func testNotificationScope() {
    var j = Journal()
    var gate = ReviewGate()
    var tree = DeskDemo.devices(0)
    j.observe(tree, at: DeskDemo.start)
    let dock = j.live.first { $0.parent == nil }!.id
    let serial = j.records.firstIndex { $0.device.token == "serial" }!
    j.approve(dock, name: "Desk", at: DeskDemo.clock(1))
    tree[0].revision = "Updated"
    j.observe(tree, at: DeskDemo.clock(2))
    precondition(gate.alerts(j) == [dock] && gate.alerts(j).isEmpty)
    // Approving is a separate user action without an intervening scan.
    j.approve(dock, name: "Desk", at: DeskDemo.clock(3))
    tree[0].revision = "Again"
    j.observe(tree, at: DeskDemo.clock(4))
    precondition(gate.alerts(j) == [dock] && gate.alerts(j).isEmpty)

    // An unresolved root change cannot suppress a child arriving later.
    tree[3].kinds.insert(.network)
    j.observe(tree, at: DeskDemo.clock(5))
    precondition(gate.alerts(j) == [dock] && gate.alerts(j).isEmpty)
    tree[3].token = "new-instance"
    j.observe(tree, at: DeskDemo.clock(6))
    precondition(gate.alerts(j) == [dock] && gate.alerts(j).isEmpty)
    j.records[serial].mutedUntil = DeskDemo.clock(10)
    tree[3].keyboard = true
    tree[3].kinds.insert(.hid)
    j.observe(tree, at: DeskDemo.clock(7))
    precondition(gate.alerts(j).isEmpty)
    j.observe(tree, at: DeskDemo.clock(11))
    precondition(gate.alerts(j).isEmpty)
    tree[3].keyboard = false
    j.observe(tree, at: DeskDemo.clock(12))
    precondition(gate.alerts(j) == [dock]) // generic HID now differs
    tree[3].keyboard = true
    j.observe(tree, at: DeskDemo.clock(13))
    precondition(gate.alerts(j) == [dock]) // cleared, then observed again
    let root = j.records.firstIndex { $0.id == dock }!
    j.records[root].mutedUntil = DeskDemo.clock(20)
    j.observe(Array(tree.dropLast()), at: DeskDemo.clock(14))
    precondition(gate.alerts(j).isEmpty)
    j.observe(tree, at: DeskDemo.clock(15))
    precondition(gate.alerts(j).isEmpty)
    j.observe(tree, at: DeskDemo.clock(25))
    precondition(gate.alerts(j).isEmpty)
    j.observe(tree, at: DeskDemo.clock(80))
    precondition(!j.findings(for: dock).contains { $0.title == "Repeated reconnects" })
}

private func testUpstreamChangeAndSpoofableIDs() {
    var j = Journal()
    var tree = DeskDemo.devices(0)
    j.observe(tree, at: DeskDemo.start)
    let dock = j.live.first { $0.device.token == "dock" }!.id
    let disk = j.live.first { $0.device.token == "ssd" }!.id
    j.approve(dock, name: "Approved desk", at: DeskDemo.clock(1))
    tree[0].token = "different-hub"
    tree[0].digest = "different-serial"
    for i in 1..<tree.count { tree[i].parent = "different-hub" }
    j.observe(tree.reversed(), at: DeskDemo.clock(2))
    let replacement = j.live.first { $0.parent == nil }!
    precondition(replacement.id != dock && !j.approved(replacement.id))
    precondition(j.record(disk)?.parent == replacement.id && !j.approved(disk))
    precondition(j.record(dock)?.connected == false)
    precondition(j.baseline(disk)?.records.first { $0.id == disk }?.parent == dock)
    precondition(j.events.contains { $0.action == .moved && $0.recordID == disk })

    let key = SymmetricKey(size: .bits256)
    var adapter = tree[1]
    for raw in ["", "000000", "Unknown", " N/A ", String(repeating: "s", count: 1100)] {
        adapter.serial = raw
        precondition(adapter.prepared(key: key).digest == nil)
    }
    adapter.serial = "A\nB"
    let first = adapter.prepared(key: key)
    adapter.serial = "A B"
    precondition(first.digest != adapter.prepared(key: key).digest)

    var network = tree[2]
    network.parent = nil
    j = Journal()
    j.observe([network], at: DeskDemo.start)
    let ethernet = j.live[0].id
    j.approve(ethernet, name: "Network adapter", at: DeskDemo.clock(1))
    network.networks = ["en20", "en20"]
    j.observe([network], at: DeskDemo.clock(2))
    precondition(j.findings(for: ethernet).isEmpty)
    network.networks.append("en21")
    j.observe([network], at: DeskDemo.clock(3))
    precondition(j.findings(for: ethernet).map(\.title) == ["New network interface"])
    precondition(j.events.last?.action == .interfaces_changed)
}
