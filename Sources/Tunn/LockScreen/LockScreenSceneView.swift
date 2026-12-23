import SwiftUI

enum LockScreenBackdrop: String, CaseIterable, Identifiable, Codable {
    case black = "Black"
    case cover = "Cover"
    case wallpaper = "Your Wallpaper"

    var id: String { rawValue }
}

/// What the lock screen looks like while a song plays: clock, lyrics and light, with room for the password.
struct LockScreenSceneView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var lyrics: LyricsService
    @ObservedObject var stage: LockScreenStage
    let audio: AudioSyncEngine
    /// The first display has the clock and the password field of macOS.
    let hasLogin: Bool
    let notch: CGSize?

    @State private var isShown = false

    private var palette: AlbumPalette { settings.effectivePalette(from: music.palette) }
    /// Some scenes bring their own background, which would hide the wallpaper.
    private var style: LyricStyle { settings.lockScreenBackdrop == .wallpaper ? settings.lyricStyle.floating : settings.lyricStyle }
    /// Lets the clock and password of macOS through instead of covering them.
    private var isClear: Bool { settings.lockScreenBackdrop == .wallpaper || stage.isSteppingAside }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                picture(geo.size)
                    .opacity(stage.isSteppingAside ? 0 : 1)
                    .mask { LoginWindowMask(isOpen: hasLogin) }
                if settings.edgeLightEnabled {
                    EdgeLightView(settings: settings, music: music, audio: audio, notch: notch)
                }
            }
        }
        .opacity(isShown ? 1 : 0)
        .animation(.easeInOut(duration: 0.35), value: stage.isSteppingAside)
        .onAppear { withAnimation(.easeOut(duration: 0.7)) { isShown = true } }
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    private func picture(_ size: CGSize) -> some View {
        ZStack(alignment: .top) {
            backdrop
            if lyrics.lines.isEmpty {
                AlbumArtworkShowcaseView(settings: settings, music: music, audio: audio, coverSize: size.height * 0.42)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let scene = style.scene {
                LyricSceneView(
                    settings: settings, music: music, lyrics: lyrics, audio: audio, scene: scene,
                    insets: NSEdgeInsets(top: size.height * 0.21, left: size.width * 0.03, bottom: size.height * 0.15, right: size.width * 0.03)
                )
            } else {
                KineticLyricsView(
                    settings: settings, music: music, lyrics: lyrics, audio: audio, forceFullScale: true,
                    displayScale: StageMetrics.textScale(for: size)
                )
                .padding(.top, size.height * 0.21)
                .padding(.bottom, size.height * 0.15)
            }
            if hasLogin, !isClear { LockScreenClock(color: clockColor, height: size.height).padding(.top, size.height * 0.065) }
        }
    }

    @ViewBuilder
    private var backdrop: some View {
        switch settings.lockScreenBackdrop {
        case .black: Color.black
        case .cover:
            // An overlay, because a square picture that fills a wide screen would make everything around it taller.
            Color.black
                .overlay {
                    if let art = music.artwork {
                        Image(nsImage: art).resizable().aspectRatio(contentMode: .fill).blur(radius: 50, opaque: true).scaleEffect(1.2).opacity(0.5)
                    }
                }
                .clipped()
        case .wallpaper: Color.black.opacity(0.42)
        }
    }

    private var clockColor: Color { palette.primary.mix(with: .white, amount: 0.72) }
}

private struct LockScreenClock: View {
    let color: Color
    let height: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(spacing: 0) {
                Text(context.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.system(size: height * 0.021, weight: .semibold))
                Text(context.date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits)))
                    .font(.system(size: height * 0.098, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText())
            }
            .foregroundStyle(color)
            // Pale covers would swallow the numbers.
            .shadow(color: .black.opacity(0.5), radius: height * 0.016)
        }
    }
}

/// Leaves a soft opening where macOS asks for the password.
private struct LoginWindowMask: View {
    let isOpen: Bool

    var body: some View {
        GeometryReader { geo in
            Rectangle().overlay {
                if isOpen {
                    Ellipse()
                        .frame(width: 300, height: 58)
                        .blur(radius: 14)
                        .position(x: geo.size.width / 2, y: geo.size.height * 0.935)
                        .blendMode(.destinationOut)
                }
            }
            .compositingGroup()
        }
    }
}

/// Cover, title and playback buttons in the corner of the lock screen.
struct LockScreenPlayer: View {
    static let size = CGSize(width: 330, height: 76)

    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var stage: LockScreenStage

    var body: some View {
        HStack(spacing: 12) {
            SongBadge(music: music, palette: settings.effectivePalette(from: music.palette), size: 48)
            Spacer(minLength: 4)
            button("backward.fill", "Previous song") { music.previousTrack() }
            button(music.isPlaying ? "pause.fill" : "play.fill", music.isPlaying ? "Pause" : "Play") { music.togglePlayPause() }
            button("forward.fill", "Next song") { music.nextTrack() }
        }
        .padding(.horizontal, 14)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(.white.opacity(0.14), lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }

    private func button(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).frame(width: 30, height: 34).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private extension Color {
    func mix(with other: NSColor, amount: CGFloat) -> Color {
        Color(nsColor: NSColor(self).usingColorSpace(.sRGB)?.blended(withFraction: amount, of: other) ?? other)
    }
}
