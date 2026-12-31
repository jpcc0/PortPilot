import Foundation

/// These are presentation states. Only Casebook.recordCheck can confirm a result.
struct ConnectionGuide {
    enum Step: Equatable {
        case saved, noReference, otherInterface, observing, differences, incomplete, pending, checking
        case checked(CheckOutcome)
    }

    let snapshot: NetworkSnapshot
    let reference: NetworkSnapshot?
    let defaults: [LinkState]
    let changes: [NetworkSnapshot.Change]
    let slowdown: NetworkSnapshot.Change?
    let move: NetworkSnapshot.Change?
    let hardware: [NetworkSnapshot.Change]
    let missing: [String]
    let lastCheck: Incident?
    let step: Step
    let expired: Bool
    let savedDate: Date?
    let sample: Bool

    init(_ app: Pilot, snapshot: NetworkSnapshot, routes: [LinkState]) {
        let net = app.network
        let saved = app.showingSaved
        sample = app.demo
        self.snapshot = snapshot
        defaults = saved ? (snapshot.link.primary ? [snapshot.link] : []) : routes.filter(\.primary)
        expired = !saved && (net.mapOld || snapshot.infrastructure?.isOld(at: snapshot.date) == true)
        let base = saved ? nil : app.referenceFor(snapshot)
        reference = base
        savedDate = net.baselineID == nil ? app.activePlace?.date ?? net.baseline?.date : net.baseline?.date
        hardware = saved ? [] : app.connectionHardwareChanges
        var rows = base.map { snapshot.changes(from: $0) } ?? []
        slowdown = rows.first {
            $0.field == "Ethernet media" && LinkSpeed.mbps($0.old) > LinkSpeed.mbps($0.new) && LinkSpeed.mbps($0.new) > 0
        }
        move = rows.first { $0.field == "Reported switch port" }
        // Keep the headline evidence visible even with many other differences.
        let leading = [slowdown, move].compactMap { $0 }
        rows.removeAll { row in leading.contains { $0.field == row.field } }
        changes = leading + rows
        missing = base.map { snapshot.unavailable(from: $0) } ?? []
        guard !saved else { lastCheck = nil; step = .saved; return }
        let relevant = app.book.events.reversed().lazy.filter {
            $0.referenceID == base?.id && $0.interfaceID == snapshot.link.id &&
            $0.environmentID == snapshot.environmentID && $0.sessionID == snapshot.sessionID
        }
        lastCheck = relevant.first { $0.outcome != nil }
        if base == nil {
            step = net.baseline == nil ? .noReference : .otherInterface
        } else if net.afterRefresh != nil {
            step = .checking
        } else if let status = app.checkStatus, status == lastCheck?.outcome,
                  status == .unverified || (status == .changed ? !changes.isEmpty : changes.isEmpty && missing.isEmpty) {
            step = .checked(status)
        } else if !changes.isEmpty {
            step = .differences
        } else if !missing.isEmpty {
            step = .incomplete
        } else if relevant.first(where: { $0.outcome == nil })?.restoredID != nil {
            step = .pending
        } else {
            step = .observing
        }
    }

    var noRoute: Bool { step != .saved && defaults.isEmpty }
    var showSwitch: Bool {
        snapshot.link.kind == "Ethernet" || snapshot.neighbor != nil || expired || reference?.attachment != nil
    }
    var reviewNeeded: Bool {
        if !hardware.isEmpty || !changes.isEmpty || !missing.isEmpty || expired { return true }
        return step == .pending || step == .checked(.unverified) || step == .otherInterface
    }

    static func featured(_ records: [Record], interface: String?) -> ArraySlice<Record> {
        guard records.count > 4 else { return records[...] }
        // Keep the actual adapter, dock and drives in reach on a crowded bus.
        func priority(_ record: Record) -> Int {
            if let interface, record.device.networks.contains(interface) { return 0 }
            if record.device.kinds.contains(.hub) { return 1 }
            if record.device.kinds.contains(.storage) { return 2 }
            if record.review || record.device.keyboard { return 3 }
            return 4
        }
        return records.sorted { priority($0) < priority($1) }.prefix(4)
    }

    var headline: String {
        if step == .saved { return "Saved connection" }
        if let slowdown { return "Ethernet slowed to " + slowdown.new }
        if move != nil { return "Switch port changed" }
        if !changes.isEmpty { return "Connection changed" }
        if noRoute { return "No default route reported" }
        if !hardware.isEmpty { return "Attached devices changed" }
        if step == .pending { return "Ready to verify" }
        if step == .checked(.recovered) { return "Connection recovered" }
        return (snapshot.link.primary ? "Using " : "Inspecting ") + snapshot.link.kind
    }

    var route: String {
        if defaults.isEmpty {
            return step == .saved ? "Not recorded for this interface" : "None reported by macOS"
        }
        return defaults.map { link in
            let family = link.primaryRoute.map { " (" + $0 + ")" } ?? ""
            let address = link.id == snapshot.link.id ? "" : " · " + link.address
            return link.kind + " " + link.id + family + address
        }.joined(separator: ", ")
    }

