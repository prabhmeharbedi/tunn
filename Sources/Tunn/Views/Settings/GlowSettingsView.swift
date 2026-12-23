import SwiftUI
import AppKit

struct GlowSettingsView: View {
    @ObservedObject var settings: AppSettings
    let theme: SettingsTheme

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SettingsCard(title: "Edge Light", theme: theme) {
            Toggle("Edge light (⌃⌥E)", isOn: $settings.edgeLightEnabled)
            if settings.edgeLightEnabled {
                Toggle("Glow around the whole screen", isOn: $settings.wholeScreenEdgeLight)
            }
        }
        if settings.edgeLightEnabled {
            if settings.wholeScreenEdgeLight && NSScreen.screens.count > 1 { displaysCard }
            styleCard
            shapeCard
        }
        SettingsCard(title: "Beat Reactivity", theme: theme) {
            Toggle("Follow the beat", isOn: $settings.beatSyncEnabled)
            SettingsSlider(title: "Sensitivity", value: $settings.beatSensitivity, range: 0.4...2.5, suffix: "×", decimals: 1, theme: theme)
                .disabled(!settings.beatSyncEnabled)
            if reduceMotion {
                Text("Reduce Motion is on in macOS, so beat flashes are turned off.")
                    .font(.caption)
                    .foregroundStyle(theme.ink.opacity(0.65))
            }
        }
        paletteCard
    }

    private var displaysCard: some View {
        SettingsCard(title: "Displays", theme: theme) {
            ForEach(NSScreen.screens, id: \.self) { screen in
                let id = OverlayWindowManager.displayID(for: screen)
                Toggle(screen.localizedName, isOn: Binding(
                    get: { settings.isDisplayEnabled(id) },
                    set: { settings.setDisplay(id, enabled: $0) }
                ))
            }
        }
    }

    private var styleCard: some View {
        SettingsCard(title: "Light Style", theme: theme) {
            SettingsChoiceGrid(
                options: EdgeLightStyle.allCases, selection: $settings.edgeStyle, theme: theme,
                label: \.rawValue, detail: { $0.subtitle }
            )
            if settings.edgeStyle == .strobeRush && !reduceMotion {
                Label("Contains fast flashes. Avoid this style if you are sensitive to flashing light.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var shapeCard: some View {
        SettingsCard(title: "Shape", theme: theme) {
            SettingsSlider(title: "Intensity", value: percent($settings.edgeOpacity), range: 20...100, suffix: "%", theme: theme)
            SettingsSlider(title: "Thickness", value: $settings.edgeThickness, range: 8...70, suffix: "pt", theme: theme)
            // The neon tube is always crisp.
            if settings.edgeStyle != .neon {
                SettingsSlider(title: "Softness", value: $settings.edgeBlur, range: 0...60, suffix: "pt", theme: theme)
            }
            SettingsSlider(title: "Speed", value: $settings.edgeSpeed, range: 0.2...3, suffix: "×", decimals: 1, theme: theme)
        }
    }

    private var paletteCard: some View {
        SettingsCard(title: "Colors", theme: theme) {
            Toggle("Use my own colors", isOn: $settings.useCustomPalette)
            if settings.useCustomPalette {
                ColorPicker("Primary", selection: color($settings.customPrimaryHex), supportsOpacity: false)
                ColorPicker("Secondary", selection: color($settings.customSecondaryHex), supportsOpacity: false)
            } else {
                Text("Colors come from the album cover.")
                    .font(.caption)
                    .foregroundStyle(theme.ink.opacity(0.65))
            }
        }
    }

    private func color(_ hex: Binding<String>) -> Binding<Color> {
        Binding(get: { Color(hex: hex.wrappedValue) ?? .blue }, set: { hex.wrappedValue = $0.toHex() })
    }

    private func percent(_ value: Binding<Double>) -> Binding<Double> {
        Binding(get: { value.wrappedValue * 100 }, set: { value.wrappedValue = $0 / 100 })
    }
}
