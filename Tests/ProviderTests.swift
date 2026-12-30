import Foundation

// All fixtures are synthetic. No Keychain item, socket or provider account is used.
private final class ProviderFixture {
    static let key = "synthetic-only-value"
    let profile: ProviderProfile
    let credential: ProviderCredential
    var steps: [(String, String)]

    init(_ kind: ProviderKind, scope: String = "", detail: String = "", steps: [(String, String)]) throws {
        var draft = ProviderProfile(kind)
        if draft.origin.isEmpty {
            draft.origin = kind == .aruba ? "https://eu-apigw.central.arubanetworks.com" : "https://controller.example:9443"
        }
        draft.scope = scope
        draft.detail = detail
        self.profile = draft
        self.steps = steps
        credential = try ProviderCredential(profile: draft, secret: Self.key)
    }

    func read(selection: String? = nil) async throws -> ProviderInventory {
        let report = try await ProviderReader(credential) { request in
            guard !self.steps.isEmpty, let url = request.url else { preconditionFailure("Unexpected request") }
            let (suffix, json) = self.steps.removeFirst()
            precondition(url.absoluteString == self.profile.origin + suffix)
            precondition(url.user == nil && url.password == nil && !url.absoluteString.contains(Self.key))
            precondition(request.httpMethod == "GET" && request.httpBody == nil && !request.httpShouldHandleCookies)
            let accept = self.profile.kind == .kubernetes ? "application/json;as=Table;g=meta.k8s.io;v=v1" : "application/json"
            precondition(request.value(forHTTPHeaderField: "Accept") == accept)
            let auth = request.value(forHTTPHeaderField: "Authorization")
            switch self.profile.kind {
            case .unifi:
                precondition(auth == nil && request.value(forHTTPHeaderField: "X-API-Key") == Self.key)
            case .omada:
                precondition(auth == "AccessToken=" + Self.key)
            case .mikrotik:
                precondition(auth == "Basic " + Data(("reader:" + Self.key).utf8).base64EncodedString())
            case .proxmox:
                precondition(auth == "PVEAPIToken=audit@pve!inventory=" + Self.key)
            default: precondition(auth == "Bearer " + Self.key)
            }
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                           headerFields: ["Content-Type": "application/json; charset=utf-8"])!
            return (response, Data(json.utf8))
        }.read(selection: selection)
        precondition(steps.isEmpty)
        return report
    }
}

