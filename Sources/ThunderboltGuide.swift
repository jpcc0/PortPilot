import Darwin
import Foundation

extension ThunderboltReport {
    func nameInUse(_ value: String, except port: ThunderboltPort, labels: [String: String]) -> Bool {
        guard !value.isEmpty else { return false }
        return ports.contains { other in
            guard other.id != port.id else { return false }
            // Keep another socket's system name reserved even when it's labeled.
            return other.title.localizedCaseInsensitiveCompare(value) == .orderedSame ||
                other.address.localizedCaseInsensitiveCompare(value) == .orderedSame ||
                labels[other.id]?.localizedCaseInsensitiveCompare(value) == .orderedSame
        }
    }

    func displayLabel(for port: ThunderboltPort, labels: [String: String]) -> String? {
        // Earlier labels and partial reports can leave duplicate names behind.
        guard let label = labels[port.id], !nameInUse(label, except: port, labels: labels) else { return nil }
        return label
    }

    private func name(_ port: ThunderboltPort, labels: [String: String]) -> String {
        if let label = displayLabel(for: port, labels: labels) { return label }
        // Receptacle numbers can repeat across controllers.
        return ports.contains { $0.number == port.number && $0.id != port.id } ? port.address : port.title
    }

    func recommendation(labels: [String: String]) -> (title: String, detail: String) {
        guard !ports.isEmpty else {
            return ("No Thunderbolt ports reported", "Check System Information → Thunderbolt/USB4, then check again.")
        }
        let free = idle
        let best = picks
        let uncertain = partial || ports.contains { $0.state == .unknown }
        guard let limit = best.first?.limit else {
            if free.isEmpty {
                if uncertain {
                    return ("No confirmed idle port", "Some connections are unknown. Check the sockets and try again.")
                }
                return ("All reported ports are connected",
                        "Eject mounted drives in Finder before unplugging. Check again with an empty port to see its limit.")
            }
            let title = free.count == 1 ? "\(name(free[0], labels: labels)) · limit unknown" : "No idle limits reported"
            return (title, "macOS didn’t report enough information to compare idle ports. Connected links can’t tell you the maximum.")
        }

        let names = best.map { name($0, labels: labels) }.joined(separator: best.count == 2 ? " or " : ", ")
        var detail = best.count == 1 ? "Highest reported idle limit." : "Tied for the highest reported idle limit."
        let missing = free.filter { $0.limit == nil }
        if missing.count == 1 {
            detail += " \(name(missing[0], labels: labels)) has no reported limit and could be just as fast or faster."
        } else if !missing.isEmpty {
            detail += " Other idle ports have no reported limit and could be just as fast or faster."
        }
        if uncertain { detail += " Some connections are unknown and couldn’t be compared." }
        return ("\(names) · up to \(limit) Gb/s", detail)
    }
}

/// Model-wide socket locations from Apple's diagrams and linked specifications.
/// A controller number alone cannot identify a particular socket on the chassis.
enum ThunderboltGuide {
    static func hint(for model: String) -> String? {
        switch model {
        // https://support.apple.com/en-us/102852
        // https://support.apple.com/en-us/121555 and https://support.apple.com/en-us/128108
        case "Mac16,10", "Mac16,11":
            return "Use the three rear ports for Thunderbolt 4 on M4 or Thunderbolt 5 on M4 Pro. The two front ports are USB only."
        case "Mac17,16":
            return "Use the three rear Thunderbolt 5 ports. The two front ports are USB only."
        case "Mac18,5":
            return "Use the three rear Thunderbolt 4 ports. The two front ports are USB only."
        case "Mac14,12":
            return "All four USB-C ports on the back support Thunderbolt 4."
        case "Mac14,3", "Macmini9,1":
            return "Both USB-C ports on the back support Thunderbolt."

        // https://support.apple.com/en-us/102231
        // https://support.apple.com/en-us/111900 and https://support.apple.com/en-us/111835
        // https://support.apple.com/en-us/122211 and https://support.apple.com/en-us/128107
        case "Mac13,1", "Mac14,13":
            return "Use the four rear Thunderbolt 4 ports. The two front ports are USB only."
        case "Mac13,2", "Mac14,14":
            return "The two front and four rear USB-C ports all support Thunderbolt 4."
        case "Mac16,9", "Mac17,14":
            return "Use the four rear Thunderbolt 5 ports. The two front ports are USB only."
        case "Mac15,14", "Mac17,15":
            return "The two front and four rear USB-C ports all support Thunderbolt 5."

        // https://support.apple.com/en-us/108054 and https://support.apple.com/en-us/109523
        case "iMac21,1", "Mac15,5":
            return "Use the two rear ports marked with a lightning bolt. The other two support USB 3 only."
        case "iMac21,2", "Mac15,4", "Mac16,2", "Mac18,3":
            return "Both USB-C ports on the back support Thunderbolt."
        case "Mac16,3", "Mac18,4":
            return "All four USB-C ports on the back support Thunderbolt 4."

        // https://support.apple.com/en-us/102869 and https://support.apple.com/en-us/108052
        // https://support.apple.com/guide/macbook-air/apd7e765329d/mac
        // https://support.apple.com/guide/macbook-pro/apd921215d6c/mac
        case "MacBookAir10,1", "Mac14,2", "Mac14,15", "Mac15,12", "Mac15,13",
             "MacBookPro17,1", "Mac14,7", "Mac15,3":
            return "Both USB-C ports on the left support Thunderbolt / USB 4."
        case "Mac16,12", "Mac16,13", "Mac17,3", "Mac17,4":
            return "Both USB-C ports on the left support Thunderbolt 4."
        case "MacBookPro18,1", "MacBookPro18,2", "MacBookPro18,3", "MacBookPro18,4",
             "Mac14,5", "Mac14,6", "Mac14,9", "Mac14,10",
             "Mac15,6", "Mac15,7", "Mac15,8", "Mac15,9", "Mac15,10", "Mac15,11",
             "Mac16,1", "Mac17,2", "Mac18,1":
            return "The two USB-C ports on the left and the one on the right all support Thunderbolt 4."
        case "Mac16,5", "Mac16,6", "Mac16,7", "Mac16,8",
             "Mac17,6", "Mac17,7", "Mac17,8", "Mac17,9", "Mac17,10", "Mac17,11", "Mac17,12", "Mac17,13":
            return "The two USB-C ports on the left and the one on the right all support Thunderbolt 5."
        default:
            return nil
        }
    }

    /// Call only while reading the live Mac. Samples use hint(for:) with their own model.
    static func localHint() -> String? {
        #if TESTING
        LiveAccess.check()
        #endif
        var bytes = [UInt8](repeating: 0, count: 128)
        var length = bytes.count
        let status = bytes.withUnsafeMutableBytes {
            sysctlbyname("hw.model", $0.baseAddress, &length, nil, 0)
        }
        guard status == 0, length > 1, length <= bytes.count, bytes[length - 1] == 0 else { return nil }
        return hint(for: String(decoding: bytes.prefix(length - 1), as: UTF8.self))
    }
}
