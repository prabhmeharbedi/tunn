import SwiftUI

/// Big enough to read from the sofa: the song fills the screen when it starts, then the lyrics take over.
struct PartySceneView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var lyrics: LyricsService
    let audio: AudioSyncEngine

    @State private var isIntroducing = true

    private static let introLength: Duration = .seconds(6)
    /// Many TVs cut off the edges of the picture.
    private static let safeMargin: CGFloat = 0.05
    private static let textBoost: CGFloat = 1.3

    private var palette: AlbumPalette { settings.effectivePalette(from: music.palette) }
    private var showsLyrics: Bool { !isIntroducing && !lyrics.lines.isEmpty }

    var body: some View {
        GeometryReader { geo in
            let isVinyl = settings.stageBackdrop == .vinylStage && settings.lyricStyle.scene == nil
            let badge = max(52, geo.size.height * 0.085)
            ZStack(alignment: .bottomLeading) {
                StageBackdropView(settings: settings, music: music, audio: audio, isCovered: showsLyrics && settings.lyricStyle.scene != nil)
                if showsLyrics {
                    StageSceneView(settings: settings, music: music, lyrics: lyrics, audio: audio, layout: .centerLyrics,
                                   insets: NSEdgeInsets(top: geo.size.height * Self.safeMargin, left: geo.size.width * Self.safeMargin,
                                                        bottom: geo.size.height * Self.safeMargin + badge * 1.2, right: geo.size.width * Self.safeMargin))
                }
                if settings.edgeLightEnabled { EdgeLightView(settings: settings, music: music, audio: audio) }
                Group {
                    if showsLyrics {
                        StageContentView(settings: settings, music: music, lyrics: lyrics, audio: audio,
                                         layout: isVinyl ? .splitStage : .centerLyrics, textBoost: isVinyl ? 1.1 : Self.textBoost)
                    } else {
                        AlbumArtworkShowcaseView(settings: settings, music: music, audio: audio,
                                                 coverSize: min(geo.size.height * 0.56, geo.size.width * 0.5))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .transition(.opacity)
                .padding(.horizontal, geo.size.width * Self.safeMargin)
                .padding(.vertical, geo.size.height * Self.safeMargin)
                // Keeps the lyrics above the badge.
                .padding(.bottom, showsLyrics && !isVinyl ? badge * 1.2 : 0)

                if showsLyrics, !isVinyl {
                    SongBadge(music: music, palette: palette, size: badge)
                        .shadow(color: .black.opacity(0.5), radius: 12)
                        .padding(.horizontal, geo.size.width * Self.safeMargin)
                        .padding(.vertical, geo.size.height * Self.safeMargin)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.9), value: showsLyrics)
        }
        .background(.black)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
        .task(id: music.currentTrack.id) {
            isIntroducing = true
            do { try await Task.sleep(for: Self.introLength) } catch { return }
            isIntroducing = false
        }
    }
}
