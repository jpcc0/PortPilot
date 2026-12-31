import Foundation

/// Only destinations belong here. Queries never reach a device index, a provider or a command handler.
struct QuickFind {
    enum Destination: Hashable {
        case room(Workspace), page(NetworkPage), defaultRoute, firmware, settings

        var path: String {
            switch self {
            case .room(let room): return "Workspace → " + room.rawValue
            case .page(let page): return "Network → " + page.rawValue
            case .defaultRoute: return "Connection → Current"
            case .firmware: return "Security → Firmware"
            case .settings: return "PortPilot → Settings"
            }
        }
    }

    let destination: Destination
    let title: String
    private let aliases: [String]

    private init(_ destination: Destination, _ title: String, _ aliases: [String]) {
        self.destination = destination
        self.title = title
        self.aliases = aliases
    }

    // Order also determines the empty state and breaks ties between equally good matches.
    static let destinations: [QuickFind] = [
        .init(.defaultRoute, "Show default route", ["connection", "network path", "internet", "ethernet", "link speed"]),
        .init(.room(.thunderbolt), "Compare Thunderbolt ports", ["fast port", "fastest port", "best port", "socket", "USB4", "dock speed"]),
        .init(.room(.changes), "Review changes", ["what changed", "compare setup", "differences", "saved connection"]),
        .init(.room(.devices), "Devices", ["dock", "accessories", "USB", "drive", "adapter", "port check", "baseline"]),
        .init(.room(.directory), "Inventory", ["where is my Pi", "raspberry pi", "find device", "address", "nodes", "clients"]),
        .init(.page(.map), "Network topology", ["map", "switch port", "diagram", "where is my switch"]),
        .init(.page(.traffic), "Activity and replay", ["dropout", "traffic", "rates", "bandwidth", "slow network"]),
        .init(.page(.providers), "Sources", ["controller", "controllers", "provider", "reports", "inventory source"]),
        .init(.room(.security), "Security", ["findings", "alerts", "identities", "review"]),
        .init(.room(.timeline), "Timeline", ["history", "events", "incidents", "past changes", "disconnect"]),
        .init(.room(.places), "Saved environments", ["versions", "places", "reference", "saved setup"]),
        .init(.page(.overview), "Interface details", ["IP", "DNS", "gateway", "Wi-Fi", "wifi", "VPN"]),
        .init(.page(.services), "Advertised services", ["Bonjour", "printers", "file shares"]),
        .init(.page(.changes), "Compare networks", ["network baseline", "compare connections"]),
        .init(.firmware, "Firmware", ["versions", "updates"]),
        .init(.settings, "Settings…", ["start at login", "open at login", "startup", "launch", "monitoring",
                                       "preferences", "theme", "appearance", "glass", "notifications", "menu bar"])
    ]

    static func matches(_ query: String) -> [QuickFind] {
        func words(_ text: String) -> [Substring] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }
        }
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return destinations }
        let terms = words(query)
        guard !terms.isEmpty else { return [] }
        func score(_ item: QuickFind) -> Int? {
            let name = words(item.title)
            if name == terms { return 0 }
            let alternatives = item.aliases.map(words)
            if alternatives.contains(terms) { return 1 }
            if terms.allSatisfy({ term in name.contains { $0.hasPrefix(term) } }) { return 2 }
            var tokens = name + alternatives.flatMap { $0 }
            // Include network page names such as Compare. Indexing the app name
            // here would also make Settings a match for "port".
            if case .page = item.destination { tokens += words(item.destination.path) }
            return terms.allSatisfy({ term in tokens.contains { $0.hasPrefix(term) } }) ? 3 : nil
        }
        return destinations.enumerated().compactMap { index, item in
            score(item).map { ($0, index) }
        }.sorted { $0 < $1 }.map { destinations[$0.1] }
    }
}

extension Pilot {
    func showDestination(_ destination: QuickFind.Destination) {
        switch destination {
        case .settings: openSettings?(); return
        case .defaultRoute: showDefaultRoute(); return
        case .room(.thunderbolt): openThunderbolt(); return
        case .room(let room):
            if room == .changes { savedView = false }
            go(room)
        case .page(let page): openPage(page)
        case .firmware: securitySection = "Firmware"; go(.security)
        }
        showWindow?()
    }

    func showDefaultRoute(changes: Bool = false) {
        // go also restores any sample rows put aside while inspecting a USB accessory.
        go(changes ? .changes : .connection)
        let previous = network.selection
        network.followDefault()
        if previous != network.selection { checkStatus = nil }
        savedView = false
        inspectingChange = false
        portFocus = "mac"
        showWindow?()
    }
}
