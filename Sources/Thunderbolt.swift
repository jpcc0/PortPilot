import Foundation
import CoreFoundation

/// A Mac receptacle, never a port on a downstream accessory. The index in
/// receptacle_N_tag is local to a bus and is NOT the physical receptacle ID.
struct ThunderboltPort: Identifiable, Equatable {
    enum State: Equatable { case connected, idle, unknown }
    let number: Int
    let bus: Int?
    let state: State
    let limit: Int?        // Advertised "Up to", in Gb/s.
    let link: Int?         // Current connected link, in Gb/s.
    let accessory: String?

    // The journal retains only this Mac-local key and a label the user chose.
    // Never use an accessory UID, serial or domain UUID as a label.
    var id: String { "tb-host/\(bus.map { String($0) } ?? "-")/\(number)" }
    var title: String { "Port \(number)" }
    var address: String { title + (bus.map { " · Bus \($0)" } ?? "") }
    var speed: String {
        if state == .connected { return link.map { "\($0) Gb/s link" } ?? "Link rate unknown" }
        if let limit { return "Up to \(limit) Gb/s" }
        return state == .idle ? "Limit unknown" : "Speed unknown"
    }
    var status: String {
        switch state {
        case .connected: return "Connected"
        case .idle: return "Idle"
        case .unknown: return "Connection unknown"
        }
    }
}

struct ThunderboltReport: Equatable {
    let ports: [ThunderboltPort]
    let partial: Bool
    var idle: [ThunderboltPort] { ports.filter { $0.state == .idle } }
    var picks: [ThunderboltPort] {
        let free = idle
        guard let highest = free.compactMap(\.limit).max() else { return [] }
        return free.filter { $0.limit == highest }
    }
    var incomplete: Bool {
        partial || ports.contains { $0.state == .unknown || ($0.state == .idle && $0.limit == nil) }
    }

    // A missing speed prevents ranking, but the host identity and connection
    // state alone are enough to track a change. The parser sorts and de-duplicates IDs.
    var canTrackConnections: Bool {
        !partial && !ports.isEmpty && ports.allSatisfy { $0.bus != nil && $0.state != .unknown }
    }

    func newlyConnected(since old: Self) -> ThunderboltPort? {
        guard canTrackConnections, old.canTrackConnections, old.ports.map(\.id) == ports.map(\.id) else { return nil }
        // Also reject a simultaneous rate or accessory change on another socket.
        let changes = zip(old.ports, ports).filter { $0.0 != $0.1 }
        guard changes.count == 1, let change = changes.first,
              change.0.state == .idle, change.1.state == .connected else { return nil }
        if let limit = change.0.limit, let link = change.1.link, link > limit { return nil }
        return change.1
    }

    enum Failure: Error { case unreadable, ambiguous }
    private typealias Row = [String: Any]

    static func parse(_ data: Data) throws -> Self {
        guard !data.isEmpty, data.count <= 4 * 1024 * 1024,
              let object = try JSONSerialization.jsonObject(with: data) as? Row,
              let buses = object["SPThunderboltDataType"] as? [Row], buses.count <= 64
        else { throw Failure.unreadable }
        var rows = [ThunderboltPort]()
        var seen = Set<String>()
        var partial = false
        for host in buses {
            let bus = (host["_name"] as? String).flatMap(busNumber)
            let slots = host.keys.filter { key in
                key.range(of: #"^receptacle_[0-9]+_tag$"#, options: .regularExpression) != nil
            }
            if slots.isEmpty { partial = true }
            guard slots.count <= 32 else { throw Failure.unreadable }
            for slot in slots {
                guard let entry = host[slot] as? Row,
                      let number = receptacle(entry["receptacle_id_key"]) else { partial = true; continue }
                let state: ThunderboltPort.State
                switch entry["receptacle_status_key"] as? String {
                case "receptacle_no_devices_connected": state = .idle
                case "receptacle_connected": state = .connected
                default: state = .unknown
                }
                let rate = speed(entry["current_speed_key"] as? String)
                var name: String?
                // _items describes the whole bus. A multi-port controller
                // doesn't tell us which child belongs to which socket here.
                if state == .connected, slots.count == 1,
                   let children = host["_items"] as? [Row], children.count == 1,
                   let child = children.first,
                   let raw = (child["device_name_key"] ?? child["_name"]) as? String {
                    let safe = clean(raw, limit: 64)
                    if !safe.isEmpty { name = safe }
                }
                let port = ThunderboltPort(number: number, bus: bus, state: state,
                    limit: rate.limit, link: state == .connected ? rate.link : nil, accessory: name)
                guard seen.insert(port.id).inserted else { throw Failure.ambiguous }
                rows.append(port)
            }
        }
        if rows.isEmpty && partial { throw Failure.unreadable }
        rows.sort { lhs, rhs in
            if lhs.number == rhs.number { return (lhs.bus ?? -1) < (rhs.bus ?? -1) }
            return lhs.number < rhs.number
        }
        return Self(ports: rows, partial: partial)
    }

    private static func busNumber(_ raw: String) -> Int? {
        let key = raw.lowercased()
        guard key.hasPrefix("thunderbolt") || key.hasPrefix("usb4"),
              let last = key.split(whereSeparator: { $0 == "_" || $0 == " " }).last,
              let n = Int(last), (0...255).contains(n) else { return nil }
        return n
    }

    private static func receptacle(_ raw: Any?) -> Int? {
        let value: String
        if let string = raw as? String { value = string }
        else if let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            value = number.stringValue
        } else { return nil }
        guard let n = Int(value), (0...255).contains(n) else { return nil }
        return n
    }

    private static func speed(_ raw: String?) -> (limit: Int?, link: Int?) {
        guard let raw, raw.utf8.count <= 80 else { return (nil, nil) }
        var value = raw.filter { !$0.isWhitespace }
        let ceiling = value.lowercased().hasPrefix("upto")
        if ceiling { value.removeFirst(4) }
        // Reject byte rates, lane counts, and unrecognised units. Never parse
        // the first number of a model name as a speed.
        guard let unit = ["Gb/s", "Gbps", "Gbit/s"].first(where: { value.hasSuffix($0) }),
              let n = Int(value.dropLast(unit.count)), (1...1000).contains(n) else { return (nil, nil) }
        return ceiling ? (n, nil) : (nil, n)
    }

    static func sample(connected: Bool = false, tied: Bool = false) -> Self {
        Self(ports: [
            ThunderboltPort(number: 1, bus: 1, state: .connected, limit: nil, link: 20, accessory: "Studio display"),
            ThunderboltPort(number: 2, bus: 0, state: connected ? .connected : .idle,
                            limit: connected ? nil : 40, link: connected ? 40 : nil,
                            accessory: connected ? "Thunderbolt SSD" : nil),
            ThunderboltPort(number: 3, bus: 2, state: .idle, limit: tied ? 40 : nil, link: nil, accessory: nil)
        ], partial: false)
    }
}
