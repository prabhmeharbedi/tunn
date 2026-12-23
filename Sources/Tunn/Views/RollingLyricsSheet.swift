import SwiftUI
import AppKit

// MARK: - Continuous Full-Song Rolling Lyrics Sheet (Equatable — Zero 60fps Churn on Inactive Lines!)

struct ContinuousRollingLyricsSheet: View, Equatable {
    let lines: [LyricLine]
    let activeIndex: Int?
    let upcomingIndex: Int?
    let trackID: String
    let trackTitle: String
    let trackArtist: String
    let isPlaying: Bool
    let style: LyricStyle
    let fontDesign: Font.Design
    let fontSize: CGFloat
    let palette: AlbumPalette
    let isLightUI: Bool

    let settings: AppSettings
    let music: MusicMonitor
    let audio: AudioSyncEngine

    /// The sung line stays level with the middle of the album cover beside it.
    private static let focusAnchor = UnitPoint(x: 0.5, y: 0.42)

    @State private var hoveredLineID: Int? = nil
    @State private var userBrowsing: Bool = false
    @State private var resumeScrollTask: Task<Void, Never>? = nil
    @State private var measured = MeasuredRows()

    /// Lines this far from the sung one exist as views. The rest only hold their place.
    private static let mounted = -3...6
    private static let lineHeight: CGFloat = 1.2

    private struct MeasuredRows {
        var layout = ""
        var heights: [Int: CGFloat] = [:]
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.trackID == rhs.trackID &&
        lhs.lines.count == rhs.lines.count &&
        lhs.lines.first?.text == rhs.lines.first?.text &&
        lhs.lines.last?.text == rhs.lines.last?.text &&
        lhs.activeIndex == rhs.activeIndex &&
        lhs.upcomingIndex == rhs.upcomingIndex &&
        lhs.isPlaying == rhs.isPlaying &&
        lhs.style == rhs.style &&
        lhs.fontDesign == rhs.fontDesign &&
        abs(lhs.fontSize - rhs.fontSize) < 0.25 &&
        lhs.palette == rhs.palette &&
        lhs.isLightUI == rhs.isLightUI &&
        lhs.trackTitle == rhs.trackTitle &&
        lhs.trackArtist == rhs.trackArtist
    }

    private var ink: Color {
        isLightUI ? Color(white: 0.08) : .white
    }

    /// The focal index that the continuous roll keeps anchored smoothly in the sweet spot.
    private var focusIndex: Int {
        if let active = activeIndex { return active }
        if let upcoming = upcomingIndex { return upcoming }
        return max(0, lines.count - 1)
    }

    private var isCenteredStyle: Bool {
        style == .fisheye
    }

    private var rowHorizontalAlignment: HorizontalAlignment {
        isCenteredStyle ? .center : .leading
    }

    private var rowAlignment: Alignment {
        isCenteredStyle ? .center : .leading
    }

    private var rowScaleAnchor: UnitPoint {
        isCenteredStyle ? .center : .leading
    }

    private var rowDesign: Font.Design { style.wordDesign(fontDesign) }

    private var heroFontSize: CGFloat { style.sungFontSize(fontSize) }

    private var rowSpacing: CGFloat {
        switch style {
        case .messages: return 14
        case .fisheye: return max(22, fontSize * 0.48)
        default: return max(24, fontSize * 0.56)
        }
    }

    private var scrollTargetID: String {
        if activeIndex == nil && upcomingIndex != nil && isPlaying {
            return "interlude-\(upcomingIndex!)"
        }
        return "line-\(focusIndex)"
    }

