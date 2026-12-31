import AppKit
import Combine
import SwiftUI

enum AppearanceTests {
    @MainActor static func run() {
        let domain = "com.jpcc0.PortPilot.Tests.Appearance." + UUID().uuidString
        let otherDomain = domain + ".other"
        let defaults = UserDefaults(suiteName: domain)!
        let other = UserDefaults(suiteName: otherDomain)!
        defer {
            defaults.removePersistentDomain(forName: domain)
            other.removePersistentDomain(forName: otherDomain)
        }
        let materialKey = AppearancePreferences.materialKey
        let colorKey = AppearancePreferences.colorKey
        let first = AppearancePreferences(defaults: defaults)
        precondition(first.material == .liquidGlass && first.color == .system && first.color.name == nil)
        precondition(defaults.object(forKey: materialKey) == nil && defaults.object(forKey: colorKey) == nil)

        defaults.set("unknown", forKey: materialKey)
        defaults.set(["dark"], forKey: colorKey)
        let invalid = AppearancePreferences(defaults: defaults)
        precondition(invalid.material == .liquidGlass && invalid.color == .system)
        defaults.set("solid", forKey: materialKey)
        defaults.set("unknown", forKey: colorKey)
        defaults.set(30, forKey: "retention")
        let prefs = AppearancePreferences(defaults: defaults)
        precondition(prefs.material == .solid && prefs.color == .system)
        var colors = [AppearanceColor]()
        let observer = prefs.$color.sink { colors.append($0) }
        defer { observer.cancel() }
        prefs.color = .light
        precondition(prefs.color.name == .aqua)
        prefs.material = .liquidGlass
        prefs.color = .dark
        precondition(prefs.color.name == .darkAqua)
        prefs.material = .solid
        let reopened = AppearancePreferences(defaults: UserDefaults(suiteName: domain))
        precondition(reopened.material == .solid && reopened.color == .dark)
        let independent = AppearancePreferences(defaults: other)
        precondition(independent.material == .liquidGlass && independent.color == .system)
        independent.color = .light
        prefs.restoreDefaults()
        precondition(colors == [.system, .light, .dark, .system])
        precondition(defaults.object(forKey: materialKey) == nil && defaults.object(forKey: colorKey) == nil)
        let restored = AppearancePreferences(defaults: defaults)
        precondition(restored.material == .liquidGlass && restored.color == .system)
        precondition(defaults.integer(forKey: "retention") == 30)
        precondition(AppearancePreferences(defaults: other).color == .light)

        let model = Pilot()
        let live = model.appearance
        precondition(live.temporary) // TESTING must never use the app domain.
        model.demo = true
        let sample = model.appearance
        precondition(sample.temporary && sample !== live)
        sample.color = .dark
        sample.material = .solid
        model.demo = false
        precondition(model.appearance === live && live.material == .liquidGlass && live.color == .system)
        sample.restoreDefaults()
        model.start(demonstration: true, temporary: true)
        model.demo = false // Check the temporary-session guard without starting live monitoring.
        precondition(model.appearance === sample)
        model.stop()

        for sdk in [false, true] {
            for runtime in [false, true] {
                func decision(_ material: AppearanceMaterial, transparency: Bool = false,
                              contrast: Bool = false, motion: Bool = false) -> AppearanceTreatment {
                    AppearanceTreatment(material, reduceTransparency: transparency, increaseContrast: contrast,
                                        reduceMotion: motion, builtWithGlass: sdk, runtimeSupportsGlass: runtime)
                }
                let normal = decision(restored.material)
                precondition(normal.finish == (sdk && runtime ? .glass : .regularMaterial))
                precondition((normal.explanation == nil) == (sdk && runtime))
                let still = decision(.liquidGlass, motion: true)
                precondition(still.reduceMotion && !normal.reduceMotion && still.finish == normal.finish)
                precondition(decision(.solid, contrast: true).increaseContrast)
                for override in [decision(.liquidGlass, transparency: true), decision(.liquidGlass, contrast: true),
                                 decision(.liquidGlass, transparency: true, contrast: true)] {
                    precondition(override.finish == .opaque && override.explanation != nil)
                }
                precondition(decision(.solid).finish == .opaque && decision(.solid, contrast: true).explanation == nil)
                precondition(restored.material == .liquidGlass && decision(restored.material) == normal)
            }
        }
        let current = AppearanceTreatment(.liquidGlass, reduceTransparency: false, increaseContrast: false, reduceMotion: false)
        #if PORTPILOT_HAS_GLASS
        if #available(macOS 26.0, *) { precondition(current.finish == .glass) }
        else { precondition(current.finish == .regularMaterial) }
        #else
        precondition(current.finish == .regularMaterial)
        #endif
        if let expected = ProcessInfo.processInfo.environment["PORTPILOT_EXPECT_FINISH"] {
            precondition(String(describing: current.finish) == expected,
                         "Expected \(expected) but got \(current.finish). Check SwiftUI SDK support and the build probe.")
        }
        print("PASS appearance defaults, suite isolation, live changes, restore, accessibility and availability (\(current.finish))")
        if CommandLine.arguments.contains("--appearance-check") { checkWindow() }
    }

    /// Optional WindowServer check. Switch preference sources with the same
    /// Settings window open. Neither session starts monitoring or uses disk.
    @MainActor private static func checkWindow() {
        let application = NSApplication.shared
        let original = application.appearance
        let model = Pilot()
        let live = model.appearance
        model.demo = true
        let sample = model.appearance
        precondition(live.temporary && sample.temporary)
        live.color = .dark
        sample.color = .light
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(app: model)))
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.setFrameOrigin(NSPoint(x: -32000, y: -32000))
        window.orderFront(nil)
        defer {
            window.close()
            live.restoreDefaults()
            sample.restoreDefaults()
            application.appearance = original
        }
        func expect(_ color: AppearanceColor) {
            let deadline = Date().addingTimeInterval(3)
            repeat { Media.settle() } while application.appearance?.name != color.name && Date() < deadline
            precondition(application.appearance?.name == color.name)
            precondition(window.effectiveAppearance.name == application.effectiveAppearance.name)
        }
        expect(.light)
        precondition(window.contentView?.bounds.size == NSSize(width: 530, height: 604))
        model.demo = false
        expect(.dark)
        model.demo = true
        expect(.light)
        sample.restoreDefaults()
        expect(.system)
        print("PASS Settings window size, preference source changes and System color inheritance")
    }
}
