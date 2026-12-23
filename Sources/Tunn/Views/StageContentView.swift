import SwiftUI

/// Sizes for the cover and lyrics on a stage of any shape. The two are placed as one centered group.
struct StageMetrics: Equatable {
    let isPortrait: Bool
    let coverSize: CGFloat
    let coverColumn: CGFloat
    let soloCover: CGFloat
    let lyricColumn: CGFloat
    let spacing: CGFloat
    /// Moves the group right by the room that short lines leave empty, so what is seen is centered.
    let nudge: CGFloat

    /// Space under the cover for the title and the spectrum.
    private static let captionHeight: CGFloat = 170

    static func isPortrait(_ size: CGSize) -> Bool { size.height > size.width * 1.02 }

    static func textScale(for size: CGSize) -> CGFloat {
        let reference = isPortrait(size) ? min(size.width * 0.92, size.height * 0.52) : min(size.height * 0.88, size.width * 0.56)
        return max(0.78, min(1.55, reference / 680))
    }

    /// - Parameter lyrics: the widths the song's lines need, without the room for their glow.
    init(size: CGSize, coverScale: CGFloat, isVinyl: Bool, lyrics: LyricWidths) {
        isPortrait = Self.isPortrait(size)
        let tallestCover = max(140, size.height - Self.captionHeight)
        let base = isPortrait ? min(size.width * 0.5, size.height * 0.30) : min(size.height * (isVinyl ? 0.52 : 0.56), size.width * (isVinyl ? 0.26 : 0.30))
        let cover = min(tallestCover, isPortrait ? size.height * 0.36 : size.width * 0.34, max(140, base * coverScale))
        let columnRatio: CGFloat = isVinyl ? 1.48 : 1.12
        coverSize = cover
        coverColumn = cover * columnRatio
        let solo = isPortrait ? min(size.height * 0.5, size.width * 0.72) : min(size.height * 0.56, size.width * 0.40)
        soloCover = min(tallestCover, size.width * 0.8, max(160, solo * coverScale))
        let glow = LyricMetrics.glowInset
        let gap = max(56, min(120, size.width * 0.04))
        spacing = isPortrait ? max(20, size.height * 0.03) : gap - glow
        // On a very wide screen the cover and lyrics stay together in the middle instead of spreading to the edges.
        let widestGroup = min(size.width, max(size.width * 0.72, size.height * 1.85))
        let room = isPortrait ? size.width : widestGroup - coverColumn - spacing
        lyricColumn = max(220, min(room, lyrics.column + glow * 2))
        let emptyRight = max(0, lyricColumn - glow - lyrics.typical)
        let emptyLeft = isVinyl ? 0 : (coverColumn - cover) / 2
        let margin = max(0, (size.width - coverColumn - spacing - lyricColumn) / 2)
        nudge = isPortrait ? 0 : max(0, min(margin, (emptyRight - emptyLeft) / 2))
    }

    /// The left and right edges of the cover and lyric columns, measured from the left edge of the stage.
    func groupEdges(in width: CGFloat) -> (left: CGFloat, right: CGFloat) {
        let total = coverColumn + spacing + lyricColumn
        return ((width - total) / 2 + nudge, (width + total) / 2 + nudge)
    }
}

