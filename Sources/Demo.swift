import Foundation

enum DeskDemo {
    static let start = ISO8601DateFormatter().date(from: "2026-01-15T12:00:00Z")!
    static func clock(_ seconds: Int) -> Date { start.addingTimeInterval(TimeInterval(seconds)) }

    static func devices(_ second: Int) -> [Device] {
        let changed = second >= 30
        let port = changed ? "02" : "04"
        var result = [
            Device(token: "dock", controller: "USB controller 1", path: "01", name: "Desk dock",
                   vendor: "Harbor Devices", vid: 0x2C70, pid: 0x3011, revision: "2.10", digest: "hub",
                   kinds: changed ? [.hub, .hid] : [.hub], interfaces: changed ? ["09 · Hub", "03/01/01 · Boot keyboard"] : ["09 · Hub"],
                   keyboard: changed, link: "10 Gb/s", maximum: "10 Gb/s", requestMA: 150),
            Device(token: "ssd", parent: "dock", path: "01 / " + port, name: "Studio SSD",
                   vendor: "Northline", vid: 0x2244, pid: 0x7210, revision: "1.04", digest: "ssd", kinds: [.storage],
                   interfaces: ["08/06/62 · UAS"], link: changed ? "480 Mb/s" : "5 Gb/s", maximum: "5 Gb/s", requestMA: 450,
                   volumes: [Volume(name: "Studio", filesystem: "APFS", mounted: true, capacity: 1000000000000, free: 642000000000, removable: true)]),
            Device(token: "lan", parent: "dock", path: "01 / 03", name: "USB Ethernet",
                   vendor: "Harbor Devices", vid: 0x2C70, pid: 0x3013, revision: "1.00", digest: "lan", kinds: [.network],
                   interfaces: ["02/06 · CDC Ethernet"], link: "5 Gb/s", networks: ["en8"]),
            Device(token: "serial", parent: "dock", path: "01 / 05", name: "Serial adapter",
                   vendor: "Coastline", vid: 0x1044, pid: 0x2030, revision: "1.01", digest: "serial", kinds: [.serial],
                   interfaces: ["02/02 · CDC ACM"], link: "12 Mb/s", ports: ["/dev/cu.usbserial-DEMO"])
        ]
        if (42..<45).contains(second) { result.removeLast() }
        for i in result.indices {
            result[i].controller = "USB controller 1"
            result[i].source = "Simulation · USB descriptors"
        }
        return result
    }

    static func advance(_ journal: inout Journal, to second: Int) {
        if second == 10, let dock = journal.live.first(where: { $0.device.token == "dock" }) {
            journal.approve(dock.id, name: "Desk dock", at: clock(second))
            return
        }
        journal.observe(devices(second), at: clock(second)) { device, action in
            if device.token == "serial" {
                if second == 42 && action == .disconnected { return UUID(uuidString: "0dc0ffbb-4dcd-403a-b4f9-9528a0641861")! }
                if second == 45 && action == .connected { return UUID(uuidString: "7c29c847-e827-44e0-9616-70e6aa29017d")! }
            }
            return UUID()
        }
    }

    static func completed() -> Journal {
        var journal = Journal()
        for step in [0, 10, 30, 42, 45] { advance(&journal, to: step) }
        return journal
    }
}
