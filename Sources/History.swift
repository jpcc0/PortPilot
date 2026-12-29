import Foundation
import CryptoKit

extension Device {
    var functions: String {
        let titles = kinds.sorted().map { $0 == .hid && keyboard ? "Keyboard" : $0.title }
        return titles.isEmpty ? "Unavailable" : titles.joined(separator: ", ")
    }

    var fingerprint: String {
        [String(vid ?? -1), String(pid ?? -1), vendor, name].joined(separator: "\u{1f}")
    }

    var signature: [String] {
        var features = kinds.map(\.rawValue) + interfaces
        if keyboard { features.append("keyboard") }
        // BSD names can change across ports. An additional interface is meaningful.
        if !networks.isEmpty { features.append("network count \(networks.count)") }
        return features.sorted()
    }

    func prepared(key: SymmetricKey?) -> Device {
        var value = self
        value.vendor = clean(vendor)
        value.name = clean(name)
        if value.name.isEmpty { value.name = "Unnamed accessory" }
        value.interfaces = Array(Set(interfaces.prefix(128).map { clean($0) })).sorted()
        value.path = clean(path, limit: 250)
        value.controller = clean(controller)
        value.revision = revision.map { clean($0) }
        value.volumes = volumes.map { v in
            var copy = v
            copy.name = clean(v.name)
            copy.filesystem = v.filesystem.map { clean($0) }
            return copy
        }
        value.ports = ports.filter { $0.hasPrefix("/dev/") && clean($0, limit: 256) == $0 }.sorted()
        value.networks = Set(networks.map { clean($0) }).sorted()
        if let serial = serial {
            value.digest = nil
            let label = clean(serial).lowercased()
            let placeholder = ["", "unknown", "n/a", "none"].contains(label)
                || label.allSatisfy { $0 == "0" }
            if !placeholder, serial.utf8.count <= 1024, let key = key {
                let mac = HMAC<SHA256>.authenticationCode(for: Data(serial.utf8), using: key)
                value.digest = Data(mac).base64EncodedString()
            }
        }
        value.serial = nil
        return value
    }

    var archived: Device {
        var value = self
        value.serial = nil
        value.ports = []
        value.token = ""
        value.parent = nil
        return value
    }
}

extension Journal {
    func record(_ id: UUID?) -> Record? { records.first { $0.id == id } }
    var live: [Record] { records.filter(\.connected) }

    func branch(_ root: UUID, connectedOnly: Bool = true) -> [Record] {
        var ids: Set<UUID> = [root]
        let pool = connectedOnly ? live : records
        while true {
            let size = ids.count
            for r in pool where r.parent.map(ids.contains) == true { ids.insert(r.id) }
            if ids.count == size { return pool.filter { ids.contains($0.id) } }
        }
    }

    func baseline(_ id: UUID) -> Revision? {
        revisions.last { $0.revoked == nil && $0.records.contains { $0.id == id } }
    }

    func approved(_ id: UUID) -> Bool {
        guard let record = record(id), !record.review, baseline(id) != nil else { return false }
        return findings(for: id).allSatisfy { !$0.actionable }
    }

    mutating func approve(_ id: UUID, name: String, at date: Date) {
        guard let root = record(id), root.connected else { return }
        let members = branch(id)
        let label = clean(name, limit: 60)
        let snapshot = members.map { r -> Record in
            var value = r
            value.device = r.device.archived
            value.review = false
            return value
        }
        revisions.append(Revision(name: label.isEmpty ? root.name : label, date: date, root: id, records: snapshot))
        for index in records.indices where members.contains(where: { $0.id == records[index].id }) {
            records[index].review = false
        }
        events.append(Event(utc: date, action: .approved, recordID: id, device: root.device.archived, parent: root.parent, detail: revisions.last!.name))
    }

    mutating func revoke(_ id: UUID, at date: Date) {
        // A named arrangement is approved as a unit. Revoke all applicable versions,
        // so an earlier revision cannot silently become active again.
        for i in revisions.indices where revisions[i].revoked == nil && revisions[i].records.contains(where: { $0.id == id }) {
            revisions[i].revoked = date
        }
        events.append(Event(utc: date, action: .revoked, recordID: id))
    }

    mutating func forget(_ id: UUID) {
        if let r = record(id) { labels.removeValue(forKey: r.device.path) }
        records.removeAll { $0.id == id }
        events.removeAll { $0.recordID == id }
        for i in records.indices where records[i].parent == id { records[i].parent = nil }
        for i in events.indices where events[i].parent == id { events[i].parent = nil }
        revisions.removeAll { $0.root == id }
        for i in revisions.indices {
            revisions[i].records.removeAll { $0.id == id }
            for j in revisions[i].records.indices where revisions[i].records[j].parent == id {
                revisions[i].records[j].parent = nil
            }
        }
    }

