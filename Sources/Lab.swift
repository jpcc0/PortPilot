import Foundation

/// The legacy desk and Blackbox demo stays independent of the lab exercise.
enum SampleRoom { case desk, lab, office }

extension PortMap {
    mutating func prepareLab(speed: String) {
        nodes[0].name = "This Mac"
        nodes[1].name = "Lab switch"
        nodes[1].model = "Edge 16"
        links[0].speed = speed
        links[3].portA = "16"
        for i in links.indices where links[i].b == "ap" {
            links[i].a = "core"
            links[i].portA = "05"
        }
        links[2].speed = "1 Gb/s"
        links[2].vlan = "30"
        ports = (1...16).map { n in
            let name = String(format: "%02d", n)
            let edge = links.first { $0.a == "access" && $0.portA == name }
            return Port(device: "access", name: name, state: edge == nil ? "Down" : "Up",
                        speed: edge?.speed, vlan: edge?.vlan, uplink: n == 16)
        }
    }
}

extension Pilot {
    func seedCluster() {
        guard demo, let physical = network.current?.infrastructure, let mac = physical.node("mac") else { return }
        var nodes = [mac]
        for i in 1...4 {
            nodes.append(.init(id: "worker-\(i)", name: "Worker \(i)", role: "kubernetes node", availability: "Ready"))
        }
        nodes.append(.init(id: "web", name: "Web service", role: "workload", availability: "Running", services: ["Namespace demo"]))
        let placement = PortMap.Link(a: "worker-2", portA: "Node", b: "web", portB: "Pod", evidence: "logical")
        let report = PortMap(version: 1, observed: physical.observed, interface: physical.interface, nodes: nodes,
                             links: [placement], scope: "sample.k3s", complete: false, provider: "K3s · demo")
        book.context?.retain(report)
    }
    private func linkLabNodes() {
        guard demo, let context = book.context,
              let cluster = context.currentReadings.first(where: { $0.scope == "sample.k3s" }),
              let lab = context.currentReadings.first(where: { $0.scope == "sample.lab" }) else { return }
        for i in 1...4 {
            guard let node = cluster.map.node("worker-\(i)"), let pi = lab.map.node("pi\(i)") else { continue }
            book.context?.associations.append(.init(first: DirectoryIndex.deviceKey(cluster, node),
                                                    second: DirectoryIndex.deviceKey(lab, pi), date: network.clock))
        }
    }

    func tryLab(changed: Bool = true) {
        sample()
        guard demo else { return }
        advance()
        network.room = .office
        network.simulate(.normal)
        savePlace("Office", label: "Local readings", note: "")
        officeID = activePlace?.groupID
        // End the Office session before seeding lab services and reports.
        activate(nil)
        network.room = .lab
        network.simulate(.normal)
        seedCluster()
        savePlace("Home Lab", label: "Lab bench", note: "Four nodes on the access switch")
        labID = activePlace?.groupID
        linkLabNodes()
        if let key = book.context?.key {
            book.context?.requirements[key] = [Requirement.Kind.dock, .wired, .speed, .nodes].map { Requirement(kind: $0) }
        }
        network.simulate(changed ? .slowMove : .normal)
        go(.connection)
    }
}
