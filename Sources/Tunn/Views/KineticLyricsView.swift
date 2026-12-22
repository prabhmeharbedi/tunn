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

    static let stageTextBoost: CGFloat = 1.25

    @State private var pillExpanded: Bool = false

    init(
        settings: AppSettings,
        music: MusicMonitor,
        lyrics: LyricsService,
        audio: AudioSyncEngine,
        forceFullScale: Bool = false,
        displayScale: CGFloat = 1.0,
        onPillExpand: (() -> Void)? = nil
    ) {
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

    private var usesContinuousRoll: Bool {
        settings.lyricStyle.fillsColumn
    }

    var body: some View {
        Group {
            if !lyrics.lines.isEmpty {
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
                    // Dedicated single-stage kinetic styles (Constellation, Rain, Glass Pill, Typewriter, Cinema Subtitles)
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
        .padding(.horizontal, usesContinuousRoll ? 0 : 24)
        .padding(.vertical, usesContinuousRoll ? 0 : 24)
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

    // MARK: - Single-Stage Focused Styles (Constellation / Rain / Glass Pill / Typewriter / Cinema Subtitles)

    @ViewBuilder
    private var focusedStageBody: some View {
        if let idx = activeIndex, idx < lyrics.lines.count {
            let current = lyrics.lines[idx]
            let next = idx + 1 < lyrics.lines.count ? lyrics.lines[idx + 1] : nil

            Group {
                switch settings.lyricStyle {
                case .constellation:
                    constellationView(current: current)
                case .rain:
                    rainView(current: current)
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

    // MARK: - Constellation (Word-by-Word Starlight Ignition)

    private func constellationView(current: LyricLine) -> some View {
        let words = KineticWordTiming.visualWords(for: current)
        let beat = CGFloat(audio.beatPulse)
        return FlowWordLayout(spacing: max(18, fontSize * 0.56), lineSpacing: max(34, fontSize * 0.56), alignment: .center) {
            ForEach(Array(words.enumerated()), id: \.element.id) { idx, word in
                let prog = wordProgress(word)
                let lit = prog > 0.01
                let isCurrent = prog > 0.001 && prog < 0.999
                let arc = isCurrent ? sin(prog * .pi) : 0.0
                let yOff = CGFloat(((idx % 3) - 1) * 14)

                HStack(spacing: 8) {
                    Circle()
                        .fill(lit ? palette.accent : ink.opacity(0.22))
                        .frame(width: isCurrent ? 9 : (lit ? 6 : 4), height: isCurrent ? 9 : (lit ? 6 : 4))
                        .shadow(color: palette.primary, radius: lit ? 12 : 0)
                        .scaleEffect(1.0 + CGFloat(arc) * 0.55 + (isCurrent ? beat * 0.25 : 0))

                    LiquidKineticWord(
                        text: word.text,
                        progress: prog,
                        settled: LiquidKineticWord.settled(at: adjustedTime, start: word.startTime),
                        size: fontSize * 0.94,
                        weight: lit ? .semibold : .light,
                        design: settings.lyricFont.design,
                        italic: false,
                        isLightUI: isLightUI,
                        baseColor: ink.opacity(0.20),
                        activeColor: ink,
                        glowColor: palette.secondary,
                        beatPulse: beat,
                        liftAmount: 6.5,
                        scaleAmount: 0.085
                    )
                }
                .offset(y: yOff)
                .animation(.spring(response: 0.34, dampingFraction: 0.76), value: lit)
            }
        }
        .id(current.id)
        .transition(.oneLineAtATime)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Rain Cascade (Word-by-Word Beat Drop)

    private func rainView(current: LyricLine) -> some View {
        let words = KineticWordTiming.visualWords(for: current)
        let beat = CGFloat(audio.beatPulse)
        return FlowWordLayout(spacing: max(10, fontSize * 0.34), lineSpacing: max(38, fontSize * 0.60), alignment: .center) {
            ForEach(Array(words.enumerated()), id: \.element.id) { idx, word in
                let prog = wordProgress(word)
                let active = prog > 0.001
                let isCurrent = prog > 0.001 && prog < 0.999
                let arc = isCurrent ? sin(prog * .pi) : 0.0
                let elapsed = max(0, adjustedTime - word.startTime)
                let driftDown = active ? min(18.0, elapsed * 4.2) : -28.0
                let color: Color = active ? ink.opacity(max(0.54, 1.0 - elapsed * 0.11)) : .clear
                let glow: Color = isCurrent ? palette.accent.opacity(0.92) : palette.primary.opacity(0.45)
                let scale: CGFloat = 1.0 + CGFloat(arc) * 0.11 + (isCurrent ? beat * 0.04 : 0)
                let drop: CGFloat = CGFloat(driftDown) + CGFloat((idx % 2) * 4)

                Text(word.text)
                    .font(.system(size: fontSize * 1.06, weight: isCurrent ? .bold : .medium, design: settings.lyricFont.design))
                    .fixedSize(horizontal: true, vertical: true)
                    .foregroundStyle(color)
                    .shadow(color: glow, radius: isCurrent ? 20 : 10, y: 4)
                    .scaleEffect(scale)
                    .offset(y: drop)
                    .animation(.interpolatingSpring(stiffness: 135, damping: 16), value: active)
            }
        }
        .id(current.id)
        .transition(.oneLineAtATime)
        .frame(maxWidth: .infinity)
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

        return TimelineView(.animation(minimumInterval: 1.0 / 12.0)) { timeline in
            let blink = Int(timeline.date.timeIntervalSinceReferenceDate * 2.4) % 2 == 0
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
