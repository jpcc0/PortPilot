import Foundation

extension ProviderReader {
    func unifi(selection: String?) async throws {
        let base = ["proxy", "network", "integration", "v1", "sites", profile.scope]
        let devices = try await pages(base + ["devices"], field: "data")
        let clients = try await pages(base + ["clients"], field: "data")
        var inventory = [String: String]()
        for row in devices {
            guard let key = row.exact("id"), ProviderProfile.identifier(key) else { throw ProviderIssue.format }
            let features = (row["features"] as? [String] ?? []).map { $0.lowercased().replacingOccurrences(of: "_", with: "") }
            let role = features.contains("accesspoint") ? "access point" : features.contains("switching") ? "switch" : "device"
            let unit = id("device", key)
            inventory[key] = unit
            result.adopted.insert(unit)
            try add(.init(id: unit, name: row.field("name") ?? row.field("model") ?? "UniFi device", role: role,
                          ip: row.field("ipAddress"), vendor: "Ubiquiti", model: row.field("model"),
                          firmware: row.field("firmwareVersion"), availability: row.field("state"),
                          advisory: row.flag("firmwareUpdatable") == true ? "Firmware update available" : nil))
        }
        for row in clients {
            guard let key = row.exact("id") else { throw ProviderIssue.format }
            try add(.init(id: id("client", key), name: row.field("name") ?? "UniFi client",
                          role: row.field("type") ?? "client", ip: row.field("ipAddress")))
        }
        if let unit = selection {
            // Revalidate membership against this read before constructing one detail URL.
            guard let key = inventory.first(where: { $0.value == unit })?.key else { throw ProviderIssue.changed }
            guard let detail = try await get(base + ["devices", key]) as? ProviderRow, detail.exact("id") == key else {
                throw ProviderIssue.format
            }
            if let uplink = detail["uplink"] as? ProviderRow, let parent = uplink.exact("deviceId"),
               let hub = inventory[parent] {
                try connect(unit, "Uplink", hub, "Parent", evidence: "logical")
            }
            guard let interfaces = detail["interfaces"] as? ProviderRow else { throw ProviderIssue.format }
            let ports = try interfaces["ports"] == nil ? [] : interfaces.rows("ports")
            for item in ports {
                guard let number = item.exact("idx") else { throw ProviderIssue.format }
                let poe = item["poe"] as? ProviderRow
                let power = poe?.field("state") ?? poe?.flag("enabled").map { $0 ? "Enabled" : "Disabled" }
                try port(.init(device: unit, name: number, state: item.field("state"),
                               speed: item.field("speedMbps").map { clean($0 + " Mb/s") }, poe: power))
            }
        }
        result.notes.append("UniFi parent IDs are logical. A connected client or active port alone does not establish an assignment.")
        if let selection, let name = result.devices.first(where: { $0.id == selection })?.name {
            result.notes.append("Reported ports for " + name + " · " + String(result.ports.count))
        } else {
            result.notes.append("Choose Read ports beside an adopted device to request its details.")
        }
    }

