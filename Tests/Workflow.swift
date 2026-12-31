import SwiftUI

func testWorkflow() throws {
    testQuickFind()
    testQuickRoute()
    if CommandLine.arguments.contains("--verify-navigation") { try verifyNavigation() }
    let model = Pilot()
    model.start(demonstration: true, temporary: true)
    let sampleLabels = model.journal.labels
    let original = model.selected!.id
    model.present(.approve)
    model.draft = "Desk\u{202e}dock"
    model.confirm(.approve)
    precondition(model.step == 10 && model.revision?.name == "Desk dock")
    let initial = model.revision!.id
    model.toggleTravel()
    model.advance()
    precondition(model.step == 30 && model.revision?.id == initial)
    model.reviewLater()
    model.toggleTravel()
    precondition(model.message?.contains("Travel summary") == true)
    precondition(model.journal.revisions.count == 1)
    model.select(model.journal.live.first { $0.device.kinds.contains(.serial) })
    model.beginCheck()
    model.advance()
    precondition(model.unplugged && model.selected?.connected == false)
    model.advance()
    precondition(model.replugged == model.selection && model.selected?.connected == true)
    model.present(.port)
    model.draft = "Workbench port"
    model.confirm(.port)
    model.present(.alias)
    model.draft = "Console"
    model.confirm(.alias)
    for term in ["console", "workbench", "Coastline", "usbserial", "0x1044", "serial"] {
        model.search = term
        precondition(model.filtered.contains { $0.id == model.selection })
    }
    model.select(model.journal.record(original))
    model.present(.approve)
    model.confirm(.approve)
    precondition(model.journal.revisions.count == 2 && model.changes.isEmpty)
    let dir = URL(fileURLWithPath: ".build").appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LocalStore(url: dir.appendingPathComponent("test.json"))
    try store.write(model.journal)
    let decoded = try store.read()
    precondition(decoded.events.map(\.id) == model.journal.events.map(\.id))
    precondition(decoded.records.allSatisfy { $0.device.ports.isEmpty && $0.device.token.isEmpty })
    precondition(decoded.record(original)?.connected == true)
    precondition(decoded.revisions.count == 2 && decoded.approved(original))
    model.showCount = false
    model.showInternal = true
    model.notify = true
    model.retention = 7
    model.draft = "Previous session"
    model.sample()
    precondition(model.showCount && !model.showInternal && !model.notify && model.retention == 90)
    precondition(model.draft.isEmpty)
    precondition(model.step == 0 && model.journal.labels == sampleLabels && model.journal.revisions.isEmpty)
    print("PASS workflow, search, A/B replug, travel summary, isolation and disk round trip")
}

private func testQuickFind() {
    let expected: [(String, QuickFind.Destination)] = [
        ("  Fast   PORT! ", .room(.thunderbolt)), ("dock", .room(.devices)),
        ("Where is my Pi?", .room(.directory)), ("dropout", .page(.traffic)),
        ("what changed", .room(.changes)), ("sources", .page(.providers)), ("controllers", .page(.providers)),
        ("start at login", .settings), ("theme", .settings), ("appearance", .settings),
        ("glass", .settings), ("thund port", .room(.thunderbolt)), ("wi-fi", .page(.overview)),
        ("default route", .defaultRoute), ("firmware", .firmware)
    ]
    for (query, destination) in expected {
        precondition(QuickFind.matches(query).first?.destination == destination, query)
    }
    let empty = QuickFind.matches("  \n").map(\.destination)
    precondition(empty == QuickFind.destinations.map(\.destination) && Set(empty).count == empty.count)
    let compare = QuickFind.matches("compare").map(\.destination)
    precondition(compare.prefix(2) == [.room(.thunderbolt), .page(.changes)])
    precondition(QuickFind.matches("dock").map(\.destination) == [.room(.devices), .room(.thunderbolt)])
    precondition(QuickFind.matches("port").map(\.destination) == [.room(.thunderbolt), .room(.devices), .page(.map)])
    for query in ["???", "dropout delete", "desk dock", "en8", "quit", "try sample lab"] {
        precondition(QuickFind.matches(query).isEmpty, query)
    }
    precondition(!PilotDelegate.shouldOpenWindow(login: true, demo: false, verification: false))
    precondition(PilotDelegate.shouldOpenWindow(login: false, demo: false, verification: false))
    precondition(PilotDelegate.shouldOpenWindow(login: true, demo: true, verification: false))
    precondition(PilotDelegate.shouldOpenWindow(login: true, demo: false, verification: true))

    LiveAccess.allow(false)
    defer { LiveAccess.allow(true) }
    let app = Pilot()
    app.start(demonstration: true, temporary: true)
    defer { app.stop() }
    app.tryLab()
    let session = app.network.sessionID
    let count = app.book.events.count
    var windows = 0, settings = 0
    app.showWindow = { windows += 1 }
    app.openSettings = { settings += 1 }
    for destination in empty {
        if destination == .room(.changes) { app.savedView = true }
        app.showDestination(destination)
        switch destination {
        case .room(let room): precondition(app.room == room)
        case .page(let page): precondition(app.room == .network && app.network.page == page)
        case .defaultRoute: precondition(app.room == .connection && app.network.selected?.primary == true)
        case .firmware: precondition(app.room == .security && app.securitySection == "Firmware")
        case .settings: precondition(settings == 1)
        }
        precondition(app.demo && app.network.sample && app.network.sessionID == session)
        precondition(!app.savedView)
        precondition(app.book.events.count == count && !app.monitoring && !app.network.browsing)
        precondition(app.replay.track == nil && app.bookStore == nil && !app.ownsHistory)
    }
    precondition(windows == empty.count - 1 && settings == 1)
    print("PASS Go to ranking, synonyms, ambiguity, empty and unmatched queries, login policy and isolated destinations")
}

