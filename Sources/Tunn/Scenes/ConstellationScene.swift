import AppKit

/// Every word is a star and every line is a constellation. The camera flies from star to star with the voice, then pulls
/// back to show the whole figure, which sinks into the sky and stays there.
@MainActor
final class ConstellationScene: LyricScene {
    let root = CALayer()
    private var stage: SceneStage?
    private var sky: NightSky?
    private var art: StarArt?
    /// Figures and plans are only kept to save work. They come out the same whenever they are made.
    private var figures: [Int: StarFigure] = [:]
    private var plans: [Int: [StarPlan]] = [:]
    private let skyLayer = CALayer(), oldLayer = CALayer(), liveLayer = CALayer()
    private let remembered = 6, tries = 3

    func prepare(_ stage: SceneStage) {
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        for layer in [skyLayer, oldLayer, liveLayer] {
            layer.sublayers?.forEach { $0.removeFromSuperlayer() }
            root.addSublayer(layer)
        }
        figures = [:]
        plans = [:]
        self.stage = stage
        guard stage.size.width >= 1, stage.size.height >= 1 else { return sky = nil }
        let art = StarArt(stage)
        self.art = art
        sky = NightSky(stage, art: art, into: skyLayer)
    }

    func draw(_ moment: SceneMoment) {
        guard let stage, let sky, let art else { return }
        let time = moment.time, current = stage.lineIndex(at: time) ?? -1
        let wanted = stage.lines.indices.clamped(to: max(0, current - remembered)..<max(0, current + 2))
        for index in figures.keys where !wanted.contains(index) { figures.removeValue(forKey: index)?.remove() }
        // Goes up by one, smoothly, each time a line leaves. It turns the sky and ages the old figures.
        var gone = Double(wanted.lowerBound), view = SkyView()
        for index in wanted {
            guard time > stage.lines[index].start - StarFigure.early else { figures[index]?.hide(); continue }
            let figure = figures[index] ?? makeFigure(index, stage, art)
            figures[index] = figure
            gone += figure.sunk(at: time)
            view = view.adding(figure.view(at: time))
        }
        let pan = sky.draw(moment, turn: gone, view: view)
        for (index, figure) in figures where time > stage.lines[index].start - StarFigure.early {
            figure.draw(moment, age: gone - Double(index), limit: Double(remembered), pan: pan)
        }
        warmUp(after: current, time: time)
    }

    /// Makes one picture that will be needed soon, so no single frame has to make many.
    private func warmUp(after current: Int, time: Double) {
        guard let stage, let art else { return }
        if let figure = figures[current], figure.makeNext(at: time) { return }
        let next = current + 1
        guard stage.lines.indices.contains(next), stage.lines[next].start - time < 4 else { return }
        if let figure = figures[next] { _ = figure.makeNext(at: time); return }
        if (plans[next]?.count ?? 0) < tries { return addPlan(next, stage, art) }
        figures[next] = makeFigure(next, stage, art)
    }

    private func makeFigure(_ index: Int, _ stage: SceneStage, _ art: StarArt) -> StarFigure {
        while (plans[index]?.count ?? 0) < tries { addPlan(index, stage, art) }
        let best = plans.removeValue(forKey: index)?.min { $0.cost < $1.cost }
        let next = index + 1 < stage.lines.count ? stage.lines[index + 1].start : .infinity
        return StarFigure(stage.lines[index], index: index, next: next, plan: best ?? .empty, stage: stage, art: art, live: liveLayer, old: oldLayer)
    }

    private func addPlan(_ index: Int, _ stage: SceneStage, _ art: StarArt) {
        let area = StarFigure.area(of: stage), made = plans[index] ?? []
        let font = SceneText.font(size: 100, weight: .bold, design: stage.design)
        let isRoomy = area.width > 4 && area.height > 4 && !area.isNull
        let plan = isRoomy ? StarPlanner.plan(stage.lines[index].words, in: area, unit: art.unit, textScale: stage.textScale, isStill: stage.reducesMotion,
                                              width: { SceneText.width($0, font: font) / 100 }, seed: "\(stage.songID)\(index)-\(made.count)") : .empty
        plans[index] = made + [plan]
    }
}

/// How far the camera is from the middle of the sky, and how near.
private struct SkyView {
    var x = 0.0, y = 0.0, near = 0.0
    func adding(_ other: SkyView) -> SkyView { SkyView(x: x + other.x, y: y + other.y, near: near + other.near) }
}

