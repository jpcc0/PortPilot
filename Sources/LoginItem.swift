import AppKit
import ServiceManagement

/// The OS owns login consent. Never persist a second copy of its setting.
enum LoginItem {
    static let installCommand = "./scripts/setup --install"

    enum State: Equatable {
        case enabled, disabled, needsApproval, needsInstall, unavailable, failed, sample

        var message: String {
            switch self {
            case .enabled: return "PortPilot will open when you sign in. Close the window to keep monitoring in the menu bar."
            case .disabled: return "Login is off. You can still close the window and keep monitoring in the menu bar."
            case .needsApproval: return "Approval required. Allow PortPilot in Login Items, then return here to check its status."
            case .needsInstall: return "Quit this copy. Move PortPilot to Applications or run \(LoginItem.installCommand) in the project folder, then open the installed app."
            case .unavailable: return "No login item found. Turn on the switch to ask macOS to register this app."
            case .failed: return "macOS couldn’t change the login item. Check Login Items, then try again from Applications."
            case .sample: return "Login is unavailable in the sample. Choose “Use this Mac” to manage it."
            }
        }
    }

    static func installed(_ bundle: URL, home: URL) -> Bool {
        let path = bundle.standardizedFileURL.resolvingSymlinksInPath()
        let locations = [home.appendingPathComponent("Applications"), URL(fileURLWithPath: "/Applications")]
        return locations.contains {
            path.path == $0.resolvingSymlinksInPath().appendingPathComponent("PortPilot.app").path
        }
    }

    static func isLoginLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event, event.eventID == kAEOpenApplication else { return false }
        let login = AEKeyword(keyAELaunchedAsLogInItem)
        return event.paramDescriptor(forKeyword: login) != nil || event.attributeDescriptor(forKeyword: login) != nil
    }

    static func read() -> State {
        #if TESTING
        return .sample
        #else
        let isolated = ["--capture", "--verify-launch", "--idle-check", "--smoke"]
        guard !CommandLine.arguments.contains(where: isolated.contains) else { return .sample }
        guard installed(Bundle.main.bundleURL, home: FileManager.default.homeDirectoryForCurrentUser) else {
            return .needsInstall
        }
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .requiresApproval: return .needsApproval
        case .notRegistered: return .disabled
        case .notFound: return .unavailable
        @unknown default: return .unavailable
        }
        #endif
    }

    static func set(_ enabled: Bool) -> State {
        update(enabled, read: read) {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        }
    }

    /// Resubmitting a pending request cannot grant consent. Read back the actual status
    /// even after an error, since macOS may have recorded a request pending approval.
    static func update(_ enabled: Bool, read: () -> State, change: () throws -> Void) -> State {
        let before = read()
        switch (before, enabled) {
        // On an installed, newly copied bundle macOS can report notFound before
        // the first registration. Only an explicit enable action may retry it.
        case (.disabled, true), (.unavailable, true), (.enabled, false), (.needsApproval, false): break
        default: return before
        }
        do { try change() }
        catch {
            if CommandLine.arguments.contains("--enable-login") {
                fputs("ServiceManagement registration returned error \((error as NSError).code).\n", stderr)
            }
        }
        let after = read()
        if enabled && after == .needsApproval { return .needsApproval }
        return after == (enabled ? .enabled : .disabled) ? after : .failed
    }
}