/// The album cover and lyrics in the chosen layout. The Studio, Full Screen and Party Mode all use it.
struct StageContentView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var lyrics: LyricsService
    let audio: AudioSyncEngine
    var layout: StageLayoutMode
    var textBoost: CGFloat = 1
    /// Extra room at the bottom in the Cinema layout while the controls are showing.
    var bottomInset: CGFloat = 0

    private var palette: AlbumPalette { settings.effectivePalette(from: music.palette) }
    /// The cover keeps its place while the next song's lyrics load.
    private var hasLyrics: Bool { !lyrics.lines.isEmpty || (lyrics.isLoading && music.currentTrack.source != .none) }

    var body: some View {
        GeometryReader { geo in
            let scale = StageMetrics.textScale(for: geo.size) * textBoost
            let metrics = StageMetrics(
                size: geo.size, coverScale: CGFloat(settings.stageCoverScale),
                isVinyl: settings.stageBackdrop == .vinylStage, lyrics: lyricWidths(scale)
            )
            content(metrics, size: geo.size, scale: scale)
                .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func lyricWidth(_ scale: CGFloat) -> CGFloat { lyricWidths(scale).column }

    private func lyricWidths(_ scale: CGFloat) -> LyricWidths {
        let fontSize = CGFloat(settings.lyricFontSize) * KineticLyricsView.stageTextBoost * scale
        guard settings.lyricStyle.fillsColumn else { return LyricWidths(column: fontSize * 18, typical: fontSize * 18) }
        return LyricColumnCache.shared.widths(lines: lyrics.lines, style: settings.lyricStyle, fontSize: fontSize, design: settings.lyricFont.design)
    }

    /// A scene fills the whole stage behind the controls instead, see `StageSceneView`.
    static func showsScene(settings: AppSettings, lyrics: LyricsService, layout: StageLayoutMode) -> Bool {
        settings.lyricStyle.scene != nil && layout != .albumShowcase && !lyrics.lines.isEmpty
    }

    @ViewBuilder
    private func content(_ metrics: StageMetrics, size: CGSize, scale: CGFloat) -> some View {
        switch layout {
        case _ where Self.showsScene(settings: settings, lyrics: lyrics, layout: layout): Color.clear
        case .splitStage where hasLyrics: split(metrics, scale: scale)
        case .cinema: cinema(size, scale: scale)
        case .centerLyrics where hasLyrics:
            lyricsView(scale: scale).frame(width: min(size.width, lyricWidth(scale) + LyricMetrics.glowInset * 2))
        case .splitStage, .centerLyrics:
            VStack(spacing: 20) {
                cover(metrics.soloCover, isPlain: settings.stageBackdrop == .gallery)
                StageNotice(settings: settings, music: music, lyrics: lyrics)
                    .scaleEffect(max(1, scale * 1.2), anchor: .top)
            }
        case .albumShowcase: cover(metrics.soloCover)
        }
    }

    private func split(_ metrics: StageMetrics, scale: CGFloat) -> some View {
        let stack = metrics.isPortrait ? AnyLayout(VStackLayout(spacing: metrics.spacing)) : AnyLayout(HStackLayout(spacing: metrics.spacing))
        return stack {
            cover(metrics.coverSize).frame(width: metrics.isPortrait ? nil : metrics.coverColumn)
            lyricsView(scale: scale).frame(width: metrics.lyricColumn)
        }
        .offset(x: metrics.nudge)
        .animation(.easeInOut(duration: 0.5), value: lyrics.lines.count)
    }

    /// Lyrics low on the picture, with the song underneath.
    private func cinema(_ size: CGSize, scale: CGFloat) -> some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            if hasLyrics {
                lyricsView(scale: scale * 0.85)
                    .frame(width: min(size.width, lyricWidth(scale * 0.85) + LyricMetrics.glowInset * 2), height: max(170, size.height * 0.34))
            }
            SongBadge(music: music, palette: palette)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .liquidGlassCard(cornerRadius: 18, tint: palette.deep.opacity(0.30))
        }
        .padding(.bottom, bottomInset)
        .animation(.easeInOut(duration: 0.3), value: bottomInset)
    }

    private func lyricsView(scale: CGFloat) -> some View {
        KineticLyricsView(settings: settings, music: music, lyrics: lyrics, audio: audio, forceFullScale: true, displayScale: scale)
            .frame(maxHeight: .infinity)
    }

    private func cover(_ size: CGFloat, isPlain: Bool = false) -> some View {
        AlbumArtworkShowcaseView(
            settings: settings, music: music, audio: audio, coverSize: size, showMetadata: true, showSpectrum: !isPlain
        )
    }
}

/// The chosen full-picture lyric style, from edge to edge.
struct StageSceneView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var lyrics: LyricsService
    let audio: AudioSyncEngine
    let layout: StageLayoutMode
    /// Room for the controls.
    var insets = NSEdgeInsets(top: 84, left: 0, bottom: 100, right: 0)
    var textBoost: CGFloat = 1

    var body: some View {
        if let scene = settings.lyricStyle.scene, StageContentView.showsScene(settings: settings, lyrics: lyrics, layout: layout) {
            LyricSceneView(settings: settings, music: music, lyrics: lyrics, audio: audio, scene: scene, insets: insets, textBoost: textBoost)
                .transition(.opacity)
        }
    }
}

/// A small cover with the song's title and artist.
struct SongBadge: View {
    @ObservedObject var music: MusicMonitor
    let palette: AlbumPalette
    var size: CGFloat = 52

    var body: some View {
        HStack(spacing: size * 0.24) {
            Group {
                if let art = music.artwork {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        LinearGradient(colors: [palette.primary, palette.secondary], startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(.white)
                    }
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(music.currentTrack.title).font(.system(size: size * 0.29, weight: .bold)).foregroundStyle(.white)
                Text(music.currentTrack.artist).font(.system(size: size * 0.24, weight: .medium)).foregroundStyle(.white.opacity(0.76))
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}
