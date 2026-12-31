import Darwin
import Foundation
import CoreWLAN

func testTelemetry() throws {
    try testInterfaceSettings()
    testInterfaceCounters()
    testNetworkConsent()
    try testTelemetryNetworkReview()
    testTelemetryTopology()
    print("PASS interface settings, masked identifiers, 64-bit rates, resets, simulated activity and discovery teardown")
}

private func testInterfaceSettings() throws {
    let fixture = """
    en2: flags=8863<UP> mtu 9000
        ether 02:0a:0b:0c:0d:0e
        inet 192.0.2.12 netmask 255.255.255.128
        inet6 2001:db8:2::12 prefixlen 64
        media: 10000baseT (2500baseT <full-duplex,flow-control>)
        status: active
    en3: flags=8863<UP> mtu 1500
        inet 198.51.100.4 netmask 0xffffff00
        media: autoselect (100baseTX <half-duplex>)
        status: active
    en7: flags=8863<UP> mtu 1500
        inet 192.0.2.30 netmask 0xffff00ff
        inet6 fe80::1%en7 prefixlen 129
        media: 1000baseT <full-duplex>
        status: inactive
    utun4: flags=8051<UP> mtu 1280
        inet6 fe80::2%utun4 prefixlen 64
    utun5: flags=8051<UP> mtu 1280
    """
    let links = LocalLinks.parse(fixture)
    precondition(links.count == 5)
    precondition(links[0].mtu == 9000 && links[0].media == "2.5 Gb/s" && links[0].duplex == "Full")
    precondition(links[0].maskedMAC == "02:0A:0B:••:••:••" && links[1].duplex == "Half")
    precondition(links[0].ipv4 == "192.0.2.12/25")
    precondition(links[2].addresses == ["192.0.2.30", "fe80::1%en7"] && links[2].media.isEmpty && links[2].duplex == nil)
    precondition(LocalLinks.parse("").isEmpty && LocalLinks.parse("lo0: flags=1").isEmpty)
    precondition(LocalLinks.media("autoselect (100GbaseCR4)") == "100 Gb/s")
    precondition(LocalLinks.media("autoselect (1000baseT)") == "1 Gb/s")
    precondition(LocalLinks.media("10GbaseT (none)").isEmpty && LocalLinks.media("31000baseT").isEmpty)
    precondition(LocalLinks.capacity("2.5 Gb/s") == 2_500_000_000 && LocalLinks.capacity("Unknown") == nil)
    precondition(LocalLinks.maskedMAC("00:00:00:00:00:00") == nil && LocalLinks.maskedMAC("invalid") == nil)
    precondition(LocalLinks.mask(for: "192.0.2.12/25") == "255.255.255.128")
    precondition(LocalLinks.mask(for: "fe80::2%utun4/64") == "ffff:ffff:ffff:ffff::")
    precondition(LocalLinks.mask(for: "2001:db8::/128") == "ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff")
    precondition(LocalLinks.mask(for: "192.0.2.30/33") == nil && LocalLinks.mask(for: "192.0.2.30/0") == "0.0.0.0")
    precondition(LocalLinks.prefix("0xffffffff") == 32 && LocalLinks.prefix("0") == nil)
    precondition(TelemetryConfiguration.security(.wpa3Enterprise) == "WPA3 Enterprise")
    precondition(TelemetryConfiguration.security(.unknown) == nil)
    precondition(TelemetryConfiguration.firewallState("Firewall is enabled. (State = 1)") == "On")
    precondition(TelemetryConfiguration.firewallState("State = 20") == nil)
    precondition(TelemetryConfiguration.firewallState("Access denied") == nil)

    let state = "State:/Network/Service/", setup = "Setup:/Network/Service/"
    let values: TelemetryConfiguration.Settings = [
        "State:/Network/Global/IPv4": ["PrimaryInterface": "en2", "Router": "192.0.2.1"],
        "State:/Network/Global/IPv6": ["PrimaryInterface": "utun4", "Router": "fe80::1%utun4"],
        "State:/Network/Global/DNS": ["ServerAddresses": ["192.0.2.53"]],
        "Setup:/Network/Global/IPv4": ["ServiceOrder": ["A", "B", "C"]],
        state+"A/IPv4": ["InterfaceName": "en3", "Router": "198.51.100.1"],
        state+"B/IPv4": ["InterfaceName": "en2", "Router": "192.0.2.1"],
        state+"B/IPv6": ["InterfaceName": "en2"],
        state+"B/DNS": ["ServerAddresses": ["192.0.2.55", "192.0.2.54", "192.0.2.55"]],
        setup+"B/IPv4": ["ConfigMethod": "DHCP"],
        setup+"B/IPv6": ["ConfigMethod": "Automatic"],
        state+"C/IPv6": ["InterfaceName": "utun4"],
        setup+"C/Interface": ["Type": "VPN"],
        setup+"D/Interface": ["Type": "VPN", "DeviceName": "utun5"]
    ]
    var config = TelemetryConfiguration(settings: values, types: ["en2": "Ethernet", "en3": "Wi-Fi"])
    config.lease = { $0 == "B" ? .init(server: "192.0.2.10", start: nil, expiration: nil) : nil }
    let rows = Dictionary(uniqueKeysWithValues: config.decorate(links).map { ($0.id, $0) })
    precondition(rows["en2"]?.primaryIPv4 == true && rows["en2"]?.primaryIPv6 == false)
    precondition(rows["en2"]?.defaultGateways == ["192.0.2.1"] && rows["en2"]?.serviceOrder == 2)
    precondition(rows["en2"]?.lease?.server == "192.0.2.10" && rows["en2"]?.ipv6Method == "Automatic")
    precondition(rows["en2"]?.dns == ["192.0.2.55", "192.0.2.54"] && rows["en2"]?.dnsScope == "Interface")
    precondition(rows["en3"]?.dnsScope == "System" && rows["en3"]?.dns == ["192.0.2.53"])
    precondition(rows["en3"]?.media == "" && rows["en3"]?.duplex == nil && rows["en3"]?.serviceOrder == 1)
    precondition(rows["en3"]?.defaultGateways == [] && rows["en3"]?.gateways == ["198.51.100.1"])
    precondition(rows["utun4"]?.vpn == "VPN" && rows["utun4"]?.primaryIPv6 == true)
    precondition(rows["utun5"]?.vpn == nil && rows["utun5"]?.kind == "Tunnel")
    let ephemeral = TelemetryConfiguration(settings: [state+"E/IPv4": ["InterfaceName": "utun5"]],
                                           tunnelServices: [state+"E/IPSec"])
    precondition(ephemeral.decorate([links[4]])[0].vpn == "IPSec")
    let denied = TelemetryConfiguration(settings: [:]).decorate([links[0]])[0]
    precondition(denied.primaryIPv4 == nil && denied.lease == nil && denied.dns.isEmpty && denied.serviceOrder == nil)

    let legacy = #"{"id":"en2","kind":"Ethernet","addresses":[],"gateways":[],"dns":[],"dnsScope":"","media":"","status":"Active","primary":false}"#
    let old = try JSONDecoder().decode(LinkState.self, from: Data(legacy.utf8))
    precondition(old.duplex == nil && old.vpn == nil && old.mtu == nil)
    let sample = TelemetrySample.decorate(SampleNetwork.link(false))
    let data = try JSONEncoder().encode(sample)
    let restored = try JSONDecoder().decode(LinkState.self, from: data)
    precondition(restored.mtu == 1500 && restored.maskedMAC == nil && restored.lease == nil && restored.manufacturer == nil)
    let encoded = String(decoding: data, as: UTF8.self)
    precondition(!encoded.contains("02:00:5E") && !encoded.contains("192.0.2.10"))
}

