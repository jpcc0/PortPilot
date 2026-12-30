import AppKit

enum LoginTests {
    static func run() throws {
        func event(_ id: AEEventID) -> NSAppleEventDescriptor {
            NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: id,
                                   targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                                   transactionID: AETransactionID(kAnyTransactionID))
        }
        let loginKey = AEKeyword(keyAELaunchedAsLogInItem)
        let launch = event(AEEventID(kAEOpenApplication))
        precondition(!LoginItem.isLoginLaunch(nil) && !LoginItem.isLoginLaunch(launch))
        launch.setParam(NSAppleEventDescriptor(boolean: true), forKeyword: loginKey)
        precondition(LoginItem.isLoginLaunch(launch))
        let viaAttribute = event(AEEventID(kAEOpenApplication))
        viaAttribute.setAttribute(NSAppleEventDescriptor(boolean: true), forKeyword: loginKey)
        precondition(LoginItem.isLoginLaunch(viaAttribute))
        let reopen = event(AEEventID(kAEReopenApplication))
        reopen.setParam(NSAppleEventDescriptor(boolean: true), forKeyword: loginKey)
        precondition(!LoginItem.isLoginLaunch(reopen))

        let home = URL(fileURLWithPath: "/Fixtures/Home")
        func installed(_ relative: String) -> Bool {
            LoginItem.installed(home.appendingPathComponent(relative), home: home)
        }
        precondition(installed("Applications/PortPilot.app"))
        precondition(LoginItem.installed(URL(fileURLWithPath: "/Applications/PortPilot.app"), home: home))
        precondition(!installed("Applications-copy/PortPilot.app"))
        precondition(!installed("Applications/.build/PortPilot.app"))
        precondition(!installed("Developer/PortPilot/.build/release/PortPilot.app"))
        precondition(!installed("Applications/../Downloads/PortPilot.app"))

        // No test invocation can touch a real login item, even if launched from Applications.
        precondition(LoginItem.read() == .sample && LoginItem.set(true) == .sample)
        var current = LoginItem.State.disabled
        var writes = 0
        func apply(_ enabled: Bool, result: LoginItem.State, fail: Bool = false) -> LoginItem.State {
            LoginItem.update(enabled, read: { current }) {
                writes += 1
                current = result
                if fail { throw CocoaError(.userCancelled) }
            }
        }
        precondition(apply(true, result: .enabled) == .enabled)
        precondition(apply(true, result: .failed) == .enabled && writes == 1)
        precondition(apply(false, result: .enabled, fail: true) == .failed)
        precondition(current == .enabled)
        precondition(apply(false, result: .disabled) == .disabled)
        precondition(apply(true, result: .needsApproval, fail: true) == .needsApproval)
        precondition(apply(true, result: .enabled) == .needsApproval && writes == 4)
        precondition(apply(false, result: .disabled) == .disabled)
        precondition(apply(false, result: .failed) == .disabled && writes == 5)
        precondition(apply(true, result: .disabled) == .failed)
        current = .unavailable
        precondition(apply(false, result: .disabled) == .unavailable && writes == 6)
        precondition(apply(true, result: .enabled) == .enabled && writes == 7)
        for state in [LoginItem.State.needsInstall, .sample] {
            current = state
            precondition(apply(true, result: .enabled) == state)
            precondition(apply(false, result: .disabled) == state)
        }
        precondition(writes == 7)
        print("PASS login launch events, installed app paths, macOS approval, revoked consent, failures and sample isolation")
    }
}
