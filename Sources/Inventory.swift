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

/// Only registry or disk events extend the quiet period. Manual requests and
/// timer ticks share the pending scan without postponing it.
struct InventoryBatch {
    private let limit: DispatchTime
    private(set) var due: DispatchTime

    init(at now: DispatchTime) {
        limit = now + .seconds(2)
        due = now + .milliseconds(600)
    }

    mutating func noteEvent(at now: DispatchTime) {
        due = min(limit, now + .milliseconds(600))
    }
}

/// Main-thread entry point. All registrations, callbacks and reads use one serial queue.
final class Inventory {
    private var monitor: Monitor?
    private let makeSession: () -> DASession?
    private var receive: ((Result<[Device], Error>) -> Void)?
    private(set) var observed: Date?

    init(makeSession: @escaping () -> DASession? = { DASessionCreate(nil) }) {
        self.makeSession = makeSession
    }

    #if TESTING
    private var fixture: (() throws -> [Device])?
    convenience init(readFixture: @escaping () throws -> [Device]) {
        self.init(makeSession: { nil })
        fixture = readFixture
    }
    #endif

    func start(_ receive: @escaping (Result<[Device], Error>) -> Void) {
        stop()
        self.receive = receive
        resume()
    }

    func resume() {
        guard receive != nil else { return }
        if monitor != nil { refresh(); return }
        let worker = Monitor(makeSession: makeSession)
        #if TESTING
        if fixture == nil { LiveAccess.check() }
        worker.read = fixture
        #endif
        monitor = worker
        worker.deliver = { [weak self, weak worker] result, date in
            DispatchQueue.main.async { [weak self, weak worker] in
                guard let self, let worker, self.monitor === worker else { return }
                if case .success = result { self.observed = date }
                self.receive?(result)
            }
        }
        worker.queue.async { worker.begin() }
    }

    func refresh() {
        guard let worker = monitor else { return }
        let requested = DispatchTime.now()
        worker.queue.async { worker.refresh(requested) }
    }

    func pause() {
        guard let worker = monitor else { return }
        monitor = nil // Reject queued deliveries immediately, even during a read.
        worker.queue.async { worker.end() }
    }

    func stop() {
        pause()
        receive = nil
        observed = nil
    }

    deinit { stop() }

    static var activeCount: Int { Monitor.activeCount }

    var observerCount: Int {
        guard let worker = monitor else { return 0 }
        return worker.queue.sync { worker.observerCount }
    }
}

private final class Monitor {
    // Wake and restart also wait for teardown of the preceding generation.
    private static let serial = DispatchQueue(label: "PortPilot.inventory", qos: .utility)
    let queue = Monitor.serial
    var deliver: ((Result<[Device], Error>, Date) -> Void)?
    var read: (() throws -> [Device])?
    private var batch: InventoryBatch?
    private var completed: DispatchTime?
    private var retrying = false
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
        if read != nil { schedule(); return }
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
            read = { try Registry.snapshot(session) }
            schedule()
        } catch {
            end()
            completed = .now()
            deliver?(.failure(error), Date())
        }
    }

    func refresh(_ requested: DispatchTime) {
        // A scan already running when this request was queued has answered it.
        if let completed, requested <= completed { return }
        schedule(event: false)
    }

    private func schedule(event: Bool = true) {
        let now = DispatchTime.now()
        if batch != nil {
            if event { batch?.noteEvent(at: now) }
            return
        }
        let next = InventoryBatch(at: now)
        batch = next
        enqueue(at: next.due)
    }

    // Maintain only one queued task, even during a long stream of notifications.
    private func enqueue(at deadline: DispatchTime) {
        let job = DispatchWorkItem { [weak self] in self?.scan() }
        pending = job
        queue.asyncAfter(deadline: deadline, execute: job)
    }

    private func scan() {
        guard let due = batch?.due else { return }
        if DispatchTime.now() < due { enqueue(at: due); return }
        batch = nil
        pending = nil
        guard let read else { begin(); return } // Retry failed observer registration.
        let date = Date()
        let result = Result { try read() }
        completed = .now()
        // Hot-plug can invalidate the iterator mid-read. Allow one settled retry
        // before surfacing the gap. A failed read is never an empty inventory.
        if case .failure(InventoryError.interrupted) = result, !retrying {
            retrying = true
            schedule()
            return
        }
        retrying = false
        deliver?(result, date)
    }

    func end() {
        pending?.cancel()
        pending = nil
        batch = nil
        read = nil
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
