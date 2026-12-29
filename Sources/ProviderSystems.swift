import Foundation

extension ProviderReader {
    func tailscale() async throws {
        guard let body = try await get(["api", "v2", "tailnet", "-", "devices"]) as? ProviderRow else {
            throw ProviderIssue.format
        }
        for row in try body.rows("devices") {
            guard let key = row.exact("nodeId") ?? row.exact("id") else { throw ProviderIssue.format }
            let addresses = row["addresses"] as? [String] ?? []
            let device = id("node", key)
            result.lastSeen[device] = row.field("lastSeen")
            let ip = addresses.first.map { clean($0) }.flatMap { $0.isEmpty ? nil : $0 }
            try add(.init(id: device, name: row.field("hostname") ?? row.field("name") ?? "Tailnet device",
                          role: "Tailnet device", ip: ip, model: row.field("os"), firmware: row.field("clientVersion"),
                          advisory: row.flag("updateAvailable") == true ? "Client update available" : nil))
        }
        result.notes.append("Tailnet membership and last-seen times do not establish live connectivity or physical links.")
    }

    func proxmox() async throws {
        guard let body = try await get(["api2", "json", "cluster", "resources"]) as? ProviderRow else {
            throw ProviderIssue.format
        }
        let all = try body.rows("data")
        var hosts = [String: String]()
        for row in all where row.exact("type") == "node" {
            guard let key = row.exact("node") else { throw ProviderIssue.format }
            let server = id("node", key)
            try add(.init(id: server, name: key, role: "proxmox", vendor: "Proxmox VE", availability: row.field("status")))
            hosts[key] = server
        }
        for row in all where ["qemu", "lxc"].contains(row.exact("type") ?? "") {
            guard let key = row.exact("id") else { throw ProviderIssue.format }
            let guest = id("guest", key)
            let role = row.exact("type") == "lxc" ? "container" : "vm"
            try add(.init(id: guest, name: row.field("name") ?? key, role: role, availability: row.field("status")))
            if let node = row.exact("node"), let server = hosts[node] {
                try connect(server, "Host", guest, "Guest", evidence: "logical")
            }
        }
        result.notes.append("Virtual machines and containers are grouped by their reported host. These are logical relationships.")
    }

    func mikrotik() async throws {
        let response = try await get(["rest", "system", "resource"], [".proplist": "board-name,version"])
        guard let resource = (response as? ProviderRow) ?? (response as? [ProviderRow])?.first,
              resource.field("version") != nil || resource.field("board-name") != nil else { throw ProviderIssue.format }
        let router = id("router", "system")
        try add(.init(id: router, name: "RouterOS", role: "router", vendor: "MikroTik",
                      model: resource.field("board-name"), firmware: resource.field("version")))
        guard let lan = try await get(["rest", "interface", "ethernet"],
                                     [".proplist": "name,disabled,running,poe-out"]) as? [ProviderRow],
              let bridge = try await get(["rest", "interface", "bridge", "port"],
                                         [".proplist": "interface,pvid,disabled"]) as? [ProviderRow] else {
            throw ProviderIssue.format
        }
        let memberships = Dictionary(grouping: bridge.filter { $0.flag("disabled") != true }) { $0.exact("interface") }
        var names = [String: ProviderPort]()
        for row in lan {
            guard let name = row.exact("name") else { throw ProviderIssue.format }
            let records = memberships[name] ?? []
            let pvid = records.count == 1 ? records.first?.field("pvid") : nil
            let state = row.flag("disabled") == true ? "Disabled" : row.flag("running").map { $0 ? "Running" : "Down" }
            let item = ProviderPort(device: router, name: name, state: state, vlan: pvid, poe: row.field("poe-out"))
            try port(item)
            names[name] = item
        }
        result.notes.append("RouterOS reports bridge PVIDs and configured PoE modes. Only unambiguous Ethernet LLDP reports create links.")
        let neighbors: Any
        do {
            neighbors = try await get(["rest", "ip", "neighbor", "lldp"],
                                      [".proplist": "interface,address,lldp-chassis-id,lldp-system-name,lldp-port-id"])
        } catch ProviderIssue.http(404) {
            result.notes.append("This RouterOS version does not provide the LLDP detail menu.")
            return
        }
        guard let rows = neighbors as? [ProviderRow] else { throw ProviderIssue.format }
        var peers = Set<String>()
        for row in rows {
            guard let identity = row.exact("lldp-chassis-id") else { continue }
            let peer = id("lldp", identity)
            if peers.insert(peer).inserted {
                try add(.init(id: peer, name: row.field("lldp-system-name") ?? "LLDP neighbor",
                              role: "neighbor", ip: row.field("address")))
            }
            guard let interfaces = row.exact("interface"), let remote = row.exact("lldp-port-id") else { continue }
            let candidates = interfaces.split(separator: ",").compactMap { names[String($0)] }
            guard candidates.count == 1, let local = candidates.first,
                  local.state != "Down", local.state != "Disabled" else { continue }
            try connect(router, local.name, peer, remote, evidence: "lldp", metrics: local)
        }
    }
}