    func omada() async throws {
        let base = ["openapi", "v1", profile.scope, "sites", profile.detail]
        var switches = [String: String]()
        var connected = [String: String]()
        let devices = try await pages(base + ["devices"], field: "data")
        let states = ["0": "Disconnected", "1": "Connected", "2": "Pending", "3": "Heartbeat missed", "4": "Isolated"]
        for row in devices {
            guard let key = row.exact("mac")?.uppercased() else { throw ProviderIssue.format }
            let unit = id("device", key)
            let type = row.field("type") ?? "device"
            let model = row.field("model") ?? row.field("modelName")
            let state = row.field("status").map { states[$0] ?? clean("Status " + $0) }
            try add(.init(id: unit, name: row.field("name") ?? model ?? "Omada device", role: type,
                          ip: row.field("ip"), vendor: "TP-Link", model: model,
                          firmware: row.field("firmwareVersion"), availability: state))
            if state == "Connected" {
                connected[key] = unit
                if type.lowercased() == "switch" { switches[key] = unit }
            }
        }
        let speeds = ["1": "10 Mb/s", "2": "100 Mb/s", "3": "1 Gb/s", "4": "2.5 Gb/s",
                      "5": "10 Gb/s", "6": "5 Gb/s", "7": "25 Gb/s", "8": "100 Gb/s"]
        for row in devices {
            guard let key = row.exact("mac")?.uppercased(), let child = connected[key],
                  let parentKey = row.exact("uplinkDeviceMac")?.uppercased(), let parent = connected[parentKey] else { continue }
            if let name = row.exact("uplinkDevicePort"), !["0", "-"].contains(name), switches[parentKey] != nil {
                let metrics = ProviderPort(device: parent, name: name, speed: row.exact("linkSpeed").flatMap { speeds[$0] })
                try connect(parent, name, child, "Uplink", evidence: "controller", metrics: metrics)
            } else {
                try connect(child, "Uplink", parent, "Parent", evidence: "logical")
            }
        }
        for row in try await pages(base + ["clients"], field: "data") {
            guard let key = row.exact("mac")?.uppercased() else { throw ProviderIssue.format }
            let client = PortMap.Station(id: id("client", key), name: row.field("name") ?? row.field("hostName") ?? "Client",
                                         role: "client", ip: row.field("ip"), vendor: row.field("vendor"),
                                         model: row.field("model"), availability: row.flag("active").map { $0 ? "Online" : "Offline" },
                                         vlan: row.field("vid"))
            try add(client)
            if row.flag("active") == true, row.flag("wireless") == false, row.exact("connectDevType") == "switch",
               let key = row.exact("switchMac")?.uppercased() {
                try assignment(client, device: switches[key], port: row.exact("standardPort") ?? row.exact("port"))
            }
        }
        result.notes.append("Only active wired clients with an explicit switch and port are linked. Uplinks without a switch port are logical.")
    }

    func aruba() async throws {
        let path = ["monitoring", "v1"]
        let query = ["fields": "status,model,ip_address,firmware_version,uplink_ports", "calculate_total": "true"]
        var switches = [String: String]()
        var uplinks = [String: Set<String>]()
        for row in try await pages(path + ["switches"], field: "switches", parameters: query) {
            guard let key = row.exact("serial") else { throw ProviderIssue.format }
            let unit = id("switch", key)
            try add(.init(id: unit, name: row.field("name") ?? "Aruba switch", role: "switch",
                          ip: row.field("ip_address"), vendor: "Aruba", model: row.field("model"),
                          firmware: row.field("firmware_version"), availability: row.field("status")))
            if row.exact("status") == "Up" { switches[key] = unit }
            for item in row["uplink_ports"] as? [ProviderRow] ?? [] {
                if let number = item.exact("port") { uplinks[unit, default: []].insert(number) }
            }
        }
        if !profile.detail.isEmpty {
            if let unit = switches[profile.detail],
               let details = try await get(path + ["switches", profile.detail, "ports"]) as? ProviderRow {
                for row in try details.rows("ports") {
                    guard let number = row.exact("port_number") else { throw ProviderIssue.format }
                    let upstream = uplinks[unit]?.remove(number) != nil || row.flag("is_uplink") == true
                    let usage = [row.field("tx_usage").map { "Tx " + $0 }, row.field("rx_usage").map { "Rx " + $0 }]
                        .compactMap { $0 }.joined(separator: " / ")
                    try port(.init(device: unit, name: number, state: row.field("oper_state") ?? row.field("status"),
                                   speed: row.field("speed"), vlan: row.field("vlan"),
                                   poe: row.flag("has_poe") == true ? row.field("poe_state") : nil,
                                   utilization: usage.isEmpty ? nil : clean(usage), uplink: upstream))
                }
                result.notes.append("Aruba speed and Tx/Rx counters use the controller’s reported values. Units are unspecified.")
            } else {
                result.notes.append("No online switch matched the optional detail serial.")
            }
        }
        for unit in uplinks.keys.sorted() {
            for name in uplinks[unit, default: []].sorted() { try port(.init(device: unit, name: name, uplink: true)) }
        }
        let fields = ["fields": "name,ip_address,associated_device,vlan", "calculate_total": "true"]
        for row in try await pages(path + ["clients", "wired"], field: "clients", parameters: fields) {
            guard let key = row.exact("macaddr") else { throw ProviderIssue.format }
            let client = PortMap.Station(id: id("client", key), name: row.field("name") ?? "Wired client",
                                         role: "client", ip: row.field("ip_address"), vlan: row.field("vlan"))
            try add(client)
            if let key = row.exact("associated_device") {
                try assignment(client, device: switches[key], port: row.exact("interface_port"))
            }
        }
    }
}
