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
    print("PASS scoped directory identity, device chronology, reversible links, conflicts, readiness and partial reads")
}
