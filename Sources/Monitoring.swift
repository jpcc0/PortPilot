import SwiftUI

enum RefreshCadence: Int, CaseIterable {
    case fast = 15, regular = 30, minute = 60, fiveMinutes = 300
    static func stored(_ seconds: Int) -> Self { Self(rawValue: seconds) ?? .regular }
    var seconds: TimeInterval { Double(rawValue) }
    var label: String {
        switch self {
        case .fast: return "15 seconds"
        case .regular: return "30 seconds"
        case .minute: return "1 minute"
        case .fiveMinutes: return "5 minutes"
        }
    }
    var compact: String { rawValue < 60 ? "\(rawValue)s" : "\(rawValue / 60)m" }
    func expired(_ date: Date?, now: Date) -> Bool {
        guard let date else { return true }
        return !(-2...(seconds + 10)).contains(now.timeIntervalSince(date))
    }
}

/// A delayed wake or a clock adjustment should cause one read, never a backlog.
struct RefreshSchedule {
    private(set) var next: Date?
    private(set) var cadence = RefreshCadence.regular
    mutating func begin(_ value: RefreshCadence, at now: Date) {
        cadence = value
        next = now.addingTimeInterval(value.seconds)
    }
    mutating func stop() { next = nil }
    mutating func takeDue(at now: Date) -> Bool {
        guard let next, next <= now || next.timeIntervalSince(now) > cadence.seconds + 2 else { return false }
        begin(cadence, at: now)
        return true
    }
}

extension Pilot {
    var monitoring: Bool { watchTimer?.isValid == true }
    var currentHardware: [Record] { problem == nil && !loading ? journal.live : [] }
    var hardwareDate: Date? { demo ? journal.live.map(\.last).max() : lastHardware }
    var monitoringTitle: String {
        if network.stale || problem != nil { return "Check missed" }
        if !demo && (lastHardware == nil || network.observed == nil) { return "Checking…" }
        return demo ? "Sample readings" : "Auto · " + cadence.compact
    }
    var localTime: String {
        guard let first = hardwareDate, let second = network.observed else { return "Waiting for readings" }
        return min(first, second).formatted(date: .omitted, time: .standard)
    }
    func setCadence(_ value: RefreshCadence) {
        guard !demo, !transient, value != cadence else { return }
        cadence = value
        UserDefaults.standard.set(value.rawValue, forKey: "localRefreshSeconds")
        guard monitoring else { return }
        schedule.begin(value, at: Date())
        refresh()
    }
    func stopMonitoring() {
        watchTimer?.invalidate()
        watchTimer = nil
        schedule.stop()
    }
    func startMonitoring() {
        guard !demo else { return }
        stopMonitoring()
        schedule.begin(cadence, at: Date())
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            self?.monitorTick(at: Date())
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        watchTimer = timer
    }
    func monitorTick(at now: Date) {
        guard monitoring, !demo else { return }
        let due = schedule.takeDue(at: now)
        expireLocalReadings(at: now)
        if due { refresh() }
    }
    func refreshOnReturn() {
        guard monitoring, !demo else { return }
        let now = Date()
        expireLocalReadings(at: now)
        guard !loading, !network.busy else { return }
        if let previous = returnCheck, (0...3).contains(now.timeIntervalSince(previous)) { return }
        if let h = lastHardware, let n = network.observed, !network.stale, problem == nil,
           (0...3).contains(now.timeIntervalSince(min(h,n))) { return }
        returnCheck = now
        refresh()
    }
    private func expireLocalReadings(at now: Date) {
        if let start = lastHardware ?? firstAttempt, problem == nil, cadence.expired(start, now: now) {
            missedHardware("Hardware check overdue. Showing the last known devices.")
        }
        network.expire(at: now, cadence: cadence, since: firstAttempt,
                       reports: book.context?.currentReadings.map(\.date) ?? [])
    }

