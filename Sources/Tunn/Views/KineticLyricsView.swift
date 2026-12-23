import SwiftUI
import AppKit

// MARK: - Kinetic Lyrics View (Continuous Full-Song Rolling Engine + Word-by-Word Choreography)

struct KineticLyricsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var lyrics: LyricsService
    @ObservedObject private var timeline: PlaybackTimeline
    let audio: AudioSyncEngine

    var forceFullScale: Bool
    var displayScale: CGFloat
    var onPillExpand: (() -> Void)?
    var sceneInsets = NSEdgeInsets()

    static let stageTextBoost: CGFloat = 1.25

    @State private var pillExpanded: Bool = false

    init(
        settings: AppSettings,
        music: MusicMonitor,
        lyrics: LyricsService,
        audio: AudioSyncEngine,
        forceFullScale: Bool = false,
        displayScale: CGFloat = 1.0,
        onPillExpand: (() -> Void)? = nil,
        sceneInsets: NSEdgeInsets = NSEdgeInsets()
    ) {
        self.sceneInsets = sceneInsets
        self._settings = ObservedObject(wrappedValue: settings)
        self._music = ObservedObject(wrappedValue: music)
        self._lyrics = ObservedObject(wrappedValue: lyrics)
        self._timeline = ObservedObject(wrappedValue: music.timeline)
        self.audio = audio
        self.forceFullScale = forceFullScale
        self.displayScale = displayScale
        self.onPillExpand = onPillExpand
    }

    private var adjustedTime: Double {
        timeline.position + settings.lyricsOffsetSeconds
    }

    private var activeIndex: Int? {
        lyrics.activeLineIndex(at: adjustedTime)
    }

    private var upcomingIndex: Int? {
        lyrics.lines.firstIndex { $0.startTime > adjustedTime }
    }

    private var fontSize: CGFloat {
        CGFloat(settings.lyricFontSize) * (forceFullScale ? Self.stageTextBoost : 1.0) * displayScale
    }

    private var palette: AlbumPalette {
        settings.effectivePalette(from: music.palette)
    }

    private var isLightUI: Bool {
        settings.appearanceMode == .light && !settings.stageBackdrop.isAlwaysDark
    }

    private var ink: Color {
        isLightUI ? Color(white: 0.08) : .white
    }

    /// Otherwise the lyrics float over the desktop.
    private var isOnStage: Bool { forceFullScale }

    private var usesContinuousRoll: Bool {
        settings.lyricStyle.fillsColumn
    }

    var body: some View {
        Group {
            if let scene = (isOnStage ? settings.lyricStyle : settings.lyricStyle.floating).scene, !lyrics.lines.isEmpty {
                LyricSceneView(settings: settings, music: music, lyrics: lyrics, audio: audio, scene: scene, insets: sceneInsets)
            } else if !lyrics.lines.isEmpty {
                if usesContinuousRoll {
                    // Full-song continuous rolling sheet (zero sliding-window popping; equatable so 60fps only ticks active words!)
                    ContinuousRollingLyricsSheet(
                        lines: lyrics.lines,
                        activeIndex: activeIndex,
                        upcomingIndex: upcomingIndex,
                        trackID: music.currentTrack.id,
                        trackTitle: music.currentTrack.title,
                        trackArtist: music.currentTrack.artist,
                        isPlaying: music.isPlaying,
                        style: settings.lyricStyle,
                        fontDesign: settings.lyricFont.design,
                        fontSize: fontSize,
                        palette: palette,
                        isLightUI: isLightUI,
                        settings: settings,
                        music: music,
                        audio: audio
                    )
                    .equatable()
                } else {
                    // Dedicated single-stage kinetic styles (Glass Pill, Typewriter, Cinema Subtitles)
                    focusedStageBody
                }
            } else if music.isPlaying {
                Text(lyrics.isLoading ? "Syncing lyrics..." : "\(music.currentTrack.title) — \(music.currentTrack.artist)")
                    .font(.system(size: max(15, fontSize * 0.5), weight: .medium, design: settings.lyricFont.design))
                    .foregroundStyle(ink.opacity(0.62))
                    .shadow(color: isLightUI ? .clear : .black.opacity(0.6), radius: 8, y: 2)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlignment)
        .padding(.horizontal, usesContinuousRoll || settings.lyricStyle.scene != nil ? 0 : 24)
        .padding(.vertical, usesContinuousRoll || settings.lyricStyle.scene != nil ? 0 : 24)
    }

    private var frameAlignment: Alignment {
        if forceFullScale { return .center }
        switch settings.lyricPlacement {
        case .center: return .center
        case .top: return .top
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }

    // MARK: - Single-Stage Focused Styles (Glass Pill / Typewriter / Cinema Subtitles)

    @ViewBuilder
    private var focusedStageBody: some View {
        if let idx = activeIndex, idx < lyrics.lines.count {
            let current = lyrics.lines[idx]
            let next = idx + 1 < lyrics.lines.count ? lyrics.lines[idx + 1] : nil

            Group {
                switch settings.lyricStyle {
                case .glassPill:
                    glassPillView(current: current, next: next)
                case .typewriter:
                    typewriterView(current: current)
                case .cinematicSubtitles:
                    cinematicSubtitlesView(current: current)
                default:
                    EmptyView()
                }
            }
            .animation(.spring(response: 0.44, dampingFraction: 0.84), value: idx)
        } else if music.isPlaying {
            InterludeBreathingDotsView(
                audio: audio,
                ink: ink,
                accent: palette.accent,
                fontSize: fontSize,
                alignment: .center,
                upcomingText: upcomingIndex.flatMap { i in
                    let line = lyrics.lines[i]
                    return (line.startTime - adjustedTime < 6.0) ? line.text : nil
                },
                fontDesign: settings.lyricFont.design
            )
            .transition(.opacity.combined(with: .scale(scale: 0.92)))
        }
    }

    private func wordProgress(_ word: VisualWord) -> Double {
        let span = max(0.06, word.endTime - word.startTime)
        return min(1.0, max(0.0, (adjustedTime - word.startTime) / span))
    }

    // MARK: - Glass Pill (Verse-style Liquid Glass)

    private func glassPillView(current: LyricLine, next: LyricLine?) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                if let art = music.artwork {
                    Image(nsImage: art)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 30, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                ActiveKineticLineView(
                    line: current,
                    style: .glassPill,
                    fontSize: max(15, fontSize * 0.56),
                    fontDesign: settings.lyricFont.design,
                    palette: palette,
                    isLightUI: isLightUI,
                    alignment: .leading,
                    highlightOverride: Color(red: 1.0, green: 0.90, blue: 0.52),
                    settings: settings,
                    timeline: music.timeline,
                    audio: audio
                )
                .lineLimit(pillExpanded ? 4 : 1)
                .id(current.id)
                .transition(.oneLineAtATime)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .liquidGlassCapsule(tint: palette.primary.opacity(0.22), interactive: true)
            .shadow(color: .black.opacity(0.4), radius: 18, y: 6)
            .onTapGesture {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                    pillExpanded.toggle()
                }
                onPillExpand?()
            }

            if pillExpanded, let next = next {
                Text(next.text)
                    .font(.system(size: max(13, fontSize * 0.44), weight: .medium, design: settings.lyricFont.design))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(.black.opacity(0.55), in: Capsule())
                    .onTapGesture {
                        music.seek(to: max(0, next.startTime - settings.lyricsOffsetSeconds))
                    }
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: current.id)
    }

    // MARK: - Typewriter Terminal (Live Character-by-Character Kinetic Strike)

    private func typewriterView(current: LyricLine) -> some View {
        let words = KineticWordTiming.visualWords(for: current)
        var pieces: [String] = []
        for word in words {
            let p = wordProgress(word)
            if p >= 0.999 {
                pieces.append(word.text)
            } else if p > 0.001 {
                let count = max(1, Int(ceil(Double(word.text.count) * p)))
                pieces.append(String(word.text.prefix(count)))
            }
        }
        let revealed = pieces.joined(separator: " ")

        return LiveTimeline(fps: 12, isPlaying: music.isPlaying) { date in
            let blink = Int(date.timeIntervalSinceReferenceDate * 2.4) % 2 == 0
            HStack(spacing: 6) {
                Text(revealed.isEmpty ? " " : revealed)
                    .font(.system(size: fontSize * 0.86, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white)
                Rectangle()
                    .fill(palette.accent)
                    .frame(width: max(3, fontSize * 0.12), height: fontSize * 0.96)
                    .opacity(blink ? 1.0 : 0.25)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.16), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 14)
        }
        .id(current.id)
        .transition(.oneLineAtATime)
    }

    // MARK: - Cinema Subtitles (Centered Word-by-Word Warm Gold Sweep)

    private func cinematicSubtitlesView(current: LyricLine) -> some View {
        ActiveKineticLineView(
            line: current,
            style: .cinematicSubtitles,
            fontSize: fontSize * 0.86,
            fontDesign: settings.lyricFont.design,
            palette: palette,
            isLightUI: false,
            alignment: .center,
            highlightOverride: Color(red: 1.0, green: 0.96, blue: 0.86),
            settings: settings,
            timeline: music.timeline,
            audio: audio
        )
        .padding(.horizontal, 26)
        .padding(.vertical, 13)
        .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.9), radius: 6, y: 2)
        .frame(maxWidth: 880)
        .id(current.id)
        .transition(.oneLineAtATime)
    }
}

private extension AnyTransition {
    /// The old line is gone before the next one appears, so two lines are never on top of each other.
    static var oneLineAtATime: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.22).delay(0.12)),
            removal: .opacity.animation(.easeIn(duration: 0.12))
        )
    }
}
