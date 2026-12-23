import SwiftUI

/// First launch. Explains each macOS permission before anything triggers its prompt.
struct OnboardingView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    let onFinish: () -> Void

    private let theme = SettingsTheme(palette: .default, isLight: false)
    private var isConnected: Bool { [music.spotifyStatus, music.appleMusicStatus].contains(.connected) }

    var body: some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Welcome to Tunn")
                        .font(.system(size: 28, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Lyrics, light and artwork that move with your music.")
                        .foregroundStyle(.white.opacity(0.72))
                }
                SettingsCard(title: "Connect Your Player", theme: theme) {
                    ForEach(PlayerApp.all) { player in
                        PlayerConnectionRow(player: player, music: music, theme: theme)
                    }
                    caption("macOS asks for permission to control the player. Tunn uses it to read the current song and to play, pause and skip.")
                }
                SettingsCard(title: "Move With the Beat", theme: theme) {
                    Toggle("Follow the beat", isOn: $settings.beatSyncEnabled)
                        .toggleStyle(SettingsToggleStyle())
                    caption("macOS asks for System Audio Recording. Sound is analyzed on this Mac and never saved or sent anywhere.")
                }
                if LockScreenStage.isSupported {
                    SettingsCard(title: "Take Over the Lock Screen", theme: theme) {
                        Toggle("Lyrics on the lock screen", isOn: $settings.lockScreenEnabled)
                            .toggleStyle(SettingsToggleStyle())
                        caption("Lock your Mac while a song plays and the lyrics carry on. Touch any key and they make way for your password.")
                    }
                }
                Button(action: onFinish) {
                    Text(isConnected ? "Start Tunn" : "Continue without a player")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color(red: 0.16, green: 0.40, blue: 0.82), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                caption("You can change all of this later in Settings.")
            }
            .foregroundStyle(.white)
            .padding(28)
            .frame(maxWidth: 480)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityAddTraits(.isModal)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.white.opacity(0.68))
            .fixedSize(horizontal: false, vertical: true)
    }
}