private func checkProviderScoping() async throws {
    // The earlier reader scoped node IDs but discarded provenance on the map.
    let local = SampleNetwork.link(false)
    func report(_ kind: ProviderKind, _ scope: String, _ detail: String = "") async throws -> [String: Any] {
        let items: [(String, String)] = kind == .meraki ? [
            ("/api/v1/networks/" + scope + "/devices", #"[{"serial":"Unit","name":"Desk"}]"#),
            ("/api/v1/networks/" + scope + "/clients?perPage=512&timespan=300", "[]")
        ] : [
            ("/api2/json/cluster/resources", #"{"data":[{"id":"node/Desk","type":"node","node":"Desk"}]}"#)
        ]
        let inventory = try await ProviderFixture(kind, scope: scope, detail: detail, steps: items).read()
        let map = try inventory.map(on: local, confirmClient: false)
        let data = try JSONEncoder().encode(map)
        let copy = String(decoding: data, as: UTF8.self)
        precondition(!copy.contains(ProviderFixture.key) && !copy.contains(scope))
        return try JSONSerialization.jsonObject(with: data) as! [String: Any]
    }
    let first = try await report(.meraki, "site1")
    let repeatRead = try await report(.meraki, "site1")
    let otherTenant = try await report(.meraki, "site2")
    let otherDetail = try await report(.meraki, "site1", "filter")
    let cluster = try await report(.proxmox, "audit@pve!inventory")
    let scopes = [first, otherTenant, otherDetail, cluster].compactMap { $0["scope"] as? String }
    precondition(scopes.count == 4 && Set(scopes).count == 4, "Controller, tenant and detail scope must survive conversion to PortMap")
    precondition(first["scope"] as? String == repeatRead["scope"] as? String)
    precondition(first["complete"] as? Bool == false, "Recent clients do not establish removals")
    precondition(cluster["complete"] as? Bool == false, "Permission-filtered views do not establish removals")

    var profile = ProviderProfile(.unifi)
    profile.origin = "https://controller.example"
    profile.scope = "site1"
    let legacy = profile.inventoryScope()
    profile.origin = "https://CONTROLLER.example:443/"
    precondition(legacy == profile.inventoryScope())
    profile.origin = "https://other.example"
    precondition(legacy != profile.inventoryScope())
    let anonymous = profile.inventoryScope()
    profile.label = "Workshop"
    let named = profile.inventoryScope()
    profile.revision = UUID()
    let replaced = profile.inventoryScope()
    let restored = try JSONDecoder().decode(ProviderProfile.self, from: JSONEncoder().encode(profile))
    precondition(restored.inventoryScope() == replaced)
    precondition(Set([anonymous, named, replaced]).count == 3)
    profile.revision = UUID()
    precondition(profile.inventoryScope() != replaced)
    let old = #"{"kind":"UniFi","origin":"https://controller.example","scope":"site1","detail":"","omadaAPIKey":false}"#
    let migrated = try JSONDecoder().decode(ProviderProfile.self, from: Data(old.utf8))
    precondition(migrated.inventoryScope() == legacy)
}

private func checkProviderAccess() async throws {
    var profile = ProviderProfile(.unifi)
    profile.scope = "site"
    for origin in ["http://controller.example", "https://user:key@host", "https://host/a", "https://host?x=y",
                   "https://host#part", "https://a%2fb", "https://host:0", "https://host:65536", "https://host:",
                   "https://bad\\host", "https://.bad", "https://a\nb", "https://host/%2e%2e", "file:///data"] {
        profile.origin = origin
        precondition((try? profile.validated()) == nil)
    }
    profile.origin = "https://[2001:db8::1]:8443"
    _ = try profile.validated()
    profile.origin = "https://127.0.0.1:8443"
    _ = try profile.validated()
    for key in ["", "bad key", "bad\nheader", "bad\r\nheader", String(repeating: "x", count: 4097)] {
        precondition((try? ProviderCredential(profile: profile, secret: key)) == nil)
    }
    for invalid in ["", ".", "..", "a/b", "t?key=secret", "x%2Fy", "a#b", "a\\b"] {
        profile.scope = invalid
        precondition((try? profile.validated()) == nil)
    }
    for host in ProviderProfile.merakiHosts {
        var region = ProviderProfile(.meraki)
        region.origin = "https://" + host
        region.scope = "N_1"
        _ = try region.validated()
    }
    for kind in [ProviderKind.meraki, .aruba, .tailscale] {
        var cloud = ProviderProfile(kind)
        cloud.origin = "https://api.meraki.com.example"
        cloud.scope = "site"
        precondition((try? cloud.validated()) == nil)
    }
    profile = ProviderProfile(.omada)
    profile.origin = "https://controller.example/"
    profile.scope = "id"
    profile.detail = "site"
    profile.omadaAPIKey = true
    let credential = try ProviderCredential(profile: profile, secret: ProviderFixture.key)
    precondition(!String(describing: credential).contains(ProviderFixture.key))
    precondition(!String(reflecting: credential).contains(ProviderFixture.key))
    let request = try credential.request(["test"])
    precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer " + ProviderFixture.key)
    precondition((try? credential.request(["..", "bogus"])) == nil)

    let url = request.url!
    let json = ["Content-Type": "application/json"]
    let valid = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: json)!
    for code in [204, 301, 302, 307, 308, 401, 403, 404, 429, 503] {
        let http = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: json)!
        do { try ProviderHTTP.validate(http, request: request); preconditionFailure() }
        catch let error as ProviderIssue {
            precondition(error == .http(code))
            precondition(!error.message.contains(url.absoluteString) && !error.message.contains(ProviderFixture.key))
        }
    }
    let other = HTTPURLResponse(url: URL(string: "https://other.example")!, statusCode: 200, httpVersion: nil, headerFields: json)!
    precondition((try? ProviderHTTP.validate(other, request: request)) == nil)
    let html = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/html"])!
    precondition((try? ProviderHTTP.validate(html, request: request)) == nil)

    let reader = ProviderReader(credential) { _ in (valid, Data(repeating: 0, count: ProviderHTTP.responseLimit + 1)) }
    do { _ = try await reader.get(["test"]); preconditionFailure() }
    catch ProviderIssue.limit {}
    let bounded = ProviderReader(credential) { _ in (valid, Data("[]".utf8)) }
    for _ in 1...24 { _ = try await bounded.get(["test"]) }
    do { _ = try await bounded.get(["test"]); preconditionFailure() }
    catch ProviderIssue.limit {}
}

