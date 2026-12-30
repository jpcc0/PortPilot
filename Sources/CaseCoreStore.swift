import Foundation

/// The live model owns one writer. Queue order also applies to explicit reads,
/// deletion, and the drain before switching data sets or terminating.
final class IncidentStore {
    let url: URL
    private var mirror: URL { url.appendingPathExtension("recovery") }
    private struct Document: Codable {
        var version: Int
        var book: Casebook
    }
    private struct Header: Decodable {
        private enum Keys: CodingKey { case version }
        let version: Int?
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: Keys.self)
            guard values.contains(.version) else { version = nil; return }
            guard let number = try? values.decode(Int.self, forKey: .version) else {
                throw StorageError.unsupportedVersion
            }
            version = number
        }
    }
    enum StorageError: Error { case unsupportedVersion, unexpectedFileType }

    private let queue = DispatchQueue(label: "PortPilot.casebook", qos: .utility)
    private var failure: Error?   // Used exclusively on queue.

    // Protect just the mailbox, never encoding or I/O. Casebook is a value type.
    // New readings can replace a queued save, never a write already in progress.
    private struct Request {
        let id = UUID()
        let value: Casebook
        let failed: () -> Void
    }
    private let lock = NSLock()
    private var pending: Request?
    private var latest: UUID?

    init(url: URL) { self.url = url }

    func enqueue(_ value: Casebook, onFailure: @escaping () -> Void = {}) {
        #if TESTING
        LiveAccess.check()
        #endif
        let request = Request(value: value, failed: onFailure)
        lock.lock()
        let schedule = pending == nil
        pending = request
        latest = request.id
        if schedule { queue.async { self.writeNext() } }
        lock.unlock()
    }

    private func writeNext() {
        lock.lock()
        let next = pending
        pending = nil
        lock.unlock()
        guard let request = next else { return }
        do { try write(request.value) }
        catch {
            let action = request.failed
            let id = request.id
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let relevant = self.latest == id
                self.lock.unlock()
                if relevant { action() }
            }
        }
    }

    func flush() throws {
        try queue.sync {
            if let failure { throw failure }
        }
    }

    private func decode(_ bytes: Data) throws -> Casebook {
        let decoder = JSONDecoder()
        switch try decoder.decode(Header.self, from: bytes).version {
        case nil: return try decoder.decode(Casebook.self, from: bytes)
        case 2: return try decoder.decode(Document.self, from: bytes).book
        default: throw StorageError.unsupportedVersion
        }
    }

    func read() throws -> Casebook {
        #if TESTING
        LiveAccess.check()
        #endif
        return try queue.sync {
            do { return try decode(Data(contentsOf: url)) }
            catch CocoaError.fileReadNoSuchFile { return Casebook() }
            catch is DecodingError {
                // Never downgrade a future schema, bypass a permission error
                // or recover a deliberately removed document.
                return try decode(Data(contentsOf: mirror))
            }
        }
    }

    func save(_ data: Casebook) throws {
        try queue.sync {
            try write(data)
            discardOldFailure()
        }
    }

    private func discardOldFailure() {
        lock.lock()
        if pending == nil { latest = nil }
        lock.unlock()
    }

    private func write(_ data: Casebook) throws {
        #if TESTING
        LiveAccess.check()
        #endif
        do {
            let bytes = try JSONEncoder().encode(Document(version: 2, book: data))
            // Stage the recovery image atomically *before* the primary. A failed
            // encode or interrupted mirror write leaves the last good copy intact.
            // A successful primary commit cannot leave an older backup capable
            // of resurrecting forgotten history.
            for target in [mirror, url] {
                try bytes.write(to: target, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
            }
            failure = nil
        } catch {
            failure = error
            throw error
        }
    }

    private func removeIfPresent(_ target: URL) throws {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: target.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else { throw StorageError.unexpectedFileType }
            try FileManager.default.removeItem(at: target)
        } catch CocoaError.fileReadNoSuchFile {} catch CocoaError.fileNoSuchFile {}
    }

    func delete() throws {
        #if TESTING
        LiveAccess.check()
        #endif
        try queue.sync {
            try removeIfPresent(mirror)
            try removeIfPresent(url)
            failure = nil
            discardOldFailure()
        }
    }
}
