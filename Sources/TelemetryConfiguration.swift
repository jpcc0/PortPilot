import Foundation
import SystemConfiguration
import SystemConfiguration.SCDynamicStoreCopyDHCPInfo
import CoreWLAN
import IOKit

/// Keep System Configuration service state scoped to its BSD name.
/// Pass an empty store when configuration access is unavailable.
struct TelemetryConfiguration {
    typealias Settings = [String: [String: Any]]
    let settings: Settings
    var types = [String: String]()
    var tunnelServices = Set<String>()
    var lease: (String) -> LinkState.Lease? = { _ in nil }

    static func current(_ links: [LinkState]) -> [LinkState] {
        let store = SCDynamicStoreCreate(nil, "PortPilot" as CFString, nil, nil)
        let keys = ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6", "State:/Network/Global/DNS",
                    "Setup:/Network/Global/IPv4"]
        let patterns = ["State:/Network/Service/[^/]+/(IPv4|IPv6|DNS)$", "Setup:/Network/Service/[^/]+/(IPv4|IPv6|Interface)$"]
        let values = store.flatMap { SCDynamicStoreCopyMultiple($0, keys as CFArray, patterns as CFArray) as? Settings }
        var config = Self(settings: values ?? [:])
        // Some transient VPN services only have State entries. Check for the
        // entity name without reading VPN settings, identities, or endpoints.
        let tunnels = "State:/Network/Service/[^/]+/(VPN|IPSec)$"
        if let store = store, let keys = SCDynamicStoreCopyKeyList(store, tunnels as CFString) as? [String] {
            config.tunnelServices = Set(keys)
        }
        for interface in SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [] {
            guard let name = SCNetworkInterfaceGetBSDName(interface) as String?,
                  let type = SCNetworkInterfaceGetInterfaceType(interface) as String? else { continue }
            config.types[name] = type == "IEEE80211" ? "Wi-Fi" : type
        }
        config.lease = { id in
            guard let store = store, let data = SCDynamicStoreCopyDHCPInfo(store, id as CFString) else { return nil }
            let bytes = DHCPInfoGetOptionData(data, 54) as Data?
            let server = bytes?.count == 4 ? bytes?.map(String.init).joined(separator: ".") : nil
            let start = DHCPInfoGetLeaseStartTime(data) as Date?
            let expiry = DHCPInfoGetLeaseExpirationTime(data) as Date?
            guard server != nil || start != nil || expiry != nil else { return nil }
            return .init(server: server, start: start, expiration: expiry)
        }
        let state = try? LocalLinks.output("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"])
        let firewall = state.flatMap(firewallState)
        return config.decorate(links).map { item in
            var link = item
            link.firewall = firewall
            if link.kind == "Wi-Fi" && link.status == "Active",
               let radio = CWWiFiClient.shared().interface(withName: link.id) {
                link.wifiSecurity = security(radio.security())
            }
            if link.kind == "Ethernet" || link.kind == "Wi-Fi" { link.manufacturer = manufacturer(link.id) }
            return link
        }
    }

    func decorate(_ links: [LinkState]) -> [LinkState] {
        let global4 = settings["State:/Network/Global/IPv4"]
        let global6 = settings["State:/Network/Global/IPv6"]
        let globalDNS = settings["State:/Network/Global/DNS"]?["ServerAddresses"] as? [String] ?? []
        let order = settings["Setup:/Network/Global/IPv4"]?["ServiceOrder"] as? [String] ?? []
        let rank = Dictionary(order.enumerated().map { ($0.element, $0.offset + 1) }, uniquingKeysWith: min)
        let services = Set(settings.keys.compactMap { key -> String? in
            let parts = key.split(separator: "/")
            return parts.count == 5 && parts[2] == "Service" ? String(parts[3]) : nil
        }).sorted { a, b in
            let priorityA = rank[a] ?? Int.max
            let priorityB = rank[b] ?? Int.max
            return priorityA == priorityB ? a < b : priorityA < priorityB
        }
        return links.map { input in
            var row = input
            let name = row.id
            if let kind = types[name], row.kind != "Tunnel" { row.kind = kind }
            if row.kind == "Wi-Fi" || row.kind == "Tunnel" {
                row.media = ""
                row.duplex = nil
            }
            row.primaryIPv4 = (global4?["PrimaryInterface"] as? String).map { $0 == name }
            row.primaryIPv6 = (global6?["PrimaryInterface"] as? String).map { $0 == name }
            row.primary = row.primaryIPv4 == true || row.primaryIPv6 == true
            var routers = [String]()
            for global in [global4, global6] where (global?["PrimaryInterface"] as? String) == name {
                if let router = global?["Router"] as? String { routers.append(router) }
            }
            row.defaultGateways = Array(Set(routers)).sorted()
            var servers = [String]()
            let active = services.filter {
                let key = "State:/Network/Service/\($0)/"
                return settings[key + "IPv4"]?["InterfaceName"] as? String == name ||
                       settings[key + "IPv6"]?["InterfaceName"] as? String == name
            }
            for id in (active.isEmpty ? services : active) {
                let state = "State:/Network/Service/\(id)/"
                let setup = "Setup:/Network/Service/\(id)/"
                let v4 = settings[state + "IPv4"], v6 = settings[state + "IPv6"]
                let bound4 = v4?["InterfaceName"] as? String, bound6 = v6?["InterfaceName"] as? String
                let interface = settings[setup + "Interface"]
                let inactive = bound4 == nil && bound6 == nil && interface?["DeviceName"] as? String == name
                guard inactive || bound4 == name || bound6 == name else { continue }
                row.serviceOrder = row.serviceOrder ?? rank[id]
                if inactive || bound4 == name {
                    row.ipv4Method = row.ipv4Method ?? settings[setup + "IPv4"]?["ConfigMethod"] as? String
                }
                if inactive || bound6 == name {
                    row.ipv6Method = row.ipv6Method ?? settings[setup + "IPv6"]?["ConfigMethod"] as? String
                }
                guard !inactive else { continue }
                if bound4 == name, row.lease == nil { row.lease = lease(id) }
                if row.ipv4Method == nil && row.lease != nil { row.ipv4Method = "DHCP" }
                for family in [v4, v6] where family?["InterfaceName"] as? String == name {
                    if let router = family?["Router"] as? String { routers.append(router) }
                }
                servers += settings[state + "DNS"]?["ServerAddresses"] as? [String] ?? []
                // utun names alone also cover non-VPN services supplied by macOS.
                let type = interface?["Type"] as? String, subtype = interface?["SubType"] as? String
                if type == "VPN" || type == "IPSec" { row.vpn = type }
                if type == "PPP", let subtype = subtype, ["L2TP", "PPTP"].contains(subtype) { row.vpn = subtype }
                if row.kind == "Tunnel", row.vpn == nil {
                    row.vpn = ["VPN", "IPSec"].first { tunnelServices.contains(state + $0) }
                }
                if row.vpn != nil {
                    row.kind = "VPN"
                    row.media = ""
                    row.duplex = nil
                }
            }
            row.gateways = Set(routers).sorted()
            row.dnsScope = servers.isEmpty ? "System" : "Interface"
            var seen = Set<String>()
            row.dns = (servers.isEmpty ? globalDNS : servers).filter { seen.insert($0).inserted }
            return row
        }.sorted { a, b in
            if a.primary != b.primary { return a.primary }
            if a.addresses.isEmpty != b.addresses.isEmpty { return !a.addresses.isEmpty }
            if a.serviceOrder != b.serviceOrder { return (a.serviceOrder ?? Int.max) < (b.serviceOrder ?? Int.max) }
            return a.id.localizedStandardCompare(b.id) == .orderedAscending
        }
    }

    // Read the explicitly named vendor field only from the matched interface's controller.
    // A MAC prefix, a parent hub or a driver bundle is insufficient to identify a vendor.
    private static func manufacturer(_ name: String) -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, name))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(parent) }
        guard IOObjectConformsTo(parent, "IONetworkController") != 0,
              let value = IORegistryEntryCreateCFProperty(parent, "IOVendor" as CFString, nil, 0)?.takeRetainedValue() as? String,
              !clean(value).isEmpty else { return nil }
        return clean(value)
    }

    static func firewallState(_ raw: String) -> String? {
        guard let marker = raw.range(of: "State = ") else { return nil }
        switch raw[marker.upperBound...].prefix(while: \.isNumber) {
        case "0": return "Off"
        case "1": return "On"
        case "2": return "Block all incoming connections"
        default: return nil
        }
    }

    static func security(_ security: CWSecurity) -> String? {
        switch security {
        case .none: return "Open"
        case .WEP: return "WEP"
        case .dynamicWEP: return "Dynamic WEP"
        case .wpaPersonal: return "WPA Personal"
        case .wpaPersonalMixed: return "WPA Personal (mixed)"
        case .wpa2Personal: return "WPA2 Personal"
        case .wpa3Personal: return "WPA3 Personal"
        case .personal: return "Personal"
        case .wpaEnterprise: return "WPA Enterprise"
        case .wpaEnterpriseMixed: return "WPA Enterprise (mixed)"
        case .wpa2Enterprise: return "WPA2 Enterprise"
        case .wpa3Enterprise: return "WPA3 Enterprise"
        case .enterprise: return "Enterprise"
        case .wpa3Transition: return "WPA3 transition"
        case .OWE: return "Enhanced Open"
        case .oweTransition: return "Enhanced Open transition"
        case .unknown: return nil
        @unknown default: return nil
        }
    }
}
