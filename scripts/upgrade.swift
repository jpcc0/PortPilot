import AppKit
import Security

private struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

// This updater is intentionally limited to local ad hoc builds made by setup.
// A signed distribution must never be downgraded to a locally signed build.
private struct Build: Equatable {
    static let identifier = "com.jpcc0.PortPilot"
    let version: [Int]
    let build: Int
    let hash: Data
    var title: String { version.map(String.init).joined(separator: ".") + " (\(build))" }

    init(_ url: URL) throws {
        var code: SecStaticCode?
        var dictionary: CFDictionary?
        let strict = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        guard ownedDirectory(url),
              SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, strict, nil) == errSecSuccess,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &dictionary) == errSecSuccess,
              let info = dictionary as? [String: Any],
              info[kSecCodeInfoIdentifier as String] as? String == Self.identifier,
              let digest = info[kSecCodeInfoUnique as String] as? Data,
              let plist = info[kSecCodeInfoPList as String] as? [String: Any],
              plist["CFBundleIdentifier"] as? String == Self.identifier,
              plist["CFBundleExecutable"] as? String == "PortPilot" else {
            throw Failure("Expected a valid, user-owned PortPilot app with an intact signature.")
        }
        guard let flags = info[kSecCodeInfoFlags as String] as? UInt32,
              SecCodeSignatureFlags(rawValue: flags).contains(.adhoc) else {
            throw Failure("This copy has a different signing policy. Use an update from its original developer.")
        }
        guard let name = plist["CFBundleShortVersionString"] as? String,
              let number = plist["CFBundleVersion"] as? String, let value = Int(number), value > 0 else {
            throw Failure("Missing or invalid PortPilot version.")
        }
        let components = name.components(separatedBy: ".").compactMap(Int.init)
        guard components.count == 3, components.allSatisfy({ $0 >= 0 }),
              components.map(String.init).joined(separator: ".") == name else {
            throw Failure("Expected a three-part PortPilot version.")
        }
        version = components
        build = value
        hash = digest
    }
}

private func ownedDirectory(_ url: URL) -> Bool {
    var details = stat()
    return lstat(url.path, &details) == 0 && details.st_uid == getuid() && details.st_mode & S_IFMT == S_IFDIR
}

private func requireQuit(_ app: URL) throws {
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: Build.identifier)
    guard !running.contains(where: { $0.bundleURL?.resolvingSymlinksInPath().path == app.resolvingSymlinksInPath().path }) else {
        throw Failure("Quit the installed PortPilot before upgrading, then try again.")
    }
}

private func command(_ binary: URL, _ arguments: [String]) throws {
    let task = Process()
    task.executableURL = binary
    task.arguments = arguments
    try task.run()
    task.waitUntilExit()
    guard task.terminationStatus == 0 else { throw Failure("PortPilot verification or launch failed.") }
}

private func smoke(_ app: URL) throws {
    try command(app.appendingPathComponent("Contents/MacOS/PortPilot"), ["--smoke"])
}

func upgrade(source: URL, applications: URL, launch: (URL) throws -> Void) throws {
    let installed = applications.appendingPathComponent("PortPilot.app")
    guard ownedDirectory(applications), ownedDirectory(installed) else {
        throw Failure("No owned copy in ~/Applications. Use ./scripts/setup --install for a first install. Links are refused.")
    }
    try requireQuit(installed)
    let old = try Build(installed), new = try Build(source)
    guard new.build > old.build, !new.version.lexicographicallyPrecedes(old.version) else {
        throw Failure("Installed \(old.title). Refusing a repeat or downgrade to \(new.title).")
    }
    print("Upgrading the local ad hoc build \(old.title) to \(new.title).")
    let files = FileManager.default
    let work = applications.appendingPathComponent(".PortPilot-upgrade-" + UUID().uuidString)
    try files.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let staged = work.appendingPathComponent("PortPilot.app")
    var retain = false
    defer { if !retain { try? files.removeItem(at: work) } }
    try files.copyItem(at: source, to: staged)
    guard try Build(staged) == new else { throw Failure("Staged app does not match the source.") }
    try smoke(staged)
    try requireQuit(installed)
    guard try Build(installed) == old else { throw Failure("Installed copy changed. Try again.") }

    // Both entries share a volume. An unsupported filesystem leaves both intact.
    func exchange() -> Bool {
        renamex_np(staged.path, installed.path, UInt32(RENAME_SWAP)) == 0
    }
    guard exchange() else { throw Failure("Atomic exchange failed. Original left in place.") }
    retain = true
    do {
        guard try Build(installed) == new, try Build(staged) == old else { throw Failure("App changed during upgrade.") }
        try smoke(installed)
        try launch(installed)
        retain = false
    } catch {
        guard exchange() else {
            throw Failure("Restore failed. Your previous copy remains at ~/Applications/\(work.lastPathComponent)/PortPilot.app.")
        }
        retain = false
        throw Failure("Upgrade failed. Restored \(old.title). \(error)")
    }
}

#if !TESTING
@main struct Upgrade {
    static func main() {
        do {
            guard let home = ProcessInfo.processInfo.environment["HOME"], home.hasPrefix("/") else {
                throw Failure("HOME is missing or invalid.")
            }
            let applications = URL(fileURLWithPath: home).appendingPathComponent("Applications")
            let source = URL(fileURLWithPath: ".build/release/PortPilot.app")
            try upgrade(source: source, applications: applications) { app in
                let open = URL(fileURLWithPath: "/usr/bin/open")
                if ProcessInfo.processInfo.environment["PORTPILOT_VERIFY_LAUNCH"] == "1" {
                    let log = URL(fileURLWithPath: ".build/launch." + UUID().uuidString)
                    defer { try? FileManager.default.removeItem(at: log) }
                    try command(open, ["-n", "-W", "--stdout", log.path, app.path, "--args", "--verify-launch"])
                    guard try String(contentsOf: log).contains("Verified PortPilot live window") else {
                        throw Failure("Window check failed.")
                    }
                } else {
                    try command(open, ["-n", app.path])
                }
            }
        } catch {
            fputs("PortPilot: \(error)\n", stderr)
            exit(1)
        }
    }
}
#endif
