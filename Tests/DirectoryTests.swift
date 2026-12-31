import Foundation

func testDirectory() throws {
    var context = ReviewContext()
    context.begin(UUID())
    let when = Date(timeIntervalSince1970: 1_768_478_400)
    func reading(_ scope: String?, _ provider: String, _ seconds: Int, _ role: String = "pi") -> SourceReading {
        let date = when.addingTimeInterval(Double(seconds))
        let label = ISO8601DateFormatter().string(from: date)
        let nodes: [PortMap.Station] = [.init(id: "mac", name: "This Mac", role: "computer", ip: "192.0.2.42"),
                                        .init(id: "s", name: "Lab", role: "switch"),
                                        .init(id: "pi", name: "Node", role: role, ip: "192.0.2.30")]
        let edges: [PortMap.Link] = [.init(a: "mac", portA: "en8", b: "s", portB: "14", evidence: "controller"),
                                    .init(a: "s", portA: "05", b: "pi", portB: "Eth", evidence: "controller")]
        let map = PortMap(version: 1, observed: label, interface: "en8", nodes: nodes, links: edges,
                          scope: scope, complete: false, provider: provider)
        return SourceReading(environmentID: context.environmentID, sessionID: context.sessionID, date: date, map: map)
    }
    let old = reading("a", "Controller", -120)
    var labMap = reading("a", "Controller", -10).map
    labMap.links[1].portA = "06"
    context.sources = [old]
    context.retain(labMap)
    let inventory = context.sources.last!
    let delayed = reading("a", "Controller", -30)
    var outOfOrder = context
    outOfOrder.sources.append(delayed)
    let current = DirectoryIndex(context: outOfOrder, now: when)
    precondition(current.entries.first(where: { $0.station.id == "pi" })?.reading.id == inventory.id)
    let latestTie = reading("a", "Controller", -10)
    outOfOrder.sources.append(latestTie)
    let tied = DirectoryIndex(context: outOfOrder, now: when)
    precondition(tied.entries.first(where: { $0.station.id == "pi" })?.reading.id == latestTie.id)
    let cluster = reading("k", "Kubernetes", -5, "kubernetes node")
    context.sources.append(cluster)
    let first = DirectoryIndex.deviceKey(inventory, inventory.map.nodes[2])
    let second = DirectoryIndex.deviceKey(cluster, cluster.map.nodes[2])
    precondition(first != second)
    let required = Requirement(kind: .device, device: first)
    let model = Pilot()
    for status in ["Disconnected", "Disabled", "Stopped", "Inactive"] {
        var report = labMap
        report.nodes[2].availability = status
        var isolated = ReviewContext()
        isolated.environmentID = context.environmentID
        isolated.retain(report)
        let devices = DirectoryIndex(context: isolated, now: when)
        let check = Readiness(required, app: model, index: devices)
        precondition(check.result == .changed, "Readiness marked \(status) as \(check.result)")
    }
    let index = DirectoryIndex(context: context, now: when)
    let entry = index[first]!
    precondition(index.entries.count == 4 && entry.current && entry.socket?.name == "06")
    precondition(entry.observations.count == 2 && entry.observations[0].date == old.date)
    let differences = entry.selected.changes(after: entry.observations[0])
    precondition(differences.count == 1 && differences[0].contains("05") && differences[0].contains("06"))
    precondition(index.linked(to: first, in: context).isEmpty)
    index.link(first, second, in: &context, at: when)
    index.link(second, first, in: &context, at: when)
    precondition(index.linked(to: first, in: context).map(\.id) == [second])
    precondition(index.linked(to: second, in: context).first?.socket?.name == "06")
    precondition(context.associations.count == 1)
    context.updateNotes(.init(alias: "  Bench\nPi", room: "Lab", owner: "Team", note: "Approved label only", approved: true), for: first)
    context.track(entry, optional: false)
    context.track(entry, optional: true)
    precondition(context.requirements[context.key]?.count == 1 && context.requirements[context.key]?.first?.optional == true)
    let reloaded = try JSONDecoder().decode(ReviewContext.self, from: JSONEncoder().encode(context))
    let restored = DirectoryIndex(context: reloaded, now: when)
    precondition(restored[first]?.name == "Bench Pi" && restored[second]?.notes.approved == false)
    precondition(restored[first]?.notes.approved == true && reloaded.associations.count == 1)
    DirectoryIndex.unlink(second, first, in: &context)
    context.track(entry, optional: nil)
    precondition(context.associations.isEmpty && context.metadata[first]?.alias == "Bench Pi")
    precondition(context.requirements[context.key]?.isEmpty == true)
    let stale = DirectoryIndex(context: context, now: when.addingTimeInterval(901))
    precondition(stale[first]?.current == false && !stale.canLink(first, second, in: context))
    var partial = reading("a", "Controller", 0).map
    partial.nodes.removeLast()
    partial.links.removeLast()
    context.retain(partial)
    precondition(DirectoryIndex(context: context, now: when)[first]?.current == false)

    var ambiguous = reading("a", "Controller", 1).map
    ambiguous.nodes[2].ambiguous = true
    ambiguous.nodes[1].ip = "192.0.2.30"
    context.retain(ambiguous)
    let uncertain = DirectoryIndex(context: context, now: when)
    let suspect = uncertain.entries.first { $0.station.ambiguous == true }!
    precondition(suspect.id != first && !suspect.notes.approved && suspect.socket == nil)
    precondition(suspect.selected.conflicts.count == 2 && !uncertain.canLink(suspect.id, second, in: context))
    let legacy1 = reading(nil, "File", -2)
    let legacy2 = reading(nil, "File", -1)
    precondition(DirectoryIndex.deviceKey(legacy1, legacy1.map.nodes[2]) != DirectoryIndex.deviceKey(legacy2, legacy2.map.nodes[2]))
    context.begin(context.environmentID)
    precondition(!DirectoryIndex(context: context, now: when).entries.contains(where: \.current))
    context.begin(UUID())
    context.retain(labMap)
    let elsewhere = DirectoryIndex(context: context, now: when)
    precondition(elsewhere[first] == nil && elsewhere.entries.count == 2)
    try testPortTrace()
    try testLargeTrace()
    print("PASS scoped directory identity, device chronology, reversible links, conflicts, readiness and partial reads")
}

