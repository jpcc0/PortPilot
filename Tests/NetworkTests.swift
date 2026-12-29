import Foundation

func testNetwork() throws {
    let fixture = """
    lo0: flags=8049<UP> mtu 16384
        inet 127.0.0.1 netmask 0xff000000
    en8: flags=8863<UP> mtu 1500
        inet 192.0.2.42 netmask 0xffffff00 broadcast 192.0.2.255
        inet6 2001:db8:1::42 prefixlen 64
        media: autoselect (1000baseT <full-duplex,flow-control>)
        status: active
    en9: flags=8802<BROADCAST> mtu 1500
        media: autoselect (none)
        status: inactive
    utun4: flags=8051<UP> mtu 1380
        inet6 fe80::1%utun4 prefixlen 64 scopeid 0x10
    """
    let links = LocalLinks.parse(fixture)
    precondition(links.map(\.id) == ["en8", "en9", "utun4"])
    precondition(links[0].addresses == ["192.0.2.42/24","2001:db8:1::42/64"])
    precondition(links[0].media == "1 Gb/s" && links[1].media.isEmpty)
    precondition(LocalLinks.media("autoselect (100baseTX)") == "100 Mb/s")
    precondition(LocalLinks.media("2500Base-T") == "2.5 Gb/s")
    precondition(LocalLinks.media("10GbaseT") == "10 Gb/s")
    precondition(links[2].ipv4 == nil && links[2].address == "fe80::1%utun4/64")
    let ad = "lldp.en8.chassis.name=Studio\nlldp.en8.port.ifname=Gi0/7\nlldp.en9.port.ifname=Gi0/4"
    precondition(SwitchNotice.read(ad, interface: "en8")?.summary == "Studio · Gi0/7")
    precondition(SwitchNotice.read(ad, interface: "en1") == nil)
    precondition(SwitchNotice.read(ad + "\nlldp.en8.port.ifname=Gi0/1", interface: "en8") == nil)
    let raw = try Data(contentsOf: URL(fileURLWithPath: "docs/sample-switch-map.json"))
    var map = try PortMap.decode(raw)
    precondition(map.matches(links[0]) && !map.matches(links[1]))
    precondition(map.path(to: "gw") == ["mac","access","core","gw"])
    precondition(map.attachment == "Studio switch · 07")
    precondition(!map.isOld(at: DeskDemo.clock(10)) && map.isOld(at: DeskDemo.clock(1000)))
    map.links.append(.init(a: "nas", portA: "2", b: "core", portB: "5", evidence: "controller"))
    precondition(map.path(to: "absent").isEmpty)
    map.links[0].evidence = "inferred"
    precondition(map.attachment == nil && map.path(to: "core").isEmpty)
    map.nodes.append(map.nodes[0])
    let duplicate = try JSONEncoder().encode(map)
    precondition((try? PortMap.decode(duplicate)) == nil)
    precondition((try? PortMap.decode(Data(repeating: 0, count: 1_048_577))) == nil)
    precondition((try? PortMap.decode(Data("{}".utf8))) == nil)
    let model = Pilot()
    model.start(demonstration: true, temporary: true)
    model.openNetwork()
    let net = model.network
    precondition(net.sample && net.baselines.isEmpty && net.inventory?.entry == "access")
    net.approve("Studio network")
    let old = net.baselines[0]
    net.example(true)
    let labels = Set(net.differences.map(\.field))
    precondition(labels == Set(["Gateway","DNS servers","Ethernet media","Reported switch port","Service no longer seen"]))
    precondition(net.baselines.count == 1 && net.baselines[0].link.media == "1 Gb/s")
    var incomplete = old
    incomplete.services = nil
    incomplete.attachment = nil
    incomplete.link.gateways = []
    precondition(incomplete.changes(from: old).isEmpty)
    precondition(Set(incomplete.unavailable(from: old)) == ["gateway","controller map","Bonjour"])
    net.forget()
    precondition(net.baselines.isEmpty && model.journal.revisions.isEmpty)
    model.closeNetwork()
    precondition(!model.showingNetwork && net.rows.isEmpty && net.ads.isEmpty)
    print("PASS local links, LLDP, cyclic switch maps, evidence, incomplete observations and isolated network revisions")
}
