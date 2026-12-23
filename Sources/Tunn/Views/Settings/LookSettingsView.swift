import SwiftUI

struct LookSettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var lyrics: LyricsService
    let theme: SettingsTheme

    private let maxLyricOffset = 15.0
    private let nudge = 0.1

    var body: some View {
        SettingsCard(title: "Theme", theme: theme) {
            SettingsChoiceGrid(
                options: AppAppearanceMode.allCases, selection: appearance, columns: 3, theme: theme,
                label: \.rawValue, icon: { $0.icon }
            )
        }
        SettingsCard(title: "Stage Layout", theme: theme) {
            SettingsChoiceGrid(
                options: StageLayoutMode.allCases, selection: $settings.stageLayout, theme: theme,
                label: \.label, icon: { $0.icon }
            )
            SettingsSlider(title: "Cover size", value: $settings.stageCoverScale, range: 0.65...1.45, suffix: "×", decimals: 2, theme: theme)
        }
        typographyCard
        syncCard
        lyricStyleCard
        if settings.stageBackdrop == .songFilm {
            FilmExportCard(films: music.films, export: music.films.export, settings: settings, music: music, theme: theme)
        }
    }

    private var appearance: Binding<AppAppearanceMode> {
        Binding(get: { settings.appearanceMode }, set: { mode in
            let wasBlack = settings.appearanceMode == .oled
            settings.appearanceMode = mode
            if mode == .oled { settings.stageBackdrop = .pureBlack }
            else if wasBlack, settings.stageBackdrop == .pureBlack { settings.stageBackdrop = .liquidSilk }
        })
    }

    private var lyricStyleCard: some View {
        SettingsCard(title: "Lyric Style", theme: theme) {
            Text(settings.lyricStyle.subtitle)
                .font(.caption)
                .foregroundStyle(theme.ink.opacity(0.65))
            styleGrid("Full picture", LyricStyle.scenes)
            styleGrid("Beside the cover", LyricStyle.columns)
        }
    }

    @ViewBuilder
    private func styleGrid(_ title: String, _ styles: [LyricStyle]) -> some View {
        Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.ink.opacity(0.8))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
            ForEach(styles) { lyricStyleButton($0) }
        }
    }

    private func lyricStyleButton(_ style: LyricStyle) -> some View {
        let active = settings.lyricStyle == style
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let fill = theme.isLight
            ? [Color(white: 0.92), theme.palette.primary.opacity(0.18)]
            : [theme.palette.deep.opacity(0.95), theme.palette.primary.opacity(0.28)]
        return Button {
            withAnimation(.easeInOut(duration: 0.22)) { settings.lyricStyle = style }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    shape.fill(LinearGradient(colors: fill, startPoint: .topLeading, endPoint: .bottomTrailing))
                    LyricStyleThumbnail(style: style, pal: theme.palette, uiInk: theme.ink)
                        .padding(.horizontal, 6)
                }
                .frame(height: 54)
                .clipShape(shape)
                .overlay(shape.stroke(active ? theme.palette.accent : theme.ink.opacity(0.10), lineWidth: active ? 1.5 : 0.8))
                .accessibilityHidden(true)
                Text(style.rawValue)
                    .font(.system(size: 10.5, weight: active ? .bold : .medium))
                    .foregroundStyle(theme.ink.opacity(active ? 1 : 0.75))
                    .lineLimit(1)
            }
            .padding(5)
            .background(active ? theme.palette.primary.opacity(0.20) : .clear, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.rawValue)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var typographyCard: some View {
        SettingsCard(title: "Lyric Text", theme: theme) {
            SettingsChoiceGrid(
                options: LyricFontChoice.allCases, selection: $settings.lyricFont, theme: theme, label: \.rawValue
            )
            SettingsSlider(title: "Size", value: $settings.lyricFontSize, range: 18...84, suffix: "pt", theme: theme)
        }
    }

    private var syncCard: some View {
        SettingsCard(title: "Lyric Timing", theme: theme) {
            Group {
                SettingsSlider(title: "Offset", value: $settings.lyricsOffsetSeconds, range: -maxLyricOffset...maxLyricOffset, suffix: "s", decimals: 1, theme: theme)
                HStack {
                    SettingsPillButton(title: "Earlier", theme: theme) {
                        settings.lyricsOffsetSeconds = min(maxLyricOffset, settings.lyricsOffsetSeconds + nudge)
                    }
                    SettingsPillButton(title: "Later", theme: theme) {
                        settings.lyricsOffsetSeconds = max(-maxLyricOffset, settings.lyricsOffsetSeconds - nudge)
                    }
                    SettingsPillButton(title: "Reset", theme: theme) { settings.lyricsOffsetSeconds = 0 }
                }
                Text("Saved for this song. Higher values show lyrics earlier.")
                    .font(.caption)
                    .foregroundStyle(theme.ink.opacity(0.65))
            }
            HStack {
                Text(lyrics.statusMessage).font(.caption).foregroundStyle(theme.ink.opacity(0.65))
                Spacer()
                SettingsPillButton(title: "Reload", theme: theme) {
                    lyrics.fetchLyrics(for: music.currentTrack, refresh: true)
                }
                .disabled(lyrics.isLoading)
            }
        }
        .disabled(music.currentTrack.source == .none)
    }
}