private func testQuickRoute() {
    LiveAccess.allow(false)
    defer { LiveAccess.allow(true) }
    let app = Pilot()
    app.start(demonstration: true, temporary: true)
    defer { app.stop() }
    app.tryLab()
    let net = app.network
    let current = net.current!, saved = net.baseline!
    var other = current
    other.link.id = "en0"
    other.link.primary = false
    other.link.media = "10 Mb/s"
    other.linkDate = DeskDemo.clock(99)
    func route(_ links: [LinkState], events: [Incident] = [], observed: Date? = nil) -> QuickRoute {
        QuickRoute(rows: [other.link] + links, observed: observed, missed: false, inspected: other,
                   environmentID: net.environmentID, events: events, referenceFor: app.referenceFor)
    }
    let primary = route([current.link], observed: net.observed)
    precondition(primary.link?.id == "en8" && primary.observed == net.observed)
    precondition(primary.change?.field == "Ethernet media" && primary.change?.new == "100 Mb/s")
    let event = app.book.events.last { $0.interfaceID == "en8" && $0.level != .info }!
    var unrelated = event, elsewhere = event
    unrelated.interfaceID = other.link.id
    elsewhere.environmentID = app.officeID
    let history = route([saved.link], events: [event, unrelated, elsewhere], observed: net.observed)
    precondition(history.change == nil && history.historical?.interfaceID == saved.link.id)
    precondition(history.historical?.environmentID == net.environmentID)
    precondition(route([saved.link], events: [unrelated, elsewhere], observed: net.observed).historical == nil)
    let missing = route([], events: [event], observed: net.observed)
    precondition(missing.state == .missing && missing.link == nil && missing.change == nil && missing.historical == nil)
    precondition(route([current.link]).state == .waiting)
    var unknown = saved.link
    unknown.media = ""
    precondition(route([unknown], observed: net.observed).change == nil)
    app.simulateRefresh(1)
    let missed = QuickRoute(app)
    precondition(missed.state == .missed && missed.observed == primary.observed && missed.change == nil && missed.historical == nil)
    app.simulateRefresh(2)
    precondition(QuickRoute(app).change?.field == "Ethernet media")
    app.simulateRefresh(4)
    precondition(QuickRoute(app).change == nil && QuickRoute(app).historical != nil)

    net.select("en0")
    app.navigate(app.selection)
    app.savedView = true
    app.inspectingChange = true
    app.portFocus = .station("nas")
    app.checkStatus = .matching
    precondition(net.rows.isEmpty)
    app.showDefaultRoute(changes: true)
    precondition(app.room == .changes && net.selected?.primary == true && app.portFocus == .station("mac"))
    precondition(!app.savedView && !app.inspectingChange && app.checkStatus == nil)
    print("PASS default vs inspected interface, scoped history, unknown link, missed check, recovery and paused sample route")
}

