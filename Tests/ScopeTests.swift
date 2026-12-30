import Foundation

private struct ScopeFailures: Error, CustomStringConvertible {
    let description: String
}

/// Feed the decoder exactly what an earlier or newer controller export can say.
/// Swift's synthesized decoders ignore fields they do not understand.
func testScopes() throws {
    let time = "2026-01-15T12:00:10Z"
    let link = SampleNetwork.link(false)
    let lab = PortMap.Station(id: "lab", name: "Lab switch", role: "switch")
    let core = PortMap.Station(id: "core", name: "Core switch", role: "switch")
    let nas = PortMap.Station(id: "nas", name: "Archive NAS", role: "storage", ip: "192.0.2.8")
    let mac = PortMap.Station(id: "mac", name: "This Mac", role: "computer", ip: "192.0.2.42")
    let port = PortMap.Link(a: "nas", portA: "eth0", b: "lab", portB: "07", evidence: "controller")
    let moved = PortMap.Link(a: "core", portA: "04", b: "nas", portB: "eth0", evidence: "controller")
    let base = PortMap(version: 1, observed: time, interface: link.id, nodes: [mac, lab, core, nas], links: [port])
    func snapshot(_ map: PortMap, _ scope: String? = "lab-report", complete: Bool? = true) throws -> NetworkSnapshot {
        let encoded = try JSONEncoder().encode(map)
        var object = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        object["scope"] = scope
        object["complete"] = complete
        let report = try PortMap.decode(JSONSerialization.data(withJSONObject: object))
        return NetworkSnapshot(name: "Lab", date: report.date!, link: link, attachment: report.attachment, infrastructure: report)
    }
    var failures = [String]()
    func check(_ ok: Bool, _ title: String) {
        if !ok { failures.append(title) }
    }
    let saved = try snapshot(base)
    var vm = base
    vm.nodes = [mac, .init(id: "host", name: "Lab host", role: "proxmox")]
    vm.links = []
    var second = try snapshot(vm, "proxmox")
    second.link.media = "100 Mb/s"
    check(second.changes(from: saved).map(\.field) == ["Ethernet media"], "Cross-controller disappearance")
    check(!second.unavailable(from: saved).isEmpty, "No indication of mismatched inventory scope")
    var changed = base
    changed.links = [moved]
    let migration = try snapshot(changed)
    let moves = migration.changes(from: saved)
    check(moves.count == 1 && moves.first?.field.hasPrefix("Port assignment") == true &&
          moves.first?.old.contains("Lab switch · 07") == true && moves.first?.new.contains("Core switch · 04") == true,
          "Cross-switch NAS move with reversed endpoint order")
    check(try snapshot(changed, "office").changes(from: saved).isEmpty, "Reused station IDs across different sites")
    changed.links = [moved, port]
    let conflict = try snapshot(changed)
    check(conflict.changes(from: saved).isEmpty && !conflict.unavailable(from: saved).isEmpty,
          "Multiple new assignments for the same client interface")
    changed.links = []
    changed.nodes.removeLast()
    check(try snapshot(changed, complete: false).changes(from: saved).isEmpty, "Partial page cannot remove stations")
    check(try snapshot(changed, nil, complete: nil).changes(from: snapshot(base, nil, complete: nil)).isEmpty,
          "Legacy reports without scope cannot prove removal")
    check(try snapshot(changed).changes(from: saved).contains { $0.field == "Missing from inventory" },
          "Complete same-scope reports can show a missing station")
    var old = base
    old.observed = "2026-01-15T09:00:00Z"
    old.nodes[3].firmware = "1.0"
    var stale = try snapshot(old)
    stale.date = saved.date
    var upgrade = base
    upgrade.nodes[3].firmware = "2.0"
    check(try stale.changes(from: snapshot(upgrade)).isEmpty, "Expired inventory cannot establish firmware changes")
    changed = base
    changed.links = [.init(a: "lab", portA: "07", b: "nas", portB: "eth0", evidence: "controller")]
    check(try snapshot(changed).changes(from: saved).isEmpty, "Reversing a link is not a move")
    let assignmentKey = moves.first?.key ?? ""
    check(saved.confirmedFields(from: saved).contains(assignmentKey) &&
          !conflict.confirmedFields(from: saved).contains(assignmentKey), "Only a definite assignment may confirm a fix")

    changed.links = []
    let detached = try snapshot(changed)
    check(detached.changes(from: saved).first?.field.hasPrefix("Port assignment removed") == true &&
          saved.changes(from: detached).first?.field.hasPrefix("Port assignment added") == true,
          "Link added and removed while client retained")
    let partial = try snapshot(changed, complete: false)
    check(partial.infrastructure!.assignments(from: saved.infrastructure!).first?.kind == .unknown &&
          partial.changes(from: saved).isEmpty, "No removal when a page of assignments is missing")
    check(conflict.infrastructure!.assignments(from: saved.infrastructure!).first?.kind == .conflicting,
          "Contradictory simultaneous assignments must not appear resolved")
    let eth1 = PortMap.Link(a: "nas", portA: "eth1", b: "core", portB: "05", evidence: "controller")
    var dual = base
    dual.links = [eth1, port]
    var dualChanged = dual
    dualChanged.links = [moved, eth1]
    let directions = try snapshot(dualChanged).changes(from: snapshot(dual))
    check(directions.count == 1 && directions.first?.key == assignmentKey, "Independent NICs in reversed order")
    changed.links = [moved]
    changed.links[0].trunk = true
    check(try snapshot(changed).changes(from: saved).isEmpty, "Trunk must not imply a direct move")
    changed.links[0].trunk = nil
    changed.links[0].aggregate = true
    check(try snapshot(changed).changes(from: saved).isEmpty, "Aggregate must not imply a direct move")
    changed.links[0].aggregate = nil
    changed.ports = [.init(device: "core", name: "04", uplink: true)]
    check(try snapshot(changed).changes(from: saved).isEmpty, "Shared uplink must not imply a direct move")
    changed.ports = nil
    changed.nodes[3].ambiguous = true
    check(try snapshot(changed).changes(from: saved).isEmpty, "Uncertain identity must not move")
    changed.nodes[3].ambiguous = nil
    changed.links[0].evidence = "inferred"
    check(try snapshot(changed).changes(from: saved).isEmpty, "Replacing a measured link with inference is unknown")
    changed = base
    changed.nodes[1].name = "Renamed switch"
    check(try snapshot(changed).changes(from: saved).isEmpty, "A rename is not a move")
    changed.nodes.append(.init(id: "nas2", name: nas.name, role: nas.role, ip: nas.ip))
    changed.links.append(.init(a: "nas2", portA: "eth0", b: "lab", portB: "07", evidence: "controller"))
    let shared = try snapshot(changed)
    check(shared.changes(from: saved).map(\.field) == ["Infrastructure added"] &&
          !shared.confirmedFields(from: saved).contains(assignmentKey), "Shared port and identical names do not merge")
    changed.ports = [.init(device: "core", name: "1"), .init(device: "core", name: "1")]
    check((try? snapshot(changed)) == nil, "Duplicate port number")
    changed.ports = [.init(device: "core", name: "1", state: "on\nline")]
    check((try? snapshot(changed)) == nil, "Hostile port status")
    changed.ports = nil
    changed.nodes[3].services = ["Files", String(repeating: "x", count: 101)]
    check((try? snapshot(changed)) == nil, "Oversize service label")
    var left = saved
    var right = migration
    left.environmentID = UUID()
    right.environmentID = UUID()
    right.link.media = "100 Mb/s"
    check(right.changes(from: left).isEmpty && right.confirmedFields(from: left).isEmpty, "Same NIC at different locations")
    left = saved
    left.neighbor = "Lab · 07"
    left.neighborDate = saved.date
    right = left
    right.neighbor = "Core · 04"
    check(right.changes(from: left).map(\.field) == ["LLDP neighbor"], "Live LLDP neighbor")
    right.neighborDate = saved.date.addingTimeInterval(-901)
    check(right.changes(from: left).isEmpty && right.unavailable(from: left).contains("LLDP"),
          "Expired LLDP neighbor cannot be compared")
    right = left
    right.neighborDate = nil
    check(!right.confirmedFields(from: left).contains("LLDP neighbor"), "Undated LLDP cannot prove recovery")
    right.link.dns = []
    check(!right.confirmedFields(from: left).contains("DNS servers") &&
          left.confirmedFields(from: left).contains("DNS servers"), "DNS restoration needs a comparable reading")
    left.services = ["Print", "Files"]
    left.servicesDate = saved.date
    right = left
    right.services = []
    let lost = Set(right.changes(from: left).compactMap(\.key))
    check(lost.count == 2 && lost.isSubset(of: left.confirmedFields(from: left)),
          "Each returning advertisement must confirm only its own finding")
    right.servicesDate = nil
    check(right.changes(from: left).isEmpty && right.unavailable(from: left).contains("Bonjour"),
          "Undated Bonjour cannot prove disappearance")
    var smart = base
    smart.provider = "Home Assistant"
    smart.nodes = [mac, .init(id: "bridge", name: "Hub", role: "bridge")]
    smart.links = []
    let controller = try snapshot(smart, "smart-home", complete: false)
    smart.nodes.append(.init(id: "light", name: "Lamp", role: "device", area: "Desk"))
    smart.links = [.init(a: "bridge", portA: "Bridge", b: "light", portB: "Via", evidence: "logical")]
    let lamp = try snapshot(smart, "smart-home", complete: false)
    let seen = lamp.changes(from: controller)
    check(seen.map(\.field) == ["Newly observed device"] && seen.first?.new == "Lamp",
          "Permission-limited inventories can positively observe an additional IoT record")
    check(controller.changes(from: lamp).isEmpty, "A visibility change cannot prove the IoT record was removed")
    let lampKey = seen.first?.key ?? ""
    check(!lampKey.isEmpty && !controller.confirmedFields(from: controller).contains(lampKey) &&
          !lamp.confirmedFields(from: controller).contains(lampKey),
          "Returning to a partial inventory does not verify a new record was removed")
    check(try snapshot(smart, "other-home", complete: false).changes(from: controller).isEmpty,
          "IoT observations cannot cross installations")
    var trunk = base
    trunk.links.append(.init(a: "lab", portA: "16", b: "core", portB: "04", evidence: "lldp",
                             speed: "10 Gb/s", vlan: "10", trunk: true))
    let uplink = try snapshot(trunk)
    trunk.links[1] = .init(a: "core", portA: "04", b: "lab", portB: "16", evidence: "lldp",
                           speed: "1 Gb/s", vlan: "20", trunk: true)
    let metrics = try snapshot(trunk).changes(from: uplink)
    check(metrics.count == 2 && metrics.contains { $0.field.hasPrefix("Port speed") } &&
          metrics.contains { $0.field.hasPrefix("VLAN") }, "Reported uplink metrics survive edge reversal")
    trunk.links[1].portA = "05"
    check(try snapshot(trunk).changes(from: uplink).isEmpty, "Different switch uplinks are not client moves")
    var absent = upgrade
    absent.nodes[3].firmware = nil
    check(try snapshot(absent).unavailable(from: snapshot(upgrade)).contains("firmware"),
          "A lost firmware observation must appear as unavailable")
    if !failures.isEmpty { throw ScopeFailures(description: failures.joined(separator: " | ")) }
    print("PASS scoped inventory, independent local metrics and reported port moves")
}