    // Port numbers alone are ambiguous across switches.
    var portChange: String? {
        guard let move else { return nil }
        if let old = reference?.infrastructure?.reportedSwitch,
           let map = snapshot.infrastructure, let new = map.reportedSwitch, old.device == new.device {
            return (map.node(new.device)?.name ?? "Switch") + " · Port " + old.name + " → " + new.name
        }
        return move.old + " → " + move.new
    }

    // A local retry is always available, even when another source is needed.
    var sourceNeeded: NetworkSnapshot.Change.Source? {
        if expired { return .report }
        guard step == .checked(.unverified) || step == .incomplete else { return nil }
        if missing.contains("LLDP") { return .lldp }
        if missing.contains("Bonjour") { return .bonjour }
        if reference?.infrastructure != nil && (missing.isEmpty || missing.contains("controller map") ||
            missing.contains(where: { $0.contains("inventory") || $0.contains("switch") })) { return .report }
        if missing.isEmpty && reference?.neighbor != nil { return .lldp }
        if missing.isEmpty && reference?.services != nil { return .bonjour }
        return nil
    }

    var nextCheck: String {
        if step == .checking { return "Waiting for a new local reading." }
        if expired { return "The switch report expired. Reopen its source for a dated reading." }
        if !hardware.isEmpty && changes.isEmpty { return "Check the listed accessories against the saved arrangement." }
        if step == .checked(.unverified) || step == .incomplete {
            if sample && missing.isEmpty {
                return "The sample has unresolved findings. Check their history in Timeline."
            }
            switch sourceNeeded {
            case .lldp: return "Read the local LLDP neighbor again on \(snapshot.link.id)."
            case .bonjour: return "Check advertisements again in Services."
            case .report:
                if missing.contains("inventory scope") { return "Open a report for the same source and site as the saved version." }
                if missing.contains("inventory coverage") { return "A complete inventory of the saved site is needed to verify this change." }
                return "Read the same source again for a newer report, then recheck."
            default: return "Check again for fresh settings on \(snapshot.link.id)."
            }
        }
        if let slowdown {
            if let port = snapshot.infrastructure?.reportedSwitch {
                if step == .checked(.changed) && move != nil, let before = reference?.infrastructure?.reportedSwitch,
                   before.device == port.device {
                    return "Compare the settings on ports \(before.name) and \(port.name) for \(slowdown.old) support."
                }
                return "Check whether port \(port.name) is configured for \(slowdown.old)."
            }
            return "Check whether the adapter still negotiates \(slowdown.old) on the previous connection."
        }
        if let change = move ?? changes.first {
            if ["Ethernet media", "Duplex", "MTU", "Service priority"].contains(change.field) || change.field.hasPrefix("Port speed") {
                return "Compare the saved and current link settings before making adjustments."
            }
            return Incident.network(change, state: snapshot, source: "Saved connection").advice
        }
        if noRoute { return "Check Wi-Fi or Ethernet, then refresh the local readings." }
        switch step {
        case .otherInterface: return "Choose the saved interface or a version for \(snapshot.link.id)."
        case .noReference: return "Save this setup if you want a local reference for future changes."
        case .pending: return "The observed values match again. Check again to verify recovery."
        case .checked(.recovered), .checked(.matching): return "Fresh readings match the selected reference."
        default: return "No differences in comparable settings."
        }
    }
}

/// Bind a delayed callback or a naming dialog to the user's actual selection.
/// NetworkSnapshot.id is regenerated on every live read, so use the stable IDs.
struct ConnectionSelection: Equatable {
    let environment: UUID?
    let version: UUID?
    let reference: UUID?
    let session: UUID
    let interface: String

    init(_ app: Pilot) {
        environment = app.network.environmentID
        version = app.activePlace?.id
        reference = app.network.baseline?.id
        session = app.network.sessionID
        interface = app.network.selection
    }
}

struct ConnectionDraft {
    let selection: ConnectionSelection
    let selectedDevice: UUID?
    let snapshot: NetworkSnapshot?
    let devices: [Device]
    let reports: Set<UUID>

    init(_ app: Pilot) {
        selection = ConnectionSelection(app)
        selectedDevice = app.selection
        snapshot = app.network.current
        devices = app.journal.live.map(\.device)
        reports = Self.reports(app)
    }

    private static func reports(_ app: Pilot) -> Set<UUID> {
        Set(app.book.context?.currentReadings.filter { !$0.map.isOld(at: app.network.clock) }.map(\.id) ?? [])
    }

    func matches(_ app: Pilot) -> Bool {
        let now = app.network.current
        return app.canSaveConnection && selection == ConnectionSelection(app) && selectedDevice == app.selection &&
            snapshot?.link == now?.link && snapshot?.interfaces == now?.interfaces &&
            snapshot?.infrastructure == now?.infrastructure && snapshot?.services == now?.services &&
            snapshot?.neighbor == now?.neighbor && devices == app.journal.live.map(\.device) &&
            reports == Self.reports(app)
    }
}

extension Pilot {
    var connectionHardwareChanges: [NetworkSnapshot.Change] {
        guard !loading, problem == nil else { return [] }
        return activePlace?.compare(nil, journal: journal).filter { $0.field != "Network" } ?? []
    }

    var canSaveConnection: Bool {
        !loading && !network.stale && problem == nil && !showingSaved &&
            (network.current != nil || !journal.live.isEmpty)
    }
}