/// Opt in on a Mac with a window server. Only send events to this process's temporary sample.
private func verifyNavigation() throws {
    LiveAccess.allow(false)
    defer { LiveAccess.allow(true) }
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    application.finishLaunching()
    // Keep the unbundled test process out of the app launch and notification lifecycle.
    final class MenuTarget: NSObject, NSApplicationDelegate {
        let delegate = PilotDelegate()
        @objc func goTo() { delegate.goTo() }
    }
    let target = MenuTarget()
    application.delegate = target
    let delegate = target.delegate
    let app = delegate.model
    app.start(demonstration: true, temporary: true)
    app.tryLab()
    delegate.prepareWindow()
    let window = delegate.window!
    window.ignoresMouseEvents = true
    defer {
        withExtendedLifetime(target) { application.delegate = nil }
        delegate.popover.close()
        delegate.settings?.close()
        window.close()
        delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        application.mainMenu = nil
    }
    try FileManager.default.createDirectory(atPath: ".build/navigation", withIntermediateDirectories: true)
    func capture(_ target: NSWindow, _ name: String, content: Bool = false) throws {
        Media.settle()
        precondition(app.demo && app.transient && app.network.sample && !app.monitoring && !app.ownsHistory)
        try Media.write(Media.bitmap(target, contentOnly: content), ".build/navigation/" + name)
    }
    func key(_ text: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: (window.attachedSheet ?? window).windowNumber, context: nil,
                         characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
    }
    delegate.open()
    for width in [820, 1140] {
        let size = NSSize(width: width, height: width == 820 ? 545 : 735)
        window.setContentSize(size)
        for dark in [false, true] {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            for room in [Workspace.connection, .directory, .devices] {
                app.go(room)
                try capture(window, "\(room.rawValue)-\(width)-" + (dark ? "dark" : "light"))
                precondition(window.contentView?.bounds.size == size)
                if room == .directory && width == 820 {
                    app.appearance.material = .solid
                    try capture(window, "Inventory-solid-820-" + (dark ? "dark" : "light"))
                    precondition(window.contentView?.bounds.size == size)
                    app.appearance.restoreDefaults()
                }
            }
        }
    }

    let menu = application.mainMenu!
    let workspace = menu.item(withTitle: "Workspace")!.submenu!
    let go = workspace.item(withTitle: "Go to…")!
    let thunderbolt = workspace.item(withTitle: "Thunderbolt")!
    precondition(go.keyEquivalentModifierMask == [.command, .shift] && go.keyEquivalent.lowercased() == "p")
    precondition(thunderbolt.keyEquivalent == "9" && thunderbolt.keyEquivalentModifierMask == [.command, .option])
    precondition(window.performKeyEquivalent(with: key("f", 3, .command)))
    Media.settle()
    let prior = window.firstResponder as! NSTextView
    prior.insertText("dock", replacementRange: prior.selectedRange())
    prior.setSelectedRange(NSRange(location: 1, length: 2))
    workspace.performActionForItem(at: workspace.index(of: go))
    Media.settle()
    let sheet = window.attachedSheet!
    precondition(!delegate.validateMenuItem(go) && !delegate.validateMenuItem(thunderbolt))
    delegate.goTo()
    precondition(window.attachedSheet === sheet && sheet.attachedSheet == nil)
    let editor = sheet.firstResponder as! NSTextView
    precondition(editor.delegate is NSSearchField)
    try capture(sheet, "destinations")
    editor.insertText("unmatched", replacementRange: editor.selectedRange())
    sheet.sendEvent(key("\r", 36))
    try capture(sheet, "no-match")
    precondition(window.attachedSheet === sheet && app.room == .devices)
    sheet.sendEvent(key("\u{1b}", 53))
    Media.settle()
    precondition(window.attachedSheet == nil && window.firstResponder === prior && app.search == "dock")
    precondition(prior.selectedRange() == NSRange(location: 1, length: 2))
    precondition(window.performKeyEquivalent(with: key("k", 40, .command)))
    precondition(app.pane == .changes && app.room == .devices)
    precondition(window.performKeyEquivalent(with: key("2", 19, .command)) && app.table)
    precondition(window.performKeyEquivalent(with: key("3", 20, .command)))
    precondition(app.room == .network && app.network.page == .map)
    Media.settle()

    precondition(menu.performKeyEquivalent(with: key("P", 35, [.command, .shift])))
    Media.settle()
    let picker = window.attachedSheet!
    let query = picker.firstResponder as! NSTextView
    query.insertText("dock", replacementRange: query.selectedRange())
    picker.sendEvent(key("\u{f701}", 125, .function))
    picker.sendEvent(key("\u{f700}", 126, .function))
    picker.sendEvent(key("\u{f701}", 125, .function))
    try capture(picker, "dock")
    picker.sendEvent(key("\r", 36))
    Media.settle()
    precondition(window.attachedSheet == nil && app.room == .thunderbolt)
    app.go(.devices)
    workspace.performActionForItem(at: workspace.index(of: thunderbolt))
    precondition(app.room == .thunderbolt)
    app.go(.connection)
    let services = app.network.current?.services
    precondition(services?.isEmpty == false)
    window.close()
    precondition(!window.isVisible && !app.showingWindow)
    precondition(app.network.current?.services == services && app.network.servicesFresh)
    precondition(menu.performKeyEquivalent(with: key("9", 25, [.command, .option])))
    Media.settle()
    precondition(window.isVisible && app.showingWindow && app.room == .thunderbolt)
    try capture(window, "reopened")
    verifyConnectionPolling()
    try verifyTraceShortcut(app, window: window)
    try verifyPopover(delegate, capture: capture)
    print("PASS sample windows, menu and shortcuts, modal focus, cancellation, arrows, Return, reopen and popover")
}

