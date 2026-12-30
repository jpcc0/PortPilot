import SwiftUI
import ImageIO
import UniformTypeIdentifiers

enum Media {
    enum Failure: Error { case bitmap, encode, verification }
    static let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    static func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.32))
    }
    static func image(_ window: NSWindow, contentOnly: Bool = false) throws -> CGImage {
        settle()
        guard let view = contentOnly ? window.contentView : window.contentView?.superview else { throw Failure.bitmap }
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let bounds = view.bounds
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { throw Failure.bitmap }
        rep.size = bounds.size
        view.cacheDisplay(in: bounds, to: rep)
        guard let bitmap = rep.cgImage else { throw Failure.bitmap }
        return bitmap
    }
    static func write(_ image: CGImage, _ name: String) throws {
        let url = root.appendingPathComponent(name + ".png")
        guard let out = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw Failure.encode }
        CGImageDestinationAddImage(out, image, nil)
        guard CGImageDestinationFinalize(out) else { throw Failure.encode }
        print("\(name) · \(image.width) × \(image.height)")
    }
    static func gif(_ frames: [(CGImage, Double)], name: String = "portpilot") throws {
        let url = root.appendingPathComponent("docs/media/" + name + ".gif")
        guard let out = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else { throw Failure.encode }
        CGImageDestinationSetProperties(out, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for (frame, delay) in frames {
            let width = frame.width / 2, height = frame.height / 2
            guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failure.bitmap }
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.interpolationQuality = .high
            ctx.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let scaled = ctx.makeImage() else { throw Failure.bitmap }
            CGImageDestinationAddImage(out, scaled, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
        }
        guard CGImageDestinationFinalize(out), let src = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(src) == frames.count else { throw Failure.verification }
        print("GIF · \(frames.count) frames")
    }
    @MainActor static func run(_ delegate: PilotDelegate) async throws {
        NSTimeZone.default = TimeZone(secondsFromGMT: 0)!
        let app = delegate.model
        let window = delegate.window!
        let light = NSAppearance(named: .aqua), dark = NSAppearance(named: .darkAqua)
        window.appearance = light
        print("Display scale \(window.backingScaleFactor)")
        var frames = [(CGImage, Double)]()
        func frame(_ delay: Double, _ name: String? = nil) throws {
            let shot = try image(window)
            frames.append((shot, delay))
            if let name = name { try write(shot, "docs/media/" + name) }
        }
        guard app.demo, app.network.sample else { throw Failure.verification }
        func finish(_ name: String) throws {
            try gif(frames, name: name)
            frames.removeAll()
        }
        let network = app.network
        let menu = NSWindow(contentViewController: NSHostingController(rootView: QuickView(app: app)))
        menu.isReleasedWhenClosed = false
        menu.setFrameOrigin(window.frame.origin)
        menu.appearance = light
        func menuFrame(_ seconds: Double) throws {
            frames.append((try image(menu, contentOnly: true), seconds))
        }

        // Start with an empty physical tree and attach the sample using the live reducer.
        app.simulateHardware(.unplug)
        app.selection = nil
        try frame(1.5)
        app.simulateHardware(.normal)
        try frame(2.1)
        app.select(app.journal.live.first { $0.device.token == "lan" })
        try frame(2.1)
        app.select(app.journal.live.first { $0.device.token == "ssd" })
        try frame(2.1)
        app.select(app.journal.live.first { $0.device.token == "dock" })
        app.present(.approve)
        app.confirm(.approve)
        try frame(2.2)
        try finish("identify")

        app.sample()
        try frame(1.65)
        app.advance()
        try frame(2.2, "topology")
        app.advance()
        try frame(2.4)
        guard let button = app.seeChangesButton else { throw Failure.verification }
        window.makeFirstResponder(button)
        button.highlight(true)
        try frame(0.4)
        button.highlight(false)
        button.performClick(nil)
        guard app.pane == .changes else { throw Failure.verification }
        try frame(4.2, "security-review")
        app.select(app.journal.live.first { $0.device.kinds.contains(.storage) })
        app.pane = .check
        try frame(2.5, "port-comparison")
        try finish("hardware")

        app.tryLab(changed: false)
        guard PortFace(network.current!)?.mac == "07" else { throw Failure.verification }
        try frame(1.9)
        network.simulate(.slowMove)
        guard PortFace(network.current!)?.mac == "14", app.connectionChanges.count == 2 else { throw Failure.verification }
        try frame(2.6, "connection")
        app.savedView = true
        try frame(1.6)
        app.savedView = false
        app.inspectingChange = true
        try frame(3.1, "before-after")
        app.checkAgain()
        try frame(1.6)
        network.simulate(.normal)
        app.checkAgain()
        guard app.checkStatus == .recovered else { throw Failure.verification }
        try frame(2.5, "recheck")
        try finish("portpilot")
        network.simulate(.slowMove)
        app.inspectingChange = false
        app.portFocus = "nas"
        try write(image(window), ".build/check-nas")
        guard let context = app.book.context, let web = DirectoryIndex(context: context, now: network.clock)
            .entries.first(where: { $0.station.role == "workload" }) else { throw Failure.verification }
        app.highlightedDevice = web.id
        app.go(.directory)
        try await Task.sleep(nanoseconds: 650_000_000)
        try write(image(window), "docs/media/inventory")
        app.openPage(.traffic)
        app.replay.start(app, link: network.selected!)
        try write(image(window), "docs/media/replay")
        app.replay.reset()
        guard let office = app.environments.first(where: { $0.groupID == app.officeID }) else { throw Failure.verification }
        app.activate(office)
        app.go(.connection)
        guard app.connection?.infrastructure == nil else { throw Failure.verification }
        try write(image(window), ".build/check-office")
        app.tryLab()
        window.appearance = dark
        window.setContentSize(NSSize(width: 835, height: 572))
        try write(image(window), ".build/check-lab-dark")
        app.go(.directory)
        try await Task.sleep(nanoseconds: 650_000_000)
        try write(image(window), ".build/check-directory-dark")
        window.appearance = light
        window.setContentSize(NSSize(width: 1140, height: 735))

        app.sample()
        app.advance()
        app.savePlace("Engineering Lab", label: "Studio · workbench", note: "Check the dock and network before each field test.")
        try frame(1.8)
        app.openNetwork()
        network.atlasExpanded = true
        try frame(2.2, "network-topology")
        network.atlasExpanded = false
        network.focus = "core"
        try frame(1.9)
        network.focus = "gw"
        try frame(1.9)
        network.approve("Studio network")
        network.simulate(.suite)
        try frame(2.4, "network-compare")
        app.advance()
        app.go(.security)
        guard let keyboard = app.book.events.last(where: { $0.title == "New keyboard interface" }) else { throw Failure.verification }
        app.highlightedIncident = keyboard.id
        try frame(2.9, "security")
        try finish("overview")

        app.go(.network)
        network.simulate(.normal)
        network.page = .map
        network.atlasExpanded = true
        network.collapsedNodes = ["access", "core"]
        try frame(1.6)
        network.collapsedNodes.remove("access")
        try frame(2.1)
        network.focus = "core"
        network.collapsedNodes = []
        try frame(2.2)
        network.logicalTopology = true
        network.focus = "proxmox"
        try frame(2.2, "logical")
        network.focus = "k8s"
        try frame(2.1)
        try finish("expand")

        network.atlasExpanded = false
        network.logicalTopology = false
        for target in ["mac","access","core","gw","proxmox"] {
            network.focus = target
            try frame(2.3, target == "core" ? "switch-ports" : nil)
        }
        try finish("route")
        network.page = .overview
        try frame(2.1, "interface")
        network.page = .traffic
        try frame(2.2, "activity")
        network.page = .services
        try frame(1.6, "network-services")
        network.page = .changes
        try frame(1.6)
        network.simulate(.suite)
        guard network.differences.count >= 5 else { throw Failure.verification }
        try frame(3.6)
        network.simulate(.normal)
        try frame(1.6)
        try finish("network")

        network.simulate(.suite)
        app.go(.places)
        try frame(2, "environments")
        app.go(.security)
        app.highlightedIncident = keyboard.id
        try frame(2.7)
        app.mark(keyboard.id) { $0.bookmark = true }
        try frame(1.3)
        app.mark(keyboard.id) { $0.acknowledged = true }
        try frame(1.7)
        app.go(.timeline)
        if let dns = app.book.events.last(where: { $0.title == "DNS servers changed" }) {
            app.highlightedIncident = dns.id
        }
        try frame(2.8, "timeline")
        app.highlightedIncident = keyboard.id
        try frame(2.2)
        try finish("incident")

        menu.orderFront(nil)
        app.sample()
        try menuFrame(1.8)
        app.advance()
        try menuFrame(2)
        app.advance()
        try menuFrame(2)
        try write(image(menu, contentOnly: true), "docs/media/menu-bar")
        app.advance()
        try menuFrame(2.2)
        app.advance()
        try menuFrame(2.2)
        try finish("menu")
        menu.close()

        window.makeKeyAndOrderFront(nil)
        app.openNetwork()
        network.approve("Studio network")
        network.simulate(.suite)
        app.savePlace("Home Lab", label: "Test bench", note: "")
        for (index, appearance) in [light, dark].enumerated() {
            window.appearance = appearance
            window.setContentSize(NSSize(width: index == 0 ? 835 : 1210, height: index == 0 ? 572 : 775))
            for page in NetworkPage.allCases {
                network.page = page
                try write(image(window), ".build/check-\(index)-" + page.rawValue)
            }
            for room in [Workspace.security, .places, .timeline, .devices, .connection, .changes] {
                app.go(room)
                try write(image(window), ".build/check-\(index)-" + room.rawValue)
            }
            app.openNetwork()
        }
        app.closeNetwork()
        window.appearance = light
        window.setContentSize(NSSize(width: 1140, height: 735))
        delegate.preferences()
        try write(image(delegate.settings!), ".build/settings")
        delegate.settings?.close()
        window.makeKeyAndOrderFront(nil)
        window.appearance = dark
        window.setContentSize(NSSize(width: 860, height: 600))
        try write(image(window), ".build/laptop-dark")
        app.select(app.journal.live.first)
        app.pane = .changes
        window.setContentSize(NSSize(width: 1240, height: 800))
        try write(image(window), ".build/desktop-dark")
        window.appearance = light
        app.journal.records[0].device.requestMA = Int.max
        app.journal.records[0].alias = String(repeating: "Long device label ", count: 6)
        window.setContentSize(NSSize(width: 840, height: 570))
        try write(image(window), ".build/laptop-light")

        // Stress the real layout in a separate accessibility appearance. Never
        // change the Mac's settings or include these QA windows in public media.
        app.tryLab()
        if var dense = network.inventory, let context = app.book.context {
            dense.nodes[1].name = String(repeating: "Engineering bench ", count: 4)
            for number in 17...48 {
                dense.ports?.append(.init(device: "access", name: String(number), state: "Down"))
            }
            let reading = SourceReading(environmentID: context.environmentID, sessionID: context.sessionID,
                                        date: network.clock, map: dense)
            network.display(reading, station: "access")
            guard PortFace(network.current!)?.jacks.count == 48 else { throw Failure.verification }
            window.appearance = NSAppearance(named: .accessibilityHighContrastDarkAqua)
            window.setContentSize(NSSize(width: 1100, height: 880))
            window.contentView = NSHostingView(rootView: PilotWindow(app: app).tint(.blue)
                .environment(\.sizeCategory, .accessibilityMedium))
            try await Task.sleep(nanoseconds: 350_000_000)
            try write(image(window), ".build/check-48-contrast")
        }
    }
}
