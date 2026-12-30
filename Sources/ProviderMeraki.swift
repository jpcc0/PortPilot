import Foundation

extension ProviderReader {
    func meraki() async throws {
        let base = ["api", "v1", "networks", profile.scope]
        guard let inventory = try await get(base + ["devices"]) as? [ProviderRow],
              let clients = try await get(base + ["clients"], ["perPage": "512", "timespan": "300"]) as? [ProviderRow] else {
            throw ProviderIssue.format
        }
        guard inventory.count + clients.count <= 511 else { throw ProviderIssue.limit }
        var devices = [String: String]()
        var addresses = [String: [String]]()
        let switches = Set(clients.compactMap { row in
            row.exact("switchport") != nil && row.exact("recentDeviceConnection") == "Wired" ? row.exact("recentDeviceSerial") : nil
        })
        for row in inventory {
            guard let serial = row.exact("serial") else { throw ProviderIssue.format }
            let unit = id("device", serial)
            devices[serial] = unit
            if let mac = row.exact("mac") { addresses[mac.lowercased(), default: []].append(unit) }
            let model = row.field("model")
            let role = switches.contains(serial) || model?.hasPrefix("MS") == true ? "switch" : "device"
            try add(.init(id: unit, name: row.field("name") ?? model ?? "Meraki device", role: role,
                          ip: row.field("lanIp"), vendor: "Cisco Meraki", model: model, firmware: row.field("firmware")))
        }
        if !profile.detail.isEmpty {
            if let unit = devices[profile.detail] {
                try await merakiPorts(unit, addresses: addresses)
            } else {
                result.notes.append("No device in this network matched the optional switch serial.")
            }
        }
        for row in clients {
            guard let key = row.exact("id") else { throw ProviderIssue.format }
            let client = PortMap.Station(id: id("client", key), name: row.field("description") ?? "Meraki client",
                                         role: "client", ip: row.field("ip"), vendor: row.field("manufacturer"),
                                         availability: row.field("status"), vlan: row.field("vlan"))
            try add(client)
            if row.exact("status") == "Online", row.exact("recentDeviceConnection") == "Wired",
               let key = row.exact("recentDeviceSerial") {
                try assignment(client, device: devices[key], port: row.exact("switchport"))
            }
        }
        result.notes.append("Clients cover five minutes. Assignments use the last reported switch and port of online wired clients.")
    }

    private func merakiPorts(_ unit: String, addresses: [String: [String]]) async throws {
        let path = ["api", "v1", "devices", profile.detail, "switch", "ports"]
        guard let settings = try await get(path) as? [ProviderRow],
              let statuses = try await get(path + ["statuses"], ["timespan": "3600"]) as? [ProviderRow] else {
            throw ProviderIssue.format
        }
        var configured = [String: ProviderRow]()
        for row in settings {
            guard let key = row.exact("portId"), configured[key] == nil else { throw ProviderIssue.format }
            configured[key] = row
        }
        var peers = [String: String]()
        for row in statuses {
            guard let name = row.exact("portId") else { throw ProviderIssue.format }
            let config = configured[name]
            let poe = (row["poe"] as? ProviderRow)?.flag("isAllocated").map { $0 ? "Drawing" : "Idle" } ??
                config?.flag("poeEnabled").map { $0 ? "Enabled" : "Disabled" }
            let power = row.field("powerUsageInWh").map { $0 + " Wh" }
            let info = [poe, power].compactMap { $0 }.joined(separator: " · ")
            let rate = (row["trafficInKbps"] as? ProviderRow)?.field("total")
            let current = ProviderPort(device: unit, name: name, state: row.field("status"), speed: row.field("speed"),
                                       vlan: config?.field("vlan"), poe: info.isEmpty ? nil : clean(info),
                                       utilization: rate.map { clean($0 + " kb/s avg · 1 h") }, uplink: row.flag("isUplink") == true,
                                       trunk: config?.field("type").map { $0 == "trunk" })
            try port(current)
            guard current.state == "Connected", let report = row["lldp"] as? ProviderRow,
                  let chassis = report.exact("chassisId")?.lowercased(), let remote = report.exact("portId") else {
                continue
            }
            // Only an exact, unique chassis MAC joins a managed device. Never join on a name or IP.
            let matches = addresses[chassis] ?? []
            guard matches.count <= 1, !matches.contains(unit) else { continue }
            let neighbor: String
            if let known = matches.first ?? peers[chassis] {
                neighbor = known
            } else {
                neighbor = id("lldp", chassis)
                try add(.init(id: neighbor, name: report.field("systemName") ?? "LLDP neighbor", role: "neighbor",
                              ip: report.field("managementAddress")))
                peers[chassis] = neighbor
            }
            try connect(unit, name, neighbor, remote, evidence: "lldp", metrics: current)
        }
        result.notes.append("Traffic averages and delivered PoE energy cover one hour. The latest few minutes can be incomplete.")
    }
}