private func verifyPopover(_ delegate: PilotDelegate, capture: (NSWindow, String, Bool) throws -> Void) throws {
    let app = delegate.model
    let popover = delegate.popover
    popover.animates = false
    precondition(popover.contentViewController == nil)
    let anchor = delegate.window.contentView!
    func present(from source: NSView? = nil) {
        delegate.showPopover(relativeTo: NSRect(x: 180, y: 200, width: 20, height: 20), of: source ?? anchor, preferredEdge: .maxX)
        Media.settle()
        precondition(popover.isShown)
    }
    app.savedView = true
    present()
    let controller = popover.contentViewController!
    // SwiftUI supplies the labels separately from the native NSButtons. Exercise the
    // controls in visual order, without relying on AX permissions or screen coordinates.
    func press(row: Int, column: Int) {
        let buttons = controller.view.subviews.compactMap { $0 as? NSButton }.filter { !$0.isHidden }
        let rows = buttons.filter { $0.frame.minX < 24 }.map(\.frame.midY).sorted()
        let y = rows[row < 0 ? rows.count + row : row]
        let line = buttons.filter { abs($0.frame.midY - y) < 6 }.sorted { $0.frame.minX < $1.frame.minX }
        precondition(line.count >= 2 && line[0].frame.minX < 24, "\(row) \(buttons.map(\.frame))")
        if row == 0 { precondition(line[column].frame.midX < controller.view.bounds.midX + 30) }
        precondition(line[column].isEnabled)
        line[column].performClick(nil)
        Media.settle()
    }
    controller.view.window?.appearance = NSAppearance(named: .aqua)
    try capture(controller.view.window!, "popover", true)
    press(row: 0, column: 0) // Review changes
    precondition(!popover.isShown && app.room == .changes && !app.savedView && app.network.selected?.primary == true)
    present()
    press(row: 0, column: 1) // Show route
    precondition(!popover.isShown && app.room == .connection)
    app.simulateRefresh(1)
    present()
    controller.view.window?.appearance = NSAppearance(named: .darkAqua)
    try capture(controller.view.window!, "missed", true)
    press(row: 0, column: 0) // Retry sample check
    precondition(!app.network.stale && app.network.sample)
    app.simulateRefresh(4)
    app.replay.start(app, link: app.network.selected!)
    controller.view.window?.appearance = NSAppearance(named: .accessibilityHighContrastDarkAqua)
    try capture(controller.view.window!, "history-replay", true)
    press(row: 1, column: 0) // Compare Thunderbolt ports
    precondition(!popover.isShown && app.room == .thunderbolt && app.replay.track != nil)
    present()
    press(row: 1, column: 1) // Go to…
    precondition(!popover.isShown && delegate.window.attachedSheet?.contentViewController is QuickFindController)
    delegate.window.attachedSheet?.contentViewController?.cancelOperation(nil)
    Media.settle()
    present()
    press(row: -1, column: 1) // Settings…
    precondition(!popover.isShown && delegate.settings?.isVisible == true && app.demo)
    delegate.window.close()
    present(from: delegate.settings?.contentView)
    press(row: -1, column: 0) // Open PortPilot
    precondition(!popover.isShown && delegate.window.isVisible && app.showingWindow && app.room == .thunderbolt)

    // Exercise the actual hosts together. Release the explicit capture overrides
    // and keep the sample, current reading and replay intact across changes.
    delegate.window.appearance = nil
    present()
    let panel = controller.view.window!
    panel.appearance = nil
    let prefs = app.appearance
    let session = app.network.sessionID, reading = app.thunderbolt.checked
    let choice = app.selection, cadence = app.cadence, observed = app.network.observed
    let track = app.replay.track!.interface
    func segments(in view: NSView) -> [NSSegmentedControl] {
        view.subviews.compactMap { $0 as? NSSegmentedControl } + view.subviews.flatMap { segments(in: $0) }
    }
    func select(_ name: String) {
        for picker in segments(in: delegate.settings!.contentView!) {
            for i in 0..<picker.segmentCount where picker.label(forSegment: i) == name {
                picker.selectedSegment = i
                precondition(picker.sendAction(picker.action, to: picker.target))
                Media.settle()
                return
            }
        }
        preconditionFailure("Missing appearance choice " + name)
    }
    precondition(prefs.material == .liquidGlass && prefs.color == .system)
    for material in [AppearanceMaterial.solid, .liquidGlass] {
        select(material == .solid ? "Solid" : "Liquid Glass")
        for (name, color) in [("Light", AppearanceColor.light), ("Dark", .dark), ("System", .system)] {
            select(name)
            precondition(prefs.material == material && prefs.color == color)
            precondition(NSApp.appearance?.name == color.name)
            try capture(delegate.settings!, "settings-" + material.rawValue + "-" + name, true)
            for host in [delegate.window!, delegate.settings!, panel] {
                // NSPopover uses VibrantLight/VibrantDark instead of Aqua/DarkAqua.
                let schemes: [NSAppearance.Name] = [.aqua, .darkAqua]
                precondition(host.effectiveAppearance.bestMatch(from: schemes) == NSApp.effectiveAppearance.bestMatch(from: schemes))
            }
            precondition(app.demo && !app.monitoring && !app.ownsHistory && app.cadence == cadence)
            precondition(app.selection == choice && app.room == .thunderbolt && app.thunderbolt.checked == reading)
            precondition(app.replay.track?.interface == track && app.network.sessionID == session && app.network.observed == observed)
        }
    }
    precondition(prefs.material == .liquidGlass && prefs.color == .system)
    popover.close()
    print("PASS shared window, Settings and popover appearance without sample, selection, monitor or replay changes")
}

