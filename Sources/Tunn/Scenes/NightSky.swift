import AppKit

/// How far the camera is from the middle of the sky, and how near.
struct SkyView {
    var x = 0.0, y = 0.0, near = 0.0
    func adding(_ other: SkyView) -> SkyView { SkyView(x: x + other.x, y: y + other.y, near: near + other.near) }
}

/// The pictures every star and line is made from. Each is drawn once.
@MainActor
struct StarArt {
    let tint: NSColor, second: NSColor
    let flare: CGImage?, star: CGImage?, dot: CGImage?, comet: CGImage?
    /// 1 on a laptop screen.
    let unit: CGFloat

    init(_ stage: SceneStage) {
        unit = (min(stage.size.width, stage.size.height) / 950).clamped(to: 0.12...3)
        let tint = Self.lifted(stage.palette.primary), second = Self.lifted(stage.palette.secondary)
        self.tint = tint
        self.second = second
        flare = SceneText.draw(CGSize(width: 900, height: 900), scale: 1) { context in
            let middle = CGPoint(x: 450, y: 450)
            for (angle, length, width) in [(0.0, 445.0, 3.4), (.pi / 2, 445, 3.4), (.pi / 4, 120, 2.6), (-.pi / 4, 120, 2.6)] {
                Self.spike(context, at: middle, angle: angle, length: length, width: width * 3, tint, 0.55)
                Self.spike(context, at: middle, angle: angle, length: length * 0.72, width: width, .white, 1)
            }
            Self.glow(context, at: middle, radius: 150, tint, [(0, 0.8), (0.2, 0.34), (0.5, 0.09), (1, 0)])
            Self.glow(context, at: middle, radius: 46, .white, [(0, 1), (0.3, 1), (0.5, 0.4), (1, 0)])
        }
        star = SceneText.draw(CGSize(width: 160, height: 160), scale: 1) { context in
            let middle = CGPoint(x: 80, y: 80)
            Self.glow(context, at: middle, radius: 78, tint, [(0, 0.6), (0.3, 0.2), (1, 0)])
            for angle in [0, Double.pi / 2] { Self.spike(context, at: middle, angle: angle, length: 78, width: 7, .white, 0.9) }
            Self.glow(context, at: middle, radius: 26, .white, [(0, 1), (0.45, 0.95), (1, 0)])
        }
        dot = SceneText.draw(CGSize(width: 48, height: 48), scale: 1) { context in
            Self.glow(context, at: CGPoint(x: 24, y: 24), radius: 24, tint, [(0, 0.75), (0.35, 0.25), (1, 0)])
            Self.glow(context, at: CGPoint(x: 24, y: 24), radius: 8, .white, [(0, 1), (0.6, 1), (1, 0)])
        }
        comet = SceneText.draw(CGSize(width: 512, height: 64), scale: 1) { context in
            context.saveGState()
            context.addPath(CGPath(ellipseIn: CGRect(x: 0, y: 27, width: 960, height: 10), transform: nil))
            context.clip()
            let colors = [0, 0.25, 1].map { NSColor.white.withAlphaComponent($0).cgColor } as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.6, 1]) {
                context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 484, y: 0), options: [])
            }
            context.restoreGState()
            Self.glow(context, at: CGPoint(x: 480, y: 32), radius: 31, second, [(0, 0.7), (0.4, 0.2), (1, 0)])
            Self.glow(context, at: CGPoint(x: 480, y: 32), radius: 12, .white, [(0, 1), (0.4, 1), (1, 0)])
        }
    }

    /// Dark and grey covers still get a color that glows on black.
    static func lifted(_ color: NSColor) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? .white
        guard rgb.saturationComponent > 0.08 else { return NSColor(srgbRed: 0.62, green: 0.76, blue: 1, alpha: 1) }
        return NSColor(hue: rgb.hueComponent, saturation: min(0.62, rgb.saturationComponent), brightness: 1, alpha: 1).usingColorSpace(.sRGB) ?? rgb
    }

    static func glow(_ context: CGContext, at point: CGPoint, radius: CGFloat, _ color: NSColor, _ stops: [(CGFloat, CGFloat)]) {
        let colors = stops.map { color.withAlphaComponent($0.1).cgColor } as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: stops.map(\.0)) else { return }
        context.drawRadialGradient(gradient, startCenter: point, startRadius: 0, endCenter: point, endRadius: radius, options: [])
    }

    private static func spike(_ context: CGContext, at point: CGPoint, angle: Double, length: CGFloat, width: CGFloat, _ color: NSColor, _ alpha: CGFloat) {
        context.saveGState()
        context.translateBy(x: point.x, y: point.y)
        context.rotate(by: angle)
        context.addLines(between: [CGPoint(x: -length, y: 0), CGPoint(x: 0, y: width / 2), CGPoint(x: length, y: 0), CGPoint(x: 0, y: -width / 2)])
        context.closePath()
        context.clip()
        glow(context, at: .zero, radius: length, color, [(0, alpha), (0.35, alpha * 0.5), (1, 0)])
        context.restoreGState()
    }
}

