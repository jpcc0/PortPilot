import Foundation

private struct InventoryCheckFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private func verifyInventory(_ test: Bool, _ message: String) throws {
    if !test { throw InventoryCheckFailure(message: message) }
}

/// Synthetic metadata only. These checks also run on CI without a physical accessory.
func inventoryChecks() throws {
    // An empty service class is a normal observation. The same null iterator
    // accompanying an error must leave the previous inventory untouched.
    try Registry.consume(status: 0, iterator: 0) { _ in preconditionFailure("Unexpected service") }
    do {
        try Registry.consume(status: 5, iterator: 0) { _ in preconditionFailure("Unexpected service") }
        throw InventoryCheckFailure(message: "Registry failure treated as empty")
    } catch InventoryError.registry(5) {}
    try verifyInventory(try registryRows(Data(), status: 0).isEmpty, "No USB matches should be an empty scan")
    try verifyInventory((try? registryRows(Data(), status: 1)) == nil, "Failed ioreg treated as empty")
    try verifyInventory((try? registryRows(Data("invalid".utf8), status: 0)) == nil,
                        "Malformed registry plist treated as empty")

    var device = Device(token: "sample", path: "test", name: "Keyboard")
    Registry.addInterface(&device, number: 0, code: 3, subclass: 0, proto: 1)
    try verifyInventory(!device.keyboard && device.kinds == [.hid], "Generic HID mistaken for keyboard")
    Registry.addInterface(&device, number: 1, code: 3, subclass: 1, proto: 2)
    try verifyInventory(!device.keyboard, "Mouse mistaken for keyboard")
    Registry.addInterface(&device, number: 2, code: 3, subclass: 1, proto: 1)
    try verifyInventory(device.keyboard && device.interfaces.count == 3, "Boot keyboard missing")
    Registry.addInterface(&device, number: 3, code: 8, subclass: nil, proto: nil)
    Registry.addInterface(&device, number: 4, code: 14, subclass: nil, proto: nil)
    Registry.addInterface(&device, number: 5, code: 1, subclass: nil, proto: nil)
    Registry.addInterface(&device, number: 6, code: 2, subclass: 6, proto: nil)
    try verifyInventory(device.kinds == [.hid, .storage, .camera, .audio, .network], "Composite role mismatch")
    try verifyInventory(Registry.serialPath("/dev/cu.demo") == "/dev/cu.demo"
        && Registry.serialPath("/dev/tty.demo") == "/dev/tty.demo"
        && Registry.serialPath("/dev/cu.demo\nsecret") == nil
        && Registry.serialPath("/dev/cu.x/../other") == nil, "Invalid serial path validation")
    // Simulate a restricted process while exercising the actual asynchronous
    // failure and retry path. A denied scan must never be an empty device list.
    let restricted = Inventory(makeSession: { nil })
    defer { restricted.stop() }
    var denials = 0
    restricted.start { result in
        if case .failure(InventoryError.disk) = result { denials += 1 }
    }
    for expected in 1...2 {
        if expected == 2 { restricted.refresh() }
        let deadline = Date().addingTimeInterval(2)
        while denials < expected && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        try verifyInventory(denials == expected && restricted.observerCount == 0, "Denied disk access not handled")
    }
    let denied = InventoryError.registry(Int32(bitPattern: 0xe00002e2))
    try verifyInventory(denied.localizedDescription.contains("Permission denied"), "Permission guidance missing")
    try verifyInventory(Registry.speeds[3] == "480 Mb/s" && Registry.speeds[4] == "5 Gb/s"
        && Registry.speeds[9] == nil, "Unknown speed should be unavailable")
}

private func registryRows(_ data: Data, status: Int32) throws -> [[String: Any]] {
    guard status == 0 else { throw InventoryCheckFailure(message: "ioreg exited unsuccessfully") }
    // ioreg emits no plist at all for a successful -r search with no matches.
    if data.isEmpty { return [] }
    guard let rows = try PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]] else {
        throw InventoryCheckFailure(message: "Could not compare the registry plist")
    }
    return rows
}

