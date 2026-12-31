import Foundation

func testAtlas() throws {
    let link = SampleNetwork.link(false)
    let map = SampleNetwork.map(false)
    let records = DeskDemo.completed().live
    func checkGeometry(_ layout: AtlasLayout) {
        precondition(Set(layout.positions.keys) == Set(layout.visible))
        precondition(layout.visible.count == layout.positions.count)
        let frame = CGRect(origin: .zero, size: layout.size)
        var boxes = [CGRect]()
        for center in layout.positions.values {
            let card = AtlasLayout.card
            let box = CGRect(x: center.x - card.width/2, y: center.y - card.height/2, width: card.width, height: card.height)
            precondition(frame.contains(box) && !boxes.contains(where: { $0.intersects(box) }))
            boxes.append(box)
        }
        for wire in layout.wires {
            let edge = layout.graph.edges[wire.id]
            precondition(layout.positions[edge.a] != nil && layout.positions[edge.b] != nil)
            precondition(frame.contains(wire.start) && frame.contains(wire.end))
            let bounds = wire.route.cgPath.boundingBoxOfPath
            precondition(bounds.minX >= 0 && bounds.minY >= 0 && bounds.maxX <= frame.width && bounds.maxY <= frame.height)
            if wire.highlighted { precondition(edge.evidence != .inferred) }
        }
    }

    let physical = AtlasGraph(link: link, records: records, map: map, sample: true)
    let route = AtlasLayout(physical, focus: "gw")
    checkGeometry(route)
    let roles = route.path.compactMap { physical.nodes[$0]?.role }
    precondition(roles == [.computer, .dock, .ethernet, .switch, .switch, .router])
    precondition(physical.nodes["vm1"] == nil && !physical.nodes.values.contains { $0.role == .gateway })
    precondition(physical.links("access").contains { $0.port("access") == "07" && $0.evidence == .controller })
    precondition(physical.matches("port 24") == ["access"])
    precondition(physical.links("ap").contains { $0.facts.contains(.init("PoE", "8 W")) })
    precondition(route.highlighted.count == route.path.count - 1)
    let compact = AtlasLayout(physical, focus: "access", compact: true)
    checkGeometry(compact)
    precondition(compact.size.height < route.size.height && compact.size.height * 0.8 < 365)
    let collapsed = AtlasLayout(physical, focus: "gw", closed: ["core"])
    precondition(collapsed.selection == "core" && !collapsed.visible.contains("gw"))
    let filtered = AtlasLayout(physical, focus: "access", closed: ["core"], query: "router")
    precondition(filtered.path == route.path && filtered.matches == ["gw"])
    let empty = AtlasLayout(physical, focus: "mac", query: "No such device")
    precondition(empty.visible.isEmpty && empty.positions.isEmpty)
    checkGeometry(collapsed)
    checkGeometry(filtered)

    let withUSB = AtlasGraph(link: link, records: records, map: map, sample: true, includeAccessories: true)
    let complete = AtlasLayout(withUSB, focus: "gw")
    precondition(complete.visible.count == route.visible.count + 2)
    let spine = complete.path.compactMap { complete.positions[$0] }
    precondition(Set(spine.map(\.y)).count == 1 && spine.map(\.x) == spine.map(\.x).sorted())
    let siblings = withUSB.nodes.values.filter { $0.role == .drive || $0.role == .serial }
    precondition(siblings.count == 2)
    for sibling in siblings {
        let branch = AtlasLayout(withUSB, focus: sibling.id)
        precondition(branch.pathLabel == "Local observation")
        precondition(branch.path.compactMap { withUSB.nodes[$0]?.role } == [.computer, .dock, sibling.role])
        precondition(sibling.recordID != nil && branch.path.last == sibling.id)
    }
    for compact in [true, false] {
        for closed in [Set<String>(), ["access"], ["core"], ["core","access"]] {
            checkGeometry(AtlasLayout(withUSB, focus: "pi1", closed: closed, compact: compact))
        }
        for query in ["Pi", "Port 24", "switch", "adapter", "1 Gb/s", "ethernet", "USB"] {
            checkGeometry(AtlasLayout(withUSB, focus: "mac", query: query, compact: compact))
        }
    }
    var offlineMap = map
    if let i = offlineMap.nodes.firstIndex(where: { $0.id == "core" }) {
        offlineMap.nodes[i].availability = "Offline"
    }
    let offlineGraph = AtlasGraph(link: link, records: records, map: offlineMap)
    precondition(AtlasLayout(offlineGraph, focus: "gw").pathLabel.contains("Offline"))

    let logical = AtlasGraph(link: link, records: records, map: map, logical: true)
    let guests = AtlasLayout(logical, focus: "vm1")
    precondition(guests.path.suffix(2) == ["proxmox", "vm1"])
    precondition(guests.pathLabel == "Logical path" && !guests.visible.contains("printer"))
    let gateway = logical.nodes.values.first { $0.role == .gateway }!
    precondition(gateway.id != "gw" && logical.links(gateway.id).map(\.evidence) == [.logical])
    precondition(logical.links(gateway.id).first?.peer(gateway.id) == logical.attachment)
    checkGeometry(guests)
    checkGeometry(AtlasLayout(logical, focus: gateway.id, onlyPath: true))
    checkGeometry(AtlasLayout(logical, focus: "mac", closed: [logical.attachment]))

    var altered = map
    altered.links.append(.init(a: "mac", portA: link.id, b: "gw", portB: "LAN", evidence: "inferred"))
    altered.links.append(.init(a: "access", portA: "25", b: "core", portB: "03", evidence: "controller"))
    let cycles = AtlasGraph(link: link, records: records, map: altered)
    let alternate = AtlasLayout(cycles, focus: "gw")
    checkGeometry(alternate)
    checkGeometry(AtlasLayout(cycles, focus: "gw", compact: true))
    precondition(alternate.path == route.path && alternate.wires.filter(\.secondary).count == 2)
    let isolated = AtlasLayout(cycles, focus: "gw", onlyPath: true)
    precondition(isolated.wires.allSatisfy(\.highlighted) && isolated.visible == isolated.path)
    let verified = AtlasGraph(link: link, records: records, map: altered, inferred: false)
    precondition(!verified.edges.contains { $0.evidence == .inferred })
    altered.links[0].evidence = "inferred"
    let uncertain = AtlasGraph(link: link, records: records, map: altered)
    precondition(AtlasLayout(uncertain, focus: "gw").path.isEmpty)
    altered.links[0].evidence = "manual"
    let manual = AtlasGraph(link: link, records: records, map: altered)
    precondition(AtlasLayout(manual, focus: "access").pathLabel == "Manual path")
    let old = AtlasGraph(link: link, records: records, map: map, historical: true)
    precondition(old.nodes["core"]?.stale == true && AtlasLayout(old, focus: "gw").pathLabel == "Historical path")
    altered.interface = "en99"
    precondition(AtlasGraph(link: link, records: records, map: altered).nodes["access"] == nil)

    var duplicate = records.first { $0.device.networks.contains(link.id) }!
    duplicate.id = UUID()
    precondition(AtlasGraph.accessories(records + [duplicate], for: link.id).isEmpty)
    duplicate.parent = duplicate.id
    precondition(AtlasGraph.accessories([duplicate], for: link.id).isEmpty)
    let notice = SwitchNotice(system: "Lab", port: "Gi0/12", description: "Neighbor")
    let local = AtlasGraph(link: link, records: [], map: nil, notice: notice)
    precondition(local.nodes.count == 3 && local.edges.last?.evidence == .lldp)
    let stale = AtlasGraph(link: link, records: records, map: nil, stale: true)
    precondition(stale.nodes.count == 2 && stale.nodes.values.allSatisfy(\.stale))

    // Treat every label as hostile SVG input. The redacted document must not
    // interpolate controller data, even fields normally considered harmless.
    var privateMap = map
    privateMap.nodes[1].name = "Secret <script> & \"Station\""
    privateMap.nodes[1].role = "SecretRole"
    privateMap.nodes[1].model = "SecretModel"
    privateMap.links[0].portA = "SecretPort"
    privateMap.links[0].speed = "SecretRate"
    let confidential = AtlasLayout(AtlasGraph(link: link, records: records, map: privateMap), focus: "access")
    let svg = confidential.svg()
    let text = String(decoding: svg, as: UTF8.self)
    precondition(XMLParser(data: svg).parse() && text.contains("Redacted"))
    for secret in ["Secret", "192.0.2.", "en8", "Desk dock", "Studio router", "Harbor", "Gi0/12", "<script>"] {
        precondition(!text.contains(secret))
    }
    let labeled = confidential.svg(redacted: false)
    let xml = String(decoding: labeled, as: UTF8.self)
    precondition(XMLParser(data: labeled).parse() && xml.contains("&lt;script&gt;") && !xml.contains("<script>"))

    // Exercise the import limit without recursion, including unlinked stations.
    var large = PortMap(version: 1, observed: map.observed, interface: link.id, nodes: [map.nodes[0]], links: [])
    for i in 1..<512 {
        large.nodes.append(.init(id: "n\(i)", name: "Device \(i)", role: "switch"))
        if i != 240 && i < 510 {
            large.links.append(.init(a: i == 1 ? "mac" : "n\(i - 1)", portA: i == 1 ? link.id : "1",
                                     b: "n\(i)", portB: "2", evidence: "controller"))
        }
    }
    let many = AtlasGraph(link: link, records: [], map: large)
    let forest = AtlasLayout(many, focus: "n509")
    precondition(forest.visible.count == 513 && forest.path.isEmpty)
    checkGeometry(forest)
    large.links.removeAll()
    for i in 1..<large.nodes.count { large.nodes[i].role = "Tailnet device" }
    large.nodes[2].role = "container"
    large.nodes[3].role = "proxmox"
    large.nodes[4].role = "virtual machine"
    let tailnet = AtlasGraph(link: link, records: [], map: large, logical: true)
    let loose = AtlasLayout(tailnet, focus: "n20")
    precondition(loose.visible.contains("n509") && loose.path.isEmpty && loose.size.width < 5000)
    precondition(["n2", "n3", "n4"].allSatisfy { loose.visible.contains($0) })
    checkGeometry(loose)
    checkGeometry(AtlasLayout(tailnet, focus: "n20", query: "Device 20"))
    testTraceMaps()
    print("PASS physical and logical topology, path evidence, folded branches, 512 stations and SVG privacy")
}

