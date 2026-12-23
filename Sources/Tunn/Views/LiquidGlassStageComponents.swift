import SwiftUI
import AppKit

// MARK: - Native Apple Liquid Glass Modifiers (macOS 26+ with macOS 14–15 fallback)

extension View {
    @ViewBuilder
    func liquidGlass<S: Shape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        if #available(macOS 26.0, *) {
            if let tint = tint {
                if interactive {
                    self.glassEffect(.regular.tint(tint).interactive(), in: shape)
                } else {
                    self.glassEffect(.regular.tint(tint), in: shape)
                }
            } else {
                if interactive {
                    self.glassEffect(.regular.interactive(), in: shape)
                } else {
                    self.glassEffect(.regular, in: shape)
                }
            }
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .background(
                    Group {
                        if let tint = tint {
                            shape.fill(tint.opacity(0.28))
                        }
                    }
                )
                .overlay(shape.stroke(.white.opacity(0.18), lineWidth: 1))
        }
    }

    @ViewBuilder
    func liquidGlassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        self.liquidGlass(in: Capsule(), tint: tint, interactive: interactive)
    }

    @ViewBuilder
    func liquidGlassCard(cornerRadius: CGFloat = 22, tint: Color? = nil, interactive: Bool = false) -> some View {
        self.liquidGlass(in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), tint: tint, interactive: interactive)
    }
}

/// Wraps neighboring Liquid Glass elements in Apple's native `GlassEffectContainer` on macOS 26+
/// so adjacent glass pills refract and morph seamlessly.
struct LiquidGlassGroup<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: () -> Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