/// Clouds of light, three depths of small stars, a few that twinkle, and now and then a shooting star.
@MainActor
final class NightSky {
    private struct Plane { let layer: CALayer; let depth: Double }
    private struct Twinkle { let layer: CALayer; let home: CGPoint; let depth: Double; let speed: Double; let phase: Double }

    private let size: CGSize, art: StarArt, isStill: Bool, songID: String
    private var planes: [Plane] = [], twinkles: [Twinkle] = []
    private let meteor = CALayer()

    init(_ stage: SceneStage, art: StarArt, into parent: CALayer) {
        size = stage.size
        self.art = art
        isStill = stage.reducesMotion
        songID = stage.songID
        var random = SceneRandom(stage.songID + "sky")
        let cloud = CALayer()
        cloud.contents = Self.cloud(size, art: art, random: &random)
        cloud.bounds = CGRect(origin: .zero, size: Self.reach(size, 0.12))
        planes.append(Plane(layer: cloud, depth: 0.12))
        for (depth, count, radius) in [(0.18, 520, 0.65), (0.3, 130, 1.05), (0.5, 20, 1.7)] {
            planes.append(Plane(layer: field(count: count, radius: radius * art.unit, depth: depth, scale: stage.scale, random: &random), depth: depth))
        }
        planes.forEach { parent.addSublayer($0.layer) }
        for _ in 0..<14 {
            let layer = CALayer(), side = CGFloat(random.next(9...26)) * art.unit
            layer.contents = art.star
            layer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            parent.addSublayer(layer)
            twinkles.append(Twinkle(layer: layer, home: CGPoint(x: random.next(-0.2...1.2) * size.width, y: random.next(-0.2...1.2) * size.height),
                                    depth: random.next(0.2...0.4), speed: random.next(0.5...1.7), phase: random.next(0...6)))
        }
        meteor.contents = art.comet
        meteor.anchorPoint = CGPoint(x: 0.94, y: 0.5)
        parent.addSublayer(meteor)
    }

    /// Large enough that the camera never sees the edge.
    private static func reach(_ size: CGSize, _ depth: Double) -> CGSize {
        CGSize(width: size.width * (1.14 + 2.6 * depth), height: size.height * (1.14 + 2.6 * depth))
    }