private func testInterfaceCounters() {
    var message = if_msghdr2()
    message.ifm_msglen = UInt16(MemoryLayout<if_msghdr2>.size)
    message.ifm_type = UInt8(RTM_IFINFO2)
    message.ifm_version = UInt8(RTM_VERSION)
    message.ifm_index = 8
    message.ifm_flags = IFF_UP
    message.ifm_snd_drops = -1
    message.ifm_data.ifi_ibytes = 5_000_000_000
    message.ifm_data.ifi_obytes = 7_000_000_000
    message.ifm_data.ifi_ierrors = 4
    message.ifm_data.ifi_iqdrops = 3
    let bytes = withUnsafeBytes(of: &message) { Data($0) }
    let decoded = TelemetryCounters.decode(bytes, index: 8, time: 5)
    precondition(decoded?.received == 5_000_000_000 && decoded?.sent == 7_000_000_000)
    precondition(decoded?.errorsIn == 4 && decoded?.dropsIn == 3 && decoded?.dropsOut == nil)
    precondition(TelemetryCounters.decode(bytes, index: 9, time: 0) == nil)
    precondition(TelemetryCounters.decode(bytes.dropLast(), index: 8, time: 0) == nil)
    precondition(TelemetryCounters.decode(Data(count: 8), index: 8, time: 0) == nil)
    precondition(TelemetryCounters.read("../") == nil)
    var series = TrafficHistory()
    var now = TelemetryCounters(index: 1, time: 10, received: 300, sent: 100)
    series.ingest(now)
    precondition(series.points.isEmpty)
    now.time += 2
    now.received += 1_000
    now.sent += 200
    series.ingest(now)
    precondition(series.points.last?.received == 4_000 && series.points.last?.sent == 800 && series.observed == 2)
    now.time += 1
    now.received = 7
    series.ingest(now)
    precondition(series.points.isEmpty && series.observed == 0)
    now.time += 1
    now.sent = UInt64.max
    series.ingest(now)
    now.sent = 2
    now.time += 1
    series.ingest(now)
    precondition(series.points.isEmpty)
    now.time += 1
    now.index = 2
    series.ingest(now)
    precondition(series.points.isEmpty)
    now.time += 60
    series.ingest(now)
    precondition(series.points.isEmpty)
    series.ingest(nil)
    precondition(series.latest == nil && series.observed == nil)
    for i in 0...1_500 {
        now.time = Double(i)
        series.ingest(now)
    }
    precondition(series.points.count == TrafficHistory.limit && series.points.last?.received == 0)
    precondition(series.recent(60).count == 61 && series.recent(300).count == 301)
    precondition(TelemetrySample.standard.points.count == 900)
    precondition(TelemetrySample.reduced.points.allSatisfy { $0.received < 100_000_000 && $0.sent < 100_000_000 })
    precondition(TelemetrySample.standard.points.last?.received == 65_123_752)
}

