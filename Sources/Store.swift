import LocalAuthentication
import Foundation
import Security
import CryptoKit

struct LocalStore {
    var url: URL
    static func userStore() throws -> LocalStore {
        #if TESTING
        LiveAccess.check()
        #endif
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let folder = base.appendingPathComponent("PortPilot", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return LocalStore(url: folder.appendingPathComponent("history-v1.json"))
    }
    func read() throws -> Journal {
        guard FileManager.default.fileExists(atPath: url.path) else { return Journal() }
        return try JSONDecoder().decode(Journal.self, from: Data(contentsOf: url))
    }
    func write(_ journal: Journal) throws {
        #if TESTING
        LiveAccess.check()
        #endif
        var copy = journal
        for i in copy.records.indices { copy.records[i].device = copy.records[i].device.archived }
        try JSONEncoder().encode(copy).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    static func installKey() -> SymmetricKey? {
        #if TESTING
        LiveAccess.check()
        #endif
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.jpcc0.PortPilot", kSecAttrAccount as String: "local-matching"]
        var query = item
        query[kSecReturnData as String] = true
        let context = LAContext()
        context.interactionNotAllowed = true
        query[kSecUseAuthenticationContext as String] = context
        var ref: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &ref)
        if status == errSecSuccess, let data = ref as? Data { return SymmetricKey(data: data) }
        guard status == errSecItemNotFound else { return nil }
        let key = SymmetricKey(size: .bits256)
        var add = item
        add[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess ? key : nil
    }
}

/// Only the process holding this descriptor may load and update live history.
/// The OS releases the lock on exit, including a crash. Never unlink a locked file.
final class HistoryLease {
    enum Failure: Error { case busy, unavailable }
    private let descriptor: Int32

    init(directory: URL) throws {
        let file = directory.appendingPathComponent(".monitor.lock")
        let fd = open(file.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
        guard fd >= 0 else { throw Failure.unavailable }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            close(fd)
            throw Failure.unavailable
        }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let error = errno
            close(fd)
            throw error == EWOULDBLOCK ? Failure.busy : Failure.unavailable
        }
        descriptor = fd
    }
    deinit { close(descriptor) }
}
