import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case look = "Look"
    case glow = "Glow"
    case sound = "Sound"
    case desktop = "Desktop"
    case party = "Party"
    case app = "App"

    var id: String { rawValue }
}

struct SettingsDrawerView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var lyrics: LyricsService
    @ObservedObject var audio: AudioSyncEngine
    let overlays: OverlayWindowManager
    let updates: UpdateChecker
    let isLightUI: Bool

    @State private var tab: SettingsTab = .look

    private var theme: SettingsTheme {
        SettingsTheme(palette: settings.effectivePalette(from: music.palette), isLight: isLightUI)
    }

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    switch tab {
                    case .look: LookSettingsView(settings: settings, music: music, lyrics: lyrics, theme: theme)
                    case .glow: GlowSettingsView(settings: settings, theme: theme)
                    case .sound: SoundSettingsView(settings: settings, audio: audio, theme: theme)
                    case .desktop: DesktopSettingsView(settings: settings, overlays: overlays, theme: theme)
                    case .party: PartySettingsView(settings: settings, party: overlays.party, hue: overlays.party.hue, theme: theme)
                    case .app: GeneralSettingsView(settings: settings, music: music, audio: audio, updates: updates, theme: theme)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 22)
            }
        }
        .toggleStyle(SettingsToggleStyle())
        .tint(theme.palette.primary)
        .liquidGlassCard(cornerRadius: 26, tint: background, interactive: false)
        .padding(.vertical, 14)
        .padding(.trailing, 14)
    }

    private var background: Color {
        if settings.appearanceMode == .oled { return .black.opacity(0.76) }
        return isLightUI ? .white.opacity(0.42) : theme.palette.deep.opacity(0.45)
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(SettingsTab.allCases) { item in
                let active = tab == item
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { tab = item }
                } label: {
                    Text(item.rawValue)
                        .font(.system(size: 11.5, weight: active ? .bold : .medium))
                        .foregroundStyle(theme.ink.opacity(active ? 1 : 0.68))
                        .lineLimit(1)
                        .fixedSize()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(active ? theme.selection : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .background(theme.control, in: Capsule())
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }
}
