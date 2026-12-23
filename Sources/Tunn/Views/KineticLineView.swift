import SwiftUI

// MARK: - 60fps Active Line Word-by-Word Kinetic Performer (Isolated High-Refresh Subview!)

struct ActiveKineticLineView: View {
    let line: LyricLine
    let style: LyricStyle
    let fontSize: CGFloat
    let fontDesign: Font.Design
    let palette: AlbumPalette
    let isLightUI: Bool
    let alignment: HorizontalAlignment
    let highlightOverride: Color?

    @ObservedObject var settings: AppSettings
    @ObservedObject var timeline: PlaybackTimeline
    let audio: AudioSyncEngine

    private var adjustedTime: Double {
        timeline.position + settings.lyricsOffsetSeconds
    }

    private var ink: Color {
        isLightUI ? Color(white: 0.08) : .white
    }

    private func progress(for word: VisualWord) -> Double {
        let span = max(0.06, word.endTime - word.startTime)
        return min(1.0, max(0.0, (adjustedTime - word.startTime) / span))
    }

    var body: some View {
        let words = KineticWordTiming.visualWords(for: line)
        let beat = CGFloat(audio.beatPulse)

        FlowWordLayout(spacing: LyricMetrics.wordSpacing(fontSize), lineSpacing: LyricMetrics.lineSpacing(fontSize), alignment: alignment) {
            ForEach(words) { word in
                let prog = progress(for: word)
                let isCurrent = prog > 0.001 && prog < 0.999
                let isPast = prog >= 0.999
                let landed = prog > 0.001
                let settled = LiquidKineticWord.settled(at: adjustedTime, start: word.startTime)

                LyricWordBox(text: word.text, style: style, size: fontSize, design: fontDesign) {
                switch style {
                case .neonGlow:
                    LiquidKineticWord(
                        text: word.text,
                        progress: prog,
                        settled: settled,
                        size: fontSize,
                        weight: style.wordWeight,
                        design: .rounded,
                        italic: false,
                        isLightUI: isLightUI,
                        baseColor: ink.opacity(0.22),
                        activeColor: isCurrent ? .white : (isPast ? palette.accent : ink),
                        glowColor: palette.primary,
                        beatPulse: beat,
                        liftAmount: 8.5,
                        scaleAmount: 0.11
                    )
                    .shadow(color: isCurrent ? palette.secondary.opacity(0.92) : .clear, radius: 10, x: 2.5, y: 0)
                    .shadow(color: isCurrent ? palette.accent.opacity(0.88) : .clear, radius: 10, x: -2.5, y: 0)

                case .ship3D:
                    LiquidKineticWord(
                        text: word.text,
                        progress: prog,
                        settled: settled,
                        size: fontSize,
                        weight: .bold,
                        design: fontDesign,
                        italic: false,
                        isLightUI: isLightUI,
                        baseColor: ink.opacity(0.18),
                        activeColor: ink,
                        glowColor: palette.accent,
                        beatPulse: beat,
                        liftAmount: 9.0,
                        scaleAmount: 0.105,
                        unsungDrop: 7.0
                    )
                    .rotation3DEffect(
                        .degrees(18 * (1 - settled)),
                        axis: (x: 1, y: 0, z: 0),
                        perspective: 0.55
                    )

                case .editorialSerif:
                    LiquidKineticWord(
                        text: word.text,
                        progress: prog,
                        settled: settled,
                        size: fontSize,
                        weight: .regular,
                        design: .serif,
                        italic: landed,
                        isLightUI: isLightUI,
                        baseColor: ink.opacity(0.40),
                        activeColor: ink,
                        glowColor: palette.accent,
                        beatPulse: beat,
                        liftAmount: 6.5,
                        scaleAmount: 0.08
                    )

                case .posterEditorial:
                    LiquidKineticWord(
                        text: word.text,
                        progress: prog,
                        settled: settled,
                        size: fontSize,
                        weight: isCurrent ? .semibold : .regular,
                        design: .serif,
                        italic: true,
                        isLightUI: isLightUI,
                        baseColor: ink.opacity(0.22),
                        activeColor: ink,
                        glowColor: palette.accent,
                        beatPulse: beat,
                        liftAmount: 7.5,
                        scaleAmount: 0.085,
                        unsungDrop: 5.0
                    )

                case .messages:
                    LiquidKineticWord(
                        text: word.text,
                        progress: prog,
                        settled: settled,
                        size: fontSize,
                        weight: .semibold,
                        design: fontDesign,
                        italic: false,
                        isLightUI: false,
                        baseColor: Color.white.opacity(0.40),
                        activeColor: .white,
                        glowColor: .white,
                        beatPulse: beat,
                        liftAmount: 4.0,
                        scaleAmount: 0.065
                    )

                default:
                    // Classic Karaoke (Apple Music Sing), Fisheye, Glass Pill, Cinema Subtitles
                    LiquidKineticWord(
                        text: word.text,
                        progress: prog,
                        settled: settled,
                        size: fontSize,
                        weight: style.wordWeight,
                        design: fontDesign,
                        italic: false,
                        isLightUI: isLightUI,
                        baseColor: ink.opacity(0.40),
                        activeColor: highlightOverride ?? ink,
                        glowColor: highlightOverride ?? palette.accent,
                        beatPulse: beat,
                        liftAmount: style == .glassPill ? 3.5 : 8.0,
                        scaleAmount: style == .glassPill ? 0.055 : 0.10,
                        unsungDrop: style == .glassPill ? 0 : 3.0
                    )
                }
                }
            }
        }
    }
}