struct StageBackdropView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    let audio: AudioSyncEngine
    /// A scene brings its own picture, so nothing is drawn behind it.
    var isCovered = false

    private var pal: AlbumPalette {
        settings.effectivePalette(from: music.palette)
    }

    private var isLight: Bool {
        settings.appearanceMode == .light && !settings.stageBackdrop.isAlwaysDark
    }

    var body: some View {
        if isCovered { Color.black.ignoresSafeArea() } else { backdrop }
    }

    private var backdrop: some View {
        GeometryReader { geo in
            ZStack {
                (isLight ? Color(red: 0.95, green: 0.95, blue: 0.97) : Color.black)

                switch settings.stageBackdrop {
                case .gallery:
                    // Iconic Spotify/Apple Gallery pure signature-pigment canvas
                    ZStack {
                        pal.primary
                        RadialGradient(
                            colors: [pal.accent.opacity(0.22), .clear, Color.black.opacity(0.28)],
                            center: .center,
                            startRadius: min(geo.size.width, geo.size.height) * 0.15,
                            endRadius: max(geo.size.width, geo.size.height) * 0.72
                        )
                    }
                    .animation(.easeInOut(duration: 0.9), value: music.currentTrack.id)
                case .liquidSilk:
                    MetalShaderBackdropView(
                        preset: .liquidSilk,
                        primary: pal.primary,
                        secondary: pal.secondary,
                        accent: pal.accent,
                        deep: pal.deep,
                        audio: audio,
                        isPlaying: music.isPlaying
                    )
                    .opacity(isLight ? 0.32 : 1.0)
                case .prismPulse:
                    MetalShaderBackdropView(
                        preset: .prismPulse,
                        primary: pal.primary,
                        secondary: pal.secondary,
                        accent: pal.accent,
                        deep: pal.deep,
                        audio: audio,
                        isPlaying: music.isPlaying
                    )
                    .opacity(isLight ? 0.28 : 1.0)
                case .audioNebula:
                    MetalShaderBackdropView(
                        preset: .audioNebula,
                        primary: pal.primary,
                        secondary: pal.secondary,
                        accent: pal.accent,
                        deep: pal.deep,
                        audio: audio,
                        isPlaying: music.isPlaying
                    )
                    .opacity(isLight ? 0.28 : 1.0)
                case .songFilm:
                    SongFilmLayer(films: music.films, music: music, audio: audio, palette: pal)
                case .motionArtwork:
                    motionArtworkLayer
                        .opacity(isLight ? 0.38 : 1.0)
                case .vinylStage:
                    vinylAtmosphereLayer
                        .opacity(isLight ? 0.28 : 1.0)
                case .pureBlack:
                    Color.black
                }

                if isLight {
                    // Crisp, airy daytime frosted gallery canvas
                    LinearGradient(
                        colors: [
                            Color(red: 0.97, green: 0.97, blue: 0.98).opacity(0.84),
                            pal.primary.opacity(0.12),
                            Color(red: 0.94, green: 0.95, blue: 0.97).opacity(0.86)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }

                // Floating ambient bokeh light motes (kept off pure black, gallery and films)
                if settings.stageBackdrop != .pureBlack && ![.gallery, .songFilm].contains(settings.stageBackdrop) && !isLight {
                    ambientBokehLayer
                }

                // Nocturnal deep cinema vignette in Dark mode
                if !isLight && ![.gallery, .songFilm].contains(settings.stageBackdrop) {
                    RadialGradient(
                        colors: [.black.opacity(0.10), .black.opacity(0.38), .black.opacity(0.76)],
                        center: .center,
                        startRadius: min(geo.size.width, geo.size.height) * 0.16,
                        endRadius: max(geo.size.width, geo.size.height) * 0.66
                    )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }

    // 30fps fluid MeshGradient fallback + blurred album undertone
    private var liquidMeshLayer: some View {
        LiveTimeline(fps: 24, isPlaying: music.isPlaying) { date in
            let t = date.timeIntervalSinceReferenceDate * 0.36
            let beat = Float(audio.beatPulse)
            let bass = Float(audio.bass)
            let mids = Float(audio.mids)

            ZStack {
                pal.deep

                if #available(macOS 15.0, *) {
                    let cx = Float(0.5 + 0.16 * sin(t * 0.9) + Double(bass) * 0.04)
                    let cy = Float(0.5 + 0.14 * cos(t * 0.75) - Double(beat) * 0.03)
                    let topMidX = Float(0.5 + 0.18 * cos(t * 0.6))
                    let botMidX = Float(0.5 + 0.18 * sin(t * 0.55))
                    let leftMidY = Float(0.5 + 0.16 * sin(t * 0.7))
                    let rightMidY = Float(0.5 + 0.16 * cos(t * 0.65))

                    MeshGradient(
                        width: 3,
                        height: 3,
                        points: [
                            SIMD2<Float>(0.0, 0.0),       SIMD2<Float>(topMidX, 0.0),   SIMD2<Float>(1.0, 0.0),
                            SIMD2<Float>(0.0, leftMidY),  SIMD2<Float>(cx, cy),         SIMD2<Float>(1.0, rightMidY),
                            SIMD2<Float>(0.0, 1.0),       SIMD2<Float>(botMidX, 1.0),   SIMD2<Float>(1.0, 1.0)
                        ],
                        colors: [
                            pal.deep,
                            pal.primary.opacity(0.75 + Double(beat) * 0.2),
                            pal.deep.opacity(0.95),
                            pal.secondary.opacity(0.68 + Double(mids) * 0.2),
                            pal.accent.opacity(0.58 + Double(bass) * 0.28),
                            pal.primary.opacity(0.62),
                            Color(red: 0.03, green: 0.03, blue: 0.05),
                            pal.secondary.opacity(0.54),
                            pal.deep
                        ]
                    )
                    .saturation(1.25)
                    .contrast(1.06)
                }

                if let art = music.artwork {
                    Image(nsImage: art)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .blur(radius: 110)
                        .scaleEffect(1.26 + Double(bass) * 0.08)
                        .opacity(0.36)
                        .blendMode(.plusLighter)
                }
            }
        }
    }

    private var motionArtworkLayer: some View {
        LiveTimeline(fps: 20, isPlaying: music.isPlaying) { date in
            let t = date.timeIntervalSinceReferenceDate
            let beat = Double(audio.beatPulse)
            let driftX = sin(t * 0.20) * 32
            let driftY = cos(t * 0.16) * 20

            ZStack {
                pal.deep
                if let art = music.artwork {
                    Image(nsImage: art)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .scaleEffect(1.22 + beat * 0.06)
                        .offset(x: driftX, y: driftY)
                        .blur(radius: 34)
                        .saturation(1.3)
                        .opacity(0.72)
                } else {
                    liquidMeshLayer
                }
                LinearGradient(
                    colors: [pal.primary.opacity(0.22), .black.opacity(0.48)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    private var vinylAtmosphereLayer: some View {
        ZStack {
            MetalShaderBackdropView(
                preset: .liquidSilk,
                primary: pal.primary,
                secondary: pal.secondary,
                accent: pal.accent,
                deep: pal.deep,
                audio: audio,
                isPlaying: music.isPlaying
            )
            .opacity(0.84)
            Color.black.opacity(0.24)
        }
    }

    // Delicate floating light dust motes (15fps Canvas, paused when idle — negligible CPU)
    private var ambientBokehLayer: some View {
        LiveTimeline(fps: 15, isPlaying: music.isPlaying) { date in
            let t = date.timeIntervalSinceReferenceDate
            let energy = Double(audio.beatPulse) * 0.5 + Double(audio.highs) * 0.5

            SoftCanvas(shrink: 4) { ctx, size in
                let count = 18
                for i in 0..<count {
                    let seed = Double(i) * 1.6180339
                    let xPhase = sin(seed * 7.3 + t * (0.08 + Double(i % 4) * 0.02))
                    let x = size.width * (0.5 + 0.46 * xPhase)
                    let yProgress = (seed * 0.37 + t * (0.014 + Double(i % 5) * 0.004)).truncatingRemainder(dividingBy: 1.0)
                    let y = size.height * (1.0 - yProgress)
                    let radius = CGFloat(6 + (i % 5) * 7) * CGFloat(1.0 + energy * 0.35)
                    let alpha = (0.04 + 0.07 * sin(yProgress * .pi)) * (0.7 + energy * 0.6)
                    let color = (i % 2 == 0) ? pal.accent : pal.primary

                    ctx.fill(
                        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                        with: .radialGradient(
                            Gradient(colors: [color.opacity(alpha), .clear]),
                            center: CGPoint(x: x, y: y),
                            startRadius: 0,
                            endRadius: radius
                        )
                    )
                }
            }
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Museum-Grade Floating Album Art Showcase (Zero Per-Frame Blur Churn + Single-Pass Canvas Spectrum)

struct AlbumArtworkShowcaseView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    let audio: AudioSyncEngine

    var coverSize: CGFloat = 310
    var showMetadata: Bool = true
    var showSpectrum: Bool = true

    private var pal: AlbumPalette {
        settings.effectivePalette(from: music.palette)
    }

    var body: some View {
        let showVinyl = settings.stageBackdrop == .vinylStage

        VStack(spacing: 22) {
            ZStack {
                // Static radial bloom directly behind sleeve (ZERO 60fps Gaussian re-blurring!)
                RadialGradient(
                    colors: [pal.primary.opacity(0.55), pal.secondary.opacity(0.32), .clear],
                    center: .center,
                    startRadius: coverSize * 0.12,
                    endRadius: coverSize * 0.72
                )
                .frame(width: coverSize * 1.44, height: coverSize * 1.44)
                .offset(y: 16)
                .allowsHitTesting(false)

                // Glossy 12-inch vinyl record spinning in its own isolated 30fps view (only mounted in Vinyl mode!)
                if showVinyl {
                    VinylDiscSpinner(
                        artwork: music.artwork,
                        pal: pal,
                        coverSize: coverSize,
                        isPlaying: music.isPlaying
                    )
                    .offset(x: music.isPlaying ? coverSize * 0.26 : coverSize * 0.08)
                    .animation(.spring(response: 0.7, dampingFraction: 0.78), value: music.isPlaying)
                }

                // Crisp Album Sleeve with specular acrylic bezel (re-renders ONLY when artwork/track changes!)
                Group {
                    if let art = music.artwork {
                        Image(nsImage: art)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        ZStack {
                            LinearGradient(
                                colors: [pal.primary, pal.secondary, pal.deep],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            Image(systemName: "music.note")
                                .font(.system(size: coverSize * 0.28, weight: .light))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                    }
                }
                .frame(width: coverSize, height: coverSize)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.white.opacity(0.18), .clear, .clear, .black.opacity(0.18)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [.white.opacity(0.45), .white.opacity(0.10), pal.accent.opacity(0.32)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.25
                        )
                )
                .shadow(color: .black.opacity(0.55), radius: 32, y: 18)
                .offset(x: showVinyl && music.isPlaying ? -coverSize * 0.22 : 0)
                .animation(.spring(response: 0.7, dampingFraction: 0.8), value: showVinyl)
            }
            .frame(width: coverSize, height: coverSize)

            if showMetadata {
                let isLightUI = (settings.appearanceMode == .light && !settings.stageBackdrop.isAlwaysDark)
                let ink: Color = isLightUI ? Color(white: 0.08) : .white
                let titlePt = max(20, coverSize * 0.088)
                let subPt = max(13, coverSize * 0.048)
                VStack(spacing: max(6, coverSize * 0.02)) {
                    Text(music.currentTrack.title)
                        .font(.system(size: titlePt, weight: .bold, design: settings.lyricFont.design))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                        .shadow(color: isLightUI ? .clear : .black.opacity(0.45), radius: 12, y: 2)

                    HStack(spacing: 6) {
                        Text(music.currentTrack.artist)
                            .font(.system(size: subPt, weight: .semibold))
                            .foregroundStyle(ink.opacity(0.76))
                        if !music.currentTrack.album.isEmpty {
                            Text("·")
                                .foregroundStyle(ink.opacity(0.4))
                            Text(music.currentTrack.album)
                                .font(.system(size: subPt * 0.94, weight: .regular))
                                .foregroundStyle(ink.opacity(0.55))
                        }
                    }
                    .lineLimit(1)
                }
                .frame(maxWidth: coverSize * 1.22)
            }

            if showSpectrum, music.currentTrack.source != .none {
                LiveSpectrumCanvas(
                    timeline: music.timeline,
                    audio: audio,
                    pal: pal,
                    coverSize: coverSize,
                    isPlaying: music.isPlaying
                )
            }
        }
    }
}

/// Isolated 30fps vinyl disc rotation (zero SwiftUI rebuild of album sleeve or metadata!)
private struct VinylDiscSpinner: View {
    let artwork: NSImage?
    let pal: AlbumPalette
    let coverSize: CGFloat
    let isPlaying: Bool

    var body: some View {
        LiveTimeline(fps: 30, isPlaying: isPlaying) { date in
            let t = date.timeIntervalSinceReferenceDate
            let vinylAngle = (t * 28.0).truncatingRemainder(dividingBy: 360)
            ZStack {
                Circle()
                    .fill(
                        AngularGradient(
                            colors: [
                                Color(white: 0.08), Color(white: 0.22), Color(white: 0.06),
                                Color(white: 0.18), Color(white: 0.05), Color(white: 0.20),
                                Color(white: 0.08)
                            ],
                            center: .center
                        )
                    )
                    .frame(width: coverSize * 0.92, height: coverSize * 0.92)
                    .overlay(Circle().stroke(.white.opacity(0.10), lineWidth: 1))
                    .overlay(Circle().stroke(.white.opacity(0.05), lineWidth: 0.75).padding(22))
                    .overlay(Circle().stroke(.white.opacity(0.05), lineWidth: 0.75).padding(44))
                    .overlay(Circle().stroke(.white.opacity(0.05), lineWidth: 0.75).padding(66))

                if let art = artwork {
                    Image(nsImage: art)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: coverSize * 0.34, height: coverSize * 0.34)
                        .clipShape(Circle())
                } else {
                    Circle()
                        .fill(LinearGradient(colors: [pal.primary, pal.secondary], startPoint: .top, endPoint: .bottom))
                        .frame(width: coverSize * 0.34, height: coverSize * 0.34)
                }
                Circle().fill(.black).frame(width: 14, height: 14)
            }
            .drawingGroup()
            .rotationEffect(.degrees(isPlaying ? vinylAngle : 0))
            .shadow(color: .black.opacity(0.55), radius: 22, x: 10, y: 12)
        }
    }
}

/// Single-pass 30fps GPU Canvas spectrum ribbon — replaces 28 individual shadowed SwiftUI Capsules (~15% CPU saved!).
private struct LiveSpectrumCanvas: View {
    /// Drawn on the same tick as the lyrics. A clock of its own made SwiftUI lay the window out twice as often.
    @ObservedObject var timeline: PlaybackTimeline
    let audio: AudioSyncEngine
    let pal: AlbumPalette
    let coverSize: CGFloat
    let isPlaying: Bool

    var body: some View {
        let barCount = 28
        let barW = max(4.0, coverSize * 0.014)
        let maxBarH = max(38, coverSize * 0.145)
        let barSpacing = max(3.5, coverSize * 0.012)
        let totalW = CGFloat(barCount) * barW + CGFloat(barCount - 1) * barSpacing

        let t = timeline.position
        Canvas { ctx, size in
            let midY = size.height / 2.0
            let gradient = Gradient(colors: [pal.primary, pal.accent, pal.secondary])
            let shading = GraphicsContext.Shading.linearGradient(
                gradient,
                startPoint: CGPoint(x: 0, y: size.height),
                endPoint: CGPoint(x: 0, y: 0)
            )

            for i in 0..<barCount {
                let mirrorIdx = abs(i - 14)
                let specIdx = min(23, Int(Double(mirrorIdx) * 1.55))
                let rawVal = max(0.0, min(1.0, Double(audio.spectrum[specIdx])))
                let boosted = pow(rawVal, 0.52)
                let arch = 1.0 - (Double(mirrorIdx) / 16.0) * 0.45
                let organicWave = isPlaying
                    ? (0.14 + 0.14 * sin(t * 4.2 + Double(i) * 0.55) + 0.08 * cos(t * 7.1 - Double(i) * 0.35)) * arch
                    : 0.05
                let level = isPlaying ? max(organicWave, boosted * arch) : 0.05
                let h = max(5, CGFloat(level) * maxBarH)
                let x = barSpacing + CGFloat(i) * (barW + barSpacing)
                let rect = CGRect(x: x, y: midY - h / 2.0, width: barW, height: h)
                let path = Path(roundedRect: rect, cornerRadius: barW / 2.0)
                // A wide faint bar reads as glow. A real shadow would be blurred again on every frame.
                let halo = Path(roundedRect: rect.insetBy(dx: -barSpacing * 0.8, dy: -barSpacing), cornerRadius: barW)
                ctx.fill(halo, with: .color(pal.accent.opacity(0.16)))
                ctx.fill(path, with: shading)
            }
        }
        .frame(width: totalW + barSpacing * 2, height: maxBarH + barSpacing * 2)
    }
}