private func verifyTraceShortcut(_ app: Pilot, window: NSWindow) throws {
    let network = app.network
    let index = DirectoryIndex(context: app.book.context!, now: network.clock)
    let web = index.entries.first { $0.station.id == "web" }!
    let path = index.trace(from: web.id, reading: web.selected.id, link: network.selected, now: network.clock)!
    let original = window.contentView
    let originalSize = original!.frame.size
    defer {
        window.contentView = original
        window.setContentSize(originalSize)
        Media.settle()
    }
    var opened: PortTrace.Target?
    let panel = TracePanel(app: app, network: network, path: path, back: {},
                           preview: Binding(get: { opened }, set: { opened = $0 }))
    window.contentView = NSHostingView(rootView: panel)
    window.setContentSize(NSSize(width: 500, height: 545))
    Media.settle()
    func key(_ text: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: window.windowNumber, context: nil, characters: text,
                         charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
    }
    for _ in 0..<2 {
        window.sendEvent(key("\u{f700}", 126, [.function, .numericPad]))
        Media.settle()
    }
    try Media.write(Media.bitmap(window, contentOnly: true), ".build/navigation/worker")
    precondition(window.performKeyEquivalent(with: key("\r", 36, .command)))
    Media.settle()
    precondition(opened?.reading.id == web.reading.id && opened?.focus == "worker-2" && opened?.logical == true,
                 "Expected the selected Worker 2 in the placement report, got \(opened?.focus ?? "none")")
    print("PASS trace arrows then Command-Return on the selected report")
}

private func verifyConnectionPolling() {
    let model = Pilot() // No observers or live session.
    let link = SampleNetwork.link(false)
    model.network.setFixtureLinks([link])
    final class Count { var value = 0 }
    let reads = Count()
    let recorder = ReplayBuffer { name in
        await MainActor.run {
            precondition(name == link.id)
            reads.value += 1
            return TelemetryCounters(index: 8, time: ProcessInfo.processInfo.systemUptime,
                                     received: UInt64(1000 * reads.value), sent: 0)
        }
    }
    recorder.start(model, link: link)
    let view = ConnectionTraffic(source: .local(link.id, link.anchor, UUID()), replay: recorder)
    let host = NSWindow(contentViewController: NSHostingController(rootView: view))
    host.isReleasedWhenClosed = false
    host.ignoresMouseEvents = true
    host.orderFront(nil)
    defer { host.close(); recorder.reset() }
    let deadline = Date().addingTimeInterval(5)
    while recorder.track!.readings.isEmpty && Date() < deadline { Media.settle() }
    let intervals = recorder.track!.readings.count
    precondition(intervals > 0 && reads.value == intervals + 1, "Duplicate foreground reads: \(reads.value) for \(intervals) intervals")
    recorder.togglePause()
    Media.settle()
    precondition(reads.value > intervals + 1 && recorder.track!.readings.count == intervals)
    print("PASS Connection shares one read per replay tick and samples independently during pause")
}
