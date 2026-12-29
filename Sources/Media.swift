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
    static func run(_ delegate: PilotDelegate) throws {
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
        try gif(frames)
        let menu = NSWindow(contentViewController: NSHostingController(rootView: QuickView(app: app)))
        menu.isReleasedWhenClosed = false
        menu.setFrameOrigin(window.frame.origin)
        menu.appearance = light
        menu.orderFront(nil)
        try write(image(menu, contentOnly: true), "docs/media/menu-bar")
        menu.close()

        // Never inspect local links, preferences or services during capture.
        guard app.demo else { throw Failure.verification }
        frames.removeAll()
        app.openNetwork()
        let network = app.network
        guard network.sample, network.focus == "access" else { throw Failure.verification }
        try frame(2.6, "network-topology")
        network.focus = "core"
        try frame(1.8)
        network.focus = "gw"
        try frame(1.5)
        network.page = .services
        try frame(1.6, "network-services")
        network.approve("Studio network")
        try frame(1.4)
        network.example(true)
        guard network.differences.count >= 5 else { throw Failure.verification }
        try frame(3.6, "network-compare")
        try gif(frames, name: "network")
        window.appearance = dark
        window.setContentSize(NSSize(width: 840, height: 570))
        try write(image(window), ".build/network-dark")
        network.page = .map
        try write(image(window), ".build/network-small")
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
    }
}