private func testNetworkConsent() {
    // Substitute both network operations. No search, lookup, or LLDP client is run.
    var browsers = [NetServiceBrowser]()
    var names = [String]()
    var resolves = 0
    let browser = LocalAds(browse: { browsers.append($0); names.append($1) }, resolve: { _ in resolves += 1 })
    let printer = NetService(domain: "local.", type: "_ipp._tcp.", name: "Printer")
    var updates = 0, message = ""
    var ready = false
    precondition(browsers.isEmpty && resolves == 0)
    browser.start { _, state, complete in updates += 1; message = state; ready = complete }
    precondition(names == ["_ipp._tcp.", "_smb._tcp."] && !ready)
    let old = browsers[0]
    browser.netServiceBrowser(old, didFind: printer, moreComing: false)
    browser.netServiceBrowser(old, didFind: printer, moreComing: false)
    precondition(resolves == 1)
    browser.netService(printer, didNotResolve: [:])
    browser.netServiceBrowser(old, didNotSearch: [:])
    precondition(!ready && message.contains("Local Network"))
    browser.stop()
    precondition(printer.delegate == nil && old.delegate == nil)
    browser.start { _, _, _ in updates += 1 }
    let count = updates
    browser.netServiceBrowser(old, didFind: printer, moreComing: false)
    browser.netServiceDidResolveAddress(printer)
    browser.netServiceBrowserDidStopSearch(old)
    precondition(count == updates && resolves == 1)
    browser.stop()

    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    precondition(inet_pton(AF_INET, "192.0.2.88", &address.sin_addr) == 1)
    let data = withUnsafeBytes(of: &address) { Data($0) }
    precondition(LocalAds.address(data) == "192.0.2.88" && LocalAds.address(Data(count: 2)) == nil)
    let report = "lldp.en8.via=LLDP\nlldp.en8.chassis.name=Studio\nlldp.en8.port.ifname=07"
    precondition(LocalLinks.notice(in: report, for: "en8")?.summary == "Studio · 07")
    precondition(LocalLinks.notice(in: report, for: "en4") == nil && LocalLinks.notice(in: "", for: "en8") == nil)
    precondition(LocalLinks.notice(in: report + "\nlldp.en8.via=LLDP", for: "en8") == nil)
    precondition(LocalLinks.notice(in: report.replacingOccurrences(of: "LLDP", with: "CDP"), for: "en8") == nil)
}

