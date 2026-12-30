import Foundation
import CryptoKit

// This one-shot session has no service calls, states, history or subscriptions.
// The three commands below are used by the Home Assistant registry UI.
enum HomeAssistantInventory {
    typealias Exchange = (String?) async throws -> Data

    private enum Registry: String, CaseIterable {
        case areas = "config/area_registry/list"
        case devices = "config/device_registry/list"
        case entities = "config/entity_registry/list"
    }

    static func endpoint(_ profile: ProviderProfile) throws -> URL {
        guard profile.kind == .homeAssistant else { throw ProviderIssue.endpoint }
        var parts = try profile.validated()
        parts.scheme = "wss"
        parts.path = "/api/websocket"
        guard let url = parts.url else { throw ProviderIssue.endpoint }
        return url
    }

    // URLSession can present the secure WebSocket upgrade as HTTPS. Check the
    // current request and the final response before sending any auth message.
    static func matches(_ url: URL?, expected: URL) -> Bool {
        guard let url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "wss" || parts.scheme == "https" else { return false }
        parts.scheme = "wss"
        return parts.url == expected
    }

    static func fetch(_ credential: ProviderCredential) async throws -> ProviderInventory {
        try Task.checkCancellation()
        let url = try endpoint(credential.profile)
        let session = ProviderHTTP.ephemeralSession()
        let socket = session.webSocketTask(with: url)
        socket.maximumMessageSize = ProviderHTTP.responseLimit
        let timeout = Task {
            try await Task.sleep(nanoseconds: 20_000_000_000)
            socket.cancel()
        }
        defer {
            timeout.cancel()
            socket.cancel(with: .goingAway, reason: nil)
            session.invalidateAndCancel()
        }
        socket.resume()
        return try await withTaskCancellationHandler {
            try await read(credential) { message in
                if let message {
                    guard matches(socket.currentRequest?.url, expected: url),
                          socket.response == nil || matches(socket.response?.url, expected: url) else {
                        throw ProviderIssue.transport
                    }
                    try await socket.send(.string(message))
                }
                switch try await socket.receive() {
                case .data(let data): return data
                case .string(let text): return Data(text.utf8)
                @unknown default: throw ProviderIssue.format
                }
            }
        } onCancel: {
            socket.cancel()
        }
    }

    static func read(_ credential: ProviderCredential, exchange: Exchange) async throws -> ProviderInventory {
        let observed = Date()
        let profile = credential.profile
        _ = try endpoint(profile)
        var remaining = 8_388_608
        func response(_ command: String? = nil) async throws -> ProviderRow {
            try Task.checkCancellation()
            let data = try await exchange(command)
            try Task.checkCancellation()
            guard data.count <= ProviderHTTP.responseLimit, data.count <= remaining else { throw ProviderIssue.limit }
            remaining -= data.count
            guard let row = try? JSONSerialization.jsonObject(with: data) as? ProviderRow else { throw ProviderIssue.format }
            return row
        }
        let hello = try await response()
        guard hello.exact("type") == "auth_required" else { throw ProviderIssue.format }
        let auth = try await response(credential.homeAuthentication())
        guard auth.exact("type") == "auth_ok" else { throw ProviderIssue.http(401) }
        var lists = [Registry: [ProviderRow]]()
        for (offset, registry) in Registry.allCases.enumerated() {
            let id = offset + 1
            let command = try JSONSerialization.data(withJSONObject: ["id": id, "type": registry.rawValue] as ProviderRow)
            let row = try await response(String(decoding: command, as: UTF8.self))
            guard row.exact("type") == "result", row.exact("id") == String(id) else { throw ProviderIssue.format }
            if row.flag("success") == false {
                let code = (row["error"] as? ProviderRow)?.exact("code")
                throw code == "unauthorized" ? ProviderIssue.http(403) : ProviderIssue.format
            }
            guard row.flag("success") == true else { throw ProviderIssue.format }
            lists[registry] = try row.rows("result")
        }
        let label = [profile.kind.rawValue, profile.label].compactMap { $0 }.joined(separator: " · ")
        return try reduce(lists, observed: observed, scope: profile.inventoryScope(), label: label)
    }

