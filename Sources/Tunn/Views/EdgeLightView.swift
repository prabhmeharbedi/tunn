import SwiftUI

struct EdgeLightView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    let audio: AudioSyncEngine
    /// The camera housing, when the light runs along the edge of a real screen.
    var notch: CGSize?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Reduce Motion swaps the flashing style for a calm one and slows the rest.
    private var style: EdgeLightStyle {
        reduceMotion && settings.edgeStyle == .strobeRush ? .breathingHalo : settings.edgeStyle
    }

    var body: some View {
        if style == .neon { neon } else { drawn }
    }

    /// Drawn by Core Animation, so it stays sharp on large screens and costs very little.
    private var neon: some View {
        GeometryReader { geo in
            SceneSurface(
                scene: RimScene.self,
                stage: SceneStage(
                    size: geo.size, scale: 2, songID: "", title: "", artist: "", lines: [],
                    palette: ScenePalette(settings.effectivePalette(from: music.palette)),
                    textScale: CGFloat(settings.edgeThickness / AppSettings.normalEdgeThickness),
                    // The rim reads the housing's size from here.
                    insets: NSEdgeInsets(top: notch?.height ?? 0, left: notch?.width ?? 0, bottom: 0, right: 0),
                    reducesMotion: reduceMotion
                ),
                isPlaying: music.isPlaying,
                moment: { [settings, music, audio] in
                    let answers = settings.beatSyncEnabled
                    return SceneMoment(time: music.currentPosition * settings.edgeSpeed, beat: answers ? audio.beatPulse : 0,
                                       bass: answers ? audio.bass : 0, energy: audio.energy)
                }
            )
        }
        .opacity(music.isPlaying ? settings.edgeOpacity : 0)
        .animation(.easeInOut(duration: 0.6), value: music.isPlaying)
        .allowsHitTesting(false)
    }

    private var drawn: some View {
        LiveTimeline(fps: 30, isPlaying: music.isPlaying) { date in
            let t = date.timeIntervalSinceReferenceDate * settings.edgeSpeed * (reduceMotion ? 0.3 : 1)
            let pal = settings.effectivePalette(from: music.palette)
            let beatBoost = settings.beatSyncEnabled ? (audio.bass * 0.65 + audio.beatPulse * 0.85) : 0.15
            let baseThick = CGFloat(settings.edgeThickness) * (1.0 + CGFloat(beatBoost) * 0.45)
            let activeAlpha = music.isPlaying ? settings.edgeOpacity : 0.0

            let blur = CGFloat(settings.edgeBlur)
            SoftCanvas(shrink: SoftCanvas.shrink(forBlur: blur), blur: blur) { ctx, size in
                guard activeAlpha > 0.01 else { return }
                let rect = CGRect(origin: .zero, size: size)

                switch style {
                case .neon: break
                case .ribbon:
                    drawRibbon(ctx: &ctx, rect: rect, t: t, thickness: baseThick, pal: pal, energy: audio.energy)
                case .auraWash:
                    drawAuraWash(ctx: &ctx, rect: rect, t: t, thickness: baseThick * 1.5, pal: pal, bass: audio.bass)
                case .pulseRim:
                    drawPulseRim(ctx: &ctx, rect: rect, t: t, thickness: baseThick, pal: pal, pulse: audio.beatPulse, bass: audio.bass)
                case .drift:
                    drawDrift(ctx: &ctx, rect: rect, t: t, thickness: baseThick * 1.3, pal: pal)
                case .prismCorners:
                    drawPrismCorners(ctx: &ctx, rect: rect, t: t, thickness: baseThick * 3.8, pal: pal, pulse: audio.beatPulse)
                case .equalizerBars:
                    drawEdgeSpectrum(ctx: &ctx, rect: rect, thickness: baseThick * 1.6, pal: pal, spectrum: audio.spectrum)
                case .comet:
                    drawTwinComets(ctx: &ctx, rect: rect, t: t, thickness: baseThick * 0.9, pal: pal, pulse: audio.beatPulse)
                case .horizon:
                    drawHorizon(ctx: &ctx, rect: rect, t: t, thickness: baseThick * 1.9, pal: pal, bass: audio.bass)
                case .sideWaves:
                    drawSideCurtains(ctx: &ctx, rect: rect, t: t, thickness: baseThick * 2.1, pal: pal, mids: audio.mids, bass: audio.bass)
                case .breathingHalo:
                    drawBreathingHalo(ctx: &ctx, rect: rect, t: t, thickness: baseThick * 1.3, pal: pal)
                case .strobeRush:
                    drawBeatRush(ctx: &ctx, rect: rect, t: t, thickness: baseThick * 1.8, pal: pal, pulse: audio.beatPulse, highs: audio.highs)
                case .notchCrown:
                    drawNotchCrown(ctx: &ctx, rect: rect, t: t, thickness: baseThick * 2.2, pal: pal, bass: audio.bass)
                }
            }
            .opacity(activeAlpha)
            .animation(.easeInOut(duration: 0.5), value: music.isPlaying)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - 12 Lighting Renderers

    private func perimeterPath(in rect: CGRect, inset: CGFloat) -> Path {
        Path(roundedRect: rect.insetBy(dx: inset, dy: inset), cornerRadius: 14)
    }

    private func drawRibbon(ctx: inout GraphicsContext, rect: CGRect, t: Double, thickness: CGFloat, pal: AlbumPalette, energy: Double) {
        let path = perimeterPath(in: rect, inset: thickness * 0.35)
        let angle = Angle.radians(t * 0.85)
        let grad = Gradient(colors: [pal.primary, pal.secondary, pal.accent, pal.primary, pal.secondary, pal.primary])
        let shading = GraphicsContext.Shading.conicGradient(
            grad,
            center: CGPoint(x: rect.midX, y: rect.midY),
            angle: angle
        )
        ctx.stroke(path, with: shading, style: StrokeStyle(lineWidth: thickness, lineCap: .round, lineJoin: .round))

        // Inner bright highlight ribbon
        let innerShading = GraphicsContext.Shading.conicGradient(
            Gradient(colors: [.white.opacity(0.35 + energy * 0.35), pal.accent, .clear, pal.primary, .white.opacity(0.3)]),
            center: CGPoint(x: rect.midX, y: rect.midY),
            angle: .radians(-t * 0.85 * 1.3)
        )
        ctx.stroke(perimeterPath(in: rect, inset: 4), with: innerShading, lineWidth: max(4, thickness * 0.25))
    }

    private func drawAuraWash(ctx: inout GraphicsContext, rect: CGRect, t: Double, thickness: CGFloat, pal: AlbumPalette, bass: Double) {
        let spread = thickness * (1.1 + CGFloat(bass) * 0.7)
        let topGrad = Gradient(colors: [pal.primary.opacity(0.85), .clear])
        let botGrad = Gradient(colors: [pal.secondary.opacity(0.85), .clear])
        let leftGrad = Gradient(colors: [pal.accent.opacity(0.7 + 0.2 * sin(t)), .clear])
        let rightGrad = Gradient(colors: [pal.primary.opacity(0.7 + 0.2 * cos(t)), .clear])

        ctx.fill(Path(CGRect(x: 0, y: 0, width: rect.width, height: spread)),
                 with: .linearGradient(topGrad, startPoint: .zero, endPoint: CGPoint(x: 0, y: spread)))
        ctx.fill(Path(CGRect(x: 0, y: rect.height - spread, width: rect.width, height: spread)),
                 with: .linearGradient(botGrad, startPoint: CGPoint(x: 0, y: rect.height), endPoint: CGPoint(x: 0, y: rect.height - spread)))
        ctx.fill(Path(CGRect(x: 0, y: 0, width: spread, height: rect.height)),
                 with: .linearGradient(leftGrad, startPoint: .zero, endPoint: CGPoint(x: spread, y: 0)))
        ctx.fill(Path(CGRect(x: rect.width - spread, y: 0, width: spread, height: rect.height)),
                 with: .linearGradient(rightGrad, startPoint: CGPoint(x: rect.width, y: 0), endPoint: CGPoint(x: rect.width - spread, y: 0)))
    }

    private func drawPulseRim(ctx: inout GraphicsContext, rect: CGRect, t: Double, thickness: CGFloat, pal: AlbumPalette, pulse: Double, bass: Double) {
        let w = thickness * (0.65 + CGFloat(pulse) * 1.15 + CGFloat(bass) * 0.4)
        let grad = Gradient(colors: [pal.primary, pal.accent, pal.secondary, pal.primary])
        let shading = GraphicsContext.Shading.conicGradient(grad, center: CGPoint(x: rect.midX, y: rect.midY), angle: .radians(t * 0.4))
        ctx.stroke(perimeterPath(in: rect, inset: w * 0.3), with: shading, lineWidth: w)
        if pulse > 0.25 {
            ctx.stroke(perimeterPath(in: rect, inset: 3), with: .color(.white.opacity(pulse * 0.55)), lineWidth: 5)
        }
    }

    private func drawDrift(ctx: inout GraphicsContext, rect: CGRect, t: Double, thickness: CGFloat, pal: AlbumPalette) {
        let sx = rect.width * CGFloat(0.5 + 0.45 * sin(t * 0.35))
        let sy = rect.height * CGFloat(0.5 + 0.45 * cos(t * 0.28))
        let grad = Gradient(colors: [pal.primary, pal.secondary, pal.accent, pal.primary])
        let shading = GraphicsContext.Shading.linearGradient(
            grad,
            startPoint: CGPoint(x: sx, y: 0),
            endPoint: CGPoint(x: rect.width - sx, y: rect.height)
        )
        ctx.stroke(perimeterPath(in: rect, inset: thickness * 0.4), with: shading, lineWidth: thickness)
        let accentSpot = Path(ellipseIn: CGRect(x: sx - thickness * 3, y: sy - thickness * 3, width: thickness * 6, height: thickness * 6))
        ctx.stroke(accentSpot, with: .color(pal.accent.opacity(0.25)), lineWidth: 10)
    }

    private func drawPrismCorners(ctx: inout GraphicsContext, rect: CGRect, t: Double, thickness: CGFloat, pal: AlbumPalette, pulse: Double) {
        let r = thickness * (1.0 + CGFloat(pulse) * 0.45)
        let corners: [(CGPoint, Color)] = [
            (CGPoint(x: 0, y: 0), pal.primary),
            (CGPoint(x: rect.width, y: 0), pal.secondary),
            (CGPoint(x: rect.width, y: rect.height), pal.accent),
            (CGPoint(x: 0, y: rect.height), pal.primary)
        ]
        for (idx, item) in corners.enumerated() {
            let breath = 0.75 + 0.25 * sin(t * 0.9 + Double(idx) * 1.57)
            let spotRect = CGRect(x: item.0.x - r, y: item.0.y - r, width: r * 2, height: r * 2)
            let grad = Gradient(colors: [item.1.opacity(breath), item.1.opacity(0.25), .clear])
            ctx.fill(Path(ellipseIn: spotRect), with: .radialGradient(grad, center: item.0, startRadius: 0, endRadius: r))
        }
    }

    private func drawEdgeSpectrum(ctx: inout GraphicsContext, rect: CGRect, thickness: CGFloat, pal: AlbumPalette, spectrum: [Double]) {
        let count = max(1, spectrum.count)
        let segW = rect.width / CGFloat(count)
        for i in 0..<count {
            let level = CGFloat(max(0.08, spectrum[i]))
            let h = thickness * (0.4 + level * 2.4)
            let frac = Double(i) / Double(count)
            let color = frac < 0.5 ? pal.primary : pal.secondary
            let barRect = CGRect(x: CGFloat(i) * segW + 2, y: rect.height - h, width: max(4, segW - 4), height: h)
            let grad = Gradient(colors: [color.opacity(0.95), pal.accent.opacity(0.5), .clear])
            ctx.fill(
                Path(roundedRect: barRect, cornerRadius: 8),
                with: .linearGradient(grad, startPoint: CGPoint(x: barRect.midX, y: rect.height), endPoint: CGPoint(x: barRect.midX, y: rect.height - h))
            )

            // Subtle mirrored top shimmer
            let topH = h * 0.45
            let topRect = CGRect(x: CGFloat(i) * segW + 2, y: 0, width: max(4, segW - 4), height: topH)
            ctx.fill(
                Path(roundedRect: topRect, cornerRadius: 6),
                with: .linearGradient(grad, startPoint: CGPoint(x: topRect.midX, y: 0), endPoint: CGPoint(x: topRect.midX, y: topH))
            )
        }
    }

    private func drawTwinComets(ctx: inout GraphicsContext, rect: CGRect, t: Double, thickness: CGFloat, pal: AlbumPalette, pulse: Double) {
        let path = perimeterPath(in: rect, inset: thickness * 0.4)
        let phase1 = (t * 0.16).truncatingRemainder(dividingBy: 1.0)
        let phase2 = (phase1 + 0.5).truncatingRemainder(dividingBy: 1.0)
        let tailLen: CGFloat = 0.22 + CGFloat(pulse) * 0.08

        drawTrimmedComet(ctx: &ctx, path: path, start: CGFloat(phase1), length: tailLen, color: pal.primary, width: thickness)
        drawTrimmedComet(ctx: &ctx, path: path, start: CGFloat(phase2), length: tailLen, color: pal.secondary, width: thickness)
    }

    private func drawTrimmedComet(ctx: inout GraphicsContext, path: Path, start: CGFloat, length: CGFloat, color: Color, width: CGFloat) {
        let end = start + length
        let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        if end <= 1.0 {
            ctx.stroke(path.trimmedPath(from: start, to: end), with: .color(color), style: style)
        } else {
            ctx.stroke(path.trimmedPath(from: start, to: 1.0), with: .color(color), style: style)
            ctx.stroke(path.trimmedPath(from: 0.0, to: end - 1.0), with: .color(color), style: style)
        }
    }

    private func drawHorizon(ctx: inout GraphicsContext, rect: CGRect, t: Double, thickness: CGFloat, pal: AlbumPalette, bass: Double) {
        let h = thickness * (1.0 + CGFloat(bass) * 0.85)
        let shift = CGFloat(0.2 * sin(t * 0.6))
        let topGrad = Gradient(colors: [pal.primary.opacity(0.9), pal.secondary.opacity(0.45), .clear])
        let botGrad = Gradient(colors: [pal.secondary.opacity(0.9), pal.accent.opacity(0.45), .clear])

        ctx.fill(Path(CGRect(x: 0, y: 0, width: rect.width, height: h)),
                 with: .linearGradient(topGrad, startPoint: CGPoint(x: rect.width * (0.5 + shift), y: 0), endPoint: CGPoint(x: rect.width * 0.5, y: h)))
        ctx.fill(Path(CGRect(x: 0, y: rect.height - h, width: rect.width, height: h)),
                 with: .linearGradient(botGrad, startPoint: CGPoint(x: rect.width * (0.5 - shift), y: rect.height), endPoint: CGPoint(x: rect.width * 0.5, y: rect.height - h)))
    }

    private func drawSideCurtains(ctx: inout GraphicsContext, rect: CGRect, t: Double, thickness: CGFloat, pal: AlbumPalette, mids: Double, bass: Double) {
        let w = thickness * (1.0 + CGFloat(bass + mids) * 0.65)
        let leftGrad = Gradient(colors: [pal.primary.opacity(0.9), pal.accent.opacity(0.35), .clear])
        let rightGrad = Gradient(colors: [pal.secondary.opacity(0.9), pal.primary.opacity(0.35), .clear])
        let yShift = CGFloat(sin(t * 0.7)) * rect.height * 0.15

        ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: rect.height)),
                 with: .linearGradient(leftGrad, startPoint: CGPoint(x: 0, y: rect.midY + yShift), endPoint: CGPoint(x: w, y: rect.midY)))
        ctx.fill(Path(CGRect(x: rect.width - w, y: 0, width: w, height: rect.height)),
                 with: .linearGradient(rightGrad, startPoint: CGPoint(x: rect.width, y: rect.midY - yShift), endPoint: CGPoint(x: rect.width - w, y: rect.midY)))
    }

    private func drawBreathingHalo(ctx: inout GraphicsContext, rect: CGRect, t: Double, thickness: CGFloat, pal: AlbumPalette) {
        let breath = 0.55 + 0.45 * sin(t * 0.75)
        let w = thickness * CGFloat(0.75 + 0.65 * breath)
        let grad = Gradient(colors: [pal.primary.opacity(breath), pal.secondary.opacity(breath), pal.primary.opacity(breath)])
        ctx.stroke(
            perimeterPath(in: rect, inset: w * 0.35),
            with: .linearGradient(grad, startPoint: .zero, endPoint: CGPoint(x: rect.width, y: rect.height)),
            lineWidth: w
        )
    }

    private func drawBeatRush(ctx: inout GraphicsContext, rect: CGRect, t: Double, thickness: CGFloat, pal: AlbumPalette, pulse: Double, highs: Double) {
        let intensity = max(0.18, min(1.0, pulse * 1.2 + highs * 0.5))
        let w = thickness * CGFloat(0.5 + intensity * 1.1)
        let grad = Gradient(colors: [pal.accent.opacity(intensity), pal.primary.opacity(intensity), pal.secondary.opacity(intensity), pal.accent.opacity(intensity)])
        ctx.stroke(
            perimeterPath(in: rect, inset: w * 0.3),
            with: .conicGradient(grad, center: CGPoint(x: rect.midX, y: rect.midY), angle: .radians(t * 2.4)),
            lineWidth: w
        )
    }

    private func drawNotchCrown(ctx: inout GraphicsContext, rect: CGRect, t: Double, thickness: CGFloat, pal: AlbumPalette, bass: Double) {
        let w = rect.width * 0.44
        let h = thickness * (1.2 + CGFloat(bass) * 1.1)
        let center = CGPoint(x: rect.midX + CGFloat(sin(t * 0.7) * 40), y: 0)
        let oval = CGRect(x: center.x - w / 2, y: -h * 0.35, width: w, height: h * 1.6)
        let grad = Gradient(colors: [pal.primary.opacity(0.95), pal.secondary.opacity(0.55), .clear])
        ctx.fill(Path(ellipseIn: oval), with: .radialGradient(grad, center: center, startRadius: 8, endRadius: max(w * 0.5, h)))
    }
}