private func testPortTrace() throws {
    LiveAccess.allow(false)
    defer { LiveAccess.allow(true) }
    let pilot = Pilot()
    pilot.start(demonstration: true, temporary: true)
    defer { pilot.stop() }
    pilot.tryLab()
    let network = pilot.network
    let now = network.clock
    let link = network.selected!
    let context = pilot.book.context!
    let index = DirectoryIndex(context: context, now: now)
    let web = index.entries.first { $0.name == "Web service" }!
    let cluster = web.reading
    let lab = context.currentReadings.first { $0.scope == "sample.lab" }!
    let pi = DirectoryIndex.deviceKey(lab, lab.map.node("pi2")!)
    let worker = DirectoryIndex.deviceKey(cluster, cluster.map.node("worker-2")!)
    let path = index.trace(from: web.id, reading: cluster.id, link: link, now: now)!
    precondition(path.steps.map(\.name) == ["Web service", "Worker 2", "Pi 2", "Lab switch"])
    precondition(path.stop == nil && path.port?.socket == .init(device: "access", name: "02"))
    precondition(path.steps.map(\.observation.id) == [cluster.id, cluster.id, lab.id, lab.id])
    precondition(index[worker]?.socket == nil && index[pi]?.socket == path.port?.socket)
    guard case .origin = path.steps[0].evidence,
          case .placement(let placement) = path.steps[1].evidence,
          case .association(let confirmed) = path.steps[2].evidence,
          case .physical(let port) = path.steps[3].evidence else { preconditionFailure("Evidence order") }
    precondition(placement.evidence == "logical" && port.link.reported && port.canLocate)
    precondition(context.associations.contains { $0.first == worker && $0.second == pi && $0.date == confirmed })
    precondition(path.steps.map(\.date) == [cluster.date, cluster.date, confirmed, lab.date])
    let targets = path.steps.compactMap { path.target(for: $0) }
    precondition(targets.map(\.focus) == ["web", "worker-2", "pi2", "pi2"])
    precondition(targets.map(\.logical) == [true, true, false, false])
    precondition(targets.map(\.reading.id) == [cluster.id, cluster.id, lab.id, lab.id])
    precondition(index.trace(from: web.id, reading: lab.id, link: link, now: now) == nil)
    let old = index[pi]!.observations.first!
    precondition(old.id != lab.id && index.trace(from: pi, reading: old.id, link: link, now: now)?.stop == .earlierReading)
    precondition(index.trace(from: web.id, reading: cluster.id, link: nil, now: now)?.stop == .otherInterface)
    precondition(index.trace(from: web.id, reading: cluster.id, link: link, now: now.addingTimeInterval(901))?.stop == .historical)

    // Connection uses the station ID, independently of the Mac's port move.
    pilot.portFocus = .station("nas")
    for saved in [false, true, false] {
        pilot.savedView = saved
        let face = PortFace(pilot.connection!, focus: pilot.portFocus)!
        let jack = face.jack(for: pilot.portFocus)
        precondition(face.mac == (saved ? "07" : "14"))
        precondition(jack?.id == "12" && jack?.stations.map(\.id) == ["nas"] && pilot.portFocus == .station("nas"))
    }

    func trace(_ state: ReviewContext) -> PortTrace {
        DirectoryIndex(context: state, now: now).trace(from: web.id, reading: cluster.id, link: link, now: now)!
    }
    var changed = context
    DirectoryIndex.unlink(worker, pi, in: &changed)
    let unlinked = trace(changed)
    precondition(unlinked.steps.map(\.id) == [web.id, worker] && unlinked.stop == .missingAssociation)
    precondition(unlinked.port == nil && unlinked.target(for: unlinked.steps[1])?.logical == true)
    changed = context
    changed.sources.removeAll { $0.scope == lab.scope }
    precondition(trace(changed).stop == .missingRecord)
    var different = lab.map
    different.scope = "other"
    changed.retain(different)
    precondition(trace(changed).stop == .missingRecord, "Equal names and station IDs in another scope cannot reconnect")
    let other = changed.sources.last!
    let otherPi = DirectoryIndex.deviceKey(other, other.map.node("pi2")!)
    changed = context
    changed.sources.append(other)
    changed.associations.append(.init(first: otherPi, second: worker, date: now))
    let competing = trace(changed)
    precondition(competing.stop == .multipleLinks && competing.steps.last?.id == worker && competing.port == nil)
    changed.associations.reverse()
    precondition(trace(changed).stop == .multipleLinks)
    changed = context
    let anotherWorker = DirectoryIndex.deviceKey(cluster, cluster.map.node("worker-1")!)
    changed.associations.append(.init(first: anotherWorker, second: pi, date: now))
    precondition(trace(changed).stop == .multipleLinks, "Two records from one source claimed the linked device")
    changed = context
    changed.sources.append(other)
    var intermediate = lab.map
    intermediate.links.removeAll { $0.b == "pi2" }
    changed.sources.removeAll { $0.scope == lab.scope }
    changed.retain(intermediate)
    changed.associations.append(.init(first: pi, second: otherPi, date: now))
    precondition(trace(changed).stop == .indirect && trace(changed).port == nil)
    changed = context
    var tie = lab.map
    let edge = tie.links.firstIndex { $0.b == "pi2" }!
    tie.links[edge].portA = "15"
    changed.retain(tie)
    precondition(trace(changed).stop == .conflicting, "Contradictory snapshots at the same time")
    let nas = DirectoryIndex.deviceKey(lab, lab.map.node("nas")!)
    precondition(DirectoryIndex(context: changed, now: now)[nas]?.socket?.name == "12", "Unrelated sockets remain usable")
    // The client's edge can be identical while another occupant or the
    // switch's status contradicts a dedicated live attachment.
    var down = lab.map, shared = lab.map
    down.ports?[1].state = "Down"
    shared.links.append(.init(a: "access", portA: "02", b: "nas", portB: "eth1", evidence: "controller"))
    for other in [down, shared] {
        var tied = context
        tied.retain(other)
        for _ in 0..<2 {
            let conflict = trace(tied)
            precondition(conflict.stop == .conflicting && conflict.port == nil && conflict.steps.last?.id == pi)
            tied.sources.reverse()
        }
    }
    changed = context
    var removed = lab.map
    removed.observed = ISO8601DateFormatter().string(from: now.addingTimeInterval(1))
    removed.nodes.removeAll { $0.id == "pi2" }
    removed.links.remove(at: edge)
    removed.complete = false
    changed.retain(removed)
    precondition(trace(changed).stop == .missingRecord && trace(changed).steps.last?.id == worker)

    func altered(_ edit: (inout PortMap) -> Void) -> PortTrace {
        var state = context
        state.sources.removeAll { $0.scope == lab.scope }
        var map = lab.map
        edit(&map)
        state.retain(map)
        return trace(state)
    }
    let station = lab.map.nodes.firstIndex { $0.id == "pi2" }!
    let renamed = altered {
        $0.nodes[station].name = "Renamed"
        $0.links[edge] = .init(a: "pi2", portA: "eth0", b: "access", portB: "02", evidence: "lldp")
    }
    precondition(renamed.steps[2].name == "Renamed" && renamed.steps[2].id == pi && renamed.port?.link.evidence == "lldp")
    let cases: [(PortTrace.Stop, (inout PortMap) -> Void)] = [
        (.missingPort, { $0.links.remove(at: edge) }),
        (.missingPort, { $0.links[edge].portA = "?" }),
        (.manual, { $0.links[edge].evidence = "manual" }),
        (.inferred, { $0.links[edge].evidence = "inferred" }),
        (.trunk, { $0.links[edge].trunk = true }),
        (.aggregate, { $0.links[edge].aggregate = true }),
        (.uplink, { $0.ports?[1].uplink = true }),
        (.offline, { $0.ports?[1].state = "Down" }),
        (.shared, { $0.links[edge].portA = "12" }),
        (.conflicting, { $0.links.append(.init(a: "pi2", portA: "eth0", b: "core", portB: "15", evidence: "lldp")) }),
        (.multiplePorts, { $0.links.append(.init(a: "pi2", portA: "eth1", b: "core", portB: "15", evidence: "lldp")) })
    ]
    for (expected, edit) in cases {
        let stopped = altered(edit)
        precondition(stopped.stop == expected && stopped.port == nil && stopped.steps.last?.id == pi, "\(expected)")
        precondition(stopped.target(for: stopped.steps.last!) == nil)
    }
    precondition(altered { $0.interface = "en9" }.stop == .otherInterface)
    precondition(altered { $0.nodes[station].ambiguous = true }.stop == .missingRecord)
    precondition(altered { $0.observed = ISO8601DateFormatter().string(from: now.addingTimeInterval(-901)) }.stop == .historical)

    let place = pilot.activePlace!
    pilot.activate(pilot.environments.first { $0.groupID == pilot.officeID }!)
    let office = DirectoryIndex(context: pilot.book.context!, now: network.clock)
    precondition(office.trace(from: web.id, reading: cluster.id, link: network.selected, now: network.clock) == nil)
    pilot.activate(place)
    let returned = DirectoryIndex(context: pilot.book.context!, now: network.clock)
    precondition(returned.trace(from: web.id, reading: cluster.id, link: network.selected, now: network.clock)?.stop == .earlierReading)
    let current = returned[web.id]!.selected.id
    precondition(returned.trace(from: web.id, reading: current, link: network.selected, now: network.clock)?.port?.socket.name == "02")
    print("PASS lab trace, dated evidence, gaps, competing links and ports, identity, session change and NAS saved/current focus")
}

