import Foundation

func testMonitoring() {
    let start = Date(timeIntervalSince1970: 1_790_000_000)
    let plan = RefreshCadence.regular
    precondition(RefreshCadence.stored(-1) == plan && plan.seconds == 30)
    precondition(!plan.expired(start, now: start.addingTimeInterval(39)))
    precondition(plan.expired(start, now: start.addingTimeInterval(41)))
    precondition(plan.expired(start, now: start.addingTimeInterval(-20)))
    precondition(plan.expired(nil, now: start))
    var schedule = RefreshSchedule()
    precondition(!schedule.takeDue(at: start))
    schedule.begin(.regular, at: start)
    precondition(!schedule.takeDue(at: start.addingTimeInterval(28)))
    precondition(schedule.takeDue(at: start.addingTimeInterval(30)))
    precondition(!schedule.takeDue(at: start.addingTimeInterval(30)))
    precondition(schedule.takeDue(at: start.addingTimeInterval(1000)))
    precondition(schedule.next == start.addingTimeInterval(1030))
    schedule.stop()
    precondition(!schedule.takeDue(at: start.addingTimeInterval(2000)))

    LiveAccess.allow(false)
    defer { LiveAccess.allow(true) }
    let model = Pilot()
    model.start(demonstration: true)
    model.tryLab(changed: false)
    let saved = model.network.baseline!
    model.problem = "Unavailable"
    precondition(model.currentHardware.isEmpty)
    let failed = model.activePlace!.compare(model.network.current, journal: model.journal, hardwareAvailable: false)
    precondition(failed.contains { $0.field == "Hardware" && $0.new.contains("Unverified") })
    precondition(!failed.contains { $0.field == "Missing accessory" })
    model.problem = nil
    let first = model.network.observed
    model.refreshOnReturn()
    model.monitorTick(at: start)
    precondition(!model.monitoring && model.network.observed == first)
    model.simulateRefresh(1)
    precondition(model.network.current == nil && model.network.stale && model.network.observed == first)
    precondition(model.connectionChanges.isEmpty && model.checkStatus == nil && model.network.baseline?.id == saved.id)
    precondition(!model.readiness(index: nil).contains { $0.requirement.kind == .wired && $0.result == .passed })
    model.simulateRefresh(2)
    precondition(!model.network.stale && model.network.current?.link.media == "100 Mb/s")
    model.simulateRefresh(3)
    precondition(model.checkStatus == .changed)
    model.simulateRefresh(4)
    precondition(model.network.current?.link.media == "1 Gb/s" && model.connectionChanges.isEmpty)
    precondition(model.network.baseline?.date == saved.date && model.network.baseline?.id == saved.id)
    model.stop()
    precondition(!model.monitoring)
    print("PASS background cadence, expiration, clock jump, missed refresh, recovery and isolated sample")
}

/// Read-only local integration. No UI, persisted state, login registration or provider credentials.
func testLiveMonitor() {
    let model = Pilot()
    model.start(demonstration: false, temporary: true)
    defer { model.stop() }
    func wait(_ timeout: Double, _ ready: () -> Bool) -> Bool {
        let limit = Date().addingTimeInterval(timeout)
        while !ready(), Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        return ready()
    }
    precondition(wait(12) { model.lastHardware != nil && model.network.observed != nil })
    precondition(model.monitoring && !model.showingWindow && model.problem == nil)
    let first = Date()
    model.cadence = .fast
    model.schedule.begin(.fast, at: first)
    precondition(wait(25) {
        (model.lastHardware ?? .distantPast) > first && (model.network.observed ?? .distantPast) > first
    }, "Both local sources must refresh without an active window")
    let oldTime = model.network.observed
    let oldHardware = model.lastHardware
    model.gap("Mac went to sleep")
    precondition(!model.monitoring && model.network.stale && model.network.current == nil && model.currentHardware.isEmpty)
    model.refreshOnReturn()
    precondition(model.network.observed == oldTime && model.lastHardware == oldHardware)
    let wake = Date()
    model.wake()
    precondition(wait(12) {
        (model.lastHardware ?? .distantPast) >= wake && (model.network.observed ?? .distantPast) >= wake
    })
    precondition(model.monitoring && !model.network.stale && model.problem == nil)
    model.sample()
    precondition(!model.monitoring && model.demo && model.network.sample)
    precondition(wait(4) { Inventory.activeCount == 0 })
    print("PASS real periodic hardware and network reads without a window, simulated sleep/wake and live-to-sample teardown")
}

func testHistoryLease() throws {
    let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/lock-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try withExtendedLifetime(HistoryLease(directory: directory)) {
        do {
            _ = try HistoryLease(directory: directory)
            preconditionFailure("A second process could overwrite live history")
        } catch HistoryLease.Failure.busy { }
    }
    _ = try HistoryLease(directory: directory)
    print("PASS exclusive live history and release on close")
}
