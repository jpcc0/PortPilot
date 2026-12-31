import SwiftUI

private struct AppearanceKey: EnvironmentKey {
    static let defaultValue = AppearanceTreatment(.solid, reduceTransparency: false, increaseContrast: false, reduceMotion: false)
}

extension EnvironmentValues {
    var portPilotTreatment: AppearanceTreatment {
        get { self[AppearanceKey.self] }
        set { self[AppearanceKey.self] = newValue }
    }
}

private struct AppearanceRoot: ViewModifier {
    @ObservedObject var preferences: AppearancePreferences
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let treatment = AppearanceTreatment(preferences.material, reduceTransparency: reduceTransparency,
                                            increaseContrast: contrast == .increased, reduceMotion: reduceMotion)
        return content
            .environment(\.portPilotTreatment, treatment)
            .background {
                if treatment.finish == .opaque {
                    surface.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .onAppear { preferences.color.apply() }
            // The captured preferences can belong to the previous session.
            .onChange(of: preferences.color) { color in color.apply() }
    }
}

enum AppearanceToolbar {
    case primary, secondary
}

extension View {
    /// Use app.appearance inside the observed window or popover body so a
    /// switch into or out of a sample also switches the preference source.
    func portPilotAppearance(_ preferences: AppearancePreferences) -> some View {
        modifier(AppearanceRoot(preferences: preferences))
    }

    /// Apply once to a group of plain controls, after sizing it. Leave system
    /// toolbar items, the title-bar drag region and data surfaces unmodified.
    func portPilotToolbar(_ role: AppearanceToolbar = .primary) -> some View {
        background {
            AppearanceBackdrop(radius: role == .primary ? 16 : 9)
        }
    }

    func portPilotSidebarSelection(_ selected: Bool) -> some View {
        background {
            if selected { AppearanceBackdrop(radius: 7, selection: true) }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Only the decoration changes identity. Controls keep their layout, focus,
/// shortcuts and hit testing across both material and accessibility changes.
private struct AppearanceBackdrop: View {
    let radius: CGFloat
    var selection = false
    @Environment(\.portPilotTreatment) private var treatment
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: radius) }

    @ViewBuilder private var fill: some View {
        if treatment.finish == .opaque {
            shape.fill(panel)
        } else {
            #if PORTPILOT_HAS_GLASS
            if #available(macOS 26.0, *), treatment.finish == .glass {
                Color.clear.glassEffect(.regular, in: shape)
            } else {
                shape.fill(.regularMaterial)
            }
            #else
            shape.fill(.regularMaterial)
            #endif
        }
    }

    var body: some View {
        fill.overlay {
            if treatment.increaseContrast {
                shape.strokeBorder(Color.primary, lineWidth: 2)
            } else if selection {
                shape.strokeBorder(Color.accentColor)
            } else if treatment.finish != .glass {
                shape.strokeBorder(Color(nsColor: .separatorColor))
            }
        }
        .transaction { transaction in
            if treatment.reduceMotion {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct AppearanceSection: View {
    @ObservedObject var preferences: AppearancePreferences
    @Environment(\.portPilotTreatment) private var treatment
    @State private var previewIndex = 0

    var body: some View {
        Section("Appearance") {
            Picker("Material", selection: $preferences.material) {
                Text("Liquid Glass").tag(AppearanceMaterial.liquidGlass)
                Text("Solid").tag(AppearanceMaterial.solid)
            }.pickerStyle(.segmented)
            Picker("Color", selection: $preferences.color) {
                Text("System").tag(AppearanceColor.system)
                Text("Light").tag(AppearanceColor.light)
                Text("Dark").tag(AppearanceColor.dark)
            }.pickerStyle(.segmented)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Text("Preview")
                    preview
                    Spacer(minLength: 0)
                    Button("Restore defaults") { preferences.restoreDefaults() }
                        .accessibilityLabel("Restore appearance defaults")
                        .help("Restore Liquid Glass and System color for PortPilot")
                }
                if let explanation = treatment.explanation {
                    Text(explanation).font(.callout).foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if preferences.temporary {
                    Text("Appearance changes in this preview won’t be saved.")
                        .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var preview: some View {
        let rooms = Workspace.allCases
        let room = rooms[previewIndex]
        return HStack(spacing: 0) {
            Button { previewIndex = (previewIndex + rooms.count - 1) % rooms.count } label: {
                Image(systemName: "chevron.left").frame(width: 32, height: 32).contentShape(Rectangle())
            }.accessibilityLabel("Previous preview").accessibilityValue(room.rawValue).help("Previous preview")
            Label { Text(room.rawValue) } icon: {
                Image(systemName: room.symbol).foregroundColor(.accentColor)
            }.font(.callout.weight(.medium)).frame(width: 124)
            Button { previewIndex = (previewIndex + 1) % rooms.count } label: {
                Image(systemName: "chevron.right").frame(width: 32, height: 32).contentShape(Rectangle())
            }.accessibilityLabel("Next preview").accessibilityValue(room.rawValue).help("Next preview")
        }
        .buttonStyle(.plain)
        .portPilotToolbar()
    }
}
