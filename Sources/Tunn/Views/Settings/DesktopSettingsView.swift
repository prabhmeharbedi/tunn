import SwiftUI

struct DesktopSettingsView: View {
    @ObservedObject var settings: AppSettings
    let overlays: OverlayWindowManager
    let theme: SettingsTheme

    var body: some View {
        if LockScreenStage.isSupported { LockScreenSettingsCard(settings: settings, stage: overlays.lockScreen, theme: theme) }
        SettingsCard(title: "Mini-Player", theme: theme) {
            Toggle("Show mini-player", isOn: $settings.miniPlayerEnabled)
            if settings.miniPlayerEnabled {
                SettingsChoiceGrid(
                    options: MiniPlayerStyle.allCases, selection: $settings.miniPlayerStyle, theme: theme, label: \.rawValue
                )
            }
        }
        SettingsCard(title: "Desktop Lyrics", theme: theme) {
            Toggle("Show lyrics on the desktop", isOn: $settings.lyricsEnabled)
            if settings.lyricsEnabled { lyricOverlayOptions }
        }
        SettingsCard(title: "Wallpaper", theme: theme) {
            Toggle("Live album wallpaper", isOn: $settings.wallpaperEnabled)
            Toggle("Hide desktop icons (⌃⌥D)", isOn: $settings.hideDesktopIcons)
            if settings.wallpaperEnabled || settings.hideDesktopIcons {
                SettingsSlider(title: "Blur", value: $settings.wallpaperBlur, range: 0...80, suffix: "pt", theme: theme)
            }
        }
        SettingsCard(title: "Full-Screen Scenes", theme: theme) {
            HStack {
                SettingsPillButton(title: "Album  ⌃⌥Space", theme: theme) { overlays.toggleFullScreen() }
                SettingsPillButton(title: "Standby  ⌃⌥L", theme: theme) { overlays.toggleStandby() }
            }
            Toggle("Clock in Standby", isOn: $settings.standbyShowClock)
            Toggle("Album and controls in Standby", isOn: $settings.standbyShowAlbum)
            Toggle("Black background in Standby", isOn: $settings.standbyMinimalBlack)
            Text("Standby is a display scene. It does not lock your Mac.")
                .font(.caption)
                .foregroundStyle(theme.ink.opacity(0.65))
        }
    }

    @ViewBuilder
    private var lyricOverlayOptions: some View {
        if settings.lyricStyle.scene == nil {
            SettingsChoiceGrid(
                options: LyricPlacement.allCases, selection: $settings.lyricPlacement, columns: 3, theme: theme, label: \.rawValue
            )
        }
        Toggle("Keep above other apps", isOn: Binding(
            get: { settings.lyricLayerMode == .floating },
            set: { settings.lyricLayerMode = $0 ? .floating : .desktop }
        ))
        if settings.lyricLayerMode == .floating, settings.lyricStyle.scene == nil {
            Toggle("Let clicks pass through", isOn: $settings.lyricsClickThrough)
            Text(settings.lyricsClickThrough ? "Turn this off to drag the lyrics anywhere." : "Drag the lyrics to move them.")
                .font(.caption)
                .foregroundStyle(theme.ink.opacity(0.65))
        }
    }
}
