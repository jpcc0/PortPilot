import SwiftUI

/// Separate from the always-on registry monitor. Entering the workspace or
/// explicitly checking is the only way to request a System Information read.
final class ThunderboltSession: ObservableObject {
    enum Step: Equatable {
        case overview
        case starting
        case connect(ThunderboltReport, delayed: Bool)
        case confirm(ThunderboltPort)
        case restart(String)
    }

    typealias Reading = (report: ThunderboltReport, hint: String?)
    private static let queue = DispatchQueue(label: "com.jpcc0.PortPilot.thunderbolt", qos: .userInitiated)
    private let read: (DispatchTime, Progress) throws -> Reading
    @Published private var request: Progress?
    @Published private(set) var report: ThunderboltReport?
    @Published private(set) var checked: Date?
    @Published private(set) var hint: String?
    @Published private(set) var error: String?
    @Published private(set) var step: Step = .overview
    private var tied = false
    private var samplePlugged = false

    init(read: @escaping (DispatchTime, Progress) throws -> Reading = { deadline, request in
        let data = try ThunderboltReader.read(deadline: deadline, cancelled: { request.isCancelled })
        let report = try ThunderboltReport.parse(data)
        if request.isCancelled { throw CancellationError() }
        return (report, ThunderboltGuide.localHint())
    }) {
        self.read = read
    }

    var busy: Bool { request != nil }
    var baseline: ThunderboltReport? {
        if case .connect(let before, _) = step { return before }
        return nil
    }
    var match: ThunderboltPort? {
        if case .confirm(let port) = step { return port }
        return nil
    }

    func reset() {
        endIdentification()
        clearReading()
        tied = false
        samplePlugged = false
    }

    private func clearReading() {
        report = nil
        checked = nil
        hint = nil
        error = nil
    }

    func endIdentification() {
        request?.cancel()
        request = nil
        step = .overview
    }

    func sampleTie(_ value: Bool) {
        reset()
        tied = value
        refresh(demo: true)
    }

    func refresh(demo: Bool, identify: Bool = false) {
        guard !busy else { return }
        clearReading()
        if identify { step = .starting }
        else if baseline == nil { step = .overview }

        if demo {
            if identify { samplePlugged = false }
            else if baseline != nil { samplePlugged = true }
            let sample = ThunderboltReport.sample(connected: samplePlugged, tied: tied)
            receive(sample, initial: identify ? sample : nil)
            return
        }

        // Only Find takes a second snapshot. Both share the same deadline, and
        // a mismatch needs a user-initiated retry. Never poll for a connection.
        let token = Progress(totalUnitCount: 1)
        request = token
        let read = self.read
        Self.queue.async { [weak self] in
            guard !token.isCancelled else { return }
            let result = Result { () -> (latest: Reading, initial: ThunderboltReport?) in
                let deadline = DispatchTime.now() + .seconds(12)
                let first = try read(deadline, token)
                guard identify, first.report.canTrackConnections, !first.report.idle.isEmpty,
                      !token.isCancelled else { return (first, nil) }
                return (try read(deadline, token), first.report)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.request === token else { return }
                self.request = nil
                switch result {
                case .success(let reading):
                    self.hint = reading.latest.hint
                    self.receive(reading.latest.report, initial: reading.initial)
                case .failure(let issue):
                    let reason: String
                    if case ThunderboltReport.Failure.ambiguous = issue {
                        reason = "System Information reported the same port and bus twice. Wait for connections to settle and retry."
                    } else {
                        reason = (issue as? ThunderboltReader.Failure)?.errorDescription
                            ?? "No usable port list. Check System Information → Thunderbolt/USB4, then try again."
                    }
                    self.error = reason
                    if self.step != .overview { self.step = .restart(reason) }
                }
            }
        }
    }

    private func receive(_ latest: ThunderboltReport, initial: ThunderboltReport?) {
        report = latest
        checked = Date()
        guard step != .overview else { return }
        guard latest.canTrackConnections else {
            step = .restart("Missing port, bus or connection information. Check System Information → Thunderbolt/USB4, then retry.")
            return
        }
        if step == .starting {
            if latest.idle.isEmpty {
                step = .restart("All ports are connected. Leave one Thunderbolt socket on the Mac empty, then retry.")
            } else if initial != latest {
                step = .restart("The initial readings changed. Leave one socket empty and wait for other connections to settle.")
            } else {
                step = .connect(latest, delayed: false)
            }
        } else if let before = baseline {
            if let found = latest.newlyConnected(since: before) {
                step = .confirm(found)
            } else if before == latest {
                step = .connect(before, delayed: true)
            } else {
                step = .restart("Couldn’t verify a single new connection. Leave the socket you’re testing empty and retry without changing other connections.")
            }
        }
    }

    func canEdit(_ port: ThunderboltPort) -> Bool {
        !busy && port.bus != nil && (step == .overview || match == port) && report?.ports.contains(port) == true
    }
}

extension Pilot {
    func openThunderbolt() {
        go(.thunderbolt)
        showWindow?()
    }

    func nameThunderboltPort(_ port: ThunderboltPort, _ value: String) {
        guard thunderbolt.canEdit(port), let report = thunderbolt.report else { return }
        let label = clean(value, limit: 40)
        guard !report.nameInUse(label, except: port, labels: journal.labels) else { return }
        journal.labels[port.id] = label.isEmpty ? nil : label
        thunderbolt.endIdentification()
        if !demo { save() }
    }
}
