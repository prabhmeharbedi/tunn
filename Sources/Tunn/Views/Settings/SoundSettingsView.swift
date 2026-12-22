import SwiftUI

struct SoundSettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var audio: AudioSyncEngine
    let theme: SettingsTheme

    var body: some View {
        SettingsCard(title: "Audio FX", theme: theme) {
            SettingsChoiceGrid(
                options: AudioFXPreset.allCases, selection: preset, theme: theme,
                label: \.label, detail: { $0.subtitle }
            )
            if settings.audioFXEnabled {
                Label(audio.statusDetail, systemImage: audio.status == .fxActive ? "waveform" : "info.circle")
                    .font(.caption)
                    .foregroundStyle(theme.ink.opacity(0.75))
                if audio.status == .silentPermissionSuspected {
                    HStack {
                        SettingsPillButton(title: "Open Settings", theme: theme) { PrivacySettings.audioCapture.open() }
                        SettingsPillButton(title: "Reconnect", theme: theme) { audio.reconnect() }
                    }
                }
            }
            Text("Only your music player is affected. Calls and other apps keep their normal sound.")
                .font(.caption)
                .foregroundStyle(theme.ink.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
        }
        if settings.audioFXEnabled {
            SettingsCard(title: "Fine Tuning", theme: theme) {
                SettingsSlider(title: "Pitch", value: custom(\.fxPitchCents), range: -600...600, suffix: "¢", theme: theme)
                SettingsSlider(title: "Reverb", value: custom(\.fxReverbWet), range: 0...100, suffix: "%", theme: theme)
                SettingsSlider(title: "Echo", value: custom(\.fxDelayWet), range: 0...80, suffix: "%", theme: theme)
                Toggle("Move sound left and right", isOn: $settings.fxSpatial8DEnabled)
            }
            equalizer
        }
    }

    private var preset: Binding<AudioFXPreset> {
        Binding(get: { settings.audioFXPreset }, set: { settings.applyAudioPreset($0) })
    }

    /// Editing any value by hand turns the current preset into a custom one.
    private func custom(_ path: ReferenceWritableKeyPath<AppSettings, Float>) -> Binding<Double> {
        Binding(
            get: { Double(settings[keyPath: path]) },
            set: {
                settings[keyPath: path] = Float($0)
                settings.audioFXPreset = .custom
            }
        )
    }

    private var equalizer: some View {
        SettingsCard(title: "Equalizer", theme: theme) {
            HStack(spacing: 3) {
                ForEach(AppSettings.eqLabels.indices, id: \.self) { band in
                    VStack(spacing: 4) {
                        Slider(value: gain(band), in: -12...12)
                            .frame(width: 100)
                            .rotationEffect(.degrees(-90))
                            .frame(width: 24, height: 100)
                            .accessibilityLabel("\(AppSettings.eqLabels[band]) hertz")
                            .accessibilityValue(String(format: "%.0f decibels", settings.eqBands[band]))
                        Text(AppSettings.eqLabels[band])
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(theme.ink.opacity(0.65))
                            .accessibilityHidden(true)
                    }
                }
            }
            SettingsPillButton(title: "Reset equalizer", theme: theme) {
                settings.eqBands = Array(repeating: 0, count: AppSettings.eqFrequencies.count)
                settings.audioFXPreset = .custom
            }
        }
    }

    private func gain(_ band: Int) -> Binding<Double> {
        Binding(
            get: { Double(settings.eqBands[band]) },
            set: {
                settings.eqBands[band] = Float($0)
                settings.audioFXPreset = .custom
            }
        )
    }
}
