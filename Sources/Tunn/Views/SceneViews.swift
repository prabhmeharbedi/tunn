import SwiftUI

// MARK: - 1. Full-Screen Album Takeover (⌃⌥Space)

struct FullScreenSceneView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var lyrics: LyricsService
    let audio: AudioSyncEngine
    var onDismiss: () -> Void

    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?

    private var pal: AlbumPalette {
        settings.effectivePalette(from: music.palette)
    }

    var body: some View {
        ZStack {
            // Stage backdrop
            StageBackdropView(
                settings: settings, music: music, audio: audio,
                isCovered: StageContentView.showsScene(settings: settings, lyrics: lyrics, layout: settings.stageLayout)
            )

            StageSceneView(settings: settings, music: music, lyrics: lyrics, audio: audio, layout: settings.stageLayout)

            // Optional Edge Lighting inside full-screen takeover
            if settings.edgeLightEnabled {
                EdgeLightView(settings: settings, music: music, audio: audio)
            }

            StageContentView(settings: settings, music: music, lyrics: lyrics, audio: audio, layout: settings.stageLayout)
                .padding(.horizontal, 60)
                .padding(.top, 84)
                .padding(.bottom, 130)

            // Auto-revealing Apple Liquid Glass Full-Screen HUD (Backdrop + Layout + Styles + Transport + Exit)
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    // Backdrop switcher right inside Full-Screen
                    HStack(spacing: 4) {
                        ForEach(StageBackdropMode.allCases) { mode in
                            let active = settings.stageBackdrop == mode
                            Button {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                    settings.stageBackdrop = mode
                                }
                                bumpControls()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: mode.icon).font(.system(size: 11, weight: .semibold))
                                    Text(mode.label).font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                }
                                .foregroundStyle(active ? .white : .white.opacity(0.72))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(active ? pal.primary.opacity(0.45) : .clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                    .liquidGlassCapsule(interactive: true)

                    Spacer()

                    // Layout switcher + Exit pill
                    LiquidGlassGroup(spacing: 8) {
                        HStack(spacing: 8) {
                            HStack(spacing: 3) {
                                ForEach(StageLayoutMode.allCases) { layout in
                                    let active = settings.stageLayout == layout
                                    Button {
                                        withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                                            settings.stageLayout = layout
                                        }
                                        bumpControls()
                                    } label: {
                                        Image(systemName: layout.icon)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(active ? .white : .white.opacity(0.65))
                                            .frame(width: 32, height: 30)
                                            .background(active ? pal.primary.opacity(0.45) : .clear, in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .help(layout.label)
                                    .accessibilityLabel(layout.label)
                                }
                            }
                            .padding(3)
                            .liquidGlassCapsule(interactive: true)

                            Button(action: onDismiss) {
                                Label("Exit (Esc)", systemImage: "xmark")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                            .liquidGlassCapsule(interactive: true)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 24)

                Spacer()

                // Bottom Style Carousel + Transport
                VStack(spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(LyricStyle.allCases) { style in
                                let selected = settings.lyricStyle == style
                                Button {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                        settings.lyricStyle = style
                                    }
                                    bumpControls()
                                } label: {
                                    Text(style.rawValue)
                                        .font(.system(size: 12, weight: selected ? .bold : .medium))
                                        .foregroundStyle(selected ? .white : .white.opacity(0.78))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 7)
                                }
                                .buttonStyle(.plain)
                                .liquidGlassCapsule(tint: selected ? pal.primary.opacity(0.45) : nil, interactive: true)
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                    .frame(maxWidth: 940)

                    HStack(spacing: 24) {
                        Button(action: { music.previousTrack(); bumpControls() }) {
                            Image(systemName: "backward.fill").font(.system(size: 16)).foregroundStyle(.white.opacity(0.88))
                        }.buttonStyle(.plain).accessibilityLabel("Previous track")

                        Button(action: { music.togglePlayPause(); bumpControls() }) {
                            Image(systemName: music.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 36))
                                .foregroundStyle(.white)
                        }.buttonStyle(.plain).accessibilityLabel(music.isPlaying ? "Pause" : "Play")

                        Button(action: { music.nextTrack(); bumpControls() }) {
                            Image(systemName: "forward.fill").font(.system(size: 16)).foregroundStyle(.white.opacity(0.88))
                        }.buttonStyle(.plain).accessibilityLabel("Next track")
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 8)
                    .liquidGlassCapsule(tint: pal.deep.opacity(0.30), interactive: true)
                }
                .padding(.bottom, 26)
            }
            .opacity(showControls ? 1.0 : 0.0)
            .allowsHitTesting(showControls)
            .animation(.easeInOut(duration: 0.30), value: showControls)
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active:
                bumpControls()
            case .ended:
                break
            }
        }
        .onTapGesture { bumpControls() }
        .onAppear { bumpControls() }
        .onExitCommand(perform: onDismiss)
    }

    private func bumpControls() {
        showControls = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled {
                showControls = false
            }
        }
    }
}

