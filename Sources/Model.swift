import Foundation
import CryptoKit

func clean(_ text: String, limit: Int = 100) -> String {
    let scalars = text.unicodeScalars.prefix(limit).map { scalar -> String in
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate: return " "
        default: return String(scalar)
        }
    }
    return scalars.joined().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
}

enum Kind: String, Codable, CaseIterable, Comparable {
    case audio, camera, hid, hub, network, other, serial, storage
    static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
    var title: String {
        switch self {
        case .hid: return "HID"
        case .network: return "Ethernet"
        default: return rawValue.capitalized
        }
    }
}

struct Volume: Codable, Equatable {
    var name: String
    var filesystem: String?
    var mounted: Bool
    var capacity: Int64?
    var free: Int64?
    var removable: Bool
    var mediaToken: UInt64? = nil
    private enum CodingKeys: String, CodingKey { case name, filesystem, mounted, capacity, free, removable }
}

struct Device: Codable, Equatable {
    var token: String                  // ephemeral registry entry
    var parent: String? = nil          // upstream device token
    var controller: String = "USB"
    var path: String
    var name: String
    var vendor: String = ""
    var vid: Int? = nil
    var pid: Int? = nil
    var revision: String? = nil
    var serial: String? = nil          // memory only
    var digest: String? = nil
    var kinds: Set<Kind> = []
    var interfaces: [String] = []
    var keyboard = false
    var link: String? = nil
    var maximum: String? = nil
    var requestMA: Int? = nil
    var volumes: [Volume] = []
    var ports: [String] = []
    var networks: [String] = []
    var internalDevice = false
    var transport: String = "USB"
    var source: String = "IOKit"
}

enum Confidence: String, Codable {
    case consistent = "Consistent descriptors"
    case weak = "Uncertain match"
    case ambiguous = "Ambiguous match"
}

struct Record: Codable, Identifiable {
    var id: UUID
    var device: Device
    var parent: UUID?
    var alias = ""
    var first: Date
    var last: Date
    var connected = true
    var confidence: Confidence
    var mutedUntil: Date?
    var review = false
    var name: String { alias.isEmpty ? device.name : alias }
}

enum Action: String, Codable {
    case connected, disconnected, interfaces_changed, link, moved, updated, approved, revoked, gap, review
}

struct Event: Codable, Identifiable {
    var id = UUID()
    var utc: Date
    var action: Action
    var recordID: UUID?
    var device: Device? = nil   // last observed on disconnect
    var parent: UUID? = nil
    var detail = ""
}

struct Revision: Codable, Identifiable {
    var id = UUID()
    var name: String
    var date: Date
    var root: UUID
    var records: [Record]
    var revoked: Date?
}

struct Journal: Codable {
    var records: [Record] = []
    var events: [Event] = []
    var revisions: [Revision] = []
    var labels: [String: String] = [:]
    var travel: Date?
    var now: Date { events.last?.utc ?? Date() }
}
