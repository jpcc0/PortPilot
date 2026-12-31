import AppKit
import Combine
import SwiftUI
import UserNotifications

#if !TESTING
@main
struct PortPilot {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--login-status") || args.contains("--enable-login") {
            guard args.count == 2 else { exit(2) }
            let status = args[1] == "--enable-login" ? LoginItem.set(true) : LoginItem.read()
            print(status.message)
            if args[1] == "--enable-login" && status != .enabled { exit(status == .needsApproval ? 3 : 1) }
            return
        }
        if CommandLine.arguments.contains("--smoke") {
            let snapshot = DeskDemo.completed()
            guard let root = snapshot.live.first, snapshot.live.count == 4,
                  snapshot.findings(for: root.id).contains(where: { $0.title == "New keyboard interface" }),
                  snapshot.revisions.count == 1 else { exit(1) }
            guard SampleNetwork.map(false).path(to: "gw") == ["mac","access","core","gw"] else { exit(1) }
            let ports = ThunderboltReport.sample()
            guard ports.picks.map(\.number) == [2],
                  ThunderboltReport.sample(connected: true).newlyConnected(since: ports)?.number == 2 else { exit(1) }
            print("Packaged demo, network topology, Thunderbolt and comparison smoke passed")
            return
        }
        let app = NSApplication.shared
        let delegate = PilotDelegate()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif

