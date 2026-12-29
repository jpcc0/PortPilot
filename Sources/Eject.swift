import DiskArbitration
import Foundation
import IOKit

/// A confirmed request carries a frozen Device. No disk can be targeted by a
/// product label, mount path, BSD name, persisted identifier or demo record.
enum Eject {
    enum Failure: LocalizedError {
        case changed, busy, restricted, failed, unmounted

        var errorDescription: String? {
            switch self {
            case .changed: return "The connection changed or the disk is ambiguous. Refresh and check the volume in Finder."
            case .busy: return "The disk is busy. Close open files and wait for transfers to finish before trying again."
            case .restricted: return "macOS denied the request. Check the volume in Finder."
            case .failed: return "macOS could not unmount the volume. Check Finder before disconnecting."
            case .unmounted: return "The volume unmounted, but ejection was not confirmed. Check the disk in Finder before unplugging."
            }
        }
    }

    static func reason(_ status: DAReturn) -> Failure {
        // Disk Arbitration can also return an errno encoded by unix_err().
        switch status {
        case DAReturn(kDAReturnBusy), DAReturn(kDAReturnExclusiveAccess), (3 << 14) | EBUSY: return .busy
        case DAReturn(kDAReturnNotPermitted), DAReturn(kDAReturnNotPrivileged): return .restricted
        default: return .failed
        }
    }

    static func eligible(_ device: Device) -> Bool {
        guard !device.internalDevice, device.source == "IOKit + Disk Arbitration",
              UInt64(device.token) != nil, device.kinds.contains(.storage),
              !device.kinds.contains(.hub), device.volumes.count == 1,
              let volume = device.volumes.first, volume.mounted, volume.removable,
              !volume.name.isEmpty, clean(volume.name) == volume.name, let id = volume.mediaToken, id != 0 else { return false }
        return true
    }

    // Work and disk callbacks share a serial queue. Keep a second click from
    // starting another operation while Disk Arbitration considers the first.
    private static let queue = DispatchQueue(label: "PortPilot.eject", qos: .userInitiated)
    private static var pending = false

    static func perform(device: Device, completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async {
            guard !pending else {
                DispatchQueue.main.async { completion(.failure(Failure.busy)) }
                return
            }
            guard eligible(device) else {
                DispatchQueue.main.async { completion(.failure(Failure.changed)) }
                return
            }
            guard let session = DASessionCreate(nil) else {
                DispatchQueue.main.async { completion(.failure(Failure.restricted)) }
                return
            }
            pending = true
            DASessionSetDispatchQueue(session, queue)
            let driver = DiskDriver(session: session)
            run(device, driver: driver) { result in
                DASessionSetDispatchQueue(session, nil)
                pending = false
                DispatchQueue.main.async { completion(result) }
            }
        }
    }

    static func run(_ device: Device, driver: EjectDriver, completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            guard eligible(device), let target = device.volumes.first, let id = target.mediaToken else {
                throw Failure.changed
            }
            let fresh = try driver.snapshot()
            let matches = fresh.filter { $0.token == device.token }
            guard matches.count == 1, let current = matches.first, eligible(current),
                  current.fingerprint == device.fingerprint, current.path == device.path,
                  current.parent == device.parent, current.revision == device.revision,
                  let volume = current.volumes.first, volume.mediaToken == id,
                  volume.name == target.name, volume.filesystem == target.filesystem,
                  volume.capacity == target.capacity,
                  fresh.flatMap(\.volumes).filter({ $0.mediaToken == id }).count == 1,
                  fresh.flatMap(\.volumes).filter({ $0.mounted && $0.name.lowercased() == target.name.lowercased() }).count == 1
            else { throw Failure.changed }

            try driver.unmount(id, options: DADiskUnmountOptions(kDADiskUnmountOptionDefault)) { error in
                if let error = error { completion(.failure(error)); return }
                driver.ejectIfUnchanged(options: DADiskEjectOptions(kDADiskEjectOptionDefault)) { error in
                    if error == nil { completion(.success(())) }
                    else { completion(.failure(Failure.unmounted)) }
                }
            }
        } catch { completion(.failure(error)) }
    }
}

protocol EjectDriver {
    func snapshot() throws -> [Device]
    func unmount(_ id: UInt64, options: DADiskUnmountOptions, done: @escaping (Eject.Failure?) -> Void) throws
    func ejectIfUnchanged(options: DADiskEjectOptions, done: @escaping (Eject.Failure?) -> Void)
}

/// A short-lived binding to specific registry objects, never a device path.
struct DiskBinding {
    let volume: DADisk
    let whole: DADisk
    let volumeID: UInt64
    let wholeID: UInt64

