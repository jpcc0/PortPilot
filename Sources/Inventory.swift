import DiskArbitration
import Foundation
import IOKit

enum InventoryError: LocalizedError {
    case registry(kern_return_t), disk, interrupted

    var errorDescription: String? {
        switch self {
        case .registry(let code):
            // kIOReturnNotPrivileged and kIOReturnNotPermitted from IOReturn.h.
            if [0xe00002c1, 0xe00002e2].contains(UInt32(bitPattern: code)) {
                return "Permission denied. Check your Mac’s accessory restrictions, then retry."
            }
            return "The device registry is unavailable. Check the connection and retry."
        case .disk: return "Disk Arbitration access is unavailable. Check app restrictions, then retry."
        case .interrupted: return "The registry changed during the scan. Refresh the connection list."
        }
    }
}

/// Main-thread entry point. All registrations, callbacks and reads use one serial queue.
final class Inventory {
    private var monitor: Monitor?
    private let makeSession: () -> DASession?

    init(makeSession: @escaping () -> DASession? = { DASessionCreate(nil) }) {
        self.makeSession = makeSession
    }

    func start(_ receive: @escaping (Result<[Device], Error>) -> Void) {
        #if TESTING
        LiveAccess.check()
        #endif
        stop()
        let worker = Monitor(makeSession: makeSession)
        monitor = worker
        worker.queue.async {
            worker.deliver = { [weak self, weak worker] result in
                DispatchQueue.main.async { [weak self, weak worker] in
                    guard let worker = worker, self?.monitor === worker else { return }
                    receive(result)
                }
            }
            worker.begin()
        }
    }

    func refresh() {
        guard let worker = monitor else { return }
        worker.queue.async { worker.refresh() }
    }

    func stop() {
        guard let worker = monitor else { return }
        monitor = nil
        worker.queue.async { worker.end() }
    }

    deinit { stop() }

    static var activeCount: Int { Monitor.activeCount }

    var observerCount: Int {
        guard let worker = monitor else { return 0 }
        return worker.queue.sync { worker.observerCount }
    }
}

private final class Monitor {
    let queue = DispatchQueue(label: "PortPilot.inventory", qos: .utility)
    var deliver: ((Result<[Device], Error>) -> Void)?
    private let makeSession: () -> DASession?
    private var session: DASession?
    private var port: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var pending: DispatchWorkItem?
    private var context: UnsafeMutableRawPointer?
    var observerCount: Int { iterators.count + (session == nil ? 0 : 3) }

    init(makeSession: @escaping () -> DASession?) {
        self.makeSession = makeSession
    }

    // C callbacks can already be queued when a session is destroyed. Unique, never
    // dereferenced tokens let a late callback safely miss its retired monitor.
    private static let lock = NSLock()
    private static var nextID: UInt = 0
    private static var workers: [UInt: Monitor] = [:]

    static var activeCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return workers.count
    }

    private static func register(_ monitor: Monitor) -> UnsafeMutableRawPointer {
        lock.lock()
        defer { lock.unlock() }
        nextID += 1
        workers[nextID] = monitor
        return UnsafeMutableRawPointer(bitPattern: nextID)!
    }

    private static func lookup(_ context: UnsafeMutableRawPointer?) -> Monitor? {
        lock.lock()
        defer { lock.unlock() }
        return workers[UInt(bitPattern: context)]
    }

    private static func drain(_ iterator: io_iterator_t) {
        while true {
            let item = IOIteratorNext(iterator)
            guard item != 0 else { return }
            IOObjectRelease(item)
        }
    }

    func begin() {
        do {
            guard let session = makeSession() else { throw InventoryError.disk }
            self.session = session
            let id = Monitor.register(self)
            context = id
            DARegisterDiskAppearedCallback(session, nil, { _, token in Monitor.lookup(token)?.schedule() }, id)
            DARegisterDiskDisappearedCallback(session, nil, { _, token in Monitor.lookup(token)?.schedule() }, id)
            DARegisterDiskDescriptionChangedCallback(session, nil, nil, { _, _, token in
                Monitor.lookup(token)?.schedule()
            }, id)
            DASessionSetDispatchQueue(session, queue)
            guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
                throw InventoryError.registry(KERN_FAILURE)
            }
            self.port = port
            IONotificationPortSetDispatchQueue(port, queue)
            for type in Registry.accessories + Registry.services {
                for event in [kIOFirstMatchNotification, kIOTerminatedNotification] {
                    var iterator: io_iterator_t = 0
                    let status = IOServiceAddMatchingNotification(port, event, IOServiceMatching(type), { token, iterator in
                        guard let worker = Monitor.lookup(token) else { return }
                        Monitor.drain(iterator)
                        worker.schedule()
                    }, id, &iterator)
                    guard status == KERN_SUCCESS else { throw InventoryError.registry(status) }
                    iterators.append(iterator)
                    Monitor.drain(iterator) // consume existing services to arm the notification
                }
            }
            schedule()
        } catch {
            end()
            deliver?(.failure(error))
        }
    }

    func refresh() {
        if port == nil { begin() } else { schedule() }
    }

    /// A single trailing scan collects asynchronously published functions of a composite device.
    private func schedule() {
        pending?.cancel()
        let job = DispatchWorkItem { [weak self] in
            guard let self = self, let session = self.session else { return }
            self.pending = nil
            self.deliver?(Result { try Registry.snapshot(session) })
        }
        pending = job
        queue.asyncAfter(deadline: .now() + .milliseconds(600), execute: job)
    }

    func end() {
        pending?.cancel()
        pending = nil
        Monitor.lock.lock()
        Monitor.workers.removeValue(forKey: UInt(bitPattern: context))
        Monitor.lock.unlock()
        context = nil
        if let session = session { DASessionSetDispatchQueue(session, nil) }
        session = nil
        if let port = port { IONotificationPortSetDispatchQueue(port, nil) }
        iterators.forEach { IOObjectRelease($0) }
        iterators.removeAll()
        if let port = port { IONotificationPortDestroy(port) }
        port = nil
    }
}
