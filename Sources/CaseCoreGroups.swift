import Foundation

/// A correlation window is for navigation, never evidence of causation.
/// A change of reference, session or environment always starts a new group.
struct IncidentGroup: Identifiable {
    let id: UUID
    let start: Date
    var entries: [Incident]
    private var reference: UUID?

    private init(_ first: Incident) {
        id = first.id
        start = first.date
        entries = [first]
        reference = first.referenceID
    }

    private mutating func append(_ entry: Incident) -> Bool {
        guard let first = entries.first, first.sessionID != nil, first.sessionID == entry.sessionID,
              first.environmentID == entry.environmentID, entry.date.timeIntervalSince(start) <= 90,
              reference == nil || entry.referenceID == nil || entry.referenceID == reference else { return false }
        reference = reference ?? entry.referenceID
        entries.append(entry)
        return true
    }

    // The journal and the casebook are combined newest-first. Keep each group's
    // events chronological, even when multiple readings landed in one update.
    static func ordered(_ history: [Incident]) -> [IncidentGroup] {
        var groups: [IncidentGroup] = []
        for entry in history.reversed().sorted(by: { $0.date < $1.date }) {
            if groups.isEmpty || !groups[groups.count - 1].append(entry) {
                groups.append(IncidentGroup(entry))
            }
        }
        return groups
    }

    func matching(_ visible: Set<UUID>) -> IncidentGroup? {
        var copy = self
        copy.entries.removeAll { !visible.contains($0.id) }
        return copy.entries.isEmpty ? nil : copy
    }
}

extension Casebook {
    func muted(_ item: Record, at date: Date) -> Bool {
        let until = context?.environmentID == nil ? item.mutedUntil : policy.deviceMutes[item.id.uuidString]
        return (until ?? .distantPast) > date
    }

    func permitsFinding(_ change: Finding, in journal: Journal, at date: Date) -> Bool {
        guard permitsNotifications(at: date), let record = journal.record(change.recordID) else { return false }
        var entry = Incident.finding(change, record: record, date: date)
        entry.environmentID = context?.environmentID
        return snoozedUntil(entry, at: date) == nil
    }

    mutating func snooze(_ entry: Incident, until date: Date?) {
        for previous in events where previous.key == entry.key && marks[previous.id.uuidString]?.snoozedUntil != nil {
            marks[previous.id.uuidString]?.snoozedUntil = nil
        }
        marks[entry.id.uuidString, default: Mark()].snoozedUntil = date
    }
}