/// Opt in with --live-check. No discovery, LLDP, network traffic, or device details in the output.
func testLiveTelemetry() throws {
    // A pending queue delivery must not retain its watcher across a restart.
    var watch: NetworkWatch? = NetworkWatch()
    let isReleased = { [weak watch] in watch == nil }
    precondition(!isReleased())
    watch?.start {}
    watch?.schedule()
    watch?.stop()
    watch?.start {}
    watch?.schedule()
    watch = nil
    precondition(isReleased())
    let review = NetworkReview()
    review.enter(demo: false, preferred: nil, persist: false)
    review.pause()
    review.refresh()
    review.setBrowsing(true)
    precondition(review.stale && !review.busy && !review.browsing && review.current == nil)
    review.leave()
    let links = try LocalLinks.snapshot()
    let first = links.map { TelemetryCounters.read($0.id) }
    if !links.isEmpty { RunLoop.main.run(until: Date().addingTimeInterval(1.05)) }
    var measured = 0, available = 0
    for (link, initial) in zip(links, first) {
        precondition(link.maskedMAC?.hasSuffix(":••:••:••") != false)
        guard let initial = initial, let next = TelemetryCounters.read(link.id) else { continue }
        available += 1
        var series = TrafficHistory()
        series.ingest(initial)
        series.ingest(next)
        if let rate = series.points.last {
            precondition(rate.received.isFinite && rate.received >= 0 && rate.sent.isFinite && rate.sent >= 0)
            measured += 1
        }
    }
    print("Live interface check completed with \(links.count) interfaces, \(available) counter pairs and \(measured) valid rates.")
}

private func testTelemetryNetworkReview() throws {
    let network = NetworkReview()
    network.enter(demo: true, preferred: nil, persist: false)
    network.approve("Office")
    network.example(true)
    precondition(network.differences.count == 5)
    network.example(false)
    precondition(network.differences.isEmpty)
    let saved = network.baselines[0]

    var changed = saved
    changed.link.primaryIPv4 = false
    changed.link.primaryIPv6 = true
    precondition(changed.changes(from: saved).map(\.field) == ["Primary route"])
    var legacy = saved
    legacy.link.primaryIPv4 = nil
    legacy.link.primaryIPv6 = nil
    precondition(changed.changes(from: legacy).isEmpty)
    changed = saved
    changed.link.defaultGateways = ["192.0.2.254"]
    precondition(changed.changes(from: saved).map(\.field) == ["Default gateway"])

    var full = saved
    full.link.wifiSecurity = "WPA3 Personal"
    full.link.vpn = "VPN"
    full.attachment = nil
    var partial = full
    partial.link.addresses.removeAll { $0.contains(":") }
    partial.link.primaryIPv4 = nil
    partial.link.primaryIPv6 = nil
    partial.link.serviceOrder = nil
    partial.link.ipv4Method = nil
    partial.link.ipv6Method = nil
    partial.link.firewall = nil
    partial.link.wifiSecurity = nil
    partial.link.vpn = nil
    partial.link.duplex = nil
    partial.link.mtu = nil
    partial.infrastructure = nil
    precondition(partial.changes(from: full).isEmpty)
    precondition(Set(partial.unavailable(from: full)) == ["IPv6", "primary route", "service priority", "IPv4 method",
        "IPv6 method", "firewall", "Wi-Fi security", "VPN", "duplex", "MTU", "controller map"])

    var map = SampleNetwork.map(false)
    map.nodes[0].ip = "2001:db8:1::42"
    precondition(map.matches(full.link))
    var replacement = full.link
    replacement.addresses.removeAll { $0.contains(":") }
    precondition(replacement.anchor == full.link.anchor)
    precondition(NetworkReview.sourceChanged(from: full.link, to: replacement, map: map))
    precondition(!NetworkReview.sourceChanged(from: full.link, to: replacement, map: SampleNetwork.map(false)))
    replacement.kind = "Tunnel"
    precondition(NetworkReview.sourceChanged(from: full.link, to: replacement, map: nil))
    replacement = full.link
    replacement.vpn = nil
    precondition(NetworkReview.sourceChanged(from: full.link, to: replacement, map: nil))
    precondition(network.deleteAll() && network.baselines.isEmpty)
    network.leave()

    // All file operations are confined to an ephemeral synthetic fixture.
    let url = URL(fileURLWithPath: ".build").appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let storage = NetworkReview()
    storage.restoreBaselines(at: url)
    precondition(storage.deleteAll())
    let encoder = JSONEncoder()
    try encoder.encode([saved]).write(to: url)
    storage.restoreBaselines(at: url)
    precondition(storage.baseline?.name == "Office")
    precondition(storage.deleteAll())
    let cleared = try JSONDecoder().decode([NetworkSnapshot].self, from: Data(contentsOf: url))
    precondition(cleared.isEmpty)
    for damaged in [Data("{".utf8), try encoder.encode([saved, saved])] {
        try damaged.write(to: url)
        let unreadable = NetworkReview()
        unreadable.restoreBaselines(at: url)
        precondition(!unreadable.deleteAll() && unreadable.issue != nil)
        let preserved = try Data(contentsOf: url)
        precondition(preserved == damaged)
    }
}