private func testTraceMaps() {
    let link = SampleNetwork.link(false)
    var map = SampleNetwork.map(false)
    func trace(_ map: PortMap, _ station: String) -> PortTrace {
        var state = ReviewContext()
        state.retain(map)
        let reading = state.sources[0]
        let key = DirectoryIndex.deviceKey(reading, map.node(station)!)
        let index = DirectoryIndex(context: state, now: reading.date)
        return index.trace(from: key, reading: reading.id, link: link, now: reading.date)!
    }
    let vm = trace(map, "vm1")
    precondition(vm.steps.map(\.observation.station.id) == ["vm1", "proxmox", "core"])
    for role in ["managed switch", "unmanaged switch"] {
        var labeled = map
        let core = labeled.nodes.firstIndex { $0.id == "core" }!
        labeled.nodes[core].role = role
        let client = trace(labeled, "proxmox")
        precondition(client.port?.canLocate == true && client.port?.socket == vm.port?.socket,
                     "Inventory must offer Locate for a reported client on a \(role)")
    }
    let physical = vm.target(for: vm.steps.last!)!
    precondition(!physical.logical && physical.focus == "proxmox")
    let board = AtlasGraph(link: link, records: [], map: physical.reading.map, logical: physical.logical)
    let selected = AtlasLayout(board, focus: physical.focus)
    precondition(selected.selection == "proxmox" && selected.path.suffix(2) == ["core", "proxmox"])
    precondition(selected.caption(board.nodes[physical.focus]!).contains("Port 02"))
    let logical = vm.target(for: vm.steps.first!)!
    let guest = AtlasGraph(link: link, records: [], map: logical.reading.map, logical: logical.logical)
    let filtered = AtlasLayout(guest, focus: logical.focus, closed: ["core"], query: "Build VM")
    precondition(filtered.selection == "vm1" && filtered.pathLabel == "Logical path")
    precondition(!String(decoding: filtered.svg(), as: UTF8.self).contains("Build VM"))
    // A detached group can report its own access port without proving a
    // route back to the Mac or supporting Connection's Locate action.
    map.links.removeAll { $0.a == "mac" || $0.b == "mac" }
    let detached = trace(map, "vm1")
    precondition(detached.port?.canLocate == false && detached.port?.socket == vm.port?.socket)
    let forest = AtlasLayout(AtlasGraph(link: link, records: [], map: map), focus: physical.focus)
    precondition(forest.selection == physical.focus && forest.path.isEmpty)

    map.links = [.init(a: "vm1", portA: "Guest", b: "proxmox", portB: "Host", evidence: "logical")]
    let last = trace(map, "vm1")
    precondition(last.steps.count == 2 && last.stop == .missingAssociation)
    map.links.append(.init(a: "vm1", portA: "Guest", b: "k8s", portB: "Host", evidence: "logical"))
    precondition(trace(map, "vm1").stop == .multipleHosts)
    map.links.reverse()
    precondition(trace(map, "vm1").stop == .multipleHosts)
    map.links = [.init(a: "vm1", portA: "Via", b: "nas", portB: "Parent", evidence: "logical")]
    precondition(trace(map, "vm1").stop == .missingPlacement)
    map.links = []
    for i in 0..<12 {
        map.nodes.append(.init(id: "guest\(i)", name: "Guest", role: "vm"))
        if i > 0 {
            map.links.append(.init(a: "guest\(i - 1)", portA: "Guest", b: "guest\(i)", portB: "Host", evidence: "logical"))
        }
    }
    let deep = trace(map, "guest0")
    precondition(deep.stop == .limit && deep.port == nil)
    map.links.append(.init(a: "guest11", portA: "Guest", b: "guest9", portB: "Host", evidence: "logical"))
    let cycle = trace(map, "guest9")
    precondition(cycle.stop == .cycle && cycle.steps.count == 3 && Set(cycle.steps.map(\.id)).count == 3)
    print("PASS trace map focus, independent layers, disconnected port, ambiguous placements, depth limit and cycles")
}