// MARK: - Single Word Continuous-Arc Liquid Light Sweep & Kinetic Wave

struct LiquidKineticWord: View {
    let text: String
    let progress: Double
    /// How far the word has risen from its waiting place, from 0 to 1.
    let settled: Double
    let size: CGFloat
    let weight: Font.Weight
    let design: Font.Design
    let italic: Bool
    let isLightUI: Bool
    let baseColor: Color
    let activeColor: Color
    let glowColor: Color
    let beatPulse: CGFloat
    var liftAmount: CGFloat = 8.0
    var scaleAmount: CGFloat = 0.095
    var unsungDrop: CGFloat = 2.5

    private static let settleTime = 0.24

    /// 0 until a word is sung, then 1 within a moment. Worked out from the song's position: an animation per word
    /// would make SwiftUI redraw the window on every refresh of a fast display.
    static func settled(at time: Double, start: Double) -> Double {
        let t = ((time - start) / settleTime).clamped(to: 0...1)
        return 1 - (1 - t) * (1 - t)
    }

    var body: some View {
        let clamped = min(1.0, max(0.0, progress))
        let isCurrent = clamped > 0.001 && clamped < 0.999
        let landed = clamped > 0.001

        // Smooth continuous sine wave across the word's duration (zero sudden step pops!)
        let arc = isCurrent ? sin(clamped * .pi) : 0.0
        let waiting = CGFloat(1 - settled)
        let lift = unsungDrop * waiting - (isCurrent ? liftAmount * CGFloat(arc) + beatPulse * 2.5 : 0)
        let scale = 1.0 - 0.045 * waiting + (isCurrent ? scaleAmount * CGFloat(arc) + beatPulse * 0.028 : 0)
        let glow = CGFloat(arc)

        return ZStack(alignment: .leading) {
            if clamped < 0.999 { word.foregroundStyle(baseColor) }
            if isCurrent {
                // Only the word being sung needs the moving edge and the glow.
                word.foregroundStyle(activeColor)
                    .mask(alignment: .leading) { sweep(clamped) }
                    .shadow(color: glowColor.opacity(isLightUI ? 0.46 * arc : 0.28 + 0.72 * arc), radius: 12 + glow * 8, y: 1)
            } else if landed {
                word.foregroundStyle(activeColor)
            }
        }
        .scaleEffect(scale)
        .offset(y: lift)
    }

