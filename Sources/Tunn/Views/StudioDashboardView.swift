import SwiftUI
import AppKit

struct StudioDashboardView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var lyrics: LyricsService
    @ObservedObject var audio: AudioSyncEngine
    @ObservedObject var overlays: OverlayWindowManager
    let updates: UpdateChecker
    var onFinishOnboarding: () -> Void = {}

    @State private var showSettings: Bool = false
    @State private var showHUD: Bool = true
    @State private var hideHUDTask: Task<Void, Never>?

    private var pal: AlbumPalette {
        settings.effectivePalette(from: music.palette)
    }

    private var isLightUI: Bool {
        settings.appearanceMode == .light && !settings.stageBackdrop.isAlwaysDark
    }

    private var uiInk: Color {
        isLightUI ? Color(white: 0.10) : .white
    }

    var body: some View {
        GeometryReader { geo in
            let drawerW: CGFloat = showSettings ? 350 : 0
            let stageW = max(420, geo.size.width - drawerW)

            HStack(spacing: 0) {
                ZStack {
                    StageSceneView(settings: settings, music: music, lyrics: lyrics, audio: audio, layout: settings.stageLayout)
                    // 1. Pure, Uncluttered Center Stage (Album Art + Live Kinetic Lyrics)
                    StageContentView(
                        settings: settings, music: music, lyrics: lyrics, audio: audio,
                        layout: settings.stageLayout, bottomInset: showHUD ? 60 : 0
                    )
                    .padding(.horizontal, max(28, stageW * 0.04))
                    .padding(.top, 84)
                    .padding(.bottom, 100)

                    // 2. Minimal Auto-Hiding Liquid Glass Chrome (Top-Center Mode Pill + Top-Right Settings + Single Bottom Player Pill)
                    VStack {
                        ZStack {
                            // Top-Center Floating Liquid Glass Backdrop Mode Pill (1-click switching!)
                            VStack(spacing: 8) {
                                topBackdropGlassPill
                                UpdateNotice(updates: updates, ink: uiInk, isLight: isLightUI)
                            }

                            HStack {
                                Spacer()
                                minimalTopRightPill
                            }
                            .frame(maxHeight: .infinity, alignment: .top)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 26)
                        .padding(.horizontal, 24)

                        Spacer()

                        minimalBottomPlayerPill
                            .padding(.bottom, 26)
                            .padding(.horizontal, 24)
                    }
                    .opacity((showHUD || showSettings) ? 1.0 : 0.0)
                    .allowsHitTesting(showHUD || showSettings)
                    .animation(.easeInOut(duration: 0.35), value: showHUD)
                    .animation(.easeInOut(duration: 0.25), value: showSettings)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active = phase {
                        bumpHUD()
                    }
                }
                .onTapGesture { bumpHUD() }

                // 3. Calm, Compact 3-Tab Liquid Glass Settings Drawer (Hidden by default)
                if showSettings {
                    SettingsDrawerView(
                        settings: settings, music: music, lyrics: lyrics, audio: audio, overlays: overlays,
                        updates: updates, isLightUI: isLightUI
                    )
                        .frame(width: 350)
                        .frame(maxHeight: .infinity)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                StageBackdropView(settings: settings, music: music, audio: audio)
            )
            .overlay {
                if settings.edgeLightEnabled {
                    EdgeLightView(settings: settings, music: music, audio: audio)
                        .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea()
        .overlay {
            if !settings.hasCompletedOnboarding {
                OnboardingView(settings: settings, music: music, onFinish: onFinishOnboarding)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: settings.hasCompletedOnboarding)
        .preferredColorScheme(settings.appearanceMode == .light ? .light : .dark)
        .frame(minWidth: 640, minHeight: 500)
        .onAppear {
            bumpHUD()
        }
    }

    // MARK: - Top-Center Floating Liquid Glass Backdrop Switcher (1-Click, Auto-Hiding)

    private var topBackdropGlassPill: some View {
        ViewThatFits(in: .horizontal) {
            backdropPill(showsEveryLabel: true)
            backdropPill(showsEveryLabel: false)
        }
    }

    /// A narrow window shows icons only, with a label on the selected stage.
    private func backdropPill(showsEveryLabel: Bool) -> some View {
        HStack(spacing: 3) {
            ForEach(StageBackdropMode.allCases) { mode in
                let active = settings.stageBackdrop == mode
                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
                        settings.stageBackdrop = mode
                    }
                    bumpHUD()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode.icon)
                            .font(.system(size: 11, weight: .semibold))
                        if showsEveryLabel || active {
                            Text(mode.label)
                                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                .fixedSize()
                        }
                    }
                    .foregroundStyle(active ? .white : uiInk.opacity(0.72))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(active ? pal.primary.opacity(isLightUI ? 0.85 : 0.48) : .clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .help(mode.label)
                .accessibilityLabel(mode.label)
                .accessibilityAddTraits(active ? .isSelected : [])
            }

        }
        .padding(4)
        .liquidGlassCapsule(tint: isLightUI ? Color.white.opacity(0.45) : Color.black.opacity(0.22), interactive: true)
    }

    // MARK: - Minimal Top-Right Pill (Layout + Settings)

    private var minimalTopRightPill: some View {
        HStack(spacing: 4) {
            Menu {
                ForEach(StageLayoutMode.allCases) { layout in
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            settings.stageLayout = layout
                        }
                    } label: {
                        if settings.stageLayout == layout {
                            Label(layout.label, systemImage: "checkmark")
                        } else {
                            Label(layout.label, systemImage: layout.icon)
                        }
                    }
                }
            } label: {
                Image(systemName: settings.stageLayout.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(uiInk.opacity(0.90))
                    .frame(width: 34, height: 32)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Stage Layout")
            .accessibilityLabel("Stage layout")

            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    showSettings.toggle()
                }
            } label: {
                Image(systemName: showSettings ? "xmark" : "slider.horizontal.3")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(showSettings ? pal.primary : uiInk.opacity(0.90))
                    .frame(width: 34, height: 32)
            }
            .buttonStyle(.plain)
            .help("Settings")
            .accessibilityLabel(showSettings ? "Close settings" : "Open settings")
            .keyboardShortcut(",", modifiers: .command)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .liquidGlassCapsule(tint: isLightUI ? Color.white.opacity(0.45) : Color.black.opacity(0.22), interactive: true)
    }

    // MARK: - Single Iconic Floating Bottom Player Pill

    private var minimalBottomPlayerPill: some View {
        HStack(spacing: 16) {
            // Tiny Album Art + Title/Artist
            HStack(spacing: 10) {
                Group {
                    if let art = music.artwork {
                        Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        ZStack {
                            LinearGradient(colors: [pal.primary, pal.secondary], startPoint: .topLeading, endPoint: .bottomTrailing)
                            Image(systemName: "music.note").font(.caption).foregroundStyle(.white)
                        }
                    }
                }
                .frame(width: 38, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(music.currentTrack.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(uiInk)
                        .lineLimit(1)
                    Text(music.currentTrack.artist)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(uiInk.opacity(0.62))
                        .lineLimit(1)
                }
                .frame(width: 148, alignment: .leading)
            }

            // Transport + Ultra-Thin Scrubber
            VStack(spacing: 5) {
                HStack(spacing: 20) {
                    Button { music.previousTrack() } label: {
                        Image(systemName: "backward.fill").font(.system(size: 13))
                    }.buttonStyle(.plain).help("Previous (←)").accessibilityLabel("Previous track")

                    Button { music.togglePlayPause() } label: {
                        Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .frame(width: 22, height: 22)
                    }.buttonStyle(.plain).help(music.isPlaying ? "Pause (Space)" : "Play (Space)").accessibilityLabel(music.isPlaying ? "Pause" : "Play")

                    Button { music.nextTrack() } label: {
                        Image(systemName: "forward.fill").font(.system(size: 13))
                    }.buttonStyle(.plain).help("Next (→)").accessibilityLabel("Next track")
                }
                .foregroundStyle(uiInk)

                StageScrubberBar(
                    timeline: music.timeline,
                    duration: music.currentTrack.duration,
                    isPlaying: music.isPlaying,
                    ink: uiInk,
                    onSeek: { music.seek(to: $0) }
                )
                .frame(height: 8)
            }
            .frame(width: 240)

            // Just 2 Clean Menus: Lyric Style + Audio FX
            HStack(spacing: 6) {
                Menu {
                    Section("Lyric Style") {
                        ForEach(LyricStyle.allCases) { style in
                            Button {
                                withAnimation(.easeInOut(duration: 0.25)) {
                                    settings.lyricStyle = style
                                }
                            } label: {
                                if settings.lyricStyle == style {
                                    Label(style.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(style.rawValue)
                                }
                            }
                        }
                    }
                    Section("Sync Nudge (\(String(format: "%+.1fs", settings.lyricsOffsetSeconds)))") {
                        Text(lyrics.statusMessage)
                        Button("Earlier (+0.1s)") { settings.lyricsOffsetSeconds = min(15, settings.lyricsOffsetSeconds + 0.1) }
                        Button("Later (-0.1s)") { settings.lyricsOffsetSeconds = max(-15, settings.lyricsOffsetSeconds - 0.1) }
                        if abs(settings.lyricsOffsetSeconds) > 0.01 {
                            Button("Reset Sync (0.0s)") { settings.lyricsOffsetSeconds = 0 }
                        }
                    }
                } label: {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(uiInk.opacity(0.88))
                        .frame(width: 32, height: 32)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Lyric Style & Sync")
                .accessibilityLabel("Lyric style and sync")

                Menu {
                    ForEach(AudioFXPreset.allCases) { preset in
                        Button {
                            settings.applyAudioPreset(preset)
                        } label: {
                            if settings.audioFXPreset == preset {
                                Label(preset.rawValue, systemImage: "checkmark")
                            } else {
                                Text(preset.label)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "waveform")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(settings.audioFXEnabled ? pal.primary : uiInk.opacity(0.88))
                        .frame(width: 32, height: 32)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Audio FX")
                .accessibilityLabel("Audio FX")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .liquidGlassCapsule(tint: isLightUI ? Color.white.opacity(0.48) : Color.black.opacity(0.32), interactive: true)
    }

    private func bumpHUD() {
        showHUD = true
        hideHUDTask?.cancel()
        hideHUDTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled && !showSettings {
                showHUD = false
            }
        }
    }
}

private struct StageScrubberBar: View {
    let timeline: PlaybackTimeline
    let duration: Double
    let isPlaying: Bool
    let ink: Color
    let onSeek: (Double) -> Void

    @State private var pausedPosition: Double?

    /// The bar moves less than a pixel at a time, so it does not need to follow every step of the song.
    private static let steps = 4.0

    var body: some View {
        LiveTimeline(fps: Self.steps, isPlaying: isPlaying) { _ in bar(at: isPlaying ? timeline.position : pausedPosition ?? timeline.position) }
            // A paused song only moves when someone seeks.
            .onReceive(timeline.$position) { if !isPlaying, pausedPosition != $0 { pausedPosition = $0 } }
            .onChange(of: isPlaying) { pausedPosition = timeline.position }
    }

    private func bar(at position: Double) -> some View {
        GeometryReader { geo in
            let pct = duration > 0 ? min(1, max(0, position / duration)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(ink.opacity(0.18)).frame(height: 3)
                Capsule()
                    .fill(ink.opacity(0.90))
                    .frame(width: max(3, geo.size.width * pct), height: 3)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { val in
                        guard duration > 0 else { return }
                        let ratio = min(1, max(0, val.location.x / geo.size.width))
                        onSeek(ratio * duration)
                    }
            )
            .playbackPositionAccessibility(position: position, duration: duration, onSeek: onSeek)
        }
    }
}
