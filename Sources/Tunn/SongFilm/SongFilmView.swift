import MetalKit
import SwiftUI

/// Draws a film in time with the song. Reads the position and audio levels each frame, so SwiftUI is not redrawn.
struct SongFilmView: NSViewRepresentable {
    let film: SongFilm
    let timeline: PlaybackTimeline
    let audio: AudioSyncEngine
    let isPlaying: Bool
    let cover: NSImage?
    let palette: AlbumPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MTLCreateSystemDefaultDevice()
        view.colorPixelFormat = SongFilmRenderer.pixelFormat
        view.autoResizeDrawable = false
        view.clearColor = MTLClearColor(red: 0.02, green: 0.02, blue: 0.04, alpha: 1)
        context.coordinator.renderer = view.device.flatMap(SongFilmRenderer.init)
        view.delegate = context.coordinator
        update(view, context.coordinator)
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) { update(view, context.coordinator) }

    private func update(_ view: MTKView, _ coordinator: Coordinator) {
        view.preferredFramesPerSecond = isPlaying ? 30 : 10
        coordinator.film = film
        coordinator.timeline = timeline
        coordinator.audio = audio
        coordinator.isPlaying = isPlaying
        coordinator.reduceMotion = reduceMotion
        coordinator.show(cover, palette: palette)
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        private static let maxWidth: CGFloat = 1440
        private static let reducedMotionPace: Float = 0.25
        private static let coverFade: Float = 1.4

        var renderer: SongFilmRenderer?
        var film: SongFilm?
        weak var timeline: PlaybackTimeline?
        weak var audio: AudioSyncEngine?
        var isPlaying = false
        var reduceMotion = false

        private var levels = SongFilmRenderer.Levels()
        private var time: Float = 0
        private var lastFrame = CACurrentMediaTime()
        private var shown: (cover: NSImage?, palette: AlbumPalette)?
        private var coverAge: Float = 0

        /// A new cover fades in over the old one.
        func show(_ cover: NSImage?, palette: AlbumPalette) {
            // The palette only changes the picture when there is no cover.
            if let shown, shown.cover === cover, cover != nil || shown.palette == palette {
                self.shown = (cover, palette)
                return
            }
            guard renderer?.setCover(cover, palette: palette) == true else { return }
            shown = (cover, palette)
            coverAge = 0
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard view.window?.occlusionState.contains(.visible) == true else { return }
            matchDrawable(to: view)
            let now = CACurrentMediaTime()
            let step = Float((now - lastFrame).clamped(to: 0.001...0.05))
            lastFrame = now
            let target = SongFilmRenderer.Levels(bass: Float(audio?.bass ?? 0), mids: Float(audio?.mids ?? 0),
                                                 highs: Float(audio?.highs ?? 0), beat: reduceMotion ? 0 : Float(audio?.beatPulse ?? 0))
            levels = levels.moved(toward: target, by: min(1, step * 14))
            let pace = isPlaying ? 0.7 + levels.bass * 0.4 : 0.15
            time += step * pace * (reduceMotion ? Self.reducedMotionPace : 1)

            coverAge += step
            guard let film, let renderer, let palette = shown?.palette, let drawable = view.currentDrawable, let pass = view.currentRenderPassDescriptor else { return }
            renderer.draw(film, at: timeline?.position ?? 0, time: time, levels: levels, palette: palette,
                          coverBlend: min(1, coverAge / Self.coverFade), calm: 1, size: view.drawableSize, pass: pass) { $0.present(drawable) }
        }

        private func matchDrawable(to view: MTKView) {
            let bounds = view.bounds.size
            guard bounds.width > 1, bounds.height > 1 else { return }
            let scale = min(1, Self.maxWidth / bounds.width)
            let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
            if view.drawableSize != size { view.drawableSize = size }
        }
    }
}

final class SongFilmRenderer {
    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    struct Levels {
        var bass: Float = 0
        var mids: Float = 0
        var highs: Float = 0
        var beat: Float = 0

        func moved(toward other: Levels, by amount: Float) -> Levels {
            Levels(bass: bass + (other.bass - bass) * amount, mids: mids + (other.mids - mids) * amount,
                   highs: highs + (other.highs - highs) * amount, beat: beat + (other.beat - beat) * amount)
        }
    }