    func simulateRefresh(_ step: Int) {
        guard demo, network.sample, network.room == .lab else { return }
        savedView = false
        inspectingChange = step >= 3
        checkStatus = nil
        switch step {
        case 0: network.simulate(.normal)
        case 1: network.missedReading()
        case 2: network.simulate(.slowMove); seedCluster()
        case 3: checkAgain()
        case 4: network.simulate(.normal); checkAgain()
        default: break
        }
    }
}

struct MonitoringPreferences: View {
    @ObservedObject var app: Pilot
    var body: some View {
        Picker("Refresh this Mac", selection: Binding(get: { app.cadence }, set: app.setCadence)) {
            ForEach(RefreshCadence.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        .disabled(app.demo || app.transient)
        Text("Checks devices and network settings on changes, on wake and at this interval, even with the window closed. Controllers are read on request.")
            .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

struct MonitoringControl: View {
    @ObservedObject var app: Pilot
    @ObservedObject var net: NetworkReview
    @State private var details = false
    var body: some View {
        HStack(spacing: 5) {
            Button { details.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: net.stale || app.problem != nil ? "clock.badge.exclamationmark" :
                        (app.demo ? "play.rectangle" : "clock.arrow.2.circlepath"))
                        .foregroundColor(net.stale || app.problem != nil ? amber : .blue)
                    Text(app.monitoringTitle).font(.callout.weight(.medium)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundColor(.secondary)
                }
            }.buttonStyle(.plain).help("See when each source was checked")
                .accessibilityLabel("Monitoring, " + app.monitoringTitle + ". Show details")
                .popover(isPresented: $details, arrowEdge: .trailing) {
                    MonitoringDetails(app: app, net: net, dismiss: { details = false })
                }
            Spacer(minLength: 0)
            if !app.demo {
                Button { app.refresh() } label: {
                    Image(systemName: "arrow.clockwise")
                }.buttonStyle(.plain).disabled(net.busy)
                    .accessibilityLabel("Refresh local readings").help("Refresh devices and local network settings")
            }
        }
    }
}

struct MonitoringDetails: View {
    @ObservedObject var app: Pilot
    @ObservedObject var net: NetworkReview
    let dismiss: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(app.demo ? "Simulated checks" : "Automatic checks", systemImage: "clock.arrow.2.circlepath").font(.headline)
            if app.demo {
                Text("The lab advances when you simulate a change. No live devices or services are read.")
            } else {
                Text("PortPilot checks this Mac every " + app.cadence.label + " and when connections change. Closing the window keeps the monitor running.")
            }
            Divider()
            Text("Last successful checks").fontWeight(.medium)
            Group {
                row("Devices", date: app.hardwareDate, old: app.problem != nil)
                row("Network", date: net.observed, old: net.stale)
                if let map = net.inventory { row(map.provider ?? "Switch report", date: map.date, old: net.mapOld) }
                if let date = net.noticeDate { row("LLDP neighbor", date: date, old: net.neighbor == nil) }
                if let date = net.servicesDate { row("Bonjour", date: date, old: !net.servicesFresh) }
            }
            Divider()
            Text("Switch reports and neighbor readings expire after 15 minutes. Read the source again for a current port. Local checks never contact a controller.")
                .font(.callout).foregroundColor(.secondary)
            HStack {
                Button("Settings…") { dismiss(); app.openSettings?() }
                Spacer()
                if app.demo {
                    Button("Use this Mac") { dismiss(); app.live() }
                } else {
                    Button(net.busy ? "Refreshing…" : "Refresh now") { app.refresh() }
                        .disabled(net.busy).buttonStyle(.borderedProminent)
                }
            }
        }.fixedSize(horizontal: false, vertical: true).frame(width: 326).padding(18)
    }
    func row(_ title: String, date: Date?, old: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).fontWeight(.medium).lineLimit(2)
            Text((old ? "Last known · " : "") + (date.map(app.stamp) ?? "Unavailable"))
                .font(.callout).foregroundColor(old ? amber : .secondary).monospacedDigit()
        }
    }
}
