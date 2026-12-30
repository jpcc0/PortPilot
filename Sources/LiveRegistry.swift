import Darwin
import DiskArbitration
import Foundation
import IOKit

/// Only named registry properties are read. No user client or device node is opened.
enum Registry {
    static let accessories = ["IOUSBHostDevice", "IOThunderboltSwitch"]
    static let services = ["IOUSBHostInterface", "IOHIDDevice", "IOSerialBSDClient",
                           "IONetworkInterface", "IOSkywalkNetworkBSDClient", "IOMedia"]

    static func snapshot(_ session: DASession) throws -> [Device] {
        var devices: [String: Device] = [:]
        for type in accessories {
            try each(type) { service in
                guard let key = token(service) else { return }
                if type == "IOUSBHostDevice" {
                    devices[key] = usb(service, key)
                } else if let router = thunderbolt(service, key) {
                    devices[key] = router
                }
            }
        }

        // Look up the closest accessory on the IOService plane. A keyboard under a hub
        // belongs to the child USB device, never to every hub on its upstream path.
        let roots = Set(devices.keys)
        for type in accessories {
            try each(type) { service in
                guard let key = token(service), roots.contains(key) else { return }
                devices[key]?.parent = ancestor(of: service, in: roots)
            }
        }

        let space = mountedSpace()
        var media = [String: Set<UInt64>]()
        var bindings = [UInt64: Set<UInt64>]()
        for type in services {
            try each(type) { service in
                guard let key = ancestor(of: service, in: roots), var item = devices[key] else { return }
                switch type {
                case "IOUSBHostInterface":
                    addInterface(&item, number: integer(service, "bInterfaceNumber"),
                                 code: integer(service, "bInterfaceClass"),
                                 subclass: integer(service, "bInterfaceSubClass"),
                                 proto: integer(service, "bInterfaceProtocol"))
                case "IOHIDDevice":
                    item.kinds.insert(.hid)
                    let pairs = property(service, "DeviceUsagePairs") as? [[String: Int]] ?? []
                    if (integer(service, "PrimaryUsagePage") == 1 && integer(service, "PrimaryUsage") == 6)
                        || pairs.contains(where: { $0["DeviceUsagePage"] == 1 && $0["DeviceUsage"] == 6 }) {
                        item.keyboard = true
                        item.interfaces.append("Keyboard · HID usage 01/06")
                    }
                case "IOSerialBSDClient":
                    item.kinds.insert(.serial)
                    for field in ["IOCalloutDevice", "IODialinDevice"] {
                        if let raw = property(service, field) as? String,
                           let path = serialPath(raw) {
                            item.ports.append(path)
                        }
                    }
                case "IOMedia":
                    item.kinds.insert(.storage)
                    // Include even hidden partitions and unreadable siblings when
                    // deciding whether a volume can be safely offered for eject.
                    let id = token(service).flatMap(UInt64.init) ?? 0
                    media[key, default: []].insert(id)
                    if let volume = describe(service, session: session, space: space, bindings: &bindings) {
                        item.volumes.append(volume)
                        item.source = "IOKit + Disk Arbitration"
                    }
                default:
                    if let name = string(service, "BSD Name") ?? string(service, "IOInterfaceName") {
                        item.kinds.insert(.network)
                        item.networks.append(name)
                    }
                }
                devices[key] = item
            }
        }

        let mountedNames = Dictionary(grouping: devices.values.flatMap(\.volumes).filter(\.mounted)) { $0.name.lowercased() }
        return devices.values.map { device in
            var item = device
            if item.kinds.isEmpty { item.kinds.insert(.other) }
            item.interfaces = Set(item.interfaces).sorted()
            item.networks = Set(item.networks).sorted()
            item.ports = Set(item.ports).sorted()
            item.volumes.sort { $0.name < $1.name }
            for i in item.volumes.indices {
                guard let id = item.volumes[i].mediaToken else { continue }
                if bindings[id] != media[item.token] || mountedNames[item.volumes[i].name.lowercased()]?.count != 1 {
                    item.volumes[i].mediaToken = nil
                }
            }
            var parent = item.parent
            while let id = parent, let upstream = devices[id] {
                if upstream.internalDevice { item.internalDevice = true }
                if upstream.transport == "Thunderbolt" { item.transport = "USB via Thunderbolt" }
                parent = upstream.parent
            }
            return item
        }.sorted { ($0.path, $0.token) < ($1.path, $1.token) }
    }