private func testLargeTrace() throws {
    var state = ReviewContext()
    state.begin(UUID())
    let link = SampleNetwork.link(false)
    let now = DeskDemo.clock(10)
    let mac = SampleNetwork.map(false).nodes[0]
    var hosts = PortMap(version: 1, observed: ISO8601DateFormatter().string(from: now), interface: link.id,
                        nodes: [mac], links: [], scope: "placements", provider: "Synthetic guests")
    var clients = PortMap(version: 1, observed: hosts.observed, interface: link.id,
                          nodes: [mac, .init(id: "s", name: "Switch", role: "switch")],
                          links: [.init(a: "mac", portA: link.id, b: "s", portB: "1", evidence: "controller")],
                          scope: "bench", provider: "Synthetic clients")
    for i in 1...255 {
        hosts.nodes += [.init(id: "h\(i)", name: "Worker \(i)", role: "kubernetes node"),
                        .init(id: "g\(i)", name: "Guest \(i)", role: "workload")]
        hosts.links.append(.init(a: "g\(i)", portA: "Pod", b: "h\(i)", portB: "Node", evidence: "logical"))
        clients.nodes.append(.init(id: "c\(i)", name: "Client \(i)", role: "server"))
        clients.links.append(.init(a: "s", portA: "\(i + 1)", b: "c\(i)", portB: "eth0", evidence: "controller"))
    }
    for map in [hosts, clients] { state.retain(try PortMap.decode(JSONEncoder().encode(map))) }
    let cluster = state.sources[0], lab = state.sources[1]
    var starts = [String]()
    for i in 1...255 {
        starts.append(DirectoryIndex.deviceKey(cluster, hosts.nodes[2 * i]))
        state.associations.append(.init(first: DirectoryIndex.deviceKey(cluster, hosts.nodes[2 * i - 1]),
                                        second: DirectoryIndex.deviceKey(lab, clients.nodes[i + 1]), date: now))
    }
    let device = Requirement(kind: .device, device: starts[0])
    let usb = Requirement(kind: .device, device: DirectoryIndex.hardwareKey(UUID()))
    precondition(ReadinessRequest(state, rules: [usb], now: now) == nil)
    let request = ReadinessRequest(state, rules: [usb, device], now: now)!
    precondition(request.revision == Set([cluster.id, lab.id]))
    precondition(ReadinessRequest(state, rules: [device], now: now.addingTimeInterval(900))?.revision == request.revision)
    precondition(ReadinessRequest(state, rules: [device], now: now.addingTimeInterval(901)) == nil)
    var replaced = state
    replaced.sources[0].id = UUID()
    precondition(ReadinessRequest(replaced, rules: [device], now: now)?.revision != request.revision)
    replaced.begin(state.environmentID)
    precondition(ReadinessRequest(replaced, rules: [device], now: now) == nil)
    let begin = DispatchTime.now().uptimeNanoseconds
    let index = DirectoryIndex(context: state, now: now)
    let built = DispatchTime.now().uptimeNanoseconds
    for _ in 0..<10 {
        for (i, start) in starts.enumerated() {
            let path = index.trace(from: start, reading: cluster.id, link: link, now: now)
            precondition(path?.steps.count == 4 && path?.port?.socket.name == String(i + 2))
        }
    }
    let end = DispatchTime.now().uptimeNanoseconds
    precondition(index.entries.count == 766)
    print("PASS generated trace fixture · \(index.entries.count) entries · \(hosts.links.count + clients.links.count) edges · \(state.associations.count) associations · index \((built - begin)/1000) µs · \(starts.count * 10) traces \((end - built)/1000) µs")
}