// MARK: - 2. Ambient Standby / Lock Screen Scene (⌃⌥L)

struct StandbyLockSceneView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var lyrics: LyricsService
    let audio: AudioSyncEngine
    var onDismiss: () -> Void

    private var pal: AlbumPalette {
        settings.effectivePalette(from: music.palette)
    }

    var body: some View {
        ZStack {
            // Background: either pure OLED black or moody blurred cover
            if settings.standbyMinimalBlack {
                Color.black.ignoresSafeArea()
            } else {
                ZStack {
                    Color.black
                    if let art = music.artwork {
                        Image(nsImage: art)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .blur(radius: 65)
                            .opacity(0.45)
                            .scaleEffect(1.12)
                    }
                    Color.black.opacity(0.45)
                }
                .ignoresSafeArea()
            }

            if settings.edgeLightEnabled {
                EdgeLightView(settings: settings, music: music, audio: audio)
            }

            VStack(spacing: 28) {
                if settings.standbyShowClock {
                    TimelineView(.periodic(from: .now, by: 1.0)) { context in
                        VStack(spacing: 6) {
                            Text(context.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(.white.opacity(0.75))
                            Text(context.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                                .font(.system(size: 98, weight: .bold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.94))
                                .shadow(color: pal.primary.opacity(0.35), radius: 24)
                        }
                    }
                    .padding(.top, 44)
                }

                Spacer()

                // Kinetic Lyrics Centerpiece
                KineticLyricsView(settings: settings, music: music, lyrics: lyrics, audio: audio, forceFullScale: true)
                    .frame(maxWidth: 820, maxHeight: 320)

                Spacer()

                // Bottom Album & Controls Dock
                if settings.standbyShowAlbum {
                    HStack(spacing: 16) {
                        if let art = music.artwork {
                            Image(nsImage: art)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 54, height: 54)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(music.currentTrack.title)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(music.currentTrack.artist)
                                .font(.system(size: 13))
                                .foregroundStyle(.white.opacity(0.68))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 24)
                        HStack(spacing: 18) {
                            Button(action: { music.previousTrack() }) {
                                Image(systemName: "backward.fill").foregroundStyle(.white.opacity(0.85))
                            }.buttonStyle(.plain).accessibilityLabel("Previous track")
                            Button(action: { music.togglePlayPause() }) {
                                Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.title3)
                                    .foregroundStyle(.white)
                            }.buttonStyle(.plain).accessibilityLabel(music.isPlaying ? "Pause" : "Play")
                            Button(action: { music.nextTrack() }) {
                                Image(systemName: "forward.fill").foregroundStyle(.white.opacity(0.85))
                            }.buttonStyle(.plain).accessibilityLabel("Next track")
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .frame(width: 420)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.18), lineWidth: 1))
                }

                Text("Press Esc or Click to Return to Desktop  •  ⌃⌥L")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.35))
                    .padding(.bottom, 26)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onDismiss)
        .onExitCommand(perform: onDismiss)
    }
}

// MARK: - 3. Live Song Wallpaper & Clean Desktop Cloak

struct LiveWallpaperView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    let audio: AudioSyncEngine

    private var pal: AlbumPalette {
        settings.effectivePalette(from: music.palette)
    }

    var body: some View {
        LiveTimeline(fps: 24, isPlaying: music.isPlaying) { date in
            let t = date.timeIntervalSinceReferenceDate
            ZStack {
                LinearGradient(
                    colors: [pal.deep, pal.primary.opacity(0.55), pal.secondary.opacity(0.45), pal.deep],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                if let art = music.artwork {
                    Image(nsImage: art)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .scaleEffect(1.12 + CGFloat(sin(t * 0.18) * 0.04))
                        .blur(radius: CGFloat(settings.wallpaperBlur))
                        .opacity(0.88)
                }

                // Subtle vignette so menu bar & widgets stay legible
                RadialGradient(
                    colors: [.clear, .black.opacity(0.42)],
                    center: .center,
                    startRadius: 260,
                    endRadius: 1100
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