    /// Returns how far the deep sky has moved, for the figures that are part of it.
    func draw(_ moment: SceneMoment, turn: Double, view: SkyView) -> CGPoint {
        let time = moment.time, sway = isStill ? 0 : Double(min(size.width, size.height)) * 0.05
        let drift = CGPoint(x: (sin(turn * 1.9) * 0.7 + sin(time * 0.05) * 0.3) * sway, y: (cos(turn * 1.3) * 0.7 + cos(time * 0.063) * 0.3) * sway)
        func pan(_ depth: Double) -> CGPoint { CGPoint(x: drift.x * (0.4 + depth) - view.x * depth, y: drift.y * (0.4 + depth) - view.y * depth) }
        for plane in planes {
            let move = pan(plane.depth), near = isStill ? 1 : exp(view.near * plane.depth * 0.8) * (1 + plane.depth * 0.02 * moment.bass)
            plane.layer.position = CGPoint(x: size.width / 2 + move.x, y: size.height / 2 + move.y)
            plane.layer.transform = CATransform3DMakeScale(near, near, 1)
        }
        for item in twinkles {
            let move = pan(item.depth)
            item.layer.position = CGPoint(x: item.home.x + move.x, y: item.home.y + move.y)
            item.layer.opacity = Float(isStill ? 0.5 : 0.42 + 0.3 * sin(time * item.speed + item.phase))
        }
        drawMeteor(at: time)
        return pan(0.15)
    }

    private func drawMeteor(at time: Double) {
        let every = 13.0, turn = floor(time / every)
        var random = SceneRandom("\(songID)\(turn)")
        let age = time - turn * every - random.next(2...11), life = 0.9
        meteor.isHidden = isStill || age < 0 || age > life
        guard !meteor.isHidden else { return }
        let goesLeft = random.next() < 0.5, angle = random.next(0.3...0.62), run = size.width * 0.4
        let from = CGPoint(x: size.width * (goesLeft ? random.next(0.5...0.95) : random.next(0.05...0.5)), y: size.height * random.next(0.02...0.3))
        let way = CGVector(dx: cos(angle) * (goesLeft ? -1 : 1), dy: sin(angle)), far = run * Ease.out(age / life)
        meteor.position = CGPoint(x: from.x + way.dx * far, y: from.y + way.dy * far)
        meteor.bounds = CGRect(x: 0, y: 0, width: run * 0.55 * sin(.pi * min(1, age / life + 0.12)), height: 15 * art.unit)
        meteor.transform = CATransform3DMakeRotation(atan2(way.dy, way.dx), 0, 0, 1)
        meteor.opacity = Float(0.6 * sin(.pi * age / life))
    }

    /// One small picture of stars, turned and mirrored so that nobody sees it repeat.
    private func field(count: Int, radius: CGFloat, depth: Double, scale: CGFloat, random: inout SceneRandom) -> CALayer {
        let side = max(size.width, size.height) * 0.4, whole = Self.reach(size, depth)
        let colors = [NSColor.white, .white, art.tint, art.second].map { $0.blended(withFraction: 0.45, of: .white) ?? .white }
        let picture = SceneText.draw(CGSize(width: side, height: side), scale: min(scale, 1500 / side)) { context in
            for _ in 0..<Int(CGFloat(count) * min(1, art.unit * 2)) {
                let r = max(0.35, radius * random.next(0.5...1.25)), bright = pow(random.next(), 2.2)
                context.setFillColor(colors[Int(random.next(0...3.99))].withAlphaComponent(0.2 + 0.75 * bright).cgColor)
                context.fillEllipse(in: CGRect(x: random.next(r...max(r, side - r)) - r, y: random.next(r...max(r, side - r)) - r, width: r * 2, height: r * 2))
            }
        }
        let layer = CALayer(), columns = Int(ceil(whole.width / side)), rows = Int(ceil(whole.height / side))
        layer.bounds = CGRect(x: 0, y: 0, width: CGFloat(columns) * side, height: CGFloat(rows) * side)
        for index in 0..<(columns * rows) {
            let tile = CALayer()
            tile.contents = picture
            tile.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            tile.position = CGPoint(x: (CGFloat(index % columns) + 0.5) * side, y: (CGFloat(index / columns) + 0.5) * side)
            let turned = CATransform3DMakeRotation(CGFloat(Int(random.next(0...3.99))) * .pi / 2, 0, 0, 1)
            tile.transform = CATransform3DScale(turned, random.next() < 0.5 ? -1 : 1, 1, 1)
            layer.addSublayer(tile)
        }
        return layer
    }