    mutating func trim(before date: Date) {
        events.removeAll { $0.utc < date }
        let saved = Set(revisions.flatMap { $0.records.map(\.id) })
        records.removeAll { !$0.connected && $0.last < date && !saved.contains($0.id) }
    }

    mutating func gap(at date: Date, reason: String) {
        events.append(Event(utc: date, action: .gap, recordID: nil, detail: reason))
        for i in records.indices { records[i].device.token = "" }
    }

    mutating func observe(_ input: [Device], at date: Date, key: SymmetricKey? = nil,
                          eventID: (Device, Action) -> UUID = { _,_ in UUID() }) {
        let devices = input.map { $0.prepared(key: key) }.sorted { $0.path < $1.path }
        let prior = records
        var assigned: [String: UUID] = [:]
        var claimed = Set<UUID>()
        // Reserve continuous registry entries before resolving new siblings.
        for d in devices where !d.token.isEmpty {
            if let r = prior.first(where: { $0.connected && $0.device.token == d.token &&
                $0.device.fingerprint == d.fingerprint && $0.device.digest == d.digest }) {
                assigned[d.token] = r.id
                claimed.insert(r.id)
            }
        }
        var remaining = devices
        while !remaining.isEmpty {
            let position = remaining.firstIndex { d in
                guard let parent = d.parent else { return true }
                return assigned[parent] != nil || !remaining.contains { $0.token == parent }
            } ?? 0
            let d = remaining.remove(at: position)
            let parent = d.parent.flatMap { assigned[$0] }
            let same: (Device) -> Bool = { $0.fingerprint == d.fingerprint && $0.digest == d.digest }
            let candidates = prior.filter { same($0.device) }
            let duplicate = devices.filter(same).count > 1 || candidates.count > 1 ||
                (d.digest != nil && devices.filter { $0.digest == d.digest }.count > 1)
            let confidence: Confidence = duplicate ? .ambiguous : (d.digest == nil ? .weak : .consistent)
            let continuous = assigned[d.token]
            let available = candidates.filter { !claimed.contains($0.id) }
            let exact = available.filter { $0.parent == parent && $0.device.path == d.path }
            let similar = available.filter { $0.parent == parent && $0.device.signature == d.signature }
            var match = continuous
            if match == nil {
                if exact.count == 1 { match = exact.first?.id }
                else if !duplicate && similar.count == 1 { match = similar.first?.id }
                else if !duplicate && available.count == 1 { match = available.first?.id }
            }
            let id = match ?? UUID()
            assigned[d.token] = id
            claimed.insert(id)
            let previous = prior.first { $0.id == id }
            var entry = previous ?? Record(id: id, device: d, parent: parent, first: date, last: date, confidence: confidence)
            var actions: [Action] = []
            if !entry.connected || previous == nil { actions.append(.connected) }
            if let old = previous {
                // A service can disappear and return during one settle interval.
                // Both transitions are observed at reconciliation time. A gap clears
                // tokens, so a launch or wake alone never manufactures this pair.
                if old.connected, !old.device.token.isEmpty, !d.token.isEmpty, old.device.token != d.token {
                    events.append(Event(id: eventID(old.device, .disconnected), utc: date, action: .disconnected,
                                        recordID: id, device: old.device.archived, parent: old.parent))
                    actions.append(.connected)
                }
                if old.device.signature != d.signature { actions.append(.interfaces_changed) }
                if old.device.link != d.link { actions.append(.link) }
                if old.device.path != d.path || old.parent != parent { actions.append(.moved) }
                if old.device.revision != d.revision || old.device.volumes.map(\.mounted) != d.volumes.map(\.mounted) {
                    actions.append(.updated)
                }
                if old.parent != parent || (continuous == nil && confidence != .consistent) ||
                    (duplicate && old.confidence != .ambiguous) { entry.review = true }
            }
            entry.connected = true
            entry.last = date
            entry.device = d
            entry.parent = parent
            entry.confidence = confidence
            if let index = records.firstIndex(where: { $0.id == id }) { records[index] = entry }
            else { records.append(entry) }
            for action in actions {
                events.append(Event(id: eventID(d, action), utc: date, action: action, recordID: id, device: d.archived, parent: parent))
            }
        }
        for i in records.indices where records[i].connected && !claimed.contains(records[i].id) {
            records[i].connected = false
            let r = records[i]
            events.append(Event(id: eventID(r.device, .disconnected), utc: date, action: .disconnected, recordID: r.id,
                                device: r.device.archived, parent: r.parent))
        }
    }
}