    private var word: some View {
        Text(text)
            .font(.system(size: size, weight: weight, design: design))
            .italic(italic)
            .fixedSize()
    }

    /// Fills the word from the left with a soft edge. Taller and wider than the text, so tall letters are not cut.
    private func sweep(_ amount: Double) -> some View {
        GeometryReader { geo in
            let feather = min(22, max(6, geo.size.width * 0.2))
            HStack(spacing: 0) {
                Rectangle().frame(width: 6 + geo.size.width * CGFloat(amount))
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: feather)
            }
            .frame(height: geo.size.height + 40)
            .offset(x: -6, y: -20)
        }
    }
}

// MARK: - Inline Apple Music Sing Breathing Interlude Dots

struct InterludeBreathingDotsView: View {
    let audio: AudioSyncEngine
    let ink: Color
    let accent: Color
    let fontSize: CGFloat
    let alignment: HorizontalAlignment
    let upcomingText: String?
    let fontDesign: Font.Design

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let beat = CGFloat(audio.beatPulse)
            let dotSize = max(10, fontSize * 0.28)

            VStack(alignment: alignment, spacing: 18) {
                HStack(spacing: dotSize * 0.95) {
                    ForEach(0..<3, id: \.self) { i in
                        let wave = 0.5 + 0.5 * sin(t * 3.5 - Double(i) * 0.85)
                        let s = 0.74 + CGFloat(wave) * 0.38 + beat * 0.16
                        Circle()
                            .fill(ink.opacity(0.35 + wave * 0.60))
                            .frame(width: dotSize, height: dotSize)
                            .scaleEffect(s)
                            .shadow(color: accent.opacity(wave * 0.80), radius: 12)
                    }
                }
                if let upcomingText {
                    Text(upcomingText)
                        .font(.system(size: fontSize * 0.70, weight: .semibold, design: fontDesign))
                        .foregroundStyle(ink.opacity(0.32))
                        .blur(radius: 0.9)
                        .transition(.opacity.combined(with: .offset(y: 12)))
                }
            }
            .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : .leading)
        }
    }
}

// MARK: - A line that is not being sung

/// Uses the same words, sizes and wrapping as the sung line.
struct StillLyricLine: View {
    let line: LyricLine
    let style: LyricStyle
    let fontSize: CGFloat
    let fontDesign: Font.Design
    let alignment: HorizontalAlignment

    var body: some View {
        FlowWordLayout(spacing: LyricMetrics.wordSpacing(fontSize), lineSpacing: LyricMetrics.lineSpacing(fontSize), alignment: alignment) {
            ForEach(Array(LyricMetrics.words(in: line).enumerated()), id: \.offset) { _, word in
                LyricWordBox(text: word, style: style, size: fontSize, design: fontDesign) {
                    Text(word)
                        .font(.system(size: fontSize, weight: style == .posterEditorial ? .regular : style.wordWeight, design: fontDesign))
                        .italic(style == .posterEditorial)
                        .fixedSize()
                }
            }
        }
    }
}

/// Some styles change weight or slant while a word is sung. This keeps room for the upright and the
/// slanted form, whichever is wider, so the line never rewraps.
struct LyricWordBox<Content: View>: View {
    let text: String
    let style: LyricStyle
    let size: CGFloat
    let design: Font.Design
    @ViewBuilder let content: () -> Content

    var body: some View {
        if style.reservesItalic {
            ZStack(alignment: .leading) {
                ForEach([false, true], id: \.self) { italic in
                    Text(text)
                        .font(.system(size: size, weight: style.wordWeight, design: design))
                        .italic(italic)
                        .fixedSize()
                        .hidden()
                        .accessibilityHidden(true)
                }
                content()
            }
        } else {
            content()
        }
    }
}