    // Field order and size must match `Scene` and `Uniforms` in the shader.
    private struct SceneData {
        let look: Int32
        let energy, seed: Float
        var pad: Float = 0

        init(_ scene: FilmScene) {
            look = scene.look.rawValue
            energy = Float(scene.energy)
            seed = Float(scene.seed)
        }
    }

    private struct Uniforms {
        let resolution: SIMD2<Float>
        let time, bass, mids, highs, beat, blend: Float
        let coverBlend, calm: Float
        var pad: (Float, Float) = (0, 0)
        let glow, deep: SIMD4<Float>
        let a, b: SceneData
    }

    private let device: MTLDevice
    private var covers: (old: MTLTexture, now: MTLTexture)?
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    init?(device: MTLDevice) {
        do {
            guard let queue = device.makeCommandQueue() else { return nil }
            let library = try device.makeLibrary(source: SongFilmShader.source, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "film_vertex")
            descriptor.fragmentFunction = library.makeFunction(name: "film_fragment")
            descriptor.colorAttachments[0].pixelFormat = Self.pixelFormat
            self.queue = queue
            self.device = device
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            NSLog("Tunn: song film shader failed: \(error)")
            return nil
        }
    }

    /// Returns false if the picture could not be prepared. The previous one then stays.
    @discardableResult
    func setCover(_ cover: NSImage?, palette: AlbumPalette) -> Bool {
        guard let texture = CoverTexture.make(cover, palette: palette, device: device) else { return false }
        covers = (covers?.now ?? texture, texture)
        return true
    }

    /// Call `setCover` first. Nothing is drawn without a picture.
    /// - Parameter calm: 1 makes the film softer and darker, for a stage with lyrics in front of it.
    func draw(_ film: SongFilm, at position: Double, time: Float, levels: Levels, palette: AlbumPalette, coverBlend: Float = 1, calm: Float = 0,
              size: CGSize, pass: MTLRenderPassDescriptor, finish: (MTLCommandBuffer) -> Void) {
        guard let covers, let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let frame = film.frame(at: position)
        var uniforms = Uniforms(resolution: SIMD2(Float(size.width), Float(size.height)), time: time, bass: levels.bass,
                                mids: levels.mids, highs: levels.highs, beat: levels.beat, blend: Float(frame.blend), coverBlend: coverBlend, calm: calm,
                                glow: palette.accent.shaderColor, deep: palette.deep.shaderColor,
                                a: SceneData(film.scenes[frame.current]), b: SceneData(film.scenes[frame.next]))
        encoder.setFragmentTexture(covers.old, index: 0)
        encoder.setFragmentTexture(covers.now, index: 1)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        finish(buffer)
        buffer.commit()
    }
}

/// The film on the stage, with the album-colored silk until a song plays.
struct SongFilmLayer: View {
    @ObservedObject var films: SongFilmStudio
    @ObservedObject var music: MusicMonitor
    let audio: AudioSyncEngine
    let palette: AlbumPalette

    var body: some View {
        ZStack {
            if let film = films.film {
                SongFilmView(film: film, timeline: music.timeline, audio: audio, isPlaying: music.isPlaying,
                             cover: music.artwork, palette: palette)
            } else {
                MetalShaderBackdropView(preset: .liquidSilk, primary: palette.primary, secondary: palette.secondary,
                                        accent: palette.accent, deep: palette.deep, audio: audio, isPlaying: music.isPlaying)
            }
            // Keeps white lyrics readable over bright covers.
            LinearGradient(colors: [.black.opacity(0.22), .black.opacity(0.12), .black.opacity(0.42)], startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private extension Color {
    var shaderColor: SIMD4<Float> {
        let color = NSColor(self).usingColorSpace(.sRGB) ?? .black
        return SIMD4(Float(color.redComponent), Float(color.greenComponent), Float(color.blueComponent), 1)
    }
}
