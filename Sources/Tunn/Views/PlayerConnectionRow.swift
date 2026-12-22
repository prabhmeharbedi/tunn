import SwiftUI

struct PlayerApp: Identifiable {
    let name: String
    let bundleID: String
    let source: MusicSource

    var id: String { bundleID }

    static let all = [
        PlayerApp(name: "Spotify", bundleID: "com.spotify.client", source: .spotify),
        PlayerApp(name: "Apple Music", bundleID: "com.apple.Music", source: .appleMusic)
    ]
}

/// Shows one player's connection and the single next step that would fix it.
struct PlayerConnectionRow: View {
    let player: PlayerApp
    @ObservedObject var music: MusicMonitor
    let theme: SettingsTheme

    private var status: AutomationStatus {
        player.source == .spotify ? music.spotifyStatus : music.appleMusicStatus
    }

    var body: some View {
        HStack {
            Image(systemName: status == .connected ? "checkmark.circle.fill" : "music.note")
                .foregroundStyle(status == .connected ? Color.green : theme.ink.opacity(0.5))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(player.name)
                Text(status.rawValue).font(.caption).foregroundStyle(theme.ink.opacity(0.65))
            }
            Spacer()
            switch status {
            case .connected:
                EmptyView()
            case .notRunning:
                SettingsPillButton(title: "Open", theme: theme) { MusicMonitor.openPlayer(bundleID: player.bundleID) }
                SettingsPillButton(title: "Connect", theme: theme, action: connect)
            case .permissionDenied:
                SettingsPillButton(title: "Open Settings", theme: theme) { PrivacySettings.automation.open() }
                SettingsPillButton(title: "Retry", theme: theme, action: connect)
            case .unknown:
                SettingsPillButton(title: "Connect", theme: theme, action: connect)
            }
        }
    }

    private func connect() {
        if player.source == .spotify { music.testSpotifyPermission() } else { music.testAppleMusicPermission() }
    }
}
