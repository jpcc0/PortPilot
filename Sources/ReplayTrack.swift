import Foundation

/// Session-only, one interface. Keep just one raw counter pair as the anchor for
/// the next delta. A segment boundary breaks the line and the rate calculation.
struct ReplayTrack {
    struct Reading {
        let start: Date
        let end: Date
        let duration: TimeInterval
        let received: UInt64
        let sent: UInt64
        let rate: TrafficHistory.Rate
    }

    struct Mark: Identifiable {
        enum Kind { case gap, route, link, device }
        let id = UUID()
        let date: Date
        let kind: Kind
        let title: String
    }

    let interface: String
    private(set) var readings = [Reading]()
    private(set) var events = [Mark]()
    private(set) var range = TrafficRange.fifteen
    private(set) var end: Date
    private var segment = 0
    private var anchor: TelemetryCounters?
    private var anchorDate: Date?
    private var route: String?
    private var medium: String?
    private var status: String?

    init(interface: String, at date: Date) {
        self.interface = interface
        end = date
    }

    mutating func retain(_ range: TrafficRange) {
        self.range = range
        trim(at: end)
    }

    mutating func trim(at date: Date) {
        end = max(end, date)
        let cutoff = end.addingTimeInterval(-range.seconds)
        if let first = readings.first, first.end <= cutoff { readings.removeAll { $0.end <= cutoff } }
        if let first = events.first, first.date <= cutoff { events.removeAll { $0.date <= cutoff } }
        if readings.count > 900 { readings.removeFirst(readings.count - 900) }
        if events.count > 256 { events.removeFirst(events.count - 256) }
    }

    mutating func mark(_ kind: Mark.Kind, _ text: String, at date: Date) {
        guard date > end.addingTimeInterval(-range.seconds) else { return }
        if kind == .gap {
            anchor = nil
            anchorDate = nil
            segment += 1
            if let last = events.last, last.kind == .gap, last.title == text,
               (readings.last?.end ?? .distantPast) <= last.date {
                trim(at: date)
                return
            }
        }
        let mark = Mark(date: date, kind: kind, title: clean(text, limit: 140))
        if let index = events.firstIndex(where: { $0.date > date }) { events.insert(mark, at: index) }
        else { events.append(mark) }
        trim(at: date)
    }

    mutating func observe(_ rows: [LinkState], at date: Date) {
        let next = rows.filter { $0.primary || $0.primaryIPv4 == true || $0.primaryIPv6 == true }
            .map(\.id).sorted().joined(separator: ", ")
        let target = rows.first { $0.id == interface }
        let nextRoute = next.isEmpty ? "Unreported" : next
        let speed = target?.media ?? ""
        let nextMedia = speed.isEmpty ? "Unreported" : speed
        let nextStatus = target?.status ?? "Unavailable"
        if let route, nextRoute != route { mark(.route, "Default route · \(route) → \(nextRoute)", at: date) }
        if let medium, nextMedia != medium { mark(.link, "Link rate · \(medium) → \(nextMedia)", at: date) }
        if let status, nextStatus != status {
            mark(.link, "\(interface) · \(status) → \(nextStatus)", at: date)
            if nextStatus != "Active" { mark(.gap, "Interface unavailable", at: date) }
        }
        route = nextRoute
        medium = nextMedia
        status = nextStatus
    }

    mutating func observe(_ event: Event) {
        let role = event.device?.kinds.sorted().first?.title ?? "Accessory"
        switch event.action {
        case .connected: mark(.device, "\(role) connected", at: event.utc)
        case .disconnected: mark(.device, "\(role) disconnected", at: event.utc)
        case .interfaces_changed: mark(.device, "\(role) functions changed", at: event.utc)
        case .link: mark(.device, "\(role) transport changed", at: event.utc)
        default: break
        }
    }

    mutating func ingest(_ next: TelemetryCounters?, at date: Date) {
        trim(at: date)
        guard let next, next.up else { mark(.gap, "Counters unavailable", at: date); return }
        defer { anchor = next; anchorDate = date }
        guard let old = anchor, let previous = anchorDate else { return }
        let elapsed = date.timeIntervalSince(previous)
        guard elapsed > 0, elapsed <= 4, abs(elapsed - (next.time - old.time)) <= 1,
              var rate = TrafficHistory.rate(from: old, to: next) else {
            mark(.gap, "Counter reset or observation gap", at: date)
            return
        }
        rate.time = date.timeIntervalSinceReferenceDate
        rate.segment = segment
        readings.append(Reading(start: previous, end: date, duration: next.time - old.time,
                                received: next.received - old.received, sent: next.sent - old.sent, rate: rate))
        trim(at: date)
    }

    func foregroundRate(since start: Date, now: Date) -> TrafficHistory.Rate? {
        guard let last = readings.last, last.end == anchorDate, last.start >= start,
              (0...4).contains(now.timeIntervalSince(last.end)) else { return nil }
        return last.rate
    }

    func reading(at date: Date) -> Reading? {
        guard let item = readings.first(where: { $0.end >= date }), date > item.start,
              !events.contains(where: { $0.kind == .gap && $0.date == date }) else { return nil }
        return item
    }

    static func example(_ link: LinkState, ending date: Date) -> Self {
        let first = date.addingTimeInterval(-900)
        var track = Self(interface: link.id, at: first)
        var counter = TelemetryCounters(index: 8, time: 0, received: 0, sent: 0)
        var row = link
        row.media = "1 Gb/s"
        track.observe([row], at: first)
        track.ingest(counter, at: first)
        for (index, point) in TelemetrySample.standard.points.enumerated() {
            let time = first.addingTimeInterval(point.time)
            if index == 400 { track.mark(.gap, "Mac asleep", at: time) }
            if (400..<450).contains(index) { continue }
            if index == 570 || index == 835 {
                row.media = index == 570 ? "100 Mb/s" : link.media
                track.observe([row], at: time)
            }
            if index == 735 { track.observe(Event(utc: time, action: .connected)) }
            let speed = row.media == "100 Mb/s" ? TelemetrySample.reduced.points[index] : point
            counter.time = point.time
            counter.received += UInt64(speed.received / 8)
            counter.sent += UInt64(speed.sent / 8)
            track.ingest(counter, at: time)
        }
        return track
    }
}
