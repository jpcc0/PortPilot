import SwiftUI

/// Separate from the always-on registry monitor. Entering the workspace or
/// explicitly checking is the only way to request a System Information read.
final class ThunderboltSession: ObservableObject {
    private static let queue = DispatchQueue(label: "com.jpcc0.PortPilot.thunderbolt", qos: .userInitiated)
    private var request: DispatchWorkItem?
    private var generation = UUID()
    @Published private(set) var report: ThunderboltReport?
    @Published private(set) var checked: Date?
    @Published private(set) var hint: String?
    @Published private(set) var busy = false
    @Published private(set) var error: String?
    @Published private(set) var baseline: ThunderboltReport?
    @Published private(set) var match: ThunderboltPort?
    @Published private(set) var guidance: String?
    @Published private(set) var tied = false
    private var samplePlugged = false

    func reset() {
        generation = UUID()
        request?.cancel()
        request = nil
        report = nil
        checked = nil
        hint = nil
        busy = false
        error = nil
        tied = false
        samplePlugged = false
        endIdentification()
    }

    func endIdentification() {
        baseline = nil
        match = nil
        guidance = nil
    }

    func sampleTie(_ value: Bool) {
        endIdentification()
        tied = value
        samplePlugged = false
        refresh(demo: true)
    }

    func refresh(demo: Bool, identify: Bool = false) {
        guard !busy else { return }
        busy = true
        error = nil
        match = nil
        guidance = nil
        if identify { baseline = nil }
        if demo {
            if identify { samplePlugged = false }
            else if baseline != nil { samplePlugged = true }
            receive(.sample(connected: samplePlugged, tied: tied), identify: identify)
            return
        }
        let token = UUID()
        generation = token
        let work = DispatchWorkItem { [weak self] in
            let result = Result { try ThunderboltReport.parse(ThunderboltReader.read()) }
            let guide = ThunderboltGuide.localHint()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token else { return }
                self.request = nil
                self.hint = guide
                switch result {
                case .success(let latest): self.receive(latest, identify: identify)
                case .failure(let issue):
                    self.busy = false
                    self.report = nil
                    self.checked = nil
                    self.endIdentification()
                    self.error = (issue as? ThunderboltReader.Failure)?.errorDescription
                        ?? "The Mac didn’t report a usable list of Thunderbolt ports. Check System Information → Thunderbolt/USB4, then try again."
                }
            }
        }
        request = work
        Self.queue.async(execute: work)
    }

    private func receive(_ latest: ThunderboltReport, identify: Bool) {
        report = latest
        checked = Date()
        busy = false
        if identify {
            if latest.partial || latest.idle.isEmpty {
                guidance = "Start with one empty Thunderbolt port and a complete reading. Eject any mounted drives before disconnecting."
            } else {
                baseline = latest
            }
        } else if let before = baseline {
            if let found = latest.newlyConnected(since: before) {
                match = found
                baseline = nil
            } else if before.ports.map(\.id) == latest.ports.map(\.id),
                      before.ports.map(\.state) == latest.ports.map(\.state), !latest.partial {
                guidance = "No new Thunderbolt link yet. Check the device and cable, wait a moment, then check again."
            } else {
                baseline = nil
                guidance = "More than one change or an incomplete reading. Start again with one empty port. No label was saved."
            }
        }
    }
}

extension Pilot {
    func openThunderbolt() {
        go(.thunderbolt)
        showWindow?()
    }

    func nameThunderboltPort(_ port: ThunderboltPort, _ value: String) {
        guard !thunderbolt.busy, thunderbolt.report?.ports.contains(port) == true else { return }
        let label = clean(value, limit: 40)
        journal.labels[port.id] = label.isEmpty ? nil : label
        thunderbolt.endIdentification()
        if !demo { save() }
    }
}