    /// A milky way with dark lanes in the colors of the cover. Small, because it is soft and can be stretched.
    private static func cloud(_ size: CGSize, art: StarArt, random: inout SceneRandom) -> CGImage? {
        let ratio = 320 / max(size.width, size.height), width = max(2, Int(size.width * ratio)), height = max(2, Int(size.height * ratio))
        let noise = SkyNoise(&random), least = Double(min(width, height))
        func parts(_ color: NSColor, _ rich: CGFloat, _ light: CGFloat) -> [Double] {
            let deep = NSColor(hue: color.hueComponent, saturation: min(0.92, color.saturationComponent * rich), brightness: light, alpha: 1).usingColorSpace(.sRGB) ?? color
            return [deep.blueComponent, deep.greenComponent, deep.redComponent].map(Double.init)
        }
        let cold = parts(art.tint, 1.5, 0.62), warm = parts(art.second, 1.25, 0.72), hot = parts(art.second, 0.35, 1)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let u = (Double(x) - Double(width) / 2) / least, v = (Double(y) - Double(height) / 2) / least
                let warp = noise.cloud(u * 1.6 + 9, v * 1.6 + 4, detail: 3) - 0.5
                let off = (v + u * 0.5) * 0.9 + warp * 0.55, body = exp(-off * off * 11), core = exp(-off * off * 60)
                let puff = noise.cloud(u * 2.6 + warp * 2 + 31, v * 2.6 + warp + 17, detail: 5)
                let lane = Ease.inOut((noise.cloud(u * 3.4 - warp * 3 + 50, v * 5 + 61) - 0.47) * 6) * exp(-pow(off + 0.03, 2) * 45)
                let light = body * Ease.inOut((puff - 0.3) * 2.1) * (1 - 0.88 * lane), tone = Ease.inOut((noise.cloud(u * 1.1 + 70, v * 1.1 + 80, detail: 2) - 0.5) * 4) * 0.8
                let grain = random.next(-0.7...0.7)
                var most = 0.0
                for part in 0..<3 {
                    let value = (cold[part] + (warm[part] - cold[part]) * tone) * light * 0.4 + hot[part] * core * light * 0.12
                    let byte = (value * 255 + grain * min(1, value * 60)).clamped(to: 0...255)
                    bytes[(y * width + x) * 4 + part] = UInt8(byte)
                    most = max(most, byte)
                }
                bytes[(y * width + x) * 4 + 3] = UInt8(min(255, most + 1))
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// Soft random hills, added up from large to small.
private struct SkyNoise {
    private let grid: [Double]
    init(_ random: inout SceneRandom) { grid = (0..<4096).map { _ in random.next() } }

    func cloud(_ x: Double, _ y: Double, detail: Int = 4) -> Double {
        var sum = 0.0, size = 0.5, x = x + 100, y = y + 100
        for _ in 0..<detail {
            sum += hill(x, y) * size
            size /= 2
            x = x * 2.03 + 7
            y = y * 2.03 + 3
        }
        return sum / (1 - size * 2)
    }

    private func hill(_ x: Double, _ y: Double) -> Double {
        let i = Int(x), j = Int(y), u = x - Double(i), v = y - Double(j), a = u * u * (3 - 2 * u), b = v * v * (3 - 2 * v)
        func at(_ i: Int, _ j: Int) -> Double { grid[(j & 63) * 64 + (i & 63)] }
        let up = at(i, j) + (at(i + 1, j) - at(i, j)) * a, down = at(i, j + 1) + (at(i + 1, j + 1) - at(i, j + 1)) * a
        return up + (down - up) * b
    }
}