final class PilotDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate, NSMenuItemValidation {
    let model = Pilot()
    let popover = NSPopover()
    var status: NSStatusItem?
    private var statusMode: AnyCancellable?
    var window: NSWindow!
    var settings: NSWindow?
    var observers: [NSObjectProtocol] = []
    var capture = false
    var focusObserver: NSObjectProtocol?
    func applicationDidFinishLaunching(_ note: Notification) {
        let args = CommandLine.arguments
        capture = args.contains("--capture")
        let measure = args.contains("--idle-check")
        let launchCheck = args.contains("--verify-launch")
        let login = LoginItem.isLoginLaunch(NSAppleEventManager.shared().currentAppleEvent)
        // A second launch (including leaving a separately launched sample)
        // hands focus back to the sole writer. The notification carries no data.
        let focusName = Notification.Name("com.jpcc0.PortPilot.showLiveWindow")
        model.openExisting = { [weak self] in
            DistributedNotificationCenter.default().postNotificationName(focusName, object: nil, userInfo: nil, deliverImmediately: true)
            guard let self, !self.model.demo else { return }
            NSApp.terminate(nil)
        }
        // Select the session before a hosting view can resolve the live preferences.
        model.start(demonstration: capture || args.contains("--demo"), temporary: capture || measure || launchCheck)
        model.appearance.color.apply()
        // Resolve the requested workspace before SwiftUI lays out the first room.
        if args.contains("--network") && !capture {
            if model.demo { model.tryLab() } else { model.openNetwork() }
        }
        if args.contains("--thunderbolt") && !capture { model.go(.thunderbolt) }
        prepareWindow()
        if !capture {
            for name in [NSApplication.didBecomeActiveNotification, NSWindow.didDeminiaturizeNotification,
                         NSApplication.didUnhideNotification, NSWindow.didBecomeKeyNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    guard let self, self.window.isVisible, !self.window.isMiniaturized else { return }
                    self.model.showingWindow = true
                    self.model.refreshOnReturn()
                })
            }
            for name in [NSWindow.didMiniaturizeNotification, NSApplication.didHideNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.model.showingWindow = false
                })
            }
            status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            status?.button?.image = portGlyph()
            status?.button?.imagePosition = .imageLeading
            status?.button?.target = self
            status?.button?.action = #selector(togglePopover)
            status?.button?.toolTip = "PortPilot"
            // Clear the Sample label on a mode switch, even before the first local check finishes.
            statusMode = model.$demo.removeDuplicates().receive(on: RunLoop.main).sink { [weak self] _ in
                self?.updateStatus()
            }
            popover.behavior = .transient
            let center = NSWorkspace.shared.notificationCenter
            observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                self?.model.gap("Mac went to sleep")
            })
            observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.model.wake()
            })
            UNUserNotificationCenter.current().delegate = self
        }
        if !capture && !measure && !launchCheck {
            focusObserver = DistributedNotificationCenter.default().addObserver(forName: focusName, object: nil, queue: .main) { [weak self] _ in
                guard let self, self.model.ownsHistory else { return }
                self.open()
            }
        }
        if Self.shouldOpenWindow(login: login, demo: model.demo, verification: capture || launchCheck || measure) { open() }
        if capture {
            Task { @MainActor in
                do {
                    try await Task.sleep(nanoseconds: 500_000_000)
                    try await Media.run(self)
                    exit(0)
                } catch {
                    fputs("Capture failed: \(error)\n", stderr)
                    exit(1)
                }
            }
        }
        if launchCheck {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                guard self.window.isVisible, !self.model.loading, self.model.problem == nil else { exit(1) }
                print("Verified PortPilot " + (self.model.demo ? "demo" : "live") + " window")
                NSApp.terminate(nil)
            }
        }
        if measure {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                guard !self.model.loading, self.model.problem == nil else { print("Live monitor unavailable"); exit(1) }
                self.window.close()
                print(self.model.demo ? "Sample ready, window closed" : "Live monitor ready, window closed")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 28) { NSApp.terminate(nil) }
        }
    }
    static func shouldOpenWindow(login: Bool, demo: Bool, verification: Bool) -> Bool {
        !login || demo || verification
    }
    func prepareWindow() {
        model.showWindow = { [weak self] in self?.open() }
        model.openSettings = { [weak self] in self?.preferences() }
        model.statusUpdate = { [weak self] in self?.updateStatus() }
        makeMenu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1140, height: 735), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "PortPilot"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 820, height: 545)
        window.contentView = NSHostingView(rootView: PilotWindow(app: model).tint(.blue))
        if capture, let screen = NSScreen.screens.first(where: { $0.backingScaleFactor >= 2 }) {
            window.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - 570, y: screen.visibleFrame.midY - 367))
        } else { window.center() }
        if !capture {
            observers.append(NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                self?.model.showingWindow = false
                // Only stop an active Bonjour browser. The sample has no browser,
                // and its simulated services must survive a menu-bar reopen.
                if let network = self?.model.network, network.browsing { network.setBrowsing(false) }
            })
        }
    }
    func applicationWillTerminate(_ note: Notification) {
        if let focusObserver { DistributedNotificationCenter.default().removeObserver(focusObserver) }
        model.stop()
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        if let item = status { NSStatusBar.system.removeStatusItem(item) }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let value = response.notification.request.content.userInfo["record"] as? String
        DispatchQueue.main.async {
            if let raw = response.notification.request.content.userInfo["incident"] as? String {
                self.model.highlightedIncident = UUID(uuidString: raw)
                self.model.go(.security)
                self.open()
            } else {
                self.model.navigate(value.flatMap(UUID.init(uuidString:)), to: .changes)
            }
            completionHandler()
        }
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner])
    }
    func updateStatus() {
        let count = model.showCount ? model.reviewRoots.count : 0
        let sample = model.demo ? " Sample" : ""
        let rates = model.replay.compact.map { " " + $0 } ?? ""
        status?.button?.title = sample + (count > 0 ? " \(count)" : "") + rates
        let review = count == 0 ? "" : count == 1 ? ", 1 connection for review" : ", \(count) connections for review"
        status?.button?.setAccessibilityLabel("PortPilot" + sample + review + rates)
    }
    // Avoid creating an unused second SwiftUI hierarchy on every launch.
    func showPopover(relativeTo rect: NSRect, of view: NSView, preferredEdge edge: NSRectEdge) {
        if popover.contentViewController == nil {
            popover.contentViewController = NSHostingController(rootView: QuickView(app: model))
        }
        popover.show(relativeTo: rect, of: view, preferredEdge: edge)
    }
    @objc func togglePopover() {
        if popover.isShown { popover.performClose(nil) }
        else if let sheet = window.attachedSheet ?? settings?.attachedSheet {
            sheet.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else if let button = status?.button {
            model.network.reopenSample()
            model.refreshOnReturn()
            popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            showPopover(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }
    @objc func open() {
        popover.performClose(nil)
        model.showingWindow = true
        model.refreshOnReturn()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc func preferences() {
        popover.performClose(nil)
        if settings == nil {
            let view = NSHostingController(rootView: SettingsView(app: model))
            settings = NSWindow(contentViewController: view)
            settings?.title = "PortPilot Settings"
            settings?.styleMask = [.titled, .closable]
            settings?.isReleasedWhenClosed = false
            settings?.center()
        }
        settings?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        open()
        return true
    }
    private var canNavigate: Bool {
        model.dialog == nil && window?.attachedSheet == nil && settings?.attachedSheet == nil && NSApp.modalWindow == nil
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(goTo), #selector(chooseRoom(_:)), #selector(chooseDetail(_:)): return canNavigate
        default: return true
        }
    }
    @objc func goTo() {
        guard canNavigate else { return }
        popover.performClose(nil)
        guard let parent = settings?.isKeyWindow == true ? settings : window else { return }
        if !parent.isKeyWindow { open() }
        QuickFindController().present(on: parent, sample: model.demo) { [weak self] destination in
            self?.model.showDestination(destination)
        }
    }
    @objc func chooseRoom(_ sender: NSMenuItem) {
        if canNavigate, let name = sender.representedObject as? String, let place = Workspace(rawValue: name) {
            model.showDestination(.room(place))
        }
    }
    @objc func chooseDetail(_ item: NSMenuItem) {
        guard canNavigate else { return }
        switch item.title {
        case "Activity": model.showDestination(.page(.traffic))
        case "Sources": model.showDestination(.page(.providers))
        case "Firmware": model.showDestination(.firmware)
        case "Incident report…":
            model.securitySection = "Report"
            model.go(.timeline)
            open()
        case "Try sample lab": model.tryLab(); open()
        default: break
        }
    }
    func makeMenu() {
        let bar = NSMenu()
        func section(_ name: String) -> NSMenu {
            let menu = NSMenu(title: name)
            bar.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = menu
            return menu
        }
        let app = section("PortPilot")
        app.addItem(withTitle: "About PortPilot", action: #selector(NSApp.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(withTitle: "Settings…", action: #selector(preferences), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide PortPilot", action: #selector(NSApp.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit PortPilot", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
        let edit = section("Edit")
        for (title, action, key) in [("Undo","undo:","z"), ("Cut","cut:","x"), ("Copy","copy:","c"), ("Paste","paste:","v"), ("Select All","selectAll:","a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        let spaces = section("Workspace")
        let find = spaces.addItem(withTitle: "Go to…", action: #selector(goTo), keyEquivalent: "P")
        find.keyEquivalentModifierMask = [.command, .shift]
        find.target = self
        spaces.addItem(.separator())
        for (index, place) in Workspace.allCases.enumerated() {
            let item = spaces.addItem(withTitle: place.rawValue, action: #selector(chooseRoom(_:)), keyEquivalent: String(index + 1))
            item.keyEquivalentModifierMask = [.command, .option]
            item.representedObject = place.rawValue
            item.target = self
        }
        spaces.addItem(.separator())
        for title in ["Activity", "Sources", "Firmware", "Incident report…", "Try sample lab"] {
            spaces.addItem(withTitle: title, action: #selector(chooseDetail(_:)), keyEquivalent: "").target = self
        }
        let windows = section("Window")
        windows.addItem(withTitle: "Show PortPilot", action: #selector(open), keyEquivalent: "1").target = self
        windows.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windows.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        NSApp.mainMenu = bar
    }
}