    var body: some View {
        ZStack(alignment: .leading) {
            // The wall swings to a new angle with each line. Moving it all the time meant redrawing every line 30 times a second.
            rollingScrollView
                .rotation3DEffect(.degrees(wallTilt.yaw), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                .rotation3DEffect(.degrees(wallTilt.pitch), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
                .animation(.easeInOut(duration: 1.1), value: focusIndex)
        }
    }

    private var wallTilt: (yaw: Double, pitch: Double) {
        guard style == .ship3D else { return (0, 0) }
        return (sin(Double(focusIndex) * 1.9) * 8, cos(Double(focusIndex) * 1.3) * 3.5)
    }

    private var rollingScrollView: some View {
        GeometryReader { geo in
            let topPad = max(60, geo.size.height * Self.focusAnchor.y)
            let bottomPad = max(90, geo.size.height * (1 - Self.focusAnchor.y))
            // Anything that can change how lines wrap makes the remembered heights useless.
            let layout = "\(trackID)|\(lines.count)|\(style)|\(fontDesign)|\(fontSize)|\(geo.size.width)"

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: rowHorizontalAlignment, spacing: rowSpacing) {
                        if style == .editorialSerif || style == .posterEditorial {
                            editorialHeader
                                .padding(.bottom, 6)
                        }

                        ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                            // Inline breathing dots right above the upcoming line during intros & instrumental rests
                            if activeIndex == nil, upcomingIndex == index, isPlaying {
                                InterludeBreathingDotsView(
                                    audio: audio,
                                    ink: ink,
                                    accent: palette.accent,
                                    fontSize: fontSize,
                                    alignment: rowHorizontalAlignment,
                                    upcomingText: nil,
                                    fontDesign: rowDesign
                                )
                                .id("interlude-\(index)")
                                .padding(.vertical, 8)
                                .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: rowScaleAnchor)))
                            }

                            Group {
                                if let height = placeholderHeight(index, layout: layout) {
                                    Color.clear.frame(height: height)
                                } else {
                                    rollingRow(index: index, line: line)
                                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { remember($0, row: index, layout: layout) }
                                }
                            }
                            .id("line-\(index)")
                        }
                    }
                    .frame(maxWidth: style == .messages ? LyricMetrics.messagesWidth : .infinity, alignment: rowAlignment)
                    .padding(.horizontal, LyricMetrics.glowInset)
                    .padding(.top, topPad)
                    .padding(.bottom, bottomPad)
                }
                .modifier(ManualScrollPauseModifier(
                    userBrowsing: $userBrowsing,
                    resumeScrollTask: $resumeScrollTask
                ))
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .white, location: 0.13),
                            .init(color: .white, location: 0.85),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .onAppear {
                    DispatchQueue.main.async {
                        proxy.scrollTo(scrollTargetID, anchor: Self.focusAnchor)
                    }
                }
                .onChange(of: trackID) { _, _ in
                    userBrowsing = false
                    resumeScrollTask?.cancel()
                    proxy.scrollTo(scrollTargetID, anchor: Self.focusAnchor)
                }
                .onChange(of: scrollTargetID) { _, newTarget in
                    // The lines move under a resting pointer, which must not keep one lit.
                    hoveredLineID = nil
                    guard !userBrowsing else { return }
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.92)) {
                        proxy.scrollTo(newTarget, anchor: Self.focusAnchor)
                    }
                }
                .onChange(of: userBrowsing) { _, browsing in
                    if !browsing {
                        withAnimation(.spring(response: 0.70, dampingFraction: 0.88)) {
                            proxy.scrollTo(scrollTargetID, anchor: Self.focusAnchor)
                        }
                    }
                }
            }
        }
    }

    /// SwiftUI walks every mounted word on every frame, so a whole song of them made the app lag.
    private func placeholderHeight(_ index: Int, layout: String) -> CGFloat? {
        guard !userBrowsing, !Self.mounted.contains(index - focusIndex) else { return nil }
        // Building a whole new song just to measure it froze the window for several frames.
        return (measured.layout == layout ? measured.heights[index] : nil) ?? unmeasuredHeight
    }

    /// About the height of a line that fits on one row. Lines are measured when they come near, while still out of sight.
    private var unmeasuredHeight: CGFloat {
        heroFontSize * Self.lineHeight + 2 * max(4, fontSize * 0.10)
    }

    private func remember(_ height: CGFloat, row: Int, layout: String) {
        if measured.layout != layout { measured = MeasuredRows(layout: layout) }
        // The sung bubble in the Messages style is taller than a waiting one, so it is not remembered.
        if style == .messages, row == activeIndex { return }
        if measured.heights[row] != height { measured.heights[row] = height }
    }

    private var editorialHeader: some View {
        HStack(spacing: 10) {
            Rectangle().fill(palette.accent).frame(width: 28, height: 1.5)
            Text("\(trackArtist.uppercased())  —  \(trackTitle.uppercased())")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .tracking(2.6)
                .foregroundStyle(ink.opacity(0.62))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Single Row Inside the Continuous Sheet

    @ViewBuilder
    private func rollingRow(index: Int, line: LyricLine) -> some View {
        let isActive = (activeIndex == index)
        let delta = index - focusIndex
        let dist = abs(delta)
        let hovered = (hoveredLineID == line.id)

        if style == .messages {
            messageRollingBubble(index: index, line: line, isActive: isActive, delta: delta, dist: dist, hovered: hovered)
        } else {
            let inactiveScale = inactiveScaleFor(delta: delta, dist: dist)
            let inactiveAlpha = inactiveAlphaFor(delta: delta, dist: dist)
            let fisheyeTilt: Double = style == .fisheye
                ? max(-34, min(34, Double(-delta) * 14.0))
                : 0
            let motion: Animation? = Self.mounted.contains(delta) ? .spring(response: 0.5, dampingFraction: 0.9) : nil

            ZStack(alignment: rowAlignment) {
                if isActive {
                    ActiveKineticLineView(
                        line: line,
                        style: style,
                        fontSize: heroFontSize,
                        fontDesign: rowDesign,
                        palette: palette,
                        isLightUI: isLightUI,
                        alignment: rowHorizontalAlignment,
                        highlightOverride: nil,
                        settings: settings,
                        timeline: music.timeline,
                        audio: audio
                    )
                } else {
                    StillLyricLine(line: line, style: style, fontSize: heroFontSize, fontDesign: rowDesign, alignment: rowHorizontalAlignment)
                        .foregroundStyle(ink)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(ink.opacity(hovered ? 0.05 : 0.0))
                                .padding(-10)
                        )
                        .opacity(hovered ? min(0.75, inactiveAlpha + 0.18) : inactiveAlpha)
                }
            }
            // Both forms take the same space, so a line that starts or stops being sung never pushes or covers another.
            .padding(.vertical, max(4, fontSize * 0.10))
            .scaleEffect(isActive ? 1 : (hovered ? min(0.96, inactiveScale + 0.06) : inactiveScale), anchor: rowScaleAnchor)
            .rotation3DEffect(.degrees(isActive ? 0 : fisheyeTilt), axis: (x: 1, y: 0, z: 0), perspective: 0.65)
            .frame(maxWidth: .infinity, alignment: rowAlignment)
            .contentShape(Rectangle())
            .onHover { isOver in
                guard !isActive else { return }
                withAnimation(.easeOut(duration: 0.18)) {
                    hoveredLineID = isOver ? line.id : (hoveredLineID == line.id ? nil : hoveredLineID)
                }
            }
            .modifier(PointingHandCursorModifier(enabled: !isActive))
            .onTapGesture {
                userBrowsing = false
                resumeScrollTask?.cancel()
                music.seek(to: max(0, line.startTime - settings.lyricsOffsetSeconds))
            }
            .animation(motion, value: focusIndex)
            .animation(motion, value: isActive)
        }
    }

    // MARK: - Continuous Messages Chat Thread Row

    private func messageRollingBubble(
        index: Int,
        line: LyricLine,
        isActive: Bool,
        delta: Int,
        dist: Int,
        hovered: Bool
    ) -> some View {
        let isPast = delta < 0
        return HStack {
            if isActive {
                Spacer(minLength: 32)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(trackArtist)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(ink.opacity(0.62))
                        .padding(.trailing, 6)

                    ActiveKineticLineView(
                        line: line,
                        style: .messages,
                        fontSize: heroFontSize,
                        fontDesign: fontDesign,
                        palette: palette,
                        isLightUI: false,
                        alignment: .leading,
                        highlightOverride: .white,
                        settings: settings,
                        timeline: music.timeline,
                        audio: audio
                    )
                    .padding(.horizontal, 20)
                    .padding(.vertical, 13)
                    .background(
                        LinearGradient(
                            colors: [palette.primary.opacity(0.94), palette.secondary.opacity(0.88)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(.white.opacity(0.28), lineWidth: 1)
                    )
                    .shadow(color: palette.primary.opacity(0.50), radius: 20, y: 6)
                }
            } else {
                Text(line.text)
                    .font(.system(size: max(14, fontSize * 0.52), weight: .medium, design: fontDesign))
                    .foregroundStyle(ink.opacity(0.9))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .liquidGlassCard(cornerRadius: 18)
                    .opacity(hovered || userBrowsing ? 0.96 : max(0, (isPast ? 0.62 : 0.80) - Double(dist) * 0.15))
                Spacer(minLength: 40)
            }
        }
        .contentShape(Rectangle())
        .onHover { isOver in
            guard !isActive else { return }
            withAnimation(.easeOut(duration: 0.16)) {
                hoveredLineID = isOver ? line.id : (hoveredLineID == line.id ? nil : hoveredLineID)
            }
        }
        .modifier(PointingHandCursorModifier(enabled: !isActive))
        .onTapGesture {
            userBrowsing = false
            resumeScrollTask?.cancel()
            music.seek(to: max(0, line.startTime - settings.lyricsOffsetSeconds))
        }
        .animation(dist <= 6 ? .spring(response: 0.50, dampingFraction: 0.86) : nil, value: isActive)
    }

    // MARK: - Depth Falloff Helpers (GPU-Smart: Zero Offscreen Blur Far Off-Screen)

    private func inactiveScaleFor(delta: Int, dist: Int) -> CGFloat {
        switch dist {
        case 1: return delta > 0 ? 0.86 : 0.82
        case 2: return 0.78
        case 3: return 0.74
        default: return 0.70
        }
    }

    /// A window of one past and four coming lines slides through the song. Scrolling by hand shows the rest.
    private func inactiveAlphaFor(delta: Int, dist: Int) -> Double {
        let alpha: Double
        switch delta {
        case -1: alpha = 0.30
        case 1: alpha = 0.60
        case 2: alpha = 0.44
        case 3: alpha = 0.28
        case 4: alpha = 0.14
        default: alpha = 0
        }
        return userBrowsing ? max(0.34, alpha) : alpha
    }
}

// MARK: - Smart Manual Scroll Pause Modifier (macOS 15+ Native ScrollPhase Detection)

private struct ManualScrollPauseModifier: ViewModifier {
    @Binding var userBrowsing: Bool
    @Binding var resumeScrollTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.onScrollPhaseChange { _, newPhase in
                switch newPhase {
                case .interacting, .tracking, .decelerating:
                    resumeScrollTask?.cancel()
                    if !userBrowsing { userBrowsing = true }
                case .idle:
                    if userBrowsing {
                        resumeScrollTask?.cancel()
                        resumeScrollTask = Task { @MainActor in
                            try? await Task.sleep(for: .seconds(2.8))
                            guard !Task.isCancelled else { return }
                            userBrowsing = false
                        }
                    }
                default:
                    break
                }
            }
        } else {
            content
        }
    }
}

// MARK: - Native Pointer Cursor Modifier (Never Sticks Cursor Stack)

private struct PointingHandCursorModifier: ViewModifier {
    var enabled: Bool = true

    func body(content: Content) -> some View {
        if enabled {
            if #available(macOS 15.0, *) {
                content.pointerStyle(.link)
            } else {
                content
            }
        } else {
            content
        }
    }
}
