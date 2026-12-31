import Foundation

func testReplay() throws {
    let time = DeskDemo.clock
    var track = ReplayTrack(interface: "en8", at: time(0))
    var wire = SampleNetwork.link(false)
    track.observe([wire], at: time(0))
    var raw = TelemetryCounters(index: 8, time: 0, received: 10, sent: 5)
    func tick(_ second: Int, _ received: UInt64) {
        raw.time = Double(second)
        raw.received = received
        raw.sent += 10
        track.ingest(raw, at: time(second))
    }
    tick(0, 10)
    tick(1, 110)
    precondition(track.foregroundRate(since: time(0), now: time(1))?.received == 800)
    precondition(track.foregroundRate(since: time(1), now: time(1)) == nil)
    precondition(track.foregroundRate(since: time(0), now: time(6)) == nil)
    tick(2, 3)
    precondition(track.foregroundRate(since: time(0), now: time(2)) == nil)
    tick(3, 203)
    precondition(track.readings.map(\.received) == [100, 200])
    precondition(track.readings.map(\.rate.received) == [800, 1_600])
    precondition(track.readings[0].rate.segment != track.readings[1].rate.segment)
    precondition(track.events.count == 1 && track.reading(at: time(2)) == nil)
    raw.index = 11
    tick(4, 258)
    tick(5, 298)
    precondition(track.reading(at: time(4)) == nil && track.reading(at: time(5))?.received == 40)

    track.mark(.gap, "Asleep", at: time(6))
    precondition(track.foregroundRate(since: time(0), now: time(6)) == nil)
    tick(10, 5_000)
    tick(11, 6_000)
    precondition(track.reading(at: time(9)) == nil && track.reading(at: time(10)) == nil)
    precondition(track.reading(at: time(1))?.received == 100 && track.reading(at: time(11))?.received == 1_000)
    track.ingest(nil, at: time(12))
    track.ingest(nil, at: time(13))
    precondition(track.events.filter { $0.title == "Counters unavailable" }.count == 1)
    tick(14, 12_000)
    tick(15, 12_200)
    tick(25, 23_000)
    precondition(track.reading(at: time(14)) == nil && track.reading(at: time(25)) == nil)
    precondition(track.readings.last?.sent == 10)

    wire.primary = false
    wire.media = "100 Mb/s"
    let wifi = LinkState(id: "en0", kind: "Wi-Fi", primary: true)
    track.observe([wire, wifi], at: time(27))
    track.observe([wifi, wire], at: time(28))
    let drive = Device(token: "secret", path: "private", name: "hidden", kinds: [.storage])
    track.observe(Event(utc: time(26), action: .disconnected, device: drive))
    precondition(track.events.map(\.date) == track.events.map(\.date).sorted())
    precondition(track.events.suffix(3).map(\.kind) == [.device, .route, .link])
    precondition(track.events.first { $0.kind == .device }?.title == "Storage disconnected")
    precondition(track.events.last?.title.contains("1 Gb/s → 100 Mb/s") == true)
    track.retain(.minute)
    track.trim(at: time(76))
    precondition(track.readings.isEmpty && !track.events.isEmpty)
    track.trim(at: time(89))
    precondition(track.events.isEmpty)
    for _ in 0..<500 { track.mark(.device, "Connection", at: time(89)) }
    precondition(track.events.count == 256)

    // Enter sample mode through the shipping model. A recorder attached to a
    // simulated session must never schedule the real counter sampler.
    let pilot = Pilot()
    pilot.start(demonstration: true, temporary: true)
    pilot.network.approve("Replay example")
    let saved = pilot.network.baseline?.id
    let recorder = ReplayBuffer { _ in preconditionFailure("Live counter read in sample mode") }
    precondition(recorder.track == nil && !recorder.showRates && recorder.compact == nil)
    recorder.start(pilot, link: pilot.network.selected!)
    let demo = recorder.track!
    precondition(demo.readings.count < 900 && demo.readings.count > 800 && demo.range == .fifteen)
    precondition(demo.events.contains { $0.kind == .gap } && demo.events.contains { $0.kind == .link })
    precondition(demo.reading(at: demo.end.addingTimeInterval(-480)) == nil)
    let gap = demo.events.first { $0.kind == .gap }!
    precondition(demo.reading(at: gap.date) == nil)
    precondition(demo.reading(at: gap.date.addingTimeInterval(-1)) != nil)
    precondition(ActivityClock.stamp(gap.date, sample: true).hasSuffix(" UTC"))
    precondition(demo.readings.allSatisfy { $0.rate.time == $0.end.timeIntervalSinceReferenceDate })
    recorder.retain(.minute)
    precondition(recorder.track?.readings.count == 60)
    recorder.retain(.fifteen)
    precondition(recorder.track?.readings.count == 60)
    let count = recorder.track!.events.count
    pilot.network.simulate(.speed)
    precondition(recorder.track!.events.count > count)
    recorder.togglePause()
    let paused = recorder.track!.events.count
    pilot.network.simulate(.normal)
    precondition(recorder.track!.events.count == paused)
    recorder.reset()
    pilot.network.simulate(.speed)
    precondition(recorder.track == nil && recorder.compact == nil && !recorder.paused)
    precondition(saved != nil && pilot.network.baseline?.id == saved && pilot.network.baseline?.link.media == "1 Gb/s")
    pilot.stop()
    print("PASS opt-in replay deltas, ordered events, resets, sleep gaps, retention, sample isolation and teardown")
}