    private static func each(_ type: String, _ visit: (io_service_t) -> Void) throws {
        var iterator: io_iterator_t = 0
        let result = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(type), &iterator)
        try consume(status: result, iterator: iterator, visit)
    }

    static func consume(status: kern_return_t, iterator: io_iterator_t, _ visit: (io_service_t) -> Void) throws {
        guard status == KERN_SUCCESS else { throw InventoryError.registry(status) }
        // IOServiceGetMatchingServices returns success and a null iterator for
        // an empty class. No iterator exists to release or check for invalidation.
        guard iterator != 0 else { return }
        defer { IOObjectRelease(iterator) }
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            visit(service)
            IOObjectRelease(service)
        }
        guard IOIteratorIsValid(iterator) != 0 else { throw InventoryError.interrupted }
    }

    private static func token(_ entry: io_registry_entry_t) -> String? {
        var id: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS else { return nil }
        return String(id)
    }

    private static func ancestor(of service: io_service_t, in roots: Set<String>) -> String? {
        var cursor = service
        defer { if cursor != service { IOObjectRelease(cursor) } }
        for _ in 0..<64 {
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(cursor, kIOServicePlane, &parent) == KERN_SUCCESS else { break }
            if cursor != service { IOObjectRelease(cursor) }
            cursor = parent
            if let key = token(parent), roots.contains(key) { return key }
            // An accessory arrived during enumeration. Do not promote its interfaces
            // to its parent while waiting for the next settled snapshot.
            if IOObjectConformsTo(cursor, "IOUSBHostDevice") != 0 { break }
        }
        return nil
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, nil, 0)?.takeRetainedValue()
    }

    private static func integer(_ entry: io_registry_entry_t, _ key: String) -> Int? {
        (property(entry, key) as? NSNumber)?.intValue
    }

    private static func string(_ entry: io_registry_entry_t, _ key: String) -> String? {
        guard let value = property(entry, key) as? String else { return nil }
        let result = clean(value)
        return result.isEmpty ? nil : result
    }

    static func serialPath(_ value: String) -> String? {
        guard value.utf8.count < 256, value.hasPrefix("/dev/cu.") || value.hasPrefix("/dev/tty."),
              !value.dropFirst(5).contains("/"), clean(value, limit: 255) == value else { return nil }
        return value
    }

    // tIOUSBHostConnectionSpeed from IOUSBHostFamilyDefinitions.h, keyed by USBSpeed.
    // bcdUSB is a protocol version and cannot establish a maximum speed.
    static let speeds = [1: "12 Mb/s", 2: "1.5 Mb/s", 3: "480 Mb/s",
                         4: "5 Gb/s", 5: "10 Gb/s", 6: "20 Gb/s"]

    private static func usb(_ service: io_service_t, _ key: String) -> Device {
        let location = integer(service, "locationID").map { UInt32(truncatingIfNeeded: $0) }
        let controller = location.map { String(format: "USB %02X", $0 >> 24) } ?? "USB"
        let path = location.map { String(format: "0x%08X", $0) } ?? "Unavailable"
        let name = string(service, "USB Product Name") ?? string(service, "kUSBProductString")
        var item = Device(token: key, controller: controller, path: path, name: name ?? "USB device")
        item.vendor = string(service, "USB Vendor Name") ?? string(service, "kUSBVendorString") ?? ""
        item.vid = integer(service, "idVendor")
        item.pid = integer(service, "idProduct")
        item.revision = integer(service, "bcdDevice").map { String(format: "0x%04X", $0) }
        // Hash the original bytes later, before cleaning for display. Truncated or
        // normalized labels can accidentally merge two different serial strings.
        for field in ["USB Serial Number", "kUSBSerialNumberString"] {
            if let raw = property(service, field) as? String, raw.utf8.count <= 1024, !clean(raw).isEmpty {
                item.serial = raw
                break
            }
        }
        item.internalDevice = integer(service, "USBPortType") == 2
            || integer(service, "AAPL,device-internal") == 1 || integer(service, "built-in") == 1
        if let speed = integer(service, "USBSpeed"), let link = speeds[speed] {
            item.link = link
            if let units = integer(service, "bMaxPower"), (0...255).contains(units) {
                item.requestMA = units * (speed >= 4 ? 8 : 2)
            }
        }
        if let code = integer(service, "bDeviceClass"), let kind = interfaceKind(code, subclass: nil) {
            item.kinds.insert(kind)
        }
        return item
    }

    private static func thunderbolt(_ service: io_service_t, _ key: String) -> Device? {
        // Depth zero is the host router. Claim associations only via actual ancestry.
        guard let depth = integer(service, "Depth"), depth > 0 else { return nil }
        let route = integer(service, "Route String").map { String(format: "Route %llX", $0) }
        var item = Device(token: key, controller: "Thunderbolt", path: route ?? "Unavailable",
                          name: string(service, "Device Model Name") ?? "Thunderbolt router")
        item.transport = "Thunderbolt"
        item.vendor = string(service, "Device Vendor Name") ?? ""
        item.revision = integer(service, "Device Model Revision").map(String.init)
        item.kinds = [.hub]
        return item
    }

    private static func interfaceKind(_ code: Int, subclass: Int?) -> Kind? {
        switch code {
        case 1: return .audio
        case 2 where [6, 12, 13].contains(subclass): return .network
        case 3: return .hid
        case 8: return .storage
        case 9: return .hub
        case 14: return .camera
        default: return nil
        }
    }

    static func addInterface(_ item: inout Device, number: Int?, code: Int?, subclass: Int?, proto: Int?) {
        guard let code = code else { return }
        var label = interfaceKind(code, subclass: subclass)?.title ?? "Interface"
        if let kind = interfaceKind(code, subclass: subclass) { item.kinds.insert(kind) }
        if code == 3 && subclass == 1 && proto == 1 {
            item.keyboard = true
            label = "Boot keyboard"
        }
        let fields = [code, subclass, proto].map { $0.map { String(format: "%02X", $0) } ?? "–" }
        let index = number.map { "#\($0) " } ?? ""
        item.interfaces.append("\(index)\(label) · \(fields.joined(separator: "/"))")
    }

    private struct Space {
        var total: Int64?
        var free: Int64?
    }

    // Read the kernel's existing mount table without traversing or opening a volume.
    private static func mountedSpace() -> [String: Space] {
        var buffer: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&buffer, MNT_NOWAIT)
        guard count > 0, let buffer = buffer else { return [:] }
        defer { free(buffer) }
        var values: [String: Space] = [:]
        for index in 0..<Int(count) {
            var row = buffer[index]
            let source = withUnsafeBytes(of: &row.f_mntfromname) {
                String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
            }
            guard source.hasPrefix("/dev/disk") else { continue }
            func bytes(_ blocks: UInt64) -> Int64? {
                let count = blocks.multipliedReportingOverflow(by: UInt64(row.f_bsize))
                return count.overflow ? nil : Int64(exactly: count.partialValue)
            }
            values[String(source.dropFirst(5))] = Space(total: bytes(row.f_blocks), free: bytes(row.f_bavail))
        }
        return values
    }

    private static func describe(_ media: io_service_t, session: DASession, space: [String: Space],
                                 bindings: inout [UInt64: Set<UInt64>]) -> Volume? {
        guard let disk = DADiskCreateFromIOMedia(nil, session, media),
              let metadata = DADiskCopyDescription(disk) as? [String: Any] else { return nil }
        let name = metadata[kDADiskDescriptionVolumeNameKey as String] as? String
        let kind = metadata[kDADiskDescriptionVolumeKindKey as String] as? String
        let mounted = metadata[kDADiskDescriptionVolumePathKey as String] != nil
        let mountable = metadata[kDADiskDescriptionVolumeMountableKey as String] as? Bool == true
        let whole = metadata[kDADiskDescriptionMediaWholeKey as String] as? Bool == true
        let leaf = metadata[kDADiskDescriptionMediaLeafKey as String] as? Bool == true
        guard mounted || mountable || (whole && leaf) else { return nil }
        let stats = (metadata[kDADiskDescriptionMediaBSDNameKey as String] as? String).flatMap { space[$0] }
        let capacity = (metadata[kDADiskDescriptionMediaSizeKey as String] as? NSNumber)?.int64Value
        let removable = metadata[kDADiskDescriptionMediaRemovableKey as String] as? Bool == true
        var volume = Volume(name: clean(name ?? "Unnamed media"), filesystem: kind.map { clean($0) },
                            mounted: mounted, capacity: stats?.total ?? capacity,
                            free: mounted ? stats?.free : nil, removable: removable)
        if removable && mounted, let target = DiskBinding(disk, mounted: true) {
            bindings[target.volumeID] = [target.volumeID, target.wholeID]
            volume.mediaToken = target.volumeID
        }
        return volume
    }
}
