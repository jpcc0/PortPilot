import AppKit
import Security

private struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

private struct Release: Equatable {
    let version: [Int]
    let build: Int
    var title: String { version.map(String.init).joined(separator: ".") + " (\(build))" }

    init(_ plist: [String: Any]) throws {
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
    }

    func requireUpgrade(from old: Release) throws {
        guard self != old else {
            throw Failure("Already installed \(title). No upgrade needed. Use ./scripts/setup to run checkout changes.")
        }
        guard build > old.build, !version.lexicographicallyPrecedes(old.version) else {
            throw Failure("Installed \(old.title). Cannot upgrade to \(title). Use a higher build with the same or newer version.")
        }
    }
}

// The source manifest can rule out an upgrade early. Only signed bundle
// metadata is used for the actual install, exchange and rollback checks.
private struct Build: Equatable {
    static let identifier = "com.jpcc0.PortPilot"
    let release: Release
    let hash: Data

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
            throw Failure("Cannot verify \(url.path). Check ownership and the app signature before retrying.")
        }
        guard let flags = info[kSecCodeInfoFlags as String] as? UInt32,
              SecCodeSignatureFlags(rawValue: flags).contains(.adhoc) else {
            throw Failure("This copy has a different signing policy. Use an update from its original developer.")
        }
        release = try Release(plist)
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
    guard task.terminationReason == .exit, task.terminationStatus == 0 else {
        let action = arguments == ["--smoke"] ? "Smoke check" : "Launch request"
        throw Failure("\(action) failed or was interrupted.")
    }
}

private func smoke(_ app: URL) throws {
    try command(app.appendingPathComponent("Contents/MacOS/PortPilot"), ["--smoke"])
}

private func currentBuild(in applications: URL) throws -> Build {
    let installed = applications.appendingPathComponent("PortPilot.app")
    guard ownedDirectory(applications), ownedDirectory(installed) else {
        throw Failure("Check ownership of \(installed.path). Links are refused. For a first install, use ./scripts/setup --install.")
    }
    try requireQuit(installed)
    return try Build(installed)
}

// Keep a failed copy away from the destination. Both callers arrange cleanup
// before copying and compare the signature digest as well as the version.
private func verifiedCopy(of source: URL, matching build: Build, in work: URL) throws -> URL {
    let staged = work.appendingPathComponent("PortPilot.app")
    do {
        try FileManager.default.copyItem(at: source, to: staged)
    } catch {
        throw Failure("Could not stage the app. Check free space and permissions in \(work.deletingLastPathComponent().path). \(error.localizedDescription)")
    }
    guard try Build(staged) == build else { throw Failure("Staged app differs from the build. Rebuild from trusted source.") }
    return staged
}

private func install(source: URL, applications: URL) throws {
    guard ownedDirectory(applications) else { throw Failure("Check ownership of \(applications.path). Links are refused.") }
    let installed = applications.appendingPathComponent("PortPilot.app")
    let new = try Build(source)
    let files = FileManager.default
    let work = applications.appendingPathComponent(".PortPilot-install-" + UUID().uuidString)
    try files.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? files.removeItem(at: work) }
    let staged = try verifiedCopy(of: source, matching: new, in: work)

    // A file, directory or dangling link may appear even after preflight.
    guard ownedDirectory(applications), renamex_np(staged.path, installed.path, UInt32(RENAME_EXCL)) == 0 else {
        throw Failure("Could not install at \(installed.path). Nothing replaced. Check for a new copy or changed permissions.")
    }
    print("Installed verified PortPilot \(new.release.title) at \(installed.path).")
}

func upgrade(source: URL, applications: URL, launch: (URL) throws -> Void) throws {
    let installed = applications.appendingPathComponent("PortPilot.app")
    let old = try currentBuild(in: applications), new = try Build(source)
    try new.release.requireUpgrade(from: old.release)
    print("Upgrading the local ad hoc build \(old.release.title) to \(new.release.title).")
    let files = FileManager.default
    let work = applications.appendingPathComponent(".PortPilot-upgrade-" + UUID().uuidString)
    try files.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    var retain = false
    defer { if !retain { try? files.removeItem(at: work) } }
    let staged = try verifiedCopy(of: source, matching: new, in: work)
    try smoke(staged)
    guard try currentBuild(in: applications) == old else { throw Failure("Installed copy changed. Try again.") }

    // Both entries share a volume. An unsupported filesystem leaves both intact.
    func exchange() -> Bool {
        renamex_np(staged.path, installed.path, UInt32(RENAME_SWAP)) == 0
    }
    func matches(_ current: Build, _ backup: Build) -> Bool {
        ownedDirectory(applications) && ownedDirectory(work) &&
            (try? Build(installed)) == current && (try? Build(staged)) == backup
    }
    let inspect = Failure("Upgrade interrupted. Quit PortPilot and inspect both \(installed.path) and \(staged.path) before moving anything.")
    guard exchange() else { throw Failure("Atomic exchange failed. Original left in place.") }
    retain = true
    guard matches(new, old) else { throw inspect }
    do {
        try smoke(installed)
        try launch(installed)
    } catch {
        // Never exchange a replacement into the directory scheduled for cleanup.
        guard matches(new, old), exchange(), matches(old, new) else { throw inspect }
        retain = false
        throw Failure("Upgrade failed. Restored \(old.release.title) at \(installed.path). \(error) Quit PortPilot and retry from a macOS desktop.")
    }
    guard matches(new, old) else { throw inspect }
    retain = false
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
            switch CommandLine.arguments.dropFirst().first {
            case "--check-upgrade":
                let old = try currentBuild(in: applications)
                let manifest = URL(fileURLWithPath: "Resources/Info.plist")
                let data = try Data(contentsOf: manifest)
                let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
                guard let info = plist as? [String: Any] else { throw Failure("Check Resources/Info.plist.") }
                try Release(info).requireUpgrade(from: old.release)
                return
            case "--install":
                try install(source: source, applications: applications)
                return
            case "--upgrade":
                break
            default:
                throw Failure("Run ./scripts/setup --install or ./scripts/setup --upgrade.")
            }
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
            print("Upgraded and verified \(applications.appendingPathComponent("PortPilot.app").path).")
        } catch {
            fputs("PortPilot: \(error)\n", stderr)
            exit(1)
        }
    }
}
#endif
