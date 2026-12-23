import SwiftUI
import MetalKit
import simd

enum MetalShaderPreset: Int32 {
    case liquidSilk = 0
    case prismPulse = 1
    case audioNebula = 2
}

/// Low-overhead native GPU Metal fragment shader backdrop (compiled at runtime from MSL).
/// Reads live CoreAudio levels directly inside `draw(in:)` so SwiftUI never rebuilds on audio ticks.
struct MetalShaderBackdropView: NSViewRepresentable {
    var preset: MetalShaderPreset
    var primary: Color
    var secondary: Color
    var accent: Color
    var deep: Color
    var audio: AudioSyncEngine
    var isPlaying: Bool
    var isPaused: Bool = false

    func makeCoordinator() -> Renderer {
        Renderer()
    }

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MTLCreateSystemDefaultDevice()
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 30
        view.enableSetNeedsDisplay = false
        view.isPaused = isPaused
        // Smooth ambient shaders look identical at 1x scale and cut fragment pixels by 4x on 4K/5K Retina!
        view.layer?.contentsScale = 1.0
        view.autoResizeDrawable = false
        view.clearColor = MTLClearColor(red: 0.02, green: 0.02, blue: 0.04, alpha: 1.0)
        context.coordinator.setup(view: view)
        updateUniforms(context.coordinator, view: view)
        return view
    }

    func updateNSView(_ nsView: MTKView, context: Context) {
        updateUniforms(context.coordinator, view: nsView)
    }

    private func updateUniforms(_ renderer: Renderer, view: MTKView) {
        renderer.targetPrimary = Self.toSIMD3(primary)
        renderer.targetSecondary = Self.toSIMD3(secondary)
        renderer.targetAccent = Self.toSIMD3(accent)
        renderer.targetDeep = Self.toSIMD3(deep)
        renderer.audio = audio
        renderer.preset = preset.rawValue
        renderer.isPlaying = isPlaying
        if view.isPaused != isPaused {
            view.isPaused = isPaused
        }
        // Keep 1x drawable resolution matched to current view bounds (capped at 1440px wide for silky GPU efficiency)
        let bounds = view.bounds.size
        if bounds.width > 1 && bounds.height > 1 {
            let maxW: CGFloat = 1440
            let scale = min(1.0, maxW / bounds.width)
            let target = CGSize(width: max(64, (bounds.width * scale).rounded()), height: max(64, (bounds.height * scale).rounded()))
            if abs(view.drawableSize.width - target.width) > 2 || abs(view.drawableSize.height - target.height) > 2 {
                view.drawableSize = target
            }
        }
    }

    private static func toSIMD3(_ color: Color) -> SIMD3<Float> {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(red: 0.3, green: 0.5, blue: 0.95, alpha: 1)
        return SIMD3<Float>(Float(ns.redComponent), Float(ns.greenComponent), Float(ns.blueComponent))
    }

    final class Renderer: NSObject, MTKViewDelegate {
        struct Uniforms {
            var resolution: SIMD2<Float>
            var time: Float
            var bass: Float
            var mids: Float
            var highs: Float
            var beat: Float
            var preset: Int32
            var primary: SIMD4<Float>
            var secondary: SIMD4<Float>
            var accent: SIMD4<Float>
            var deep: SIMD4<Float>
        }

        private var commandQueue: MTLCommandQueue?
        private var pipelineState: MTLRenderPipelineState?
        private var startTime = CACurrentMediaTime()

        var targetPrimary = SIMD3<Float>(0.35, 0.55, 0.98)
        var targetSecondary = SIMD3<Float>(0.78, 0.32, 0.92)
        var targetAccent = SIMD3<Float>(0.98, 0.72, 0.40)
        var targetDeep = SIMD3<Float>(0.05, 0.05, 0.09)

        private var curPrimary = SIMD3<Float>(0.35, 0.55, 0.98)
        private var curSecondary = SIMD3<Float>(0.78, 0.32, 0.92)
        private var curAccent = SIMD3<Float>(0.98, 0.72, 0.40)
        private var curDeep = SIMD3<Float>(0.05, 0.05, 0.09)

        weak var audio: AudioSyncEngine?
        var preset: Int32 = 0
        var isPlaying: Bool = false

        private var smoothBass: Float = 0
        private var smoothMids: Float = 0
        private var smoothHighs: Float = 0
        private var smoothBeat: Float = 0
        private var phaseTime: Float = 0
        private var lastFrameTime = CACurrentMediaTime()

        func setup(view: MTKView) {
            guard let device = view.device else { return }
            self.commandQueue = device.makeCommandQueue()
            view.delegate = self

            do {
                let lib = try device.makeLibrary(source: Self.shaderSource, options: nil)
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = lib.makeFunction(name: "lv_vertex")
                desc.fragmentFunction = lib.makeFunction(name: "lv_fragment")
                desc.colorAttachments[0].pixelFormat = view.colorPixelFormat
                self.pipelineState = try device.makeRenderPipelineState(descriptor: desc)
            } catch {
                // Fallback gracefully to clear color if Metal shader fails
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard WindowVisibility.isVisible(view.window) else { return }
            guard let pipeline = pipelineState,
                  let queue = commandQueue,
                  let drawable = view.currentDrawable,
                  let pass = view.currentRenderPassDescriptor else { return }

            let now = CACurrentMediaTime()
            let dt = Float(min(0.05, max(0.001, now - lastFrameTime)))
            lastFrameTime = now

            // Smooth color interpolation (luxury silk transition on track change)
            let cRate = min(1.0, dt * 2.2)
            curPrimary += (targetPrimary - curPrimary) * cRate
            curSecondary += (targetSecondary - curSecondary) * cRate
            curAccent += (targetAccent - curAccent) * cRate
            curDeep += (targetDeep - curDeep) * cRate

            // Sync drawable size cleanly if window resized (capped at 1440px wide for minimal GPU/WindowServer overhead)
            let b = view.bounds.size
            if b.width > 1 && b.height > 1 {
                let scale = min(1.0, 1440.0 / b.width)
                let target = CGSize(width: max(64, (b.width * scale).rounded()), height: max(64, (b.height * scale).rounded()))
                if abs(view.drawableSize.width - target.width) > 2 || abs(view.drawableSize.height - target.height) > 2 {
                    view.drawableSize = target
                }
            }

            // Sample live audio directly from MainActor (MTKViewDelegate.draw runs on main thread)
            let liveBass = Float(audio?.bass ?? 0)
            let liveMids = Float(audio?.mids ?? 0)
            let liveHighs = Float(audio?.highs ?? 0)
            let liveBeat = Float(audio?.beatPulse ?? 0)

            // Smooth audio envelope
            let aRate = min(1.0, dt * 14.0)
            smoothBass += (liveBass - smoothBass) * aRate
            smoothMids += (liveMids - smoothMids) * aRate
            smoothHighs += (liveHighs - smoothHighs) * aRate
            smoothBeat += (liveBeat - smoothBeat) * min(1.0, dt * 18.0)

            let speed: Float = isPlaying ? (0.48 + smoothBass * 0.55 + smoothBeat * 0.35) : 0.18
            phaseTime += dt * speed

            var uniforms = Uniforms(
                resolution: SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height)),
                time: phaseTime,
                bass: smoothBass,
                mids: smoothMids,
                highs: smoothHighs,
                beat: smoothBeat,
                preset: preset,
                primary: SIMD4<Float>(curPrimary, 1.0),
                secondary: SIMD4<Float>(curSecondary, 1.0),
                accent: SIMD4<Float>(curAccent, 1.0),
                deep: SIMD4<Float>(curDeep, 1.0)
            )

            guard let cmdBuf = queue.makeCommandBuffer(),
                  let enc = cmdBuf.makeRenderCommandEncoder(descriptor: pass) else { return }

            enc.setRenderPipelineState(pipeline)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()

            cmdBuf.present(drawable)
            cmdBuf.commit()
        }

        private static let shaderSource = """
        #include <metal_stdlib>
        using namespace metal;

        struct VertexOut {
            float4 position [[position]];
            float2 uv;
        };

        struct Uniforms {
            float2 resolution;
            float time;
            float bass;
            float mids;
            float highs;
            float beat;
            int preset;
            float4 primary;
            float4 secondary;
            float4 accent;
            float4 deep;
        };

        vertex VertexOut lv_vertex(uint vid [[vertex_id]]) {
            float2 pos[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
            VertexOut out;
            out.position = float4(pos[vid], 0.0, 1.0);
            out.uv = (pos[vid] + 1.0) * 0.5;
            return out;
        }

        float hash21(float2 p) {
            p = fract(p * float2(123.34, 456.21));
            p += dot(p, p + 45.32);
            return fract(p.x * p.y);
        }

        float vnoise(float2 p) {
            float2 i = floor(p);
            float2 f = fract(p);
            f = f * f * (3.0 - 2.0 * f);
            float a = hash21(i);
            float b = hash21(i + float2(1.0, 0.0));
            float c = hash21(i + float2(0.0, 1.0));
            float d = hash21(i + float2(1.0, 1.0));
            return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
        }

        float fbm(float2 p) {
            float v = 0.0;
            float a = 0.52;
            float2x2 rot = float2x2(0.80, -0.60, 0.60, 0.80);
            for (int i = 0; i < 5; i++) {
                v += a * vnoise(p);
                p = rot * p * 2.04 + float2(1.7, 9.2);
                a *= 0.5;
            }
            return v;
        }

        fragment float4 lv_fragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
            float2 uv = in.uv;
            float aspect = max(0.5, u.resolution.x / max(1.0, u.resolution.y));
            float2 p = (uv - 0.5) * float2(aspect, 1.0);
            float t = u.time;

            float3 c1 = u.primary.rgb;
            float3 c2 = u.secondary.rgb;
            float3 c3 = u.accent.rgb;
            float3 bg = u.deep.rgb * 0.55;

            float3 col = bg;

            if (u.preset == 0) {
                // LIQUID SILK: Domain-warped iridescent fluid plasma
                float2 q = float2(
                    fbm(p * 1.45 + float2(t * 0.25, -t * 0.18)),
                    fbm(p * 1.45 + float2(5.2 - t * 0.21, 1.3 + t * 0.24))
                );
                float2 r = float2(
                    fbm(p * 1.9 + 2.6 * q + float2(1.7 + t * 0.30, 9.2 - t * 0.16)),
                    fbm(p * 1.9 + 2.6 * q + float2(8.3 - t * 0.22, 2.8 + t * 0.28))
                );
                float f = fbm(p * 1.8 + 2.2 * r);

                // Specular silk ridges
                float ridge = pow(clamp(1.0 - abs(f - 0.52) * 3.2, 0.0, 1.0), 3.0);
                float wave = sin(length(p) * 7.5 - t * 2.6) * 0.5 + 0.5;
                float beatWave = smoothstep(0.65, 1.0, wave) * u.beat * 0.24;

                col = mix(bg, c1, smoothstep(0.18, 0.72, f));
                col = mix(col, c2, smoothstep(0.28, 0.85, length(q)));
                col = mix(col, c3, clamp(ridge * (0.45 + u.highs * 0.45) + beatWave, 0.0, 0.85));

                // Luminous core bloom
                float core = exp(-length(p - float2(sin(t * 0.4) * 0.25, cos(t * 0.35) * 0.18)) * (1.7 - u.bass * 0.45));
                col += (c1 * 0.28 + c3 * 0.16) * core * (0.65 + u.beat * 0.65);
            } else if (u.preset == 1) {
                // PRISM PULSE: Concert-stage volumetric rings & chromatic caustics
                float d = length(p);
                float ang = atan2(p.y, p.x);

                float swirl = fbm(float2(ang * 1.6 + t * 0.35, d * 2.6 - t * 0.7));
                float rings = sin(d * 14.0 - t * 3.8 + swirl * 4.2);
                float ringGlow = pow(clamp(rings * 0.5 + 0.5, 0.0, 1.0), 4.0);

                float rays = pow(clamp(cos(ang * 5.0 + t * 0.8 + swirl * 2.5) * 0.5 + 0.5, 0.0, 1.0), 3.0);
                float radialFade = exp(-d * (1.25 - u.bass * 0.35));

                col = bg;
                col += c1 * radialFade * (0.55 + u.bass * 0.65);
                col += c2 * ringGlow * radialFade * (0.65 + u.beat * 0.85);
                col += c3 * rays * exp(-d * 1.8) * (0.35 + u.highs * 0.75);

                // Chromatic edge halo
                float halo = exp(-pow(d - (0.38 + u.beat * 0.12), 2.0) * 32.0);
                col += mix(c1, c3, 0.5 + 0.5 * sin(ang * 2.0 + t)) * halo * (0.55 + u.beat * 0.7);
            } else {
                // AUDIO NEBULA: Viral 3D cosmic aurora ribbons + twinkling starlight waves
                float2 q = p * 1.3;
                float wave1 = sin(q.x * 2.4 + t * 0.9 + fbm(q * 1.8 + t * 0.25) * 3.2);
                float wave2 = cos(q.x * 1.7 - t * 0.7 + fbm(q * 2.2 - t * 0.2) * 2.8);
                float ribbon1 = exp(-abs(q.y - wave1 * 0.28) * (5.2 - u.bass * 2.0));
                float ribbon2 = exp(-abs(q.y + 0.08 - wave2 * 0.24) * (6.0 - u.mids * 2.2));
                float ribbon3 = exp(-abs(q.y - 0.12 - (wave1 + wave2) * 0.15) * (8.5 - u.beat * 3.0));

                // Multi-layer twinkling starfield
                float2 starGrid = floor(uv * u.resolution / 6.0);
                float starRand = hash21(starGrid);
                float twinkle = 0.5 + 0.5 * sin(t * (2.5 + starRand * 5.0) + starRand * 40.0);
                float star = step(0.9965, starRand) * twinkle * (0.6 + u.highs * 1.2);

                col = bg * 0.65;
                col += c1 * ribbon1 * (0.75 + u.bass * 0.65);
                col += c2 * ribbon2 * (0.68 + u.mids * 0.55);
                col += c3 * ribbon3 * (0.65 + u.beat * 0.90);
                col += float3(1.0, 0.97, 0.92) * star;
            }

            // Ultra-subtle cinema film grain (eliminates 8-bit banding, adds luxury analog texture)
            float grain = (hash21(uv * u.resolution + fract(t * 17.3)) - 0.5) * 0.028;
            col += grain;

            // Gentle S-curve tone mapping so colors stay rich and never clip harshly
            col = col / (1.0 + col * 0.35);
            return float4(clamp(col, 0.0, 1.0), 1.0);
        }
        """
    }
}