/// The pictures every star and line is made from. Each is drawn once.
@MainActor
private struct StarArt {
    let tint: NSColor, second: NSColor
    let flare: CGImage?, halo: CGImage?, star: CGImage?, line: CGImage?, comet: CGImage?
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
        halo = SceneText.draw(CGSize(width: 256, height: 256), scale: 1) { context in
            Self.glow(context, at: CGPoint(x: 128, y: 128), radius: 128, tint, [(0, 0.5), (0.12, 0.3), (0.3, 0.13), (0.6, 0.035), (1, 0)])
        }
        star = SceneText.draw(CGSize(width: 160, height: 160), scale: 1) { context in
            let middle = CGPoint(x: 80, y: 80)
            Self.glow(context, at: middle, radius: 78, tint, [(0, 0.6), (0.3, 0.2), (1, 0)])
            for angle in [0, Double.pi / 2] { Self.spike(context, at: middle, angle: angle, length: 78, width: 7, .white, 0.9) }
            Self.glow(context, at: middle, radius: 26, .white, [(0, 1), (0.45, 0.95), (1, 0)])
        }
        line = SceneText.draw(CGSize(width: 4, height: 32), scale: 1) { context in
            for y in 0..<32 {
                let far = abs(Double(y) + 0.5 - 16)
                context.setFillColor((far < 2.2 ? NSColor.white : tint).withAlphaComponent(far < 2.2 ? 1 : 0.42 * pow(1 - far / 16, 2)).cgColor)
                context.fill(CGRect(x: 0, y: y, width: 4, height: 1))
            }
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
private final class NightSky {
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

/// Where one word goes. `star` is its place in the whole figure; the words are measured from their star.
private struct StarSpot {
    let star: CGPoint, depth: CGFloat
    var small = CGRect.zero, big = CGRect.zero
    var smallSize: CGFloat, bigSize: CGFloat
    /// Where the camera stands while the word is sung, from the middle of the near sky.
    var shot = CGPoint.zero
}

/// The whole line, worked out before its first word is sung.
private struct StarPlan {
    var spots: [StarSpot], cost: Double
    /// How much nearer the camera is while words are sung than when it shows the whole figure.
    var zoom: CGFloat = 1
    /// Small words grow less than the sky when the camera comes near.
    static func growth(_ zoom: CGFloat) -> CGFloat { pow(zoom, 0.45) }
    static let empty = StarPlan(spots: [], cost: 0)
}

private enum StarPlanner {
    static func plan(_ words: [SceneWord], in area: CGRect, unit: CGFloat, textScale: CGFloat, isStill: Bool, width: (String) -> CGFloat, seed: String) -> StarPlan {
        guard let first = words.first, let last = words.last else { return .empty }
        var random = SceneRandom(seed)
        let count = words.count, pace = (last.start - first.start) / Double(max(1, count - 1)), gap = 16 * unit
        // A fast line is sung from further away, so the camera does not have to throw itself around.
        let near = count == 1 || isStill ? 0 : [1.2, 1.38, 1.5, 1.6, 1.7][min(4, count / 2 - (count > 1 ? 1 : 0))] - 1, calm = ((pace - 0.1) / 0.25).clamped(to: 0.3...1)
        let zoom = CGFloat(1 + near * calm), least = min(area.width, area.height)
        let base = min(area.width * 0.34, area.height * (unit < 0.2 ? 0.52 : 0.36)) * textScale * (count == 1 ? 1.35 : 0.65 + 0.35 * CGFloat(((pace - 0.1) / 0.15).clamped(to: 0...1)))
        let smallBase = min(base * 0.8, max(least * (count > 12 ? 0.04 : 0.047), 26 * unit) * textScale)
        var plan = StarPlan(spots: stars(count, in: area, isBackwards: first.text.unicodeScalars.contains { (0x590...0x8FF).contains($0.value) }, random: &random), cost: 0, zoom: zoom)
        plan.cost = plan.spots.indices.dropFirst().reduce(0) { $0 + starCost(plan.spots[$1].star, Array(plan.spots[..<$1]), area) }
        let boxes = words.map { word -> (CGFloat, CGFloat) in
            // Some scripts are taller than Latin.
            (max(0.01, width(word.text)), word.text.unicodeScalars.contains { $0.value > 0x590 && $0.value < 0x2000 } ? 1.5 : 1.2)
        }
        for (index, (per, tall)) in boxes.enumerated() {
            let size = min(smallBase, area.width * 0.4 / per)
            let small = smallSpot(CGSize(width: size * per, height: size * tall), index, plan.spots, area, gap)
            plan.spots[index].small = small.box
            plan.spots[index].smallSize = size
            plan.cost += small.cost
        }
        // From here on everything is measured as the near camera sees it.
        let sky = plan.spots.map { spot -> StarSpot in
            let grow = StarPlan.growth(zoom), star = CGPoint(x: (spot.star.x - area.midX) * zoom, y: (spot.star.y - area.midY) * zoom), small = spot.small
            return StarSpot(star: star, depth: 0, small: CGRect(x: star.x + (small.minX - spot.star.x) * grow, y: star.y + (small.minY - spot.star.y) * grow, width: small.width * grow, height: small.height * grow), smallSize: 0, bigSize: 0)
        }
        let room = area.offsetBy(dx: -area.midX, dy: -area.midY)
        var before: CGRect?
        for (index, (per, tall)) in boxes.enumerated() {
            let fit = min(base, area.width * 0.86 / per), star = sky[index].star
            let big = bigSpot(CGSize(width: fit * per, height: fit * tall), index, sky, before, room: zoom > 1 ? nil : room, gap)
            before = big.box
            plan.spots[index].small = plan.spots[index].small.offsetBy(dx: -plan.spots[index].star.x, dy: -plan.spots[index].star.y)
            plan.cost += big.cost
            plan.spots[index].bigSize = fit * big.scale
            plan.spots[index].big = big.box.offsetBy(dx: -star.x, dy: -star.y)
            if zoom > 1 { plan.spots[index].shot = shot(big.box, star, index + 1 < count ? sky[index + 1].star : nil, room, gap) }
        }
        return plan
    }

    /// Leaves room in the picture on the side where the voice goes next, and never cuts the word.
    private static func shot(_ big: CGRect, _ star: CGPoint, _ next: CGPoint?, _ room: CGRect, _ gap: CGFloat) -> CGPoint {
        let ahead = next.map { CGPoint(x: (($0.x - big.midX) * 0.55).clamped(to: -room.width * 0.26...room.width * 0.26), y: (($0.y - big.midY) * 0.55).clamped(to: -room.height * 0.26...room.height * 0.26)) } ?? .zero
        return hold(CGPoint(x: big.midX + ahead.x, y: big.midY + ahead.y), big, star, room, gap)
    }

    /// The camera place closest to `wish` that shows a word and its star completely.
    static func hold(_ wish: CGPoint, _ big: CGRect, _ star: CGPoint, _ room: CGRect, _ gap: CGFloat) -> CGPoint {
        let whole = big.union(CGRect(x: star.x, y: star.y, width: 0, height: 0).insetBy(dx: -gap * 2, dy: -gap * 2))
        func fit(_ wish: CGFloat, _ low: CGFloat, _ high: CGFloat, _ middle: CGFloat) -> CGFloat { low <= high ? wish.clamped(to: low...high) : middle }
        return CGPoint(x: fit(wish.x, whole.maxX - room.width / 2, whole.minX + room.width / 2, big.midX),
                       y: fit(wish.y, whole.maxY - room.height / 2, whole.minY + room.height / 2, big.midY))
    }

    private static func stars(_ count: Int, in area: CGRect, isBackwards: Bool, random: inout SceneRandom) -> [StarSpot] {
        let flip = random.next() < 0.5 ? -1.0 : 1.0
        let rows = area.width > area.height && count < 6 ? 1 : max(1, min((count + 1) / 2, Int((Double(count) * area.height / area.width * 0.9).squareRoot().rounded())))
        var spots: [StarSpot] = []
        for index in 0..<count {
            let guide = home(index, of: count, rows: rows, flip: flip, isBackwards: isBackwards)
            var best: (cost: Double, star: CGPoint)?
            for _ in 0..<(count == 1 ? 1 : 90) {
                let off = CGPoint(x: count == 1 ? 0 : random.next(-1...1), y: count == 1 ? 0 : random.next(-1...1))
                let at = CGPoint(x: (guide.x + off.x * 0.12).clamped(to: 0.05...0.95), y: (guide.y + off.y * 0.32 / Double(rows)).clamped(to: 0.07...0.93))
                let star = CGPoint(x: area.minX + at.x * area.width, y: area.minY + at.y * area.height), cost = starCost(star, spots, area) + abs(off.x) * 0.3
                if cost < (best?.cost ?? .infinity) { best = (cost, star) }
            }
            spots.append(StarSpot(star: best?.star ?? area.origin, depth: random.next(-1...1), smallSize: 1, bigSize: 1))
        }
        return spots
    }

    /// The line runs across the sky and back again, always with room to turn.
    private static func home(_ index: Int, of count: Int, rows: Int, flip: Double, isBackwards: Bool) -> CGPoint {
        guard count > 1 else { return CGPoint(x: 0.5, y: 0.27) }
        let along = Double(index) / Double(count - 1) * Double(rows), row = min(rows - 1, Int(along)), part = along - Double(row)
        let x = 0.08 + 0.84 * (row % 2 == 0 ? part : 1 - part), step = flip * (index % 2 == 0 ? -1 : 1)
        let y = rows == 1 ? 0.5 + step * 0.24 : 0.15 + 0.7 * Double(row) / Double(rows - 1) + step * 0.2 / Double(rows)
        return CGPoint(x: isBackwards ? 1 - x : x, y: y)
    }

    private static func starCost(_ star: CGPoint, _ spots: [StarSpot], _ area: CGRect) -> Double {
        guard let last = spots.last else { return 0 }
        let reach = hypot(area.width, area.height), far = star.far(from: last.star) / reach
        var cost = max(0, (spots.count > 9 ? 0.15 : 0.19) - far) * 40 + max(0, far - 0.4) * 8
        // A flat line is not a figure.
        cost += max(0, 0.12 - abs(star.y - last.star.y) / area.height) * 14
        for (index, spot) in spots.enumerated() {
            cost += max(0, 0.13 - star.far(from: spot.star) / reach) * 60
            if index > 0, index < spots.count - 1, crosses(spots[index - 1].star, spot.star, last.star, star) { cost += 4 }
        }
        return cost
    }

    private static func smallSpot(_ size: CGSize, _ index: Int, _ spots: [StarSpot], _ area: CGRect, _ gap: CGFloat) -> (box: CGRect, cost: Double) {
        let star = spots[index].star, x = size.width / 2 + gap * 1.3, y = size.height / 2 + gap
        var best = (box: CGRect(origin: star, size: size), cost: Double.infinity)
        for (dx, dy, bias) in [(0, y, 0.0), (0, -y, 0.1), (x, 0, 0.15), (-x, 0, 0.2), (x * 0.9, y * 0.8, 0.3), (-x * 0.9, y * 0.8, 0.3), (x * 0.9, -y * 0.8, 0.3), (-x * 0.9, -y * 0.8, 0.3)] {
            let wish = CGRect(x: star.x + dx - size.width / 2, y: star.y + dy - size.height / 2, width: size.width, height: size.height), box = wish.moved(into: area)
            let cost = bias + (box == wish ? 0 : 4) + crowding(box.insetBy(dx: -gap * 0.6, dy: -gap * 0.2), spots, words: index, lines: spots.count)
            if cost < best.cost { best = (box, cost) }
        }
        return best
    }

    /// - Parameter room: where the word has to stay if the camera cannot follow it.
    private static func bigSpot(_ full: CGSize, _ index: Int, _ spots: [StarSpot], _ before: CGRect?, room: CGRect?, _ gap: CGFloat) -> (box: CGRect, cost: Double, scale: CGFloat) {
        let star = spots[index].star
        var best = (box: CGRect(origin: star, size: full), cost: Double.infinity, scale: CGFloat(1))
        for scale in [1, 0.88, 0.76, 0.64, 0.52, 0.42, 0.34] as [CGFloat] {
            let shrunk = Double(1 - scale) * 17
            guard shrunk < best.cost else { break }
            let size = CGSize(width: full.width * scale, height: full.height * scale), x = size.width / 2, y = size.height / 2 + gap * 2.6
            for (dx, dy, bias) in [(0, y, 0.0), (0, -y, 0.2), (x * 0.6, y, 0), (-x * 0.6, y, 0), (x * 0.6, -y, 0.2), (-x * 0.6, -y, 0.2), (x, y, 0.1), (-x, y, 0.1), (x, -y, 0.3), (-x, -y, 0.3),
                                   (x + gap * 5, 0, 0.4), (-x - gap * 5, 0, 0.4)] {
                let wish = CGRect(x: star.x + dx - x, y: star.y + dy - size.height / 2, width: size.width, height: size.height), box = room.map(wish.moved(into:)) ?? wish
                var cost = shrunk + bias + crowding(box.insetBy(dx: -gap, dy: -gap * 0.2), spots, words: index, lines: min(spots.count, index + 2))
                if let before, box.intersects(before) { cost += 9 }
                if cost < best.cost { best = (box, cost, scale) }
            }
        }
        return best
    }

    /// What a word at `box` would cover: the first `words` small words, and the stars and lines between the first `lines` stars.
    private static func crowding(_ box: CGRect, _ spots: [StarSpot], words: Int, lines: Int) -> Double {
        var cost = 0.0
        for index in 0..<lines {
            if index < words, box.intersects(spots[index].small) { cost += 60 }
            if box.contains(spots[index].star) { cost += 9 }
            if index > 0, hits(spots[index - 1].star, spots[index].star, box) { cost += 7 }
        }
        return cost
    }

    private static func side(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Bool { (b.x - a.x) * (c.y - a.y) > (b.y - a.y) * (c.x - a.x) }
    private static func crosses(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool { side(a, b, c) != side(a, b, d) && side(c, d, a) != side(c, d, b) }
    private static func hits(_ a: CGPoint, _ b: CGPoint, _ box: CGRect) -> Bool {
        guard max(a.x, b.x) > box.minX, min(a.x, b.x) < box.maxX, max(a.y, b.y) > box.minY, min(a.y, b.y) < box.maxY else { return false }
        return box.contains(a) || box.contains(b)
            || crosses(a, b, box.origin, CGPoint(x: box.maxX, y: box.maxY)) || crosses(a, b, CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.minX, y: box.maxY))
    }
}

/// One line of the song: first alive in front, later a small faint picture in the sky.
@MainActor
private final class StarFigure {
    /// How long before its first word a line may show, and how long it takes to sink into the sky.
    static let early = 0.8, sinking = 0.9
    /// Letters taller than this many pixels come out of a coarser blur. The blur of a huge word takes too long to draw.
    private static let sharpest: CGFloat = 230
    private struct Part { let star = CALayer(), line = CALayer(), name = CALayer(), crisp = CALayer() }

    private let line: SceneLine, stage: SceneStage, art: StarArt, spots: [StarSpot], parts: [Part], zoom: CGFloat
    private let live = CALayer(), old = CALayer(), comet = CALayer(), halos = [CALayer(), CALayer()], flares = [CALayer(), CALayer()]
    private let front: CALayer, back: CALayer
    private let area: CGRect, slot: CGPoint, turn: CGFloat, shrink: CGFloat
    /// When the camera starts to pull back, and when the figure leaves.
    private let opens: Double, leaves: Double, fade: Double
    private var inks: [Int: InkWord] = [:]
    private var bounds = CGRect.zero

    init(_ line: SceneLine, index: Int, next: Double, plan: StarPlan, stage: SceneStage, art: StarArt, live parent: CALayer, old sky: CALayer) {
        front = parent
        back = sky
        self.stage = stage
        self.art = art
        self.line = line
        spots = plan.spots
        zoom = plan.zoom
        area = Self.area(of: stage)
        parts = plan.spots.map { _ in Part() }
        let last = line.words.last?.start ?? line.start, end = max(line.end, line.words.last?.end ?? line.end)
        // The last word gets a moment, even if the next line follows at once.
        leaves = max(line.start + 0.05, min(max(next - 0.34, min(next - 0.12, last + 0.45)), end + 2.6))
        opens = max(last + 0.3, min(leaves - 0.95, (line.words.last?.end ?? end) - 0.1))
        fade = (next - leaves).clamped(to: 0.12...0.3)
        // Old figures sit in a ring, so the middle of the sky stays calm.
        var random = SceneRandom("\(stage.songID)slot\(index)")
        let ring = [(0.14, 0.15), (0.87, 0.82), (0.86, 0.14), (0.14, 0.86), (0.52, 0.93), (0.5, 0.07)][index % 6]
        slot = CGPoint(x: stage.size.width * (ring.0 + random.next(-0.03...0.03)), y: stage.size.height * (ring.1 + random.next(-0.03...0.03)))
        turn = random.next(-0.5...0.5)
        shrink = random.next(0.2...0.29)
        // The order on the screen must not depend on which line was made first.
        live.zPosition = CGFloat(index)
        old.zPosition = CGFloat(index)
        build()
    }

    /// Where stars and words may go.
    static func area(of stage: SceneStage) -> CGRect {
        let safe = stage.safeRect
        return safe.insetBy(dx: max(0, safe.width) * 0.05, dy: max(0, safe.height) * 0.06)
    }

    func remove() { [live, old].forEach { $0.removeFromSuperlayer() } }
    func hide() { [live, old].forEach { $0.isHidden = true } }

    private func build() {
        halos.forEach(live.addSublayer)
        parts.forEach { live.addSublayer($0.line) }
        ([comet] + flares + parts.map(\.star) + parts.map(\.name)).forEach(live.addSublayer)
        for part in parts {
            part.line.contents = art.line
            part.line.minificationFilter = .trilinear
            part.line.anchorPoint = CGPoint(x: 0, y: 0.5)
            part.star.contents = art.star
        }
        for flare in flares {
            flare.contents = art.flare
            flare.bounds = CGRect(x: 0, y: 0, width: 760 * art.unit, height: 760 * art.unit)
        }
        for halo in halos {
            halo.contents = art.halo
            halo.bounds = CGRect(x: 0, y: 0, width: 1500 * art.unit, height: 1500 * art.unit)
        }
        comet.contents = art.comet
        comet.anchorPoint = CGPoint(x: 0.94, y: 0.5)
        hide()
    }

    // MARK: Pictures, made when they are needed

    /// Makes one missing picture. False if there is nothing left to do.
    func makeNext(at time: Double) -> Bool {
        for index in spots.indices where line.words[index].start > time && line.words[index].start < time + 2.5 {
            if inks[index] == nil { return ink(index) != nil }
            if parts[index].crisp.contents == nil, isCoarse(index) { crisp(index); return true }
        }
        for index in spots.indices where parts[index].name.contents == nil { name(index); return true }
        guard old.contents == nil, !spots.isEmpty else { return false }
        bake()
        return true
    }

    private func isCoarse(_ index: Int) -> Bool { spots[index].bigSize * stage.scale > Self.sharpest }

    private func ink(_ index: Int) -> InkWord? {
        if let ink = inks[index] { return ink }
        let font = SceneText.font(size: spots[index].bigSize, weight: .bold, design: stage.design)
        guard let ink = InkWord(line.words[index].text, font: font, color: stage.palette.ink, scale: min(stage.scale, Self.sharpest / max(1, font.pointSize))) else { return nil }
        inks[index] = ink
        ink.layer.zPosition = 1 + CGFloat(index)
        live.addSublayer(ink.layer)
        return ink
    }

    /// The same word at full sharpness. It lies on top once the blur is gone.
    private func crisp(_ index: Int) {
        let layer = parts[index].crisp, font = SceneText.font(size: spots[index].bigSize, weight: .bold, design: stage.design)
        guard layer.contents == nil, let ink = ink(index) else { return }
        show(SceneText.picture(line.words[index].text, font: font, color: stage.palette.ink, softness: 0, scale: stage.scale), in: layer)
        layer.position = CGPoint(x: ink.size.width / 2, y: ink.size.height / 2)
        ink.layer.addSublayer(layer)
    }

    private func name(_ index: Int) {
        let layer = parts[index].name, font = SceneText.font(size: spots[index].smallSize * StarPlan.growth(zoom), weight: .semibold, design: stage.design)
        guard layer.contents == nil else { return }
        show(SceneText.picture(line.words[index].text, font: font, color: art.tint.blended(withFraction: 0.78, of: .white) ?? .white, softness: 0, scale: stage.scale), in: layer)
    }

    private func show(_ picture: SceneText.Picture?, in layer: CALayer) {
        guard let picture else { return }
        layer.contents = picture.sharp
        layer.bounds = CGRect(origin: .zero, size: picture.size).insetBy(dx: -picture.padding, dy: -picture.padding)
    }

    /// The whole figure in one small picture for its long life in the sky.
    private func bake() {
        guard old.contents == nil, let first = spots.first else { return }
        let box = spots.reduce(CGRect(origin: first.star, size: .zero)) { $0.union(CGRect(origin: $1.star, size: .zero)) }
        let around = box.insetBy(dx: -50 * art.unit / shrink, dy: -50 * art.unit / shrink), size = CGSize(width: around.width * shrink, height: around.height * shrink)
        let points = spots.map { CGPoint(x: ($0.star.x - around.minX) * shrink, y: (around.maxY - $0.star.y) * shrink) }
        bounds = around
        old.contents = SceneText.draw(size, scale: stage.scale) { [art, spots] context in
            context.setLineWidth(1.4 * max(0.6, art.unit))
            context.setStrokeColor((art.tint.blended(withFraction: 0.4, of: .white) ?? .white).withAlphaComponent(0.7).cgColor)
            context.addLines(between: points)
            context.strokePath()
            for (point, spot) in zip(points, spots) {
                let side = (32 + 9 * spot.depth) * art.unit
                if let star = art.star { context.draw(star, in: CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)) }
            }
        }
        old.bounds = CGRect(origin: .zero, size: size)
    }

    // MARK: Camera

    func sunk(at time: Double) -> Double { Ease.inOut(pow(Ease.span(time, from: leaves, lasting: Self.sinking), 0.8)) }

    /// 0 while the camera is near, 1 when the whole figure is in the picture.
    private func open(at time: Double) -> Double { Ease.inOut(Ease.span(time, from: opens, lasting: min(1.1, max(0.4, leaves + 0.5 - opens)))) }

    /// The camera follows the light and is there when the word is. The word being sung never leaves the picture.
    private func look(at time: Double) -> CGPoint {
        guard let first = spots.first, zoom > 1 else { return .zero }
        var look = first.shot
        for index in spots.indices.dropFirst() {
            let part = Ease.inOut(Ease.span(time, from: line.words[index].start - 0.36, lasting: 0.62))
            guard part > 0 else { break }
            look = CGPoint(x: look.x + (spots[index].shot.x - spots[index - 1].shot.x) * part, y: look.y + (spots[index].shot.y - spots[index - 1].shot.y) * part)
        }
        let room = area.offsetBy(dx: -area.midX, dy: -area.midY), now = spots.indices.last { line.words[$0].start - 0.16 <= time } ?? 0
        for index in max(0, now - 2)...now {
            let come = Ease.inOut(Ease.span(time, from: line.words[index].start - 0.16, lasting: index == 0 ? 0.01 : 0.36)), weight = come * (1 - settled(index, at: time))
            guard weight > 0 else { continue }
            let star = CGPoint(x: (spots[index].star.x - area.midX) * zoom, y: (spots[index].star.y - area.midY) * zoom)
            let held = StarPlanner.hold(look, spots[index].big.offsetBy(dx: star.x, dy: star.y), star, room, 16 * art.unit)
            look = CGPoint(x: look.x + (held.x - look.x) * weight, y: look.y + (held.y - look.y) * weight)
        }
        return look
    }

    /// 0 while a word is sung, 1 when it is small beside its star.
    private func settled(_ index: Int, at time: Double) -> Double {
        // A line of one word has no figure to show, so the word stays. The last word of a longer line keeps its size as long as it is sung.
        guard spots.count > 1 else { return 0.5 * Ease.inOut(Ease.span(time, from: leaves, lasting: 0.5)) }
        guard index + 1 < spots.count else { return Ease.inOut(Ease.span(time, from: opens, lasting: max(0.7, (line.words[index].end + 0.25 - opens) * 1.2))) }
        // Even in a very fast line every word stands still for a moment.
        let start = line.words[index].start, next = line.words[index + 1].start
        return Ease.inOut(Ease.span(time, from: max(next - 0.1, min(start + 0.1, next)), lasting: min(0.36, max(0.15, next - start))))
    }

    /// What this line does to the camera of the whole sky.
    func view(at time: Double) -> SkyView {
        let weight = Ease.inOut(Ease.span(time, from: line.start - 0.6, lasting: 0.9)) * (1 - sunk(at: time)) * (1 - open(at: time))
        guard weight > 0, zoom > 1 else { return SkyView() }
        let look = look(at: time)
        return SkyView(x: look.x * weight, y: look.y * weight, near: log(zoom) * weight)
    }

    // MARK: Drawing

    private func attach(_ layer: CALayer, to parent: CALayer) {
        if layer.isHidden { layer.removeFromSuperlayer() } else if layer.superlayer == nil { parent.addSublayer(layer) }
    }

    func draw(_ moment: SceneMoment, age: Double, limit: Double, pan: CGPoint) {
        let sunk = sunk(at: moment.time)
        old.isHidden = sunk <= 0 || age >= limit || spots.isEmpty
        live.isHidden = sunk >= 0.98 || spots.isEmpty
        // Layers that nobody sees leave the tree.
        attach(live, to: front)
        attach(old, to: back)
        if !old.isHidden { drawOld(sunk: stage.reducesMotion ? 1 : sunk, seen: stage.reducesMotion ? sunk : Ease.inOut((sunk - 0.72) / 0.2), age: age, limit: limit, pan: pan) }
        guard !live.isHidden else { return }
        live.opacity = Float((1 - 0.45 * Ease.inOut(sunk * 1.6)) * (1 - Ease.inOut((sunk - 0.75) / 0.23)))
        drawLive(moment, sunk: stage.reducesMotion ? 0 : sunk, pan: pan)
    }

    private func drawOld(sunk: Double, seen: Double, age: Double, limit: Double, pan: CGPoint) {
        bake()
        let size = pow(shrink, CGFloat(sunk)) / shrink
        old.position = sink(CGPoint(x: bounds.midX, y: bounds.midY), sunk, pan)
        old.transform = CATransform3DRotate(CATransform3DMakeScale(size, size, 1), turn * CGFloat(sunk), 0, 0, 1)
        old.opacity = Float(seen * (0.55 - 0.25 * Ease.out(age / limit)) * Ease.inOut(limit - age))
    }

    /// Where a point of the figure is while the figure moves away into the sky.
    private func sink(_ point: CGPoint, _ sunk: Double, _ pan: CGPoint) -> CGPoint {
        guard sunk > 0 else { return point }
        let part = CGFloat(sunk), size = pow(shrink, part), angle = turn * part
        let x = (point.x - area.midX) * size, y = (point.y - area.midY) * size
        return CGPoint(x: area.midX + (slot.x + pan.x - area.midX) * part + x * cos(angle) - y * sin(angle),
                       y: area.midY + (slot.y + pan.y - area.midY) * part + x * sin(angle) + y * cos(angle))
    }

    private func drawLive(_ moment: SceneMoment, sunk: Double, pan: CGPoint) {
        let time = moment.time, words = line.words, open = open(at: time), near = CGFloat(1 - open), look = look(at: time)
        let scale = pow(zoom, near), back = scale / zoom, grow = StarPlan.growth(scale)
        let sway = stage.reducesMotion ? 0 : (1 - Ease.inOut(sunk * 1.5)) * Double(min(area.width, area.height)) * 0.008
        let stars = spots.map { spot -> CGPoint in
            // Near stars pass faster than far ones, so the figure turns in space while the camera flies.
            let deep = 1 + spot.depth * 0.13 * near * (zoom > 1 ? 1 : 0)
            let x = ((spot.star.x - area.midX) * zoom - look.x * near) * back * deep + spot.depth * CGFloat(sin(time * 0.6) * sway)
            let y = ((spot.star.y - area.midY) * zoom - look.y * near) * back * deep + spot.depth * CGFloat(cos(time * 0.47) * sway)
            return sink(CGPoint(x: area.midX + x, y: area.midY + y), sunk, pan)
        }
        let current = spots.indices.last { words[$0].start <= time }, bye = Ease.inOut(Ease.span(time, from: leaves, lasting: fade))
        (flares + halos).forEach { $0.isHidden = true }

        for (index, spot) in spots.enumerated() {
            let word = words[index], part = parts[index], since = time - word.start, lit = Ease.out(since / 0.12)
            // Before its word a star is only a dim dot.
            let there = Ease.inOut(Ease.span(time, from: line.start - Self.early + Double(index) * 0.03, lasting: 0.6))
            let side = (34 + 10 * spot.depth) * art.unit * CGFloat(0.42 + 0.7 * lit + 0.12 * moment.beat * lit)
            part.star.position = stars[index]
            part.star.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            part.star.opacity = Float(there * (0.4 + 0.6 * lit))
            if index > 0 { drawLine(part.line, from: stars[index - 1], to: stars[index], arrival: word.start, start: words[index - 1].start, time: time) }

            let next = index + 1 < spots.count ? words[index + 1].start : opens
            drawWord(index, since: since, settled: settled(index, at: time), bye: bye, star: stars[index], grow: grow)
            guard let current, index == current || index == current - 1 else { continue }
            drawFlare(index % 2, at: stars[index], since: since, after: index == current ? 0 : time - next, moment, bye: bye)
        }
        drawComet(stars, time: time)
    }

    private func drawFlare(_ index: Int, at point: CGPoint, since: Double, after: Double, _ moment: SceneMoment, bye: Double) {
        let flare = flares[index], halo = halos[index]
        let burst = Ease.out(since / 0.09) * exp(-max(0, since - 0.09) * 4.5)
        let glow = (0.5 + 0.06 * moment.beat) * (after > 0 ? exp(-after * 7) : 1), size = CGFloat(0.4 + 0.85 * burst + 0.2 * glow)
        flare.isHidden = since < 0
        flare.position = point
        flare.transform = CATransform3DMakeScale(size, size, 1)
        flare.opacity = Float(min(1, burst + glow * 1.4) * (1 - bye))
        halo.isHidden = flare.isHidden
        halo.position = point
        halo.opacity = Float((0.55 + 0.45 * exp(-since * 4) + 0.1 * moment.bass) * Ease.out(since / 0.12) * exp(-after * 6) * (1 - bye))
    }

    private func drawLine(_ layer: CALayer, from: CGPoint, to: CGPoint, arrival: Double, start: Double, time: Double) {
        let part = race(time, arrival: arrival, start: start), length = from.far(from: to), gap = min(length * 0.2, 13 * art.unit)
        layer.isHidden = part <= 0
        guard part > 0, length > 0 else { return }
        let hot = exp(-max(0, time - arrival) * 2.2)
        layer.position = CGPoint(x: from.x + (to.x - from.x) * gap / length, y: from.y + (to.y - from.y) * gap / length)
        layer.bounds = CGRect(x: 0, y: 0, width: max(0, length * CGFloat(part) - gap * 2), height: max(8 / stage.scale, CGFloat(13 + 11 * hot) * art.unit))
        layer.transform = CATransform3DMakeRotation(atan2(to.y - from.y, to.x - from.x), 0, 0, 1)
        layer.opacity = Float(0.6 + 0.4 * hot)
    }

    /// How far the light is on its way. It arrives exactly when the word starts.
    private func race(_ time: Double, arrival: Double, start: Double) -> Double {
        let length = min(0.4, max(0.06, (arrival - start) * 0.75))
        return Ease.inOut(Ease.span(time, from: arrival - length, lasting: length))
    }

    /// The light that draws the lines. It falls from outside the picture to the first star.
    private func drawComet(_ stars: [CGPoint], time: Double) {
        let words = line.words
        comet.isHidden = true
        guard let index = stars.indices.first(where: { words[$0].start + 0.16 > time }), index > 0 || !stage.reducesMotion else { return }
        let to = stars[index], isFirst = index == 0
        let from = isFirst ? CGPoint(x: to.x + stage.size.width * (to.x < area.midX ? 0.55 : -0.55), y: to.y - stage.size.height * 0.75) : stars[index - 1]
        let part = race(time, arrival: words[index].start, start: isFirst ? words[index].start - 0.6 : words[index - 1].start), length = from.far(from: to)
        guard part > 0, length > 0 else { return }
        let after = Ease.span(time, from: words[index].start, lasting: 0.16)
        comet.isHidden = false
        comet.position = CGPoint(x: from.x + (to.x - from.x) * CGFloat(part), y: from.y + (to.y - from.y) * CGFloat(part))
        comet.bounds = CGRect(x: 0, y: 0, width: max(1, min(length * CGFloat(part), stage.size.width * 0.3) * CGFloat(1 - after)), height: 34 * art.unit)
        comet.transform = CATransform3DMakeRotation(atan2(to.y - from.y, to.x - from.x), 0, 0, 1)
        comet.opacity = Float(min(1, part * 5) * (1 - after))
    }

    private func drawWord(_ index: Int, since: Double, settled: Double, bye: Double, star: CGPoint, grow: CGFloat) {
        let word = line.words[index], spot = spots[index], name = parts[index].name, part = CGFloat(settled)
        let isSmall = settled > 0.6, isBig = since > -0.05 && settled < 1, small = spot.smallSize * grow, ratio = small / max(0.01, spot.bigSize)
        let size = pow(ratio, part), swap = max(0, (settled - 0.6) / 0.4)
        var point = CGPoint(x: star.x + spot.big.midX + (spot.small.midX * grow - spot.big.midX) * part, y: star.y + spot.big.midY + (spot.small.midY * grow - spot.big.midY) * part)
        if isBig {
            // While the camera is still on its way the word waits for it inside the picture.
            let inside = CGRect(x: point.x - spot.big.width * size / 2, y: point.y - spot.big.height * size / 2, width: spot.big.width * size, height: spot.big.height * size).moved(into: area)
            point = CGPoint(x: point.x + (inside.midX - point.x) * (1 - part), y: point.y + (inside.midY - point.y) * (1 - part))
        }
        let wide = max(spot.big.width * size * (1 - part), spot.small.width * grow), high = max(spot.big.height * size * (1 - part), spot.small.height * grow)
        // Small words fade before the edge of the picture would cut them.
        let edge = 1 - min(1, part / 0.15) * (1 - seen(CGRect(x: point.x - wide / 2, y: point.y - high / 2, width: wide, height: high)))
        // In a tiny preview the small words would only be dirt.
        name.isHidden = !isSmall || bye >= 1 || edge <= 0 || small * stage.scale < 6
        if !name.isHidden {
            self.name(index)
            let fit = size / ratio * grow / StarPlan.growth(zoom)
            name.position = point
            name.transform = CATransform3DMakeScale(fit, fit, 1)
            name.opacity = Float(0.9 * min(1, swap * 1.6) * (1 - bye) * edge)
        }
        guard isBig, bye < 1, let ink = ink(index) else {
            // A settled word does not need its big picture any more.
            if settled >= 1 || bye >= 1 { parts[index].crisp.contents = nil; inks.removeValue(forKey: index)?.layer.removeFromSuperlayer() } else { inks[index]?.layer.isHidden = true }
            return
        }
        let entrance = Ease.span(since, from: -0.05, lasting: min(0.38, max(0.14, word.end - word.start))), landed = CGFloat(Ease.out(entrance))
        ink.reveal(entrance)
        if isCoarse(index), entrance > 0.75 {
            crisp(index)
            parts[index].crisp.opacity = Float((entrance - 0.75) * 4)
        } else { parts[index].crisp.opacity = 0 }
        // The word comes out of its star.
        let whole = size * (0.86 + 0.14 * landed) * (stage.reducesMotion ? 1 : 0.97 + 0.03 * CGFloat(Ease.out(since / 3))) * min(1, spot.big.width / max(1, ink.size.width))
        ink.layer.position = CGPoint(x: point.x + (star.x - point.x) * (1 - landed) * 0.25, y: point.y + (star.y - point.y) * (1 - landed) * 0.25)
        ink.layer.transform = CATransform3DMakeScale(whole, whole, 1)
        ink.layer.opacity = Float((1 - swap * swap) * (1 - bye) * edge)
    }

    /// 0 for a box that touches the edge of the picture.
    private func seen(_ box: CGRect) -> Double {
        let safe = stage.safeRect, inside = min(box.minX - safe.minX, safe.maxX - box.maxX, box.minY - safe.minY, safe.maxY - box.maxY)
        return Double(inside / (30 * art.unit)).clamped(to: 0...1)
    }
}

private extension CGPoint {
    func far(from other: CGPoint) -> CGFloat { hypot(x - other.x, y - other.y) }
}

private extension CGRect {
    func moved(into area: CGRect) -> CGRect {
        CGRect(x: max(area.minX, min(minX, area.maxX - width)), y: max(area.minY, min(minY, area.maxY - height)), width: width, height: height)
    }
}