    private static func id(_ disk: DADisk) -> UInt64? {
        let service = DADiskCopyIOMedia(disk)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var identifier: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(service, &identifier) == KERN_SUCCESS else { return nil }
        return identifier
    }

    private static func singleLeaf(_ root: DADisk, leafID: UInt64) -> Bool {
        let service = DADiskCopyIOMedia(root)
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(service, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively),
                                            &iterator) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(iterator) }
        while true {
            let child = IOIteratorNext(iterator)
            guard child != 0 else { return IOIteratorIsValid(iterator) != 0 }
            defer { IOObjectRelease(child) }
            if IOObjectConformsTo(child, "IOMedia") != 0 {
                var identifier: UInt64 = 0
                guard IORegistryEntryGetRegistryEntryID(child, &identifier) == KERN_SUCCESS,
                      identifier == leafID else { return false }
            }
        }
    }

    init?(_ disk: DADisk, mounted: Bool) {
        guard let whole = DADiskCopyWholeDisk(disk),
              let leaf = DADiskCopyDescription(disk) as? [String: Any],
              let root = DADiskCopyDescription(whole) as? [String: Any],
              leaf[kDADiskDescriptionMediaLeafKey as String] as? Bool == true,
              leaf[kDADiskDescriptionMediaRemovableKey as String] as? Bool == true,
              root[kDADiskDescriptionMediaWholeKey as String] as? Bool == true,
              root[kDADiskDescriptionDeviceInternalKey as String] as? Bool == false,
              root[kDADiskDescriptionMediaRemovableKey as String] as? Bool == true,
              root[kDADiskDescriptionMediaEjectableKey as String] as? Bool == true,
              let volumeID = Self.id(disk), let wholeID = Self.id(whole),
              Self.singleLeaf(whole, leafID: volumeID) else { return nil }
        let path = leaf[kDADiskDescriptionVolumePathKey as String]
        if mounted {
            guard let url = path as? URL, url.isFileURL, url.deletingLastPathComponent().path == "/Volumes",
                  let name = leaf[kDADiskDescriptionVolumeNameKey as String] as? String,
                  !name.isEmpty, clean(name) == name else { return nil }
        } else if path != nil || root[kDADiskDescriptionVolumePathKey as String] != nil { return nil }
        self.volume = disk
        self.whole = whole
        self.volumeID = volumeID
        self.wholeID = wholeID
    }
}

private final class DiskDriver: EjectDriver {
    let session: DASession
    private var target: DiskBinding?

    init(session: DASession) { self.session = session }
    func snapshot() throws -> [Device] { try Registry.snapshot(session) }

    func unmount(_ id: UInt64, options: DADiskUnmountOptions, done: @escaping (Eject.Failure?) -> Void) throws {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(id))
        guard service != 0 else { throw Eject.Failure.changed }
        defer { IOObjectRelease(service) }
        guard IOObjectConformsTo(service, "IOMedia") != 0,
              let disk = DADiskCreateFromIOMedia(nil, session, service),
              let binding = DiskBinding(disk, mounted: true), binding.volumeID == id else {
            throw Eject.Failure.changed
        }
        target = binding
        DADiskUnmount(disk, options, DiskReply.finish, DiskReply.retain(done))
    }

    func ejectIfUnchanged(options: DADiskEjectOptions, done: @escaping (Eject.Failure?) -> Void) {
        guard let target = target, let fresh = DiskBinding(target.volume, mounted: false),
              fresh.volumeID == target.volumeID, fresh.wholeID == target.wholeID else {
            done(.changed)
            return
        }
        DADiskEject(fresh.whole, options, DiskReply.finish, DiskReply.retain(done))
    }
}

// Both DA operations deliver exactly one callback. The retained context owns
// the pending completion until it is transferred back to Swift on that callback.
private final class DiskReply {
    let done: (Eject.Failure?) -> Void
    init(_ done: @escaping (Eject.Failure?) -> Void) { self.done = done }

    static func retain(_ done: @escaping (Eject.Failure?) -> Void) -> UnsafeMutableRawPointer {
        Unmanaged.passRetained(DiskReply(done)).toOpaque()
    }

    static let finish: DADiskUnmountCallback = { _, dissenter, pointer in
        guard let pointer = pointer else { return }
        let reply = Unmanaged<DiskReply>.fromOpaque(pointer).takeRetainedValue()
        guard let dissenter = dissenter else { reply.done(nil); return }
        reply.done(Eject.reason(DADissenterGetStatus(dissenter)))
    }
}
