/// Every look a film can use. Each one is drawn from the album cover. Compiled once at runtime, like the other stage shaders.
enum SongFilmShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Scene { int look; float energy, seed, pad; };
    struct Uniforms {
        float2 resolution;
        float time, bass, mids, highs, beat, blend;
        float coverBlend, calm, pad1, pad2;
        float4 glow, deep;
        Scene a, b;
    };
    struct VertexOut { float4 position [[position]]; float2 uv; };
    struct Cover { texture2d<float> old; texture2d<float> now; float blend; };

    vertex VertexOut film_vertex(uint vid [[vertex_id]]) {
        float2 pos[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
        VertexOut out;
        out.position = float4(pos[vid], 0, 1);
        out.uv = (pos[vid] + 1.0) * 0.5;
        return out;
    }

    float hash2(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }
    float noise2(float2 p) {
        float2 i = floor(p), f = fract(p);
        f = f*f*f*(f*(f*6.0-15.0)+10.0);
        return mix(mix(hash2(i), hash2(i+float2(1,0)), f.x), mix(hash2(i+float2(0,1)), hash2(i+float2(1,1)), f.x), f.y);
    }
    float fbm(float2 p) {
        float v = 0.0, a = 0.55;
        float2x2 r = float2x2(0.8, -0.6, 0.6, 0.8);
        for (int i = 0; i < 3; i++) { v += a * noise2(p); p = r * p * 2.03 + 7.1; a *= 0.45; }
        return v;
    }
    float2x2 turn(float a) { float c = cos(a), s = sin(a); return float2x2(c, -s, s, c); }
    float light(float3 c) { return dot(c, float3(0.299, 0.587, 0.114)); }

    // p is centered on the cover, 1 wide, with y up. Outside it the cover is mirrored.
    float3 cover(Cover c, float2 p, float lod) {
        constexpr sampler s(filter::linear, mip_filter::linear, address::mirrored_repeat);
        float2 uv = float2(p.x + 0.5, 0.5 - p.y);
        float3 now = c.now.sample(s, uv, level(lod)).rgb;
        return c.blend >= 1.0 ? now : mix(c.old.sample(s, uv, level(lod)).rgb, now, c.blend);
    }

    float3 liquid(float2 p, Scene s, constant Uniforms &u, Cover c) {
        float t = u.time * 0.10;
        float2 o = float2(s.seed * 31.0, s.seed * 17.0);
        float2 q = float2(fbm(p * 1.1 + o + t), fbm(p * 1.1 + o + float2(5.2, 1.3) - t)) - 0.5;
        float2 r = float2(fbm(p * 1.5 + q * 2.6 + float2(1.7, 9.2) + t * 1.3), fbm(p * 1.5 + q * 2.6 + float2(8.3, 2.8) - t)) - 0.5;
        float3 col = cover(c, p * 0.34 + q * 0.5 + r * (0.75 + s.energy * 0.35), 3.6);
        // The folds catch the light, like silk or wet paint.
        float fold = r.x * 1.3 + q.y * 0.9;
        float sheen = pow(saturate(1.0 - abs(fract(fold * 2.2 + 0.5) - 0.5) * 2.4), 3.0);
        col *= 0.62 + 0.75 * smoothstep(-0.34, 0.34, r.y + q.x * 0.4);
        return col + (col * 0.9 + u.glow.rgb * 0.05) * sheen * (0.28 + u.bass * 0.4);
    }

    float3 flutedGlass(float2 p, Scene s, constant Uniforms &u, Cover c) {
        float t = u.time;
        p = turn((s.seed - 0.5) * 0.7) * p;
        float width = 0.062;
        float x = p.x / width;
        float f = fract(x) - 0.5;
        float2 q = p;
        // Each rib is a lens, so it repeats a wide slice of what is behind it.
        q.x = (floor(x) + 0.5) * width + f * width * 3.6 + sin(f * 3.14159) * 0.05;
        q.y += (0.25 - f * f) * 0.10;
        q += 0.10 * float2(sin(t * 0.21 + s.seed * 9.0), cos(t * 0.17));
        q *= 0.62 - 0.05 * s.energy - 0.03 * u.bass;
        q += 0.05 * float2(sin(q.y * 5.0 + t * 0.5), cos(q.x * 4.0 - t * 0.4));
        float3 col = cover(c, q, 2.4);
        float shade = 0.55 + 0.55 * smoothstep(-0.5, 0.35, f);
        float edge = smoothstep(0.36, 0.47, f) * (1.0 - smoothstep(0.47, 0.5, f));
        return col * shade * (1.0 - 0.35 * smoothstep(0.42, 0.5, abs(f))) + (col * 0.6 + 0.05) * edge * (0.5 + u.highs * 0.5);
    }

    float3 kaleidoscope(float2 p, Scene s, constant Uniforms &u, Cover c) {
        float t = u.time * 0.05 * (s.seed > 0.5 ? 1.0 : -1.0);
        float slices = 3.0 + floor(s.seed * 3.0);
        float slice = 3.14159 / slices;
        float r = length(p) * (1.0 - 0.05 * u.bass);
        float a = atan2(p.y, p.x) + t;
        a -= 2.0 * slice * floor(a / (2.0 * slice));
        a = abs(a - slice);
        float2 q = float2(cos(a), sin(a)) * r;
        q = turn(t * 2.0 + s.seed * 6.0) * (q * (0.72 - 0.12 * s.energy) - float2(0.24 + 0.1 * sin(u.time * 0.11), 0.1));
        float3 col = cover(c, q, 2.6);
        float seam = smoothstep(0.0, 0.05, min(a, slice - a) * r);
        return col * (0.86 + 0.14 * seam) * (1.05 - 0.35 * smoothstep(0.2, 1.2, r));
    }

    float3 dots(float2 p, Scene s, constant Uniforms &u, Cover c) {
        float t = u.time;
        float size = 0.034;
        float2 g = p / size;
        g.x += fmod(abs(floor(g.y)), 2.0) * 0.5;
        float2 cell = floor(g) + 0.5, f = g - cell;
        float2 at = cell * size;
        float2 q = at * 0.66 + 0.08 * float2(sin(t * 0.17 + at.y * 2.0), cos(t * 0.13 + at.x * 2.0)) + (s.seed - 0.5) * 0.3;
        float3 col = cover(c, q, 3.8);
        float2 from = float2((s.seed - 0.5) * 1.4, -0.35);
        float wave = 0.5 + 0.5 * sin(length(at - from) * 11.0 - t * 2.4);
        float radius = 0.13 + 0.24 * sqrt(light(col)) + wave * (0.05 + 0.09 * s.energy + 0.08 * u.bass);
        float lamp = 1.0 - smoothstep(radius - 0.05, radius + 0.03, length(f));
        float halo = exp(-dot(f, f) * 7.0);
        return col * (lamp * (1.0 + 0.35 * wave) + halo * 0.16 + 0.07);
    }

    float3 tunnel(float2 p, Scene s, constant Uniforms &u, Cover c) {
        // Enough covers that the last one is too small to see, so the tunnel has no end.
        const int layers = 18;
        const float shrink = 0.70;
        float travel = u.time * (0.16 + 0.16 * s.energy) + s.seed * 40.0;
        float whole = floor(travel), part = travel - whole;
        p += 0.05 * float2(sin(u.time * 0.23), cos(u.time * 0.19));
        float3 col = float3(0.0);
        float open = 1.0, shade = 1.0;
        // From the smallest cover outward, stopping once the pixel is filled.
        for (int i = layers - 1; i >= 0; i--) {
            float depth = float(i) + 1.0 - part;
            float size = 4.4 * pow(shrink, depth);
            // Each cover keeps its own number while it flies past. Counting any other way makes them all turn at once.
            float id = float(i) + whole;
            float2 q = turn(id * 0.16 + sin(u.time * 0.12) * 0.25) * p;
            float2 e = abs(q) - size * 0.5 + size * 0.07;
            float d = length(max(e, 0.0)) + min(max(e.x, e.y), 0.0) - size * 0.07;
            float seen = smoothstep(float(layers), float(layers) - 3.0, depth);
            float inside = seen * (1.0 - smoothstep(-0.0012, 0.0012, d));
            if (inside > 0.0) {
                float detail = clamp(9.0 - log2(size * u.resolution.y) + 0.4, 0.6, 6.0);
                float3 face = cover(c, q / size, max(detail, 2.9 - depth * 0.35) + u.calm * 1.6);
                face *= mix(1.0, 0.35, min(1.0, depth / 13.0));
                face += u.glow.rgb * 0.22 * smoothstep(-size * 0.012, 0.0, d);
                col += face * inside * open * shade;
                open *= 1.0 - inside;
                if (open < 0.004) { break; }
            }
            shade *= 1.0 - 0.62 * seen * exp(-max(d, 0.0) / (size * 0.09));
        }
        return col;
    }

    float3 look(Scene s, float2 p, constant Uniforms &u, Cover c) {
        switch (s.look) {
            case 0: return liquid(p, s, u, c);
            case 1: return flutedGlass(p, s, u, c);
            case 2: return kaleidoscope(p, s, u, c);
            case 3: return dots(p, s, u, c);
            default: return tunnel(p, s, u, c);
        }
    }

    fragment float4 film_fragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]],
                                  texture2d<float> old [[texture(0)]], texture2d<float> now [[texture(1)]]) {
        Cover c = { old, now, u.coverBlend };
        float2 p = (in.uv - 0.5) * u.resolution / min(u.resolution.x, u.resolution.y);
        float3 col;
        float energy = mix(u.a.energy, u.b.energy, u.blend);
        if (u.blend <= 0.0) {
            col = look(u.a, p, u, c);
        } else {
            // The next scene soaks through instead of fading flat.
            float mask = smoothstep(0.0, 0.35, u.blend * 1.35 - fbm(p * 2.2 + 3.0));
            col = mask <= 0.0 ? look(u.a, p, u, c) : mask >= 1.0 ? look(u.b, p, u, c) : mix(look(u.a, p, u, c), look(u.b, p, u, c), mask);
        }
        col = mix(float3(light(col)), col, 1.25);
        // Like a camera: dark covers are lifted, and white covers are dimmed so the lyrics stay readable.
        float average = light(cover(c, float2(0.0), 9.0));
        col *= clamp(0.36 / max(average, 0.01), 0.62, 2.3);
        col += mix(u.deep.rgb, u.glow.rgb, 0.35) * 0.03;
        col *= (0.82 + 0.25 * energy) * (1.0 + 0.07 * u.beat);
        // Behind lyrics, the bright parts are held back the most.
        col *= 1.0 - 0.22 * u.calm;
        col = col / (1.0 + (0.75 + 1.1 * u.calm) * light(max(col, 0.0)));
        float2 edge = in.uv - 0.5;
        col *= 1.0 - 0.6 * smoothstep(0.10, 0.50, dot(edge, edge));
        col += (hash2(in.position.xy + fract(u.time) * 91.0) - 0.5) * 0.022;
        return float4(saturate(col), 1.0);
    }
    """
}
