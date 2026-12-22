import SwiftUI

/// Under the cover when there is nothing to sing along to: says why, and offers the one step that helps.
struct StageNotice: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var lyrics: LyricsService

    private var theme: SettingsTheme {
        SettingsTheme(palette: settings.effectivePalette(from: music.palette),
                      isLight: settings.appearanceMode == .light && !settings.stageBackdrop.isAlwaysDark)
    }

    private var blocked: PlayerApp? {
        PlayerApp.all.first { ($0.source == .spotify ? music.spotifyStatus : music.appleMusicStatus) == .permissionDenied }
    }

    private var installed: [PlayerApp] {
        PlayerApp.all.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
    }

    var body: some View {
        VStack(spacing: 12) {
            if music.currentTrack.source == .none {
                if let blocked {
                    text("macOS does not let Tunn see what \(blocked.name) is playing.")
                    SettingsPillButton(title: "Allow in System Settings", theme: theme) { PrivacySettings.automation.open() }
                } else {
                    HStack {
                        ForEach(installed) { player in
                            SettingsPillButton(title: "Open \(player.name)", theme: theme) { MusicMonitor.openPlayer(bundleID: player.bundleID) }
                        }
                    }
                }
            } else if lyrics.lines.isEmpty, !lyrics.isLoading {
                text(lyrics.statusMessage)
                SettingsPillButton(title: "Look Again", theme: theme) { lyrics.fetchLyrics(for: music.currentTrack, refresh: true) }
            }
        }
    }

    private func text(_ message: String) -> some View {
        Text(message).font(.system(size: 14, weight: .medium)).foregroundStyle(theme.ink.opacity(0.72)).multilineTextAlignment(.center)
    }
}
