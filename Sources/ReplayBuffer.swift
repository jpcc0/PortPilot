import Combine
import Foundation

/// Pilot owns the recorder, independent of the window. Only an explicit Start
/// subscribes to events. A paused recorder ages out without reading counters.
final class ReplayBuffer: ObservableObject {
    @Published private(set) var track: ReplayTrack?
    @Published private(set) var paused = false
    @Published private(set) var issue: String?
    @Published var showRates = false { didSet { updateRate() } }
    @Published private(set) var compact: String? {
        didSet { if compact != oldValue { onRate?() } }
    }
    var onRate: (() -> Void)?

    private var task: Task<Void, Never>?
    private var observers = Set<AnyCancellable>()
    private var waiting = false
    private var lastEvent: UUID?
    private var generation = 0
    private var simulated = false
    private let sample: (String) async -> TelemetryCounters?

    init(sample: @escaping (String) async -> TelemetryCounters? = TelemetryCounters.sample) {
        self.sample = sample
    }

    deinit { task?.cancel() }

    func start(_ app: Pilot, link: LinkState) {
        guard track == nil, app.demo == app.network.sample else { return }
        let network = app.network
        simulated = app.demo
        let start = network.clock
        track = simulated ? .example(link, ending: start) : ReplayTrack(interface: link.id, at: start)
        network.$environmentID.removeDuplicates().dropFirst().sink { [weak self] _ in
            self?.reset()
        }.store(in: &observers)
        network.$rows.combineLatest(network.$stale).sink { [weak self, weak network] rows, stale in
            guard let self, let network, let name = self.track?.interface else { return }
            self.waiting = stale || !rows.contains(where: { $0.id == name && $0.status != "Inactive" })
            guard !self.paused else { return }
            if !stale { self.track?.observe(rows, at: network.clock) }
            if self.waiting { self.interrupt("Waiting for current interface settings", at: network.clock) }
        }.store(in: &observers)
        lastEvent = app.journal.events.last?.id
        app.$journal.dropFirst().sink { [weak self] journal in
            guard let self else { return }
            let added = journal.events.reversed().prefix { $0.id != self.lastEvent && $0.utc >= start }
            self.lastEvent = journal.events.last?.id
            guard !self.paused else { return }
            for item in added.reversed() { self.track?.observe(item) }
        }.store(in: &observers)
        if !simulated { run(link.id) }
        onRate?()
    }

    private func run(_ name: String) {
        let read = sample
        task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let token = self?.generation else { return }
                if self?.paused == false && self?.waiting == false {
                    let result = await read(name)
                    guard !Task.isCancelled else { return }
                    if self?.generation == token { self?.record(result) }
                } else {
                    self?.track?.trim(at: Date())
                }
                do { try await Task.sleep(nanoseconds: 1_000_000_000) }
                catch { return }
            }
        }
    }

    private func record(_ counters: TelemetryCounters?) {
        track?.ingest(counters, at: Date())
        if counters?.up != true {
            paused = true
            issue = "Counters unavailable. Check the interface and resume to retry."
        }
        updateRate()
    }

    private func updateRate() {
        guard showRates, !paused, !waiting, let track, let rate = track.reading(at: track.end)?.rate else {
            compact = nil
            return
        }
        compact = "↓ " + TrafficPlot.rate(rate.received) + "  ↑ " + TrafficPlot.rate(rate.sent)
    }

    private func interrupt(_ text: String, at date: Date) {
        generation += 1 // discard any pending result from the earlier segment
        track?.mark(.gap, text, at: date)
        compact = nil
    }

    func gap() {
        guard track != nil, !simulated else { return }
        waiting = true
        interrupt("Mac asleep", at: Date())
    }

    func togglePause() {
        guard let track else { return }
        issue = nil
        if !paused { interrupt("Recording paused", at: simulated ? track.end : Date()) }
        paused.toggle()
        onRate?()
    }

    func retain(_ range: TrafficRange) { track?.retain(range) }

    func reset() {
        generation += 1
        task?.cancel()
        task = nil
        observers.removeAll()
        track = nil
        paused = false
        issue = nil
        showRates = false
        waiting = false
        simulated = false
        lastEvent = nil
        onRate?()
    }
}
