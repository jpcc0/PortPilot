import AppKit
import Combine

enum AppearanceMaterial: String {
    case liquidGlass, solid
}

enum AppearanceColor: String {
    case system, light, dark

    var name: NSAppearance.Name? {
        switch self {
        case .system: return nil
        case .light: return .aqua
        case .dark: return .darkAqua
        }
    }

    /// AppKit propagates the override to all inheriting windows. Removing it
    /// lets the app follow the Mac's live appearance again.
    @MainActor func apply() {
        guard NSApp.appearance?.name != name else { return }
        NSApp.appearance = name.flatMap { NSAppearance(named: $0) }
    }
}

/// Only a live, persistent session uses the app domain. The sample can
/// preview either appearance without reading or overwriting live choices.
final class AppearancePreferences: ObservableObject {
    #if TESTING
    fileprivate static let live = AppearancePreferences(defaults: nil)
    #else
    fileprivate static let live = AppearancePreferences(defaults: .standard)
    #endif
    fileprivate static let sample = AppearancePreferences(defaults: nil)

    static let materialKey = "com.jpcc0.PortPilot.appearance.material"
    static let colorKey = "com.jpcc0.PortPilot.appearance.color"
    private let defaults: UserDefaults?
    var temporary: Bool { defaults == nil }

    @Published var material: AppearanceMaterial {
        didSet { defaults?.set(material == .liquidGlass ? nil : material.rawValue, forKey: Self.materialKey) }
    }
    @Published var color: AppearanceColor {
        didSet { defaults?.set(color == .system ? nil : color.rawValue, forKey: Self.colorKey) }
    }

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        material = AppearanceMaterial(rawValue: defaults?.string(forKey: Self.materialKey) ?? "") ?? .liquidGlass
        color = AppearanceColor(rawValue: defaults?.string(forKey: Self.colorKey) ?? "") ?? .system
    }

    func restoreDefaults() {
        material = .liquidGlass
        color = .system
    }
}

extension Pilot {
    var appearance: AppearancePreferences { demo || transient ? .sample : .live }
}

/// Re-evaluate on accessibility changes. The effective material never feeds
/// back into the user's stored preference.
struct AppearanceTreatment: Equatable {
    enum Finish { case glass, regularMaterial, opaque }
    let finish: Finish
    let explanation: String?
    let increaseContrast: Bool
    let reduceMotion: Bool

    #if PORTPILOT_HAS_GLASS
    static let builtWithGlass = true
    #else
    static let builtWithGlass = false
    #endif
    static var runtimeSupportsGlass: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    init(_ material: AppearanceMaterial, reduceTransparency: Bool, increaseContrast: Bool, reduceMotion: Bool,
         builtWithGlass: Bool = Self.builtWithGlass, runtimeSupportsGlass: Bool = Self.runtimeSupportsGlass) {
        self.increaseContrast = increaseContrast
        self.reduceMotion = reduceMotion
        if material == .solid {
            finish = .opaque
            explanation = nil
        } else if reduceTransparency || increaseContrast {
            finish = .opaque
            if reduceTransparency && increaseContrast {
                explanation = "Reduce Transparency and Increase Contrast are on. PortPilot uses solid backgrounds."
            } else {
                let setting = reduceTransparency ? "Reduce Transparency" : "Increase Contrast"
                explanation = "PortPilot uses solid backgrounds while \(setting) is on."
            }
        } else if !runtimeSupportsGlass {
            finish = .regularMaterial
            explanation = "PortPilot uses standard material on versions of macOS before 26."
        } else if !builtWithGlass {
            finish = .regularMaterial
            explanation = "This build uses standard macOS material in place of Liquid Glass."
        } else {
            finish = .glass
            explanation = nil
        }
    }
}