    static func file(_ url: URL) async throws -> ProviderInventory {
        #if TESTING
        LiveAccess.check()
        #endif
        try Task.checkCancellation()
        guard url.isFileURL, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw ProviderIssue.format
        }
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        let data = try input.read(upToCount: 1_048_577) ?? Data()
        return try parse(data)
    }

    // Explicit allowlist for a sanitized file. Raw Home Assistant registries,
    // config dumps, state exports and backups are not valid inputs.
    static func parse(_ data: Data) throws -> ProviderInventory {
        guard data.count <= 1_048_576 else { throw ProviderIssue.limit }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? ProviderRow,
              Set(root.keys) == ["version", "source", "observed", "areas", "devices", "entities"],
              root.exact("version") == "1", let source = root["source"] as? String, ProviderProfile.identifier(source),
              let stamp = root.exact("observed"), let date = ISO8601DateFormatter().date(from: stamp),
              date <= Date().addingTimeInterval(60) else { throw ProviderIssue.format }
        let allowed: [Registry: Set<String>] = [
            .areas: ["area_id", "name"],
            .devices: ["id", "name", "area_id", "via_device_id", "manufacturer", "model", "sw_version"],
            .entities: ["id", "entity_id", "device_id", "area_id", "name"]
        ]
        var lists = [Registry: [ProviderRow]]()
        for (part, key) in [(Registry.areas, "areas"), (.devices, "devices"), (.entities, "entities")] {
            let rows = try root.rows(key)
            for row in rows {
                guard row.keys.allSatisfy({ allowed[part]?.contains($0) == true }),
                      row.values.allSatisfy({ value in
                          guard let string = value as? String else { return false }
                          return !string.isEmpty && string == clean(string)
                      }) else { throw ProviderIssue.format }
            }
            lists[part] = rows
        }
        let scope = "ha-file-" + SHA256.hash(data: Data(source.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return try reduce(lists, observed: date, scope: scope, label: clean("Home Assistant file · " + source))
    }

    private static func reduce(_ lists: [Registry: [ProviderRow]], observed: Date,
                               scope: String, label: String) throws -> ProviderInventory {
        var inventory = ProviderInventory(observed: observed, scope: scope, provider: label)
        guard let areas = lists[.areas], let devices = lists[.devices], let entities = lists[.entities] else {
            throw ProviderIssue.format
        }
        guard areas.count <= 512, devices.count <= 511, entities.count <= 4096 else { throw ProviderIssue.limit }
        func unit(_ type: String, _ key: String) -> String {
            let text = [scope, type, key].joined(separator: "\0")
            return "inventory-" + SHA256.hash(data: Data(text.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        }
        var rooms = [String: String]()
        for area in areas {
            guard let key = area.exact("area_id"), let name = area.field("name"),
                  rooms.updateValue(name, forKey: key) == nil else { throw ProviderIssue.format }
        }
        var devicesByID = [String: ProviderRow]()
        var parents = [String: String]()
        var bridges = Set<String>()
        for device in devices {
            guard let key = device.exact("id"), devicesByID.updateValue(device, forKey: key) == nil else {
                throw ProviderIssue.format
            }
            let bridge = device.exact("via_device_id")
            if let parent = bridge ?? device.exact("parent_device_id") {
                guard parent != key else { throw ProviderIssue.format }
                parents[key] = parent
                if bridge != nil { bridges.insert(parent) }
            }
        }
        for key in parents.keys {
            var visited = Set<String>()
            var current = key
            while let parent = parents[current] {
                guard visited.insert(current).inserted else { throw ProviderIssue.format }
                current = parent
            }
        }
        for key in devicesByID.keys.sorted() {
            try Task.checkCancellation()
            guard let row = devicesByID[key] else { throw ProviderIssue.format }
            let id = unit("device", key)
            let role = bridges.contains(key) ? "bridge" : "device"
            let name = row.field("name_by_user") ?? row.field("name") ?? row.field("model") ?? "Smart device"
            inventory.devices.append(.init(id: id, name: name, role: role, vendor: row.field("manufacturer"),
                                           model: row.field("model"), firmware: row.field("sw_version"),
                                           area: row.exact("area_id").flatMap { rooms[$0] }))
            if let parent = parents[key], devicesByID[parent] != nil {
                let via = row.exact("via_device_id") != nil
                inventory.links.append(.init(a: unit("device", parent), portA: via ? "Bridge" : "Parent",
                                             b: id, portB: via ? "Via" : "Child", evidence: "logical"))
            }
        }
        let domains = ["light", "fan", "switch", "climate", "cover", "sensor", "binary_sensor", "button", "update"]
        var seen = Set<String>()
        for row in entities {
            try Task.checkCancellation()
            guard let key = row.exact("id"), seen.insert(key).inserted,
                  let entity = row["entity_id"] as? String, let dot = entity.firstIndex(of: ".") else {
                throw ProviderIssue.format
            }
            let domain = String(entity[..<dot])
            guard domains.contains(domain), row.field("disabled_by") == nil, row.field("hidden_by") == nil,
                  let owner = row.exact("device_id"), let device = devicesByID[owner] else { continue }
            guard inventory.devices.count < 511 else { throw ProviderIssue.limit }
            let id = unit("entity", key)
            let name = row.field("name") ?? row.field("original_name") ?? domain.replacingOccurrences(of: "_", with: " ").capitalized
            let area = (row.exact("area_id") ?? device.exact("area_id")).flatMap { rooms[$0] }
            inventory.devices.append(.init(id: id, name: name, role: "entity", area: area, services: [domain]))
            inventory.links.append(.init(a: unit("device", owner), portA: "Device",
                                         b: id, portB: clean(domain), evidence: "logical"))
        }
        inventory.notes.append("Registry membership only. An entity belongs to a device and may share a bridge. These links do not identify Ethernet ports.")
        return inventory
    }
}
