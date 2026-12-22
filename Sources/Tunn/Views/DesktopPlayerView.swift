import SwiftUI

struct DesktopPlayerView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    let audio: AudioSyncEngine

    var onOpenFullScreen: () -> Void
    var onOpenStudio: () -> Void

    @State private var isHovering: Bool = false

    private var pal: AlbumPalette {
        settings.effectivePalette(from: music.palette)
    }

    var body: some View {
        Group {
            switch settings.miniPlayerStyle {
            case .glassCard:
                glassCardView
            case .vinyl:
                vinylView
            case .compactBar:
                compactBarView
            case .albumPill:
                albumPillView
            }
        }
        .onHover { isHovering = $0 }
        .overlay(alignment: .topLeading) {
            if isHovering {
                Button {
                    settings.miniPlayerEnabled = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 18, height: 18)
                        .background(.black.opacity(0.55), in: Circle())
                        .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .help("Hide Mini-Player")
                .accessibilityLabel("Hide mini-player")
                .offset(x: 6, y: 6)
                .transition(.opacity)
            }
        }
        .contextMenu {
            Button("Open Tunn Studio") { onOpenStudio() }
            Button("Full-Screen Album (⌃⌥Space)") { onOpenFullScreen() }
            Divider()
            Button("Hide Mini-Player") { settings.miniPlayerEnabled = false }
        }
    }

    // MARK: - 1. Glass Card

    private var glassCardView: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                albumArtView(size: 62, cornerRadius: 12)

                VStack(alignment: .leading, spacing: 3) {
                    Text(music.currentTrack.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(music.currentTrack.artist)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                    if !music.currentTrack.album.isEmpty {
                        Text(music.currentTrack.album)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.45))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)

                VStack(spacing: 6) {
                    Button(action: onOpenFullScreen) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                    .help("Full-Screen Album (⌃⌥Space)")
                    .accessibilityLabel("Full-screen album")

                    Button(action: onOpenStudio) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                    .help("Open Tunn Studio")
                    .accessibilityLabel("Open Tunn Studio")
                }
            }

            progressScrubber

            HStack(spacing: 22) {
                DesktopElapsedTimeLabel(timeline: music.timeline)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))

                Spacer()

                transportButtons(iconSize: 15)

                Spacer()

                Text(formatTime(music.currentTrack.duration))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .padding(14)
        .frame(width: 310)
        .background(WindowDragArea())
        .liquidGlassCard(cornerRadius: 22, tint: pal.primary.opacity(0.22), interactive: true)
        .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
    }

    // MARK: - 2. Vinyl Turntable

    private var vinylView: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !music.isPlaying)) { timeline in
            let deg = (timeline.date.timeIntervalSinceReferenceDate * 28.0).truncatingRemainder(dividingBy: 360)

            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(white: 0.16), Color(white: 0.05), Color(white: 0.12), Color(white: 0.04)],
                                center: .center,
                                startRadius: 14,
                                endRadius: 42
                            )
                        )
                        .frame(width: 82, height: 82)
                        .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 1))

                    albumArtView(size: 40, cornerRadius: 20)
                    Circle().fill(.black).frame(width: 8, height: 8)
                }
                .rotationEffect(.degrees(music.isPlaying ? deg : 0))
                .shadow(color: pal.primary.opacity(0.5), radius: 14)

                VStack(alignment: .leading, spacing: 6) {
                    Text(music.currentTrack.title)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(music.currentTrack.artist)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)

                    transportButtons(iconSize: 13)
                        .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(width: 280)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.ultraThinMaterial)
                    WindowDragArea()
                }
            )
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(pal.primary.opacity(0.35), lineWidth: 1))
            .shadow(color: .black.opacity(0.45), radius: 20, y: 8)
        }
    }

    // MARK: - 3. Compact Bar

    private var compactBarView: some View {
        HStack(spacing: 12) {
            albumArtView(size: 38, cornerRadius: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(music.currentTrack.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(music.currentTrack.artist)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
            }

            Spacer(minLength: 6)
            transportButtons(iconSize: 13)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: 310)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [pal.deep.opacity(0.88), pal.primary.opacity(0.35)], startPoint: .leading, endPoint: .trailing))
                WindowDragArea()
            }
        )
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.16), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
    }

    // MARK: - 4. Album Pill

    private var albumPillView: some View {
        HStack(spacing: 10) {
            albumArtView(size: 32, cornerRadius: 16)
            Text(music.currentTrack.title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            // Live mini 4-bar beat equalizer
            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !music.isPlaying)) { _ in
                HStack(spacing: 2.5) {
                    ForEach(0..<4, id: \.self) { i in
                        let h = max(4, CGFloat(audio.spectrum[min(i * 4, 23)]) * 18)
                        Capsule()
                            .fill(pal.accent)
                            .frame(width: 3, height: music.isPlaying ? h : 4)
                    }
                }
            }
            Button(action: { music.togglePlayPause() }) {
                Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(music.isPlaying ? "Pause" : "Play")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(WindowDragArea())
        .liquidGlassCapsule(tint: pal.primary.opacity(0.22), interactive: true)
        .shadow(color: pal.primary.opacity(0.35), radius: 14, y: 4)
    }

    // MARK: - Shared Subviews

    private func albumArtView(size: CGFloat, cornerRadius: CGFloat) -> some View {
        Group {
            if let img = music.artwork {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [pal.primary, pal.secondary], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.4))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private func transportButtons(iconSize: CGFloat) -> some View {
        HStack(spacing: 16) {
            Button(action: { music.previousTrack() }) {
                Image(systemName: "backward.fill")
                    .font(.system(size: iconSize))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous track")

            Button(action: { music.togglePlayPause() }) {
                Image(systemName: music.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: iconSize * 1.55))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(music.isPlaying ? "Pause" : "Play")

            Button(action: { music.nextTrack() }) {
                Image(systemName: "forward.fill")
                    .font(.system(size: iconSize))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Next track")
        }
    }

    private var progressScrubber: some View {
        DesktopProgressScrubber(
            timeline: music.timeline,
            duration: music.currentTrack.duration,
            pal: pal,
            onSeek: { music.seek(to: $0) }
        )
        .frame(height: 10)
    }

    private func formatTime(_ sec: Double) -> String {
        guard sec.isFinite && sec >= 0 else { return "0:00" }
        let s = Int(sec)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct DesktopElapsedTimeLabel: View {
    @ObservedObject var timeline: PlaybackTimeline

    var body: some View {
        let sec = timeline.position
        let text: String = {
            guard sec.isFinite && sec >= 0 else { return "0:00" }
            let s = Int(sec)
            return String(format: "%d:%02d", s / 60, s % 60)
        }()
        Text(text)
    }
}

private struct DesktopProgressScrubber: View {
    @ObservedObject var timeline: PlaybackTimeline
    let duration: Double
    let pal: AlbumPalette
    let onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let progress = duration > 0 ? min(1, max(0, timeline.position / duration)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16)).frame(height: 4)
                Capsule()
                    .fill(LinearGradient(colors: [pal.primary, pal.accent], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(4, geo.size.width * progress), height: 4)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { value in
                        guard duration > 0 else { return }
                        let pct = min(1, max(0, value.location.x / geo.size.width))
                        onSeek(pct * duration)
                    }
            )
            .playbackPositionAccessibility(position: timeline.position, duration: duration, onSeek: onSeek)
        }
    }
}