// Cross-check the inspector’s hardware association against the rendered path.
private func testTelemetryTopology() {
    let link = TelemetrySample.decorate(SampleNetwork.link(false))
    let journal = DeskDemo.completed()
    let records = journal.live
    let map = SampleNetwork.map(false)
    let local = AtlasGraph(link: link, records: records, map: nil)
    let localView = AtlasLayout(local, focus: local.attachment)
    let hardware = InterfaceHardware(link, journal: journal, stale: false)
    precondition(!local.hasMap && local.edges.allSatisfy { $0.evidence == .observed })
    precondition(localView.path.dropFirst().compactMap { local.nodes[$0]?.name } == hardware.path)
    precondition(hardware.usb == "5 Gb/s" && link.media == "1 Gb/s")
    precondition(InterfaceHardware(link, journal: journal, stale: true).path.isEmpty)
    var interrupted = journal
    interrupted.gap(at: DeskDemo.clock(50), reason: "Asleep")
    precondition(InterfaceHardware(link, journal: interrupted, stale: false).usb == nil)
    var incomplete = journal
    incomplete.records.removeAll { $0.device.kinds.contains(.hub) }
    precondition(InterfaceHardware(link, journal: incomplete, stale: false).path.isEmpty)

    let siblings = AtlasGraph(link: link, records: records, map: map, includeAccessories: true)
    let connection = AtlasLayout(siblings, focus: "gw")
    precondition(siblings.nodes.values.filter { $0.recordID != nil }.count == records.count)
    precondition(connection.path.compactMap { siblings.nodes[$0]?.recordID }.count == hardware.path.count)
    precondition(!connection.path.contains { siblings.nodes[$0]?.role == .drive })
    let gap = AtlasGraph(link: link, records: records, map: nil, stale: true, includeAccessories: true)
    precondition(gap.nodes.values.allSatisfy { $0.recordID == nil && $0.stale })
    var wifi = link
    wifi.kind = "Wi-Fi"
    wifi.media = ""
    let radio = AtlasGraph(link: wifi, records: records, map: nil)
    precondition(radio.nodes[radio.attachment]?.role == .wifi && AtlasGraph.Role("VPN") == .tunnel)
    var offline = map
    let ap = offline.nodes.firstIndex { $0.id == "ap" }!
    offline.nodes[ap].availability = "Offline"
    let reported = AtlasGraph(link: link, records: records, map: offline)
    let view = AtlasLayout(reported, focus: "ap")
    precondition(reported.nodes["ap"]?.offline == true && view.caption(reported.nodes["ap"]!) == "Offline")
    offline.nodes[ap].availability = "Disconnected"
    let disconnected = AtlasGraph(link: link, records: records, map: offline)
    precondition(disconnected.nodes["ap"]?.offline == true)
    let historical = AtlasGraph(link: link, records: records, map: offline, historical: true)
    precondition(historical.nodes["ap"]?.stale == true)
    precondition(AtlasLayout(historical, focus: "ap").pathLabel == "Historical path")
    precondition(historical.edges.filter { $0.evidence == .observed }.allSatisfy { !$0.stale })

    var redundant = map
    redundant.links.append(.init(a: "access", portA: "25", b: "core", portB: "03", evidence: "controller"))
    redundant.links.append(.init(a: "mac", portA: link.id, b: "gw", portB: "LAN", evidence: "inferred"))
    let topology = AtlasGraph(link: link, records: records, map: redundant)
    let compact = AtlasLayout(topology, focus: "gw", compact: true)
    precondition(compact.path.suffix(3) == ["access", "core", "gw"])
    precondition(compact.highlighted.allSatisfy { topology.edges[$0].evidence != .inferred })
    precondition(compact.wires.filter(\.secondary).count == 2)

    var differentPort = map
    differentPort.links[0].portB = "en7"
    precondition(differentPort.attachment == nil && differentPort.entry == "mac")
    precondition(differentPort.path(to: "gw").isEmpty)
    let other = AtlasGraph(link: link, records: records, map: differentPort)
    precondition(!other.links("mac").contains { $0.evidence == .controller })
    precondition(AtlasLayout(other, focus: "access").path.isEmpty)

    var oldVLAN = map
    oldVLAN.nodes[0].vlan = "915"
    let stale = AtlasGraph(link: link, records: records, map: oldVLAN, historical: true)
    let fresh = AtlasGraph(link: link, records: records, map: oldVLAN)
    let fact = AtlasGraph.Fact("VLAN", "915")
    precondition(stale.nodes[stale.attachment]?.facts.contains(fact) == false)
    precondition(fresh.nodes[fresh.attachment]?.facts.contains(fact) == true)
}
