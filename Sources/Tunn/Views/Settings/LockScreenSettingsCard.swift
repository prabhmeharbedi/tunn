import SwiftUI

struct LockScreenSettingsCard: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var stage: LockScreenStage
    let theme: SettingsTheme

    var body: some View {
        SettingsCard(title: "Lock Screen", theme: theme) {
            Toggle("Lyrics on the lock screen", isOn: $settings.lockScreenEnabled)
            if settings.lockScreenEnabled {
                SettingsChoiceGrid(
                    options: LockScreenBackdrop.allCases, selection: $settings.lockScreenBackdrop, columns: 3, theme: theme, label: \.rawValue
                )
                Toggle("Song and buttons in the corner", isOn: $settings.lockScreenControls)
                HStack {
                    SettingsPillButton(title: stage.isPreviewing ? "Showing…" : "Preview", theme: theme) { stage.preview() }
                    SettingsPillButton(title: "Lock Now  ⌃⌥L", theme: theme) { _ = stage.lockMac() }
                }
            }
            Text("Your Mac locks as usual. Press a key or move the pointer and the lyrics step aside for your password.")
                .font(.caption)
                .foregroundStyle(theme.ink.opacity(0.65))
        }
    }
}