private func checkProviderControllers() async throws {
    let site = "/proxy/network/integration/v1/sites/site"
    let sitePages = [
        (site + "/devices?limit=100&offset=0",
         #"{"totalCount":2,"data":[{"id":"d1","name":"Studio","features":["switching"],"model":"Test","firmwareVersion":"2.5","firmwareUpdatable":true,"state":"ONLINE"}]}"#),
        (site + "/devices?limit=100&offset=1", #"{"totalCount":2,"data":[{"id":"d2","name":"Core"}]}"#),
        (site + "/clients?limit=100&offset=0", #"{"data":[{"id":"client","type":"WIRED","ipAddress":"192.0.2.42"}]}"#),
    ]
    let summary = try await ProviderFixture(.unifi, scope: "site", steps: sitePages).read()
    precondition(summary.adopted.count == 2 && summary.ports.isEmpty && summary.links.isEmpty)
    let uni = try await ProviderFixture(.unifi, scope: "site", steps: sitePages + [
        (site + "/devices/d1", #"{"id":"d1","uplink":{"deviceId":"d2"},"interfaces":{"ports":[{"idx":3,"speedMbps":1000,"state":"UP","poe":{"state":"UP"}}]}}"#),
    ]).read(selection: summary.devices[0].id)
    precondition(summary.scope != uni.scope && summary.devices.map(\.id) == uni.devices.map(\.id))
    let rows = (1...10).map { "{\"id\":\"d\($0)\",\"features\":[\"SWITCHING\"]}" }
    let many = [(site + "/devices?limit=100&offset=0", "{\"data\":[" + rows.joined(separator: ",") + "]}"),
                (site + "/clients?limit=100&offset=0", #"{"data":[]}"#)]
    let listOnly = try await ProviderFixture(.unifi, scope: "site", steps: many).read()
    let tenth = listOnly.devices[9]
    precondition(tenth.role == "switch")
    let selected = try await ProviderFixture(.unifi, scope: "site", steps: many + [
        (site + "/devices/d10", #"{"id":"d10","interfaces":{"ports":[{"idx":48,"state":"DOWN"}]}}"#)
    ]).read(selection: tenth.id)
    precondition(selected.ports.count == 1 && selected.ports[0].device == tenth.id && selected.ports[0].name == "48")
    do {
        _ = try await ProviderFixture(.unifi, scope: "site", steps: sitePages).read(selection: tenth.id)
        preconditionFailure("A disappeared switch must not receive a detail request")
    } catch ProviderIssue.changed {}
    let local = SampleNetwork.link(false)
    precondition(uni.devices.count == 3 && uni.devices[0].firmware == "2.5" && uni.devices[0].advisory != nil)
    precondition(uni.links.count == 1 && uni.links[0].evidence == "logical" && uni.candidate(on: local) == nil)
    precondition(uni.ports[0].speed == "1000 Mb/s" && uni.ports[0].poe == "UP")
    let detached = try uni.map(on: local, confirmClient: false)
    precondition(detached.matches(local) && detached.attachment == nil)
    precondition((try? uni.map(on: local, confirmClient: true)) == nil)
    let omada = "/openapi/v1/controller/sites/site/"
    let list = "?page=1&pageSize=100"
    let tp = try await ProviderFixture(.omada, scope: "controller", detail: "site", steps: [
        (omada + "devices" + list, #"{"errorCode":0,"result":{"totalRows":3,"data":[{"mac":"02-00-00-00-00-01","type":"switch","name":"Edge","status":1,"firmwareVersion":"1.2"},{"mac":"02-00-00-00-00-04","type":"ap","status":1,"uplinkDeviceMac":"02-00-00-00-00-01","uplinkDevicePort":"8","linkSpeed":3},{"mac":"02-00-00-00-00-05","type":"ap","status":1,"uplinkDeviceMac":"02-00-00-00-00-04"}]}}"#),
        (omada + "clients" + list, """
        {"errorCode":0,"result":{"data":[
        {"mac":"02-00-00-00-00-02","ip":"192.0.2.42","switchMac":"02-00-00-00-00-01","active":true,"wireless":false,"connectDevType":"switch","port":4,"vid":12},
        {"mac":"02-00-00-00-00-03","switchMac":"02-00-00-00-00-01","active":true,"wireless":true,"connectDevType":"ap","port":5}
        ]}}
        """)
    ]).read()
    precondition(tp.devices.count == 5 && tp.links.count == 3 && tp.links[2].vlan == "12")
    precondition(tp.links[0].speed == "1 Gb/s" && tp.links[0].portA == "8" && tp.links[1].evidence == "logical")
    let confirmed = try tp.map(on: local, confirmClient: true)
    precondition(confirmed.attachment == "Edge · 4" && confirmed.links[2].port("mac") == local.id)
    let unconfirmed = try tp.map(on: local, confirmClient: false)
    precondition(unconfirmed.attachment == nil)
    let studio = tp.destination(in: confirmed, kind: .omada, requested: nil)
    precondition(studio.id == confirmed.entry && studio.logical == false)
    let logical = tp.destination(in: confirmed, kind: .omada, requested: .init(id: tp.devices[2].id))
    precondition(logical.logical == true && logical.id == tp.devices[2].id)
    let client = tp.destination(in: confirmed, kind: .omada, requested: .init(id: tp.devices[3].id))
    precondition(client.id == "mac" && client.logical == false)
    let serialized = String(decoding: try JSONEncoder().encode(confirmed), as: UTF8.self)
    precondition(!serialized.contains("02-00-00-") && !serialized.contains(ProviderFixture.key))
    var duplicate = tp
    duplicate.devices.append(.init(id: "other", name: "Shared IP", role: "client", ip: "192.0.2.42"))
    precondition(duplicate.candidate(on: local) == nil)
    var wifi = local
    wifi.kind = "Wi-Fi"
    precondition(tp.candidate(on: wifi) == nil)
    let aruba = try await ProviderFixture(.aruba, detail: "S1", steps: [
        ("/monitoring/v1/switches?calculate_total=true&fields=status,model,ip_address,firmware_version,uplink_ports&limit=100&offset=0",
         #"{"switches":[{"serial":"S1","name":"Atlas","status":"Up","model":"Test","firmware_version":"3.0","uplink_ports":[{"port":"24"}]}],"total":1}"#),
        ("/monitoring/v1/switches/S1/ports", #"{"ports":[{"port_number":"2","status":"Up","speed":"1000","has_poe":true,"poe_state":"Up","tx_usage":6,"rx_usage":4}]}"#),
        ("/monitoring/v1/clients/wired?calculate_total=true&fields=name,ip_address,associated_device,vlan&limit=100&offset=0",
         #"{"clients":[{"macaddr":"02:00:00:00:00:03","name":"Desk","associated_device":"S1","interface_port":"2","vlan":3}]}"#)
    ]).read()
    precondition(aruba.links.count == 1 && aruba.links[0].poe == "Up" && aruba.links[0].vlan == "3")
    precondition(aruba.ports.count == 2 && aruba.ports.last?.uplink == true && aruba.links[0].utilization == "Tx 6 / Rx 4")
}

private func checkProviderMeraki() async throws {
    let inventory = try await ProviderFixture(.meraki, scope: "N_1", detail: "EDGE", steps: [
        ("/api/v1/networks/N_1/devices", """
        [{"serial":"EDGE","name":"Edge","model":"MS","mac":"02:00:00:00:01:01","lanIp":"192.0.2.2","firmware":"1.2"},
         {"serial":"CORE","name":"Core","model":"MS","mac":"02:00:00:00:01:02"}]
        """),
        ("/api/v1/networks/N_1/clients?perPage=512&timespan=300", """
        [{"id":"1","description":"Studio","recentDeviceSerial":"EDGE","recentDeviceConnection":"Wired","switchport":"2","vlan":"14","status":"Online","ip":"192.0.2.42"},
         {"id":"2","recentDeviceSerial":"EDGE","recentDeviceConnection":"Wireless","switchport":"9","status":"Online"},
         {"id":"3","recentDeviceSerial":"EDGE","recentDeviceConnection":"Wired","switchport":"2","status":"Offline"}]
        """),
        ("/api/v1/devices/EDGE/switch/ports", #"[{"portId":"2","poeEnabled":true,"vlan":14},{"portId":"48","vlan":88}]"#),
        ("/api/v1/devices/EDGE/switch/ports/statuses?timespan=3600", """
        [{"portId":"2","speed":"1 Gbps","status":"Connected","poe":{"isAllocated":true},"powerUsageInWh":6,"trafficInKbps":{"total":123}},
         {"portId":"48","status":"Connected","isUplink":true,"lldp":{"chassisId":"02:00:00:00:01:02","portId":"1"}}]
        """)
    ]).read()
    precondition(inventory.devices.count == 5 && inventory.links.count == 2)
    precondition(inventory.links[0].evidence == "lldp" && inventory.links[0].portA == "48")
    precondition(inventory.links[1].poe == "Drawing · 6 Wh" && inventory.links[1].utilization == "123 kb/s avg · 1 h")
    let local = SampleNetwork.link(false)
    let map = try inventory.map(on: local, confirmClient: true)
    precondition(map.attachment == "Edge · 2")
    precondition(map.ports?.map(\.name) == ["2", "48"] && map.ports?.last?.uplink == true)
    precondition(map.provider == "Cisco Meraki" && map.complete == false)
    var conflict = inventory
    conflict.links.append(.init(a: inventory.devices[3].id, portA: "Client", b: inventory.devices[0].id, portB: "2", evidence: "controller"))
    precondition(conflict.candidate(on: local) == nil)
    conflict = inventory
    conflict.links[1].trunk = true
    precondition(conflict.candidate(on: local) == nil)
    conflict.links[1].trunk = false
    conflict.links[1].aggregate = true
    precondition(conflict.candidate(on: local) == nil)
    precondition(map.path(to: inventory.devices[1].id).count == 3)
    var shared = inventory
    shared.links.append(.init(a: inventory.devices[0].id, portA: "2", b: inventory.devices[3].id, portB: "Client", evidence: "controller"))
    precondition(shared.candidate(on: local) == nil)
    var uplink = inventory
    uplink.ports[0].uplink = true
    precondition(uplink.candidate(on: local) == nil)
}

private func checkProviderSystems() async throws {
    let router = try await ProviderFixture(.mikrotik, scope: "reader", steps: [
        ("/rest/system/resource?.proplist=board-name,version", #"{"board-name":"Board","version":"7.0"}"#),
        ("/rest/interface/ethernet?.proplist=name,disabled,running,poe-out",
         #"[{"name":"ether1","running":"true","poe-out":"auto-on"},{"name":"ether2","running":"false"}]"#),
        ("/rest/interface/bridge/port?.proplist=interface,pvid,disabled", #"[{"interface":"ether1","pvid":"30"}]"#),
        ("/rest/ip/neighbor/lldp?.proplist=interface,address,lldp-chassis-id,lldp-system-name,lldp-port-id", """
        [{"interface":"bridge,ether1","lldp-chassis-id":"a","lldp-system-name":"Switch","lldp-port-id":"17"},
         {"interface":"ether1,ether2","lldp-chassis-id":"b","lldp-port-id":"4"}]
        """)
    ]).read()
    precondition(router.links.count == 1 && router.links[0].portA == "ether1" && router.links[0].portB == "17")
    precondition(router.links[0].evidence == "lldp" && router.links[0].poe == "auto-on" && router.links[0].vlan == "30")
    let cluster = try await ProviderFixture(.proxmox, scope: "audit@pve!inventory", steps: [
        ("/api2/json/cluster/resources", """
        {"data":[{"id":"qemu/101","type":"qemu","name":"Guest","node":"pve-a","status":"running"},
        {"id":"node/pve-a","type":"node","node":"pve-a","status":"online"},
        {"id":"lxc/202","type":"lxc","node":"pve-b","status":"stopped"},
        {"id":"storage/unused","type":"storage","node":"pve-a"}]}
        """)
    ]).read()
    precondition(cluster.devices.count == 3 && cluster.links.count == 1 && !cluster.links[0].reported)
    precondition(cluster.links[0].evidence == "logical" && cluster.devices[1].availability == "running")
    let tailnet = try await ProviderFixture(.tailscale, steps: [
        ("/api/v2/tailnet/-/devices", """
        {"devices":[{"nodeId":"test-node","hostname":"Studio\\nMac","addresses":["100.64.0.1"],"os":"macOS",
        "clientVersion":"1.2","updateAvailable":true,"lastSeen":"2026-01-01T00:00:00Z","user":"omit@example.invalid"}]}
        """)
    ]).read()
    precondition(tailnet.devices.count == 1 && tailnet.devices[0].name == "Studio Mac" && tailnet.links.isEmpty)
    precondition(tailnet.devices[0].firmware == "1.2" && tailnet.devices[0].advisory != nil)
    precondition(tailnet.lastSeen[tailnet.devices[0].id] == "2026-01-01T00:00:00Z")
    precondition(tailnet.devices[0].availability == nil)
    let map = try tailnet.map(on: SampleNetwork.link(false), confirmClient: false)
    let serialized = String(decoding: try JSONEncoder().encode(map), as: UTF8.self)
    precondition(!serialized.contains("omit@example.invalid") && !serialized.contains("test-node"))
    let tail = tailnet.destination(in: map, kind: .tailscale, requested: nil)
    precondition(tail.logical == true && tail.id == tailnet.devices[0].id)
}

private func checkKubernetes() async throws {
    let nodePath = "/api/v1/nodes?includeObject=Metadata&limit=100"
    let next = "/api/v1/nodes?continue=T_2-z&includeObject=Metadata&limit=100"
    let podsPath = "/api/v1/namespaces/lab/pods?includeObject=Metadata&limit=100"
    let first = """
    {"kind":"Table","apiVersion":"meta.k8s.io/v1","metadata":{"resourceVersion":"7","continue":"T_2-z","remainingItemCount":1},
     "columnDefinitions":[{"name":"Name"},{"name":"Status"}],"rows":[
      {"cells":["pi-1","Ready,SchedulingDisabled"],"object":{"kind":"PartialObjectMetadata","metadata":{"name":"pi-1","uid":"n1"}}}]}
    """
    let second = """
    {"kind":"Table","apiVersion":"meta.k8s.io/v1","metadata":{"resourceVersion":"7"},
     "columnDefinitions":[{"name":"Status"},{"name":"Name"}],"rows":[
      {"cells":["NotReady","pi-2"],"object":{"kind":"PartialObjectMetadata","metadata":{"name":"pi-2","uid":"n2"}}}]}
    """
    let pods = """
    {"kind":"Table","apiVersion":"meta.k8s.io/v1","metadata":{"resourceVersion":"9"},
     "columnDefinitions":[{"name":"Name"},{"name":"Ready"},{"name":"Status"},{"name":"Node"}],"rows":[
      {"cells":["printer","1/1","Running","pi-1"],"object":{"kind":"PartialObjectMetadata","metadata":{
        "name":"printer","uid":"p1","namespace":"lab","annotations":{"hidden":"discard-this"}}}},
      {"cells":["worker","0/1","Pending","<none>"],"object":{"kind":"PartialObjectMetadata","metadata":{
        "name":"worker","uid":"p2","namespace":"lab"}}}]}
    """
    let fixture = try ProviderFixture(.kubernetes, scope: "lab", steps: [(nodePath, first), (next, second), (podsPath, pods)])
    let inventory = try await fixture.read()
    precondition(inventory.devices.map(\.availability) == ["Ready", "Not ready", "Running", "Pending"])
    precondition(inventory.links.count == 1 && inventory.links[0].evidence == "logical")
    precondition(inventory.links[0].a == inventory.devices[0].id && inventory.links[0].b == inventory.devices[2].id)
    let map = try inventory.map(on: SampleNetwork.link(false), confirmClient: false)
    let serialized = String(decoding: try JSONEncoder().encode(map), as: UTF8.self)
    precondition(!serialized.contains("discard-this") && !serialized.contains("T_2-z") && map.attachment == nil)
    for name in ["", "Lab", "-lab", "lab.test", "lab-", "lab/path", String(repeating: "a", count: 64)] {
        precondition((try? ProviderFixture(.kubernetes, scope: name, steps: [])) == nil)
    }
    for invalid in [first.replacingOccurrences(of: "T_2-z", with: "https://other.example"),
                    first.replacingOccurrences(of: "T_2-z", with: ""), "{}", #"{"kind":"NodeList","items":[]}"#] {
        do {
            _ = try await ProviderFixture(.kubernetes, scope: "lab", steps: [(nodePath, invalid)]).read()
            preconditionFailure("Incomplete or malformed node table")
        } catch ProviderIssue.format {}
    }
    for invalid in [pods.replacingOccurrences(of: "lab", with: "other"),
                    pods.replacingOccurrences(of: "PartialObjectMetadata", with: "Pod"),
                    pods.replacingOccurrences(of: "p1", with: "p2")] {
        do {
            _ = try await ProviderFixture(.kubernetes, scope: "lab", steps: [(nodePath, second), (podsPath, invalid)]).read()
            preconditionFailure("Wrong namespace, duplicate UID or unsafe payload")
        } catch ProviderIssue.format {}
    }
    do {
        _ = try await ProviderReader(fixture.credential) { request in
            (HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!, Data())
        }.read()
        preconditionFailure("Namespace access refused")
    } catch ProviderIssue.http(403) {}

    let task = Task {
        try await ProviderReader(fixture.credential) { request in
            withUnsafeCurrentTask { $0?.cancel() }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                           headerFields: ["Content-Type": "application/json"])!
            return (response, Data(first.utf8))
        }.read()
    }
    do { _ = try await task.value; preconditionFailure("Canceled read must not fetch the next page") }
    catch is CancellationError {}
}

private func checkHomeAssistant() async throws {
    let fixture = try ProviderFixture(.homeAssistant, steps: [])
    let url = try HomeAssistantInventory.endpoint(fixture.profile)
    precondition(url.absoluteString == "wss://controller.example:9443/api/websocket")
    precondition((try? fixture.credential.request(["api", "states"])) == nil)
    for other in ["https://other.example:9443/api/websocket", "ws://controller.example:9443/api/websocket",
                  "wss://controller.example:9443/other", "wss://controller.example/api/websocket"] {
        precondition(!HomeAssistantInventory.matches(URL(string: other), expected: url))
    }
    let areas = #"[{"area_id":"a1","name":"Desk"}]"#
    let devices = """
    [{"id":"d1","name":"Bridge"},{"id":"d2","name":"Lamp","area_id":"a1","via_device_id":"d1","sw_version":"v2"}]
    """
    let entities = """
    [{"id":"e1","entity_id":"light.desk","device_id":"d2","name":"Desk light"},
     {"id":"e2","entity_id":"camera.desk","device_id":"d2","name":"omit-camera"},
     {"id":"e3","entity_id":"person.sample","name":"omit-person"}]
    """
    let hello = #"{"type":"auth_required"}"#
    let auth = #"{"type":"auth_ok"}"#
    func registry(_ id: Int, _ values: String) -> String {
        "{\"id\":\(id),\"type\":\"result\",\"success\":true,\"result\":\(values)}"
    }
    let success = [hello, auth, registry(1, areas), registry(2, devices),
                   registry(3, entities.replacingOccurrences(of: "\"e1\"", with: "\"e1\",\"unique_id\":\"omit-identifier\""))]
    func exercise(_ messages: [String]) async throws -> ProviderInventory {
        var step = 0
        let result = try await HomeAssistantInventory.read(fixture.credential) { request in
            precondition(step < messages.count)
            if let request {
                let command = try JSONSerialization.jsonObject(with: Data(request.utf8)) as! ProviderRow
                if step == 1 {
                    precondition(command.exact("type") == "auth" && command.exact("access_token") == ProviderFixture.key)
                } else {
                    let type = ["config/area_registry/list", "config/device_registry/list", "config/entity_registry/list"][step - 2]
                    precondition(Set(command.keys) == ["id", "type"] && command.exact("type") == type)
                    precondition(command.exact("id") == String(step - 1) && !request.contains(ProviderFixture.key))
                }
            } else { precondition(step == 0) }
            defer { step += 1 }
            return Data(messages[step].utf8)
        }
        precondition(step == 5)
        return result
    }
    let live = try await exercise(success)
    precondition(live.devices.map(\.role) == ["bridge", "device", "entity"])
    precondition(live.devices[2].area == "Desk" && live.devices[1].firmware == "v2")
    precondition(live.links.count == 2 && live.links.allSatisfy { $0.evidence == "logical" })
    let map = try live.map(on: SampleNetwork.link(false), confirmClient: false)
    let serialized = String(decoding: try JSONEncoder().encode(map), as: UTF8.self)
    precondition(!serialized.contains("omit-") && !serialized.contains(ProviderFixture.key) && !serialized.contains("light.desk"))
    do { _ = try await exercise([hello, #"{"type":"auth_invalid"}"#]); preconditionFailure() }
    catch ProviderIssue.http(401) {}
    do {
        _ = try await exercise([hello, auth, #"{"id":1,"type":"result","success":false,"error":{"code":"unauthorized"}}"#])
        preconditionFailure()
    } catch ProviderIssue.http(403) {}
    for responses in [["{}"], [hello, auth, registry(2, areas)], [hello, auth, registry(1, "{}")],
                      [hello, auth, registry(1, areas), registry(2, devices), registry(3, "[{}]")]] {
        do { _ = try await exercise(responses); preconditionFailure("Malformed registry") }
        catch ProviderIssue.format {}
    }
    let file = """
    {"version":1,"source":"demo-house","observed":"2026-01-15T12:00:00Z",
     "areas":\(areas),"devices":\(devices),"entities":\(entities)}
    """
    let local = try HomeAssistantInventory.parse(Data(file.utf8))
    precondition(local.scope != live.scope && local.observed == ISO8601DateFormatter().date(from: "2026-01-15T12:00:00Z"))
    precondition(local.devices.map(\.name) == live.devices.map(\.name))
    let copy = try HomeAssistantInventory.parse(Data(file.utf8))
    precondition(local.devices == copy.devices && local.scope == copy.scope)
    for invalid in [file.replacingOccurrences(of: "\"e1\"", with: "\"e1\",\"state\":\"on\""),
                    file.replacingOccurrences(of: "\"d2\"", with: "\"d1\""),
                    file.replacingOccurrences(of: "2026", with: "3000"),
                    file.replacingOccurrences(of: "Desk light", with: "Desk\\nlight"), "{}"] {
        precondition((try? HomeAssistantInventory.parse(Data(invalid.utf8))) == nil)
    }
    precondition((try? HomeAssistantInventory.parse(Data(repeating: 0, count: 1_048_577))) == nil)
}

private func checkProviderFailures() async throws {
    let base = "/api/v2/tailnet/-/devices"
    for payload in ["{}", "<html>", #"{"devices":[{}]}"#, #"{"devices":[{"id":"a"},{"id":"a"}]}"#] {
        do {
            _ = try await ProviderFixture(.tailscale, steps: [(base, payload)]).read()
            preconditionFailure("Expected invalid inventory")
        } catch ProviderIssue.format {}
    }
    let page = "/proxy/network/integration/v1/sites/s/devices?limit=100&offset=0"
    for last in [#"{"data":[]}"#, #"{"data":[],"totalCount":1}"#, #"{"data":[],"totalCount":"bad"}"#] {
        do {
            _ = try await ProviderFixture(.unifi, scope: "s", steps: [
                (page, #"{"data":[{"id":"first"}],"totalCount":2}"#),
                (page.replacingOccurrences(of: "offset=0", with: "offset=1"), last)
            ]).read()
            preconditionFailure("Partial inventory must not replace an earlier observation")
        } catch ProviderIssue.format {}
    }
    do {
        _ = try await ProviderFixture(.unifi, scope: "s", steps: [(page, #"{"data":[],"totalCount":512}"#)]).read()
        preconditionFailure("Expected page limit")
    } catch ProviderIssue.limit {}
    do {
        _ = try await ProviderFixture(.unifi, scope: "s", steps: [
            (page, #"{"data":[{"id":"../../unsafe"}]}"#),
            (page.replacingOccurrences(of: "/devices", with: "/clients"), #"{"data":[]}"#)
        ]).read()
        preconditionFailure("Expected unsafe path rejection")
    } catch ProviderIssue.format {}
    do {
        _ = try await ProviderFixture(.omada, scope: "a", detail: "b", steps: [
            ("/openapi/v1/a/sites/b/devices?page=1&pageSize=100", #"{"errorCode":-1,"msg":"omit these details"}"#)
        ]).read()
        preconditionFailure("Expected API error")
    } catch ProviderIssue.format {}
    precondition(!ProviderInventory.sample(SampleNetwork.map(false)).ports.isEmpty)
}

private final class ProviderTestRun {
    let done = DispatchSemaphore(value: 0)
    var failure: Error?
}

func testProviders() throws {
    let state = ProviderPreviewStore()
    let sample = SampleNetwork.map(false)
    state.snapshot = .init(kind: .omada, anchor: "en8", status: "Active", inventory: .sample(sample))
    state.position.tab = 1
    state.position.search = "switch"
    state.position.page = 2
    state.clear()
    precondition(state.snapshot == nil && state.position.tab == 0 && state.position.page == 0 && state.position.search.isEmpty)
    let run = ProviderTestRun()
    Task.detached {
        defer { run.done.signal() }
        do {
            try await checkProviderScoping()
            try await checkProviderAccess()
            try await checkProviderControllers()
            try await checkProviderMeraki()
            try await checkProviderSystems()
            try await checkKubernetes()
            try await checkHomeAssistant()
            try await checkProviderFailures()
        } catch { run.failure = error }
    }
    precondition(run.done.wait(timeout: .now() + 30) == .success)
    if let error = run.failure { throw error }
    print("PASS nine offline provider fixtures, read-only destinations, pagination, evidence and explicit Mac matching")
}
