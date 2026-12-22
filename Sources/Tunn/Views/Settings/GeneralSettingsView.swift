import SwiftUI

struct GeneralSettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var audio: AudioSyncEngine
    let theme: SettingsTheme

    @State private var opensAtLogin = LoginItem.isEnabled
    @State private var loginError: String?
    @State private var query = ""

    var body: some View {
        SettingsCard(title: "General", theme: theme) {
            Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: setLoginItem))
            if let loginError {
                Text(loginError).font(.caption).foregroundStyle(.orange)
            }
            Toggle("Keep the screen awake while music plays", isOn: $settings.keepScreenAwake)
            Toggle("Show album art in the Dock", isOn: $settings.dockAlbumIconEnabled)
        }
        connections
        search
        SettingsCard(title: "Keyboard", theme: theme) {
            ForEach(PlayerCommand.allCases, id: \.self) { command in
                HStack {
                    Text(command.title)
                    Spacer()
                    Text(command.keys)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(theme.control, in: RoundedRectangle(cornerRadius: 6))
                }
                .accessibilityElement(children: .combine)
            }
            Text("These work while a Tunn window is in front.")
                .font(.caption).foregroundStyle(theme.ink.opacity(0.65))
        }
        SettingsCard(title: "About", theme: theme) {
            Text("Tunn \(AppInfo.version)")
            Text("No account, no analytics. Song details are sent to the lyrics and artwork services you use. Audio never leaves this Mac.")
                .font(.caption)
                .foregroundStyle(theme.ink.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func setLoginItem(_ enabled: Bool) {
        do {
            try LoginItem.set(enabled)
            loginError = enabled && LoginItem.needsApproval
                ? "Allow Tunn in System Settings → General → Login Items to finish." : nil
        } catch {
            loginError = "macOS could not change this. Try System Settings → General → Login Items."
        }
        opensAtLogin = LoginItem.isEnabled
    }

    private var connections: some View {
        SettingsCard(title: "Connections", theme: theme) {
            ForEach(PlayerApp.all) { player in
                PlayerConnectionRow(player: player, music: music, theme: theme)
            }
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Live audio")
                    Text(audio.statusDetail)
                        .font(.caption)
                        .foregroundStyle(theme.ink.opacity(0.65))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if audio.status == .silentPermissionSuspected || audio.status == .error {
                    SettingsPillButton(title: "Open Settings", theme: theme) { PrivacySettings.audioCapture.open() }
                }
                SettingsPillButton(title: "Reconnect", theme: theme) { audio.reconnect() }
            }
        }
    }

    private var search: some View {
        SettingsCard(title: "Find a Song", theme: theme) {
            HStack(spacing: 8) {
                TextField("Song or artist", text: $query)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(theme.control, in: Capsule())
                    .onSubmit { music.searchCatalog(query: query) }
                SettingsPillButton(title: "Search", theme: theme) { music.searchCatalog(query: query) }
            }
            if music.isSearchingCatalog { ProgressView().controlSize(.small) }
            ForEach(music.catalogResults.prefix(5)) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.caption.weight(.semibold)).lineLimit(1)
                        Text(item.artist).font(.caption2).foregroundStyle(theme.ink.opacity(0.65)).lineLimit(1)
                    }
                    Spacer()
                    SettingsPillButton(title: "Spotify", theme: theme) { music.openInSpotify(item) }
                    SettingsPillButton(title: "Music", theme: theme) { music.openInAppleMusic(item) }
                }
            }
        }
    }
}
