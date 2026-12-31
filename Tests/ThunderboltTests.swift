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
    precondition(busy.ports.first?.speed == "Link rate unknown" && busy.ports.first?.limit == 80)
    precondition(busy.recommendation(labels: [:]).title == "All reported ports are connected")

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
    precondition(multiple.recommendation(labels: [:]).title == "Port 1 · Bus 0 or Port 2 · up to 40 Gb/s")

    for invalid in ["Up to 40 GB/s", "Up to 40 Gb/s x2", "Up to 40000 MB/s", "Up to 0 Gb/s",
                    "40 Gb/s", "Thunderbolt 5", "unknown"] {
        let report = try parse(other.replacingOccurrences(of: "Up to 40 Gbps", with: invalid))
        precondition(report.incomplete && report.picks.isEmpty && report.ports.first?.link == nil)
    }
    let uncertain = try parse(available.replacingOccurrences(of: "receptacle_no_devices_connected", with: "unknown"))
    let single = try parse(attached)
    precondition(uncertain.incomplete && uncertain.picks.isEmpty)
    precondition(uncertain.recommendation(labels: [:]).title == "No confirmed idle port")
    precondition(single.newlyConnected(since: uncertain) == nil && single.newlyConnected(since: before) == nil)
    let swapped = try parse(available + "," + other.replacingOccurrences(of: "receptacle_no_devices_connected", with: "receptacle_connected"))
    precondition(after.newlyConnected(since: swapped) == nil, "Two port changes should not identify a jack")
    let missing = try parse(available + #",{"_name":"thunderboltusb4_bus_0"}"#)
    precondition(missing.partial && single.newlyConnected(since: missing) == nil)
    let empty = try parse("")
    precondition(empty.ports.isEmpty && empty.picks.isEmpty)
    precondition(empty.recommendation(labels: [:]).title == "No Thunderbolt ports reported")
    let noRate = try parse(#"""
    {"_name":"usb4_bus_1",
     "receptacle_1_tag":{"receptacle_id_key":1,"receptacle_status_key":"receptacle_no_devices_connected"},
     "receptacle_2_tag":{"receptacle_id_key":2,"receptacle_status_key":"receptacle_no_devices_connected"}}
    """#)
    precondition(noRate.canTrackConnections && noRate.picks.isEmpty && noRate.idle.count == 2)
    precondition(noRate.recommendation(labels: [:]).title == "No idle limits reported")
    let noBus = try parse(available.replacingOccurrences(of: "thunderboltusb4_bus_2", with: "unknown"))
    let stillNoBus = try parse(attached.replacingOccurrences(of: "thunderboltusb4_bus_2", with: "unknown"))
    precondition(!noBus.canTrackConnections && stillNoBus.newlyConnected(since: noBus) == nil)
    let noState = other.replacingOccurrences(of: "receptacle_status_key", with: "missing")
    let unknownBefore = try parse(available + "," + noState)
    let unknownAfter = try parse(attached + "," + noState)
    precondition(unknownAfter.newlyConnected(since: unknownBefore) == nil, "Another socket has no status")
    let tooFast = try parse(attached.replacingOccurrences(of: "80 Gb/s", with: "160 Gb/s"))
    let oneIdle = try parse(available)
    precondition(tooFast.newlyConnected(since: oneIdle) == nil, "New link conflicts with the previous limit")
    let rateChanged = try parse(attached + "," + other.replacingOccurrences(of: "40 Gbps", with: "20 Gbps"))
    precondition(rateChanged.newlyConnected(since: before) == nil, "A second port changed rate")
    let downstream = try parse(attached.replacingOccurrences(of: "receptacle_no_devices_connected", with: "receptacle_connected"))
    precondition(single == downstream && downstream.newlyConnected(since: single) == nil)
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
    testThunderboltSessions()
    let pilot = Pilot()
    pilot.start(demonstration: true)
    defer { pilot.stop() }
    pilot.openThunderbolt()
    let session = pilot.thunderbolt
    session.refresh(demo: true)
    guard let sample = session.report else { preconditionFailure("Missing sample") }
    precondition(sample.ports.map(\.speed) == ["20 Gb/s link", "Up to 40 Gb/s", "Limit unknown"])
    let answer = sample.recommendation(labels: pilot.journal.labels)
    precondition(answer.title == "Rear center · up to 40 Gb/s" && answer.detail.contains("Rear right has no reported limit"))
    let center = sample.ports[1]
    for conflict in ["port 3", "Port 3 · Bus 2", "REAR RIGHT"] {
        var legacy = pilot.journal.labels
        precondition(sample.nameInUse(conflict, except: center, labels: legacy))
        pilot.nameThunderboltPort(center, conflict)
        precondition(pilot.journal.labels == legacy)
        legacy[center.id] = conflict
        precondition(sample.displayLabel(for: center, labels: legacy) == nil)
        precondition(sample.recommendation(labels: legacy).title == "Port 2 · up to 40 Gb/s",
                     "The fastest port must not be identified by another socket's name")
    }
    session.sampleTie(true)
    precondition(session.report?.recommendation(labels: pilot.journal.labels).title == "Rear center or Rear right · up to 40 Gb/s")
    session.sampleTie(false)
    precondition(session.report == sample)
    session.refresh(demo: true, identify: true)
    guard let candidate = session.baseline?.picks.first else { preconditionFailure("Sample did not start") }
    let originalLabel = pilot.journal.labels[candidate.id]
    precondition(!session.busy && session.match == nil && session.error == nil)
    pilot.nameThunderboltPort(candidate, "Before checking")
    precondition(pilot.journal.labels[candidate.id] == originalLabel)
    session.endIdentification()
    precondition(session.baseline == nil && session.step == .overview)
    session.refresh(demo: true, identify: true)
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
    session.sampleTie(false)
    precondition(session.report?.recommendation(labels: pilot.journal.labels).title == "Port 2 · up to 40 Gb/s")
    pilot.nameThunderboltPort(candidate, "Back left")
    precondition(session.report?.recommendation(labels: pilot.journal.labels).title == "Back left · up to 40 Gb/s")
    session.sampleTie(true)
    precondition(session.report?.picks.count == 2 && session.match == nil)
    pilot.confirm(.clear)
    precondition(session.report == nil && session.baseline == nil && pilot.journal.labels[port.id] == originalLabel)
    print("PASS Thunderbolt host jacks, speed evidence, ties, uncertain moves and isolated labels")
}

/// Exercise the asynchronous path with LiveAccess disabled and a finite script.
private func testThunderboltSessions() {
    let before = ThunderboltReport.sample()
    let after = ThunderboltReport.sample(connected: true)
    let tied = ThunderboltReport.sample(tied: true)
    let busy = ThunderboltReport(ports: [before.ports[0]], partial: false)
    let partial = ThunderboltReport(ports: before.ports, partial: true)
    let secondLink = ThunderboltPort(number: 3, bus: 2, state: .connected, limit: nil, link: 20, accessory: nil)
    let simultaneous = ThunderboltReport(ports: [after.ports[0], after.ports[1], secondLink], partial: false)

    func wait(_ session: ThunderboltSession) {
        let deadline = Date().addingTimeInterval(5)
        while session.busy && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        precondition(!session.busy, "Synthetic read stalled")
    }
    func check(_ session: ThunderboltSession, find: Bool = false) {
        session.refresh(demo: false, identify: find)
        if find { precondition(session.step == .starting) }
        wait(session)
    }
    func needsRestart(_ session: ThunderboltSession) {
        guard case .restart(let reason) = session.step, !reason.isEmpty else {
            preconditionFailure("An uncertain match must explain how to restart")
        }
        precondition(session.baseline == nil && session.match == nil)
    }

    // Each Find has at most two reads sharing one deadline. Check again takes one.
    var script = [Result<ThunderboltReport, Error>]()
    var deadlines = [DispatchTime]()
    let session = ThunderboltSession { deadline, _ in
        precondition(!Thread.isMainThread && !script.isEmpty)
        deadlines.append(deadline)
        return (try script.removeFirst().get(), "Sample model")
    }
    func run(_ results: Result<ThunderboltReport, Error>..., find: Bool = false) {
        script = results
        deadlines.removeAll()
        check(session, find: find)
        precondition(script.isEmpty && deadlines.allSatisfy { $0 == deadlines.first })
    }
    for unusable in [busy, partial] {
        run(.success(unusable), find: true)
        needsRestart(session)
    }
    run(.success(before), .success(tied), find: true)
    needsRestart(session) // The two initial readings disagree.
    run(.success(before), .success(before), find: true)
    precondition(session.step == .connect(before, delayed: false))
    run(.success(before))
    precondition(session.step == .connect(before, delayed: true))
    run(.success(after))
    precondition(session.match == after.ports[1] && session.hint == "Sample model")
    session.endIdentification()
    precondition(session.match == nil && session.report == after)
    for ambiguous in [simultaneous, partial] {
        run(.success(before), .success(before), find: true)
        run(.success(ambiguous))
        needsRestart(session)
    }
    run(.success(before), .success(before), find: true)
    run(.failure(ThunderboltReader.Failure.timedOut))
    needsRestart(session)
    precondition(session.error != nil && session.report == nil && session.checked == nil && session.hint == nil)
    run(.failure(ThunderboltReport.Failure.ambiguous), find: true)
    needsRestart(session)
    precondition(session.error?.contains("same port and bus") == true)
    run(.success(tied))
    precondition(session.report == tied && session.error == nil)

    // Cancel an in-flight Find, then invalidate an in-flight Check as on hide,
    // sleep or mode change. A late completion must not start or finish a match.
    let started = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    var reads = 0
    let delayed = ThunderboltSession { _, request in
        reads += 1
        if reads == 1 || reads == 4 {
            started.signal()
            precondition(release.wait(timeout: .now() + 5) == .success)
            precondition(request.isCancelled)
            return (after, "Expired")
        }
        return (before, "Current")
    }
    delayed.refresh(demo: false, identify: true)
    precondition(started.wait(timeout: .now() + 5) == .success)
    delayed.endIdentification()
    precondition(!delayed.busy && delayed.step == .overview)
    release.signal()
    check(delayed, find: true)
    precondition(delayed.baseline == before && reads == 3)
    delayed.refresh(demo: false)
    precondition(started.wait(timeout: .now() + 5) == .success)
    delayed.refresh(demo: false) // Does not queue another read while busy.
    delayed.reset()
    delayed.refresh(demo: true)
    release.signal()
    // A separate session on the same serial queue drains any late callback.
    check(ThunderboltSession { _, _ in (before, nil) })
    precondition(reads == 4 && delayed.report == before && delayed.step == .overview && delayed.hint == nil)
    print("PASS stable Thunderbolt baseline, delayed link, retry, failed reads, cancellation and late completion")
}