private func compareIORegistry(_ devices: [Device]) throws {
    // One local cross-check, never part of monitoring. Keep the plist in memory and
    // emit neither identifying text nor raw descriptors, even on failure.
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
    proc.arguments = ["-a", "-r", "-c", "IOUSBHostDevice", "-d", "1"]
    let output = Pipe()
    proc.standardOutput = output
    try proc.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    let rows = try registryRows(data, status: proc.terminationStatus)
    let usb = devices.filter { $0.transport.hasPrefix("USB") }
    try verifyInventory(rows.count == usb.count, "USB inventory changed. Retry with stable connections.")
    for row in rows {
        guard let registryID = row["IORegistryEntryID"] as? NSNumber,
              let item = usb.first(where: { $0.token == registryID.stringValue }) else {
            throw InventoryCheckFailure(message: "Registry entry missing. Retry with stable connections.")
        }
        try verifyInventory(item.vid == row["idVendor"] as? Int && item.pid == row["idProduct"] as? Int,
                            "USB descriptor mismatch")
        if let location = row["locationID"] as? NSNumber {
            try verifyInventory(item.path == String(format: "0x%08X", location.uint32Value), "USB path mismatch")
        }
        if let name = row["USB Product Name"] as? String, !clean(name).isEmpty {
            try verifyInventory(item.name == clean(name), "Product name mismatch")
        }
        if let bps = row["UsbLinkSpeed"] as? Int {
            let rates = [1_500_000: "1.5 Mb/s", 12_000_000: "12 Mb/s", 480_000_000: "480 Mb/s",
                         5_000_000_000: "5 Gb/s", 10_000_000_000: "10 Gb/s", 20_000_000_000: "20 Gb/s"]
            if let link = rates[bps] { try verifyInventory(item.link == link, "Negotiated speed mismatch") }
        }
        if let parent = item.parent {
            try verifyInventory(devices.contains { $0.token == parent }, "Dangling parent")
        }
    }
}

/// Run on the main thread with a test binary, never an exported app session.
func liveCheck() throws {
    try inventoryChecks()
    let inventory = Inventory()
    defer { inventory.stop() }
    var scans = 0
    var lastScan: Result<[Device], Error>?
    func waitForScan() throws -> [Device] {
        let deadline = Date().addingTimeInterval(12)
        while Date() < deadline && lastScan == nil {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        guard let snapshot = lastScan else {
            throw InventoryCheckFailure(message: "Timed out waiting for a settled inventory")
        }
        lastScan = nil
        return try snapshot.get()
    }
    func start() {
        inventory.start { result in
            precondition(Thread.isMainThread)
            scans += 1
            lastScan = result
        }
    }
    start()
    let first = try waitForScan()
    let count = inventory.observerCount
    try verifyInventory(count == (Registry.accessories.count + Registry.services.count) * 2 + 3,
                        "Some registry or disk notifications did not register")
    try compareIORegistry(first)
    for _ in 0..<3 {
        for _ in 0..<20 { inventory.refresh() }
        _ = try waitForScan()
        try verifyInventory(inventory.observerCount == count, "Observer count changed on refresh")
    }
    try verifyInventory(scans == 4, "Expected a single scan per burst. Retry with stable connections.")
    for _ in 0..<3 { inventory.stop(); start() }
    _ = try waitForScan()
    try verifyInventory(Inventory.activeCount == 1 && inventory.observerCount == count && scans == 5, "Stale observer delivered after restart")
    inventory.stop()
    let deadline = Date().addingTimeInterval(2)
    while Date() < deadline && Inventory.activeCount != 0 {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    try verifyInventory(Inventory.activeCount == 0, "Observer teardown failed")
    print("Live read-only comparison passed: \(first.count) accessories, \(count) registrations, \(scans) settled scans.")
}
