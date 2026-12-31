import Foundation

func testThunderbolt() throws {
    func parse(_ buses: String) throws -> ThunderboltReport {
        try ThunderboltReport.parse(Data(#"{"SPThunderboltDataType":[\#(buses)]}"#.utf8))
    }

    // Each controller may use receptacle_1_tag. Its index is not the jack number.
    let available = #"""
    {"_name":"thunderboltusb4_bus_2","domain_uuid_key":"sample-uuid",
     "receptacle_1_tag":{"receptacle_id_key":"3","current_speed_key":"Up to 120 Gb/s",
                         "receptacle_status_key":"receptacle_no_devices_connected","link_status_key":"0x100"}}
    """#
    let attached = #"""
    {"_name":"thunderboltusb4_bus_2",
     "receptacle_1_tag":{"receptacle_id_key":3,"current_speed_key":"80 Gb/s",
                         "receptacle_status_key":"receptacle_connected","link_status_key":"0x2"},
     "_items":[{"device_name_key":"Desk\n Dock","switch_uid_key":"sample-uid",
        "receptacle_upstream_ambiguous_tag":{"current_speed_key":"80 Gb/s"},
        "receptacle_1_tag":{"receptacle_id_key":9,"current_speed_key":"Up to 120 Gb/s",
                            "receptacle_status_key":"receptacle_no_devices_connected"}}]}
    """#
    let other = #"""
    {"_name":"thunderboltusb4_bus_0",
     "receptacle_1_tag":{"receptacle_id_key":1,"current_speed_key":"Up to 40 Gbps",
                         "receptacle_status_key":"receptacle_no_devices_connected"}}
    """#
    let before = try parse(available + "," + other)
    let after = try parse(other + "," + attached)
    precondition(before.ports.map(\.number) == [1, 3] && !before.incomplete)
    precondition(before.picks.map(\.number) == [3] && before.picks.first?.limit == 120)
    precondition(after.ports.count == 2 && after.picks.map(\.number) == [1],
                 "A connected link or a downstream dock port entered the available port ranking")
    guard let match = after.newlyConnected(since: before) else {
        preconditionFailure("Reordered buses and numeric vs string receptacle IDs should still match")
    }
    precondition(match.number == 3 && match.bus == 2 && match.accessory == "Desk Dock")
    precondition(match.link == 80 && match.limit == nil && !match.id.contains("sample"))
    precondition(before.newlyConnected(since: after) == nil && before.newlyConnected(since: before) == nil)
    let busy = try parse(attached.replacingOccurrences(of: "80 Gb/s", with: "Up to 80 Gb/s"))
    precondition(busy.picks.isEmpty && busy.ports.first?.link == nil)

    let multiple = try parse(#"""
    {"_name":"thunderbolt_bus_1",
     "receptacle_1_tag":{"receptacle_id_key":"1","current_speed_key":"20 Gbit/s",
                         "receptacle_status_key":"receptacle_connected"},
     "receptacle_2_tag":{"receptacle_id_key":"2","current_speed_key":"Up to 40 Gb/s",
                         "receptacle_status_key":"receptacle_no_devices_connected"},
     "_items":[{"_name":"Unassigned hub"}]}
    """# + "," + other)
    precondition(multiple.ports.count == 3 && Set(multiple.ports.map(\.id)).count == 3)
    precondition(multiple.picks.map(\.number) == [1, 2], "Keep all tied ports")
    precondition(multiple.ports.allSatisfy { $0.accessory == nil }, "Ambiguous child assigned to a port")

    for invalid in ["Up to 40 GB/s", "Up to 40 Gb/s x2", "Up to 40000 MB/s", "Up to 0 Gb/s",
                    "40 Gb/s", "Thunderbolt 5", "unknown"] {
        let report = try parse(other.replacingOccurrences(of: "Up to 40 Gbps", with: invalid))
        precondition(report.incomplete && report.picks.isEmpty && report.ports.first?.link == nil)
    }
    let uncertain = try parse(available.replacingOccurrences(of: "receptacle_no_devices_connected", with: "unknown"))
    let single = try parse(attached)
    precondition(uncertain.incomplete && uncertain.picks.isEmpty)
    precondition(single.newlyConnected(since: uncertain) == nil && single.newlyConnected(since: before) == nil)
    let swapped = try parse(available + "," + other.replacingOccurrences(of: "receptacle_no_devices_connected", with: "receptacle_connected"))
    precondition(after.newlyConnected(since: swapped) == nil, "Two port changes should not identify a jack")
    let missing = try parse(available + #",{"_name":"thunderboltusb4_bus_0"}"#)
    precondition(missing.partial && single.newlyConnected(since: missing) == nil)
    let empty = try parse("")
    precondition(empty.ports.isEmpty && empty.picks.isEmpty)
    do {
        _ = try parse(available + "," + available)
        preconditionFailure("Duplicate receptacle accepted")
    } catch ThunderboltReport.Failure.ambiguous {}
    do {
        _ = try parse(#"{"receptacle_1_tag":{"receptacle_id_key":true}}"#)
        preconditionFailure("Boolean accepted as a jack number")
    } catch ThunderboltReport.Failure.unreadable {}

    LiveAccess.allow(false)
    defer { LiveAccess.allow(true) }
    let pilot = Pilot()
    pilot.start(demonstration: true)
    defer { pilot.stop() }
    pilot.openThunderbolt()
    let session = pilot.thunderbolt
    session.refresh(demo: true, identify: true)
    guard let candidate = session.baseline?.picks.first else { preconditionFailure("Sample did not start") }
    let originalLabel = pilot.journal.labels[candidate.id]
    precondition(!session.busy && session.match == nil && session.error == nil)
    session.refresh(demo: true)
    guard let port = session.match else { preconditionFailure("Sample did not identify its new connection") }
    precondition(port.id == candidate.id && session.baseline == nil && pilot.journal.labels[port.id] == originalLabel)
    pilot.nameThunderboltPort(candidate, "Stale selection")
    precondition(pilot.journal.labels[port.id] == originalLabel)
    pilot.nameThunderboltPort(port, "  Back\n left  ")
    precondition(pilot.journal.labels[port.id] == "Back left" && session.match == nil)
    let saved = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(pilot.journal))
    precondition(saved.labels[port.id] == "Back left")
    pilot.nameThunderboltPort(port, "   ")
    precondition(pilot.journal.labels[port.id] == nil)
    pilot.nameThunderboltPort(port, "Back left")
    session.sampleTie(true)
    precondition(session.report?.picks.count == 2 && session.match == nil)
    pilot.confirm(.clear)
    precondition(session.report == nil && session.baseline == nil && pilot.journal.labels[port.id] == originalLabel)
    print("PASS Thunderbolt host jacks, speed evidence, ties, uncertain moves and isolated labels")
}
