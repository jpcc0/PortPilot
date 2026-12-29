import Foundation

enum Category: String {
    case capability = "Capability"
    case availability = "Availability"
    case performance = "Performance"
    case identity = "Recognition"
    case path = "Topology"
}

struct Finding: Identifiable {
    var recordID: UUID
    var category: Category
    var title: String
    var before: String
    var after: String
    var why: String
    var next: String
    var actionable: Bool
    var id: String { recordID.uuidString + title }
}

extension Journal {
    func findings(for id: UUID, against chosen: Revision? = nil) -> [Finding] {
        guard let root = record(id) else { return [] }
        let revision = chosen ?? baseline(id)
        let members = root.connected ? branch(id) : [root]
        var result = [Finding]()
        for item in members {
            let d = item.device
            func add(_ category: Category, _ title: String, _ old: String, _ new: String, _ why: String, _ next: String, _ actionable: Bool = true) {
                result.append(Finding(recordID: item.id, category: category, title: title, before: old, after: new, why: why, next: next, actionable: actionable))
            }
            if !item.connected {
                add(.availability, "Accessory disconnected", "Connected", "Disconnected", "This is the last observed state.", "Reconnect to refresh the evidence.", false)
                continue
            }
            let recent = events.suffix(512).filter { $0.recordID == item.id && $0.action == .connected && $0.utc >= now.addingTimeInterval(-60) }
            if recent.count >= 3 {
                add(.availability, "Repeated reconnects", "Stable", "\(recent.count) in one minute", "An unstable link can interrupt work.", "Eject mounted drives before checking the cable and power.")
            }
            guard let old = revision?.records.first(where: { $0.id == item.id })?.device else {
                let media = d.volumes.contains { $0.removable }
                add(.identity, media ? "Unexpected removable media" : (revision == nil ? "No approved connection" : "New accessory"),
                    "Unrecognized", d.functions, "There is no approved match in this arrangement.", "Check the accessory and its functions before approving.", media || revision != nil || travel != nil)
                if d.keyboard || d.kinds.contains(.hid) {
                    add(.capability, d.keyboard ? "Keyboard capability observed" : "Input interface observed", "Unrecognized", d.functions,
                        "This accessory reports input functionality.", "Confirm that you expected an input device.")
                }
                if d.kinds.contains(.network) {
                    add(.capability, "Network interface observed", "Unrecognized", "Network", "This can provide a network connection.", "Check System Settings → Network.")
                }
                continue
            }
            if item.review && chosen == nil {
                add(.identity, "Confirm this match", old.path, d.path, "The connection needs another look. Descriptors can be duplicated.", "Verify the physical device and its upstream hub.")
            }
            if d.keyboard && !old.keyboard {
                add(.capability, "New keyboard interface", old.functions, d.functions,
                    "This accessory now reports a keyboard interface. It could send keyboard input.",
                    "Check whether you attached a keyboard before accepting this change.")
            } else if d.kinds.contains(.hid) && !old.kinds.contains(.hid) {
                add(.capability, "New HID interface", old.functions, d.functions, "HID can include controls or pointing devices. Keyboard use is unconfirmed.", "Check for an expected input control.")
            }
            if d.kinds.contains(.network) && !old.kinds.contains(.network) {
                add(.capability, "New network interface", old.functions, d.functions, "The accessory can offer another network path.", "Verify the adapter in System Settings → Network.")
            }
            if old.kinds == [.storage] && !d.kinds.subtracting(old.kinds).isEmpty {
                add(.capability, "Storage now has other functions", old.functions, d.functions, "The approved storage device exposed fewer functions.", "Check which functions you expect from this drive.")
            }
            if d.volumes.contains(where: { $0.removable }) && !old.volumes.contains(where: { $0.removable }) {
                add(.availability, "Unexpected removable media", "None", "Present", "An extra volume is available.", "Check the reader or dock for inserted media.")
            }
            let missing = old.kinds.subtracting(d.kinds)
            if !missing.isEmpty || (old.keyboard && !d.keyboard) {
                add(.availability, "Missing functions", old.functions, d.functions, "Some expected functions are unavailable.", "Check the driver and upstream connection.")
            } else if old.signature != d.signature && !result.contains(where: { $0.recordID == item.id && $0.category == .capability }) {
                add(.capability, "Interface set changed", old.interfaces.joined(separator: ", "), d.interfaces.joined(separator: ", "), "The reported interface descriptors changed.", "Check recent device or firmware updates.")
            }
            if d.revision != old.revision {
                add(.identity, "Reported revision changed", old.revision ?? "Unavailable", d.revision ?? "Unavailable", "Firmware or hardware descriptors may have changed.", "Confirm the update.")
            }
            if old.link != d.link {
                add(.performance, "Reported link changed", old.link ?? "Unavailable", d.link ?? "Unavailable", "Negotiated speed can affect transfers. Throughput was not measured.", "Try one known fast cable or a direct port after ejecting the drive.", false)
            }
            if d.path != old.path {
                add(.path, "Connection path changed", old.path, d.path, "A port or hub change can alter the route.", "Confirm the new route in the tree.", false)
            }
        }
        if let revision = revision, root.connected {
            var expected: Set<UUID> = [id]
            for _ in revision.records {
                for r in revision.records where r.parent.map(expected.contains) == true { expected.insert(r.id) }
            }
            for old in revision.records where expected.contains(old.id) && !members.contains(where: { $0.id == old.id }) {
                result.append(Finding(recordID: old.id, category: .availability, title: "Missing accessory", before: old.name, after: "Absent from branch", why: "An approved child is missing from this path.", next: "Check if it was unplugged or moved to another hub.", actionable: true))
            }
        }
        return result
    }
}

struct ReviewGate {
    private var seen = Set<UUID>()
    mutating func alerts(_ journal: Journal) -> [UUID] {
        seen.formIntersection(journal.live.map(\.id))
        var result = [UUID]()
        for r in journal.live where r.parent == nil && !seen.contains(r.id) {
            guard r.mutedUntil ?? .distantPast <= journal.now else { continue }
            let changes = journal.findings(for: r.id).filter { finding in
                (finding.actionable || finding.category == .performance) &&
                (journal.record(finding.recordID)?.mutedUntil ?? .distantPast) <= journal.now
            }
            if !changes.isEmpty {
                seen.insert(r.id)
                result.append(r.id)
            }
        }
        return result
    }
}
