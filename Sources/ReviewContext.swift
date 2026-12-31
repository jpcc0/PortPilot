import Foundation

/// A version is an immutable reference. An environment can have many versions
/// and sessions. Its identifier is never derived from the adapter, IP or name.
struct ReviewContext: Codable {
    var environmentID: UUID?
    var sessionID = UUID()
    var versions: [String: UUID] = [:]
    var networks: [String: UUID] = [:]
    var sources: [SourceReading] = []
    var sourceReferences: [String: [UUID]] = [:]
    var metadata: [String: DeviceNotes] = [:]
    var associations: [ConfirmedAssociation] = []
    var requirements: [String: [Requirement]] = [:]
    var key: String { environmentID?.uuidString ?? "unassigned" }
    var version: UUID? { versions[key] }
    var approved: UUID? { networks[key] }

    mutating func begin(_ environment: UUID?) {
        sessionID = UUID()
        environmentID = environment
    }
    mutating func retain(_ map: PortMap) {
        guard let date = map.date else { return }
        let last = sources.last { $0.environmentID == environmentID && $0.scope == map.scope && $0.map.provider == map.provider && $0.sessionID == sessionID }
        if last?.map == map { return }
        sources.append(SourceReading(environmentID: environmentID, sessionID: sessionID, date: date, map: map))
    }
    mutating func prune(_ cutoff: Date) {
        let protected = Set(sourceReferences.values.flatMap { $0 })
        sources.removeAll { $0.date < cutoff && !protected.contains($0.id) }
    }
}

struct SourceReading: Codable, Identifiable {
    var id = UUID()
    let environmentID: UUID?
    let sessionID: UUID
    let date: Date
    let map: PortMap
    var scope: String? { map.scope }
}

struct DeviceNotes: Codable {
    var alias = ""
    var room = ""
    var owner = ""
    var note = ""
    var approved = false
}
struct ConfirmedAssociation: Codable, Identifiable {
    var id = UUID()
    let first: String
    let second: String
    let date: Date
}
struct Requirement: Codable, Identifiable {
    enum Kind: String, Codable, CaseIterable {
        case dock = "Dock present", wired = "Wired primary route", speed = "At least 1 Gb/s"
        case nodes = "Four ready nodes", device = "Inventory device"
    }
    var id = UUID()
    var kind: Kind
    var device: String?
    var label: String?
    var optional = false
}

extension ReviewContext {
    var currentReadings: [SourceReading] {
        var newest = [String: SourceReading]()
        for entry in sources where entry.environmentID == environmentID && entry.sessionID == sessionID {
            let key = (entry.map.provider ?? "") + "\u{1f}" + (entry.scope ?? entry.id.uuidString)
            if entry.date >= (newest[key]?.date ?? .distantPast) { newest[key] = entry }
        }
        return newest.values.sorted { $0.date > $1.date }
    }
}

extension Pilot {
    var activePlace: SavedPlace? { book.places.first { $0.id == book.context?.version } }
    var environmentName: String { activePlace?.name ?? "Unassigned" }
    var environments: [SavedPlace] {
        var groups = Set<UUID>()
        return book.places.reversed().compactMap { place in
            guard groups.insert(place.groupID).inserted else { return nil }
            let version = book.context?.versions[place.groupID.uuidString]
            return book.places.first { $0.id == version } ?? place
        }
    }
    func startContext() {
        book.registerJournal(journal)
        var context = book.context ?? ReviewContext()
        context.begin(context.environmentID)
        book.context = context
        network.configure(context, reference: activePlace?.network, invalidate: false)
        highlightedProfile = context.version
        if demo { network.publish() }
    }
    func activate(_ place: SavedPlace?) {
        book.registerJournal(journal)
        var context = book.context ?? ReviewContext()
        let switching = context.environmentID != place?.groupID
        if switching { context.begin(place?.groupID) }
        if let place {
            context.versions[context.key] = place.id
            context.networks[context.key] = nil
        }
        book.context = context
        network.configure(context, reference: place?.network, invalidate: switching)
        highlightedProfile = place?.id
        savedView = false
        checkStatus = nil
        inspectingChange = false
        portFocus = .station("mac")
        if switching && demo {
            if let id = place?.groupID, id == labID { network.room = .lab; network.simulate(.slowMove); seedCluster() }
            else if let id = place?.groupID, id == officeID { network.room = .office; network.simulate(.normal) }
        }
        highlightedIncident = nil
        if !demo { network.refresh() }
        persistBook()
        statusUpdate?()
    }
    func deletePlace(_ place: SavedPlace) {
        if place.id == activePlace?.id { activate(nil) }
        let key = place.groupID.uuidString
        if book.context?.versions[key] == place.id { book.context?.versions[key] = nil }
        book.context?.sourceReferences[place.id.uuidString] = nil
        book.places.removeAll { $0.id == place.id }
        book.events.removeAll { $0.profileID == place.id }
        highlightedProfile = nil
        persistBook()
    }
    // Substitute only the selected version's explicitly retained report for the
    // same scope. Dates and the approved local configuration stay unchanged.
    func referenceFor(_ snapshot: NetworkSnapshot) -> NetworkSnapshot? {
        guard var base = network.baseline, base.link.id == snapshot.link.id,
              snapshot.environmentID == base.environmentID else { return nil }
        if let scope = snapshot.infrastructure?.scope, scope != base.infrastructure?.scope,
           network.baselineID == nil, let place = activePlace, let context = book.context,
           let ids = context.sourceReferences[place.id.uuidString],
           let report = context.sources.last(where: { ids.contains($0.id) && $0.scope == scope && $0.map.provider == snapshot.infrastructure?.provider && $0.map.matches(base.link) }) {
            base.infrastructure = report.map
            base.attachment = report.map.attachment
        }
        return base
    }
}
