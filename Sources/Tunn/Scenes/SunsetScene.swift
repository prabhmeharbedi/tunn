import AppKit

/// Words rise out of the sea in front of a huge sun. The sun goes down with the song.
@MainActor
final class SunsetScene: LyricScene {
    let root = CALayer()
    private let sky = CALayer(), sun = CALayer(), halo = CALayer(), air = CALayer(), sea = CALayer(), shine = CALayer(), lineLayer = CALayer(), waves = CALayer(), haze = CALayer()
    private var ripples: [(layer: CALayer, speed: Double, step: CGFloat)] = []
    private let keeper = SceneLineKeeper<SunsetLine>()
    private var stage: SceneStage?, horizon: CGFloat = 0, last = 1.0

    func prepare(_ stage: SceneStage) {
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        for layer in [air, sea, lineLayer, waves] { layer.sublayers?.forEach { $0.removeFromSuperlayer() } }
        self.stage = stage
        ripples = []
        let size = stage.size, safe = stage.safeRect
        guard size.width >= 2, size.height >= 2 else { return }
        horizon = safe.minY + safe.height * 0.7
        last = max(1, stage.lines.last?.end ?? 1)
        root.masksToBounds = true
        let warm = Self.rich(stage.palette.accent, 0.8), main = Self.rich(stage.palette.primary, 0.85), side = min(size.width, size.height) * 0.62
        sky.contents = Self.ramp([(0, main, 0.03), (0.5, main, 0.2), (0.82, main, 0.5), (1, warm, 0.85)])
        sky.frame = CGRect(x: 0, y: 0, width: size.width, height: horizon)
        air.frame = sky.frame
        air.masksToBounds = true
        sun.contents = Self.disc(warm, main)
        sun.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        halo.contents = SceneText.draw(CGSize(width: 256, height: 256), scale: 1) {
            StarArt.glow($0, at: CGPoint(x: 128, y: 128), radius: 128, warm, [(0, 0.75), (0.4, 0.35), (0.7, 0.1), (1, 0)])
        }
        halo.bounds = CGRect(x: 0, y: 0, width: side * 2.5, height: side * 2.5)
        sea.frame = CGRect(x: 0, y: horizon, width: size.width, height: size.height - horizon)
        sea.masksToBounds = true
        sea.contents = Self.ramp([(0, warm, 0.42), (0.12, main, 0.26), (0.6, main, 0.09), (1, main, 0.02)])
        shine.contents = SceneText.draw(CGSize(width: 256, height: 128), scale: 1) { context in
            StarArt.glow(context, at: CGPoint(x: 128, y: 128), radius: 127, warm, [(0, 0.95), (0.3, 0.5), (0.65, 0.14), (1, 0)])
        }
        shine.frame = CGRect(x: size.width / 2 - side * 1.05, y: 0, width: side * 2.1, height: sea.bounds.height)
        haze.contents = Self.line(warm)
        haze.frame = CGRect(x: 0, y: horizon - 22, width: size.width, height: 44)
        [halo, sun].forEach(air.addSublayer)
        sea.addSublayer(shine)
        waves.frame = sea.frame
        waves.masksToBounds = true
        addRipples(size, scale: stage.scale)
        // The waves lie over the reflected words and break them up.
        [sky, air, sea, lineLayer, waves, haze].forEach(root.addSublayer)
        keeper.reset(stage, in: lineLayer)
    }

    func draw(_ moment: SceneMoment) {
        guard let stage, stage.size.width >= 2, stage.size.height >= 2 else { return }
        let side = sun.bounds.width, part = Ease.span(moment.time, from: 0, lasting: last)
        let near = stage.reducesMotion ? 1 : 1 + 0.015 * moment.bass
        sun.position = CGPoint(x: stage.size.width / 2, y: horizon - side * (0.42 - 0.5 * part))
        sun.transform = CATransform3DMakeScale(near, near, 1)
        halo.position = sun.position
        halo.opacity = Float(0.75 + 0.25 * moment.beat)
        for ripple in ripples {
            let move = stage.reducesMotion ? 0 : CGFloat((moment.time * ripple.speed).truncatingRemainder(dividingBy: 1))
            ripple.layer.position.y = move * ripple.step
            ripple.layer.position.x = stage.size.width / 2 + CGFloat(sin(moment.time * 0.7 + ripple.speed * 9)) * 14
        }
        keeper.draw(moment) { SunsetLine($1, stage: stage, horizon: self.horizon) }
    }

    /// Dark lines that slide over the reflection and break it up like small waves.
    private func addRipples(_ size: CGSize, scale: CGFloat) {
        let high = max(2, sea.bounds.height), unit = max(0.3, min(size.width, size.height) / 950)
        for (index, speed) in [0.11, 0.19].enumerated() {
            var random = SceneRandom("sea\(index)")
            let step = 120 * unit, picture = SceneText.draw(CGSize(width: size.width * 0.5, height: step), scale: 1) { context in
                for _ in 0..<26 {
                    let wide = CGFloat(random.next(0.06...0.32)) * size.width, thick = CGFloat(random.next(1...4.2)) * unit
                    let box = CGRect(x: CGFloat(random.next()) * size.width * 0.5 - wide / 2, y: thick + CGFloat(random.next()) * max(0, step - thick * 2), width: wide, height: thick)
                    context.setFillColor(NSColor.black.withAlphaComponent(random.next(0.35...0.8)).cgColor)
                    // Drawn three times, so the sides of the picture meet.
                    for shift in [-1.0, 0, 1] { context.fillEllipse(in: box.offsetBy(dx: size.width * 0.5 * shift, dy: 0)) }
                }
            }
            let layer = CALayer(), rows = Int(ceil(high / step)) + 2
            layer.anchorPoint = CGPoint(x: 0.5, y: 0)
            layer.bounds = CGRect(x: 0, y: 0, width: size.width, height: high)
            for row in 0..<min(rows, 12) {
                for column in -1...2 {
                    let tile = CALayer()
                    tile.contents = picture
                    tile.frame = CGRect(x: CGFloat(column) * size.width * 0.5, y: CGFloat(row - 1) * step, width: size.width * 0.5, height: step)
                    layer.addSublayer(tile)
                }
            }
            waves.addSublayer(layer)
            ripples.append((layer, speed, step))
        }
    }

    /// Grey covers get an evening color.
    private static func rich(_ color: NSColor, _ saturation: CGFloat) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? .systemOrange
        guard rgb.saturationComponent > 0.1 else { return NSColor(srgbRed: 1, green: 0.45, blue: 0.25, alpha: 1) }
        return NSColor(hue: rgb.hueComponent, saturation: max(saturation, rgb.saturationComponent), brightness: 1, alpha: 1).usingColorSpace(.sRGB) ?? rgb
    }

    private static func ramp(_ stops: [(CGFloat, NSColor, CGFloat)]) -> CGImage? {
        SceneText.draw(CGSize(width: 4, height: 512), scale: 1) { context in
            let colors = stops.map { stop in (NSColor.black.blended(withFraction: stop.2, of: stop.1) ?? stop.1).cgColor } as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: stops.map(\.0)) else { return }
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 512), end: .zero, options: [])
        }
    }

    private static func disc(_ warm: NSColor, _ main: NSColor) -> CGImage? {
        SceneText.draw(CGSize(width: 1024, height: 1024), scale: 1) { context in
            context.addEllipse(in: CGRect(x: 2, y: 2, width: 1020, height: 1020))
            context.clip()
            let colors = [warm.blended(withFraction: 0.35, of: .white) ?? warm, warm, warm.blended(withFraction: 0.55, of: main) ?? main].map(\.cgColor) as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.45, 1]) else { return }
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 1024), end: .zero, options: [])
        }
    }

    private static func line(_ color: NSColor) -> CGImage? {
        SceneText.draw(CGSize(width: 512, height: 44), scale: 1) { context in
            context.scaleBy(x: 1, y: 44.0 / 512)
            StarArt.glow(context, at: CGPoint(x: 256, y: 256), radius: 256, color.blended(withFraction: 0.5, of: .white) ?? color, [(0, 0.8), (0.15, 0.3), (1, 0)])
        }
    }
}

@MainActor
private final class SunsetLine: SceneLineView {
    let layer = CALayer()
    private let line: SceneLine, stage: SceneStage, horizon: CGFloat, flow: SceneFlow
    private let above = CALayer(), below = CALayer()
    private var words: [(up: CALayer, down: CALayer)] = []

    init(_ line: SceneLine, stage: SceneStage, horizon: CGFloat) {
        (self.line, self.stage, self.horizon) = (line, stage, horizon)
        let safe = stage.safeRect, top = safe.minY + safe.height * 0.09
        let area = CGRect(x: safe.minX + safe.width * 0.06, y: top, width: safe.width * 0.88, height: max(1, horizon - top))
        let texts = line.words.map(\.text), most = min(stage.size.width, stage.size.height) * 0.36 * stage.textScale
        let first = SceneFlow(texts, weight: .heavy, design: stage.design, in: area, largest: most, mostRows: 4)
        // The last row stands on the water.
        let low = zip(first.centers, first.sizes).map { $0.y + $1.height / 2 }.max() ?? horizon
        flow = SceneFlow(texts, weight: .heavy, design: stage.design, in: area.offsetBy(dx: 0, dy: max(0, horizon - low)), largest: most, mostRows: 4)
        above.frame = CGRect(x: 0, y: 0, width: stage.size.width, height: horizon)
        below.frame = CGRect(x: 0, y: horizon, width: stage.size.width, height: max(1, stage.size.height - horizon))
        for part in [above, below] { part.masksToBounds = true; layer.addSublayer(part) }
    }

    func makeNext() -> Bool {
        guard words.count < flow.centers.count else { return false }
        let index = words.count, center = flow.centers[index], scale = stage.scale, text = line.words[index].text
        let picture = SceneText.picture(text, font: flow.font, color: .white, softness: 0, scale: scale)
        let up = CALayer(picture: picture?.sharp, scale: scale, center: center)
        // A dark breath behind the letters keeps them readable in front of the sun.
        if let shade = SceneText.picture(text, font: flow.font, color: .black, softness: flow.font.pointSize * 0.13, scale: scale * 0.35) {
            let behind = CALayer()
            behind.contents = shade.soft
            behind.bounds = CGRect(x: 0, y: 0, width: shade.size.width + shade.padding * 2, height: shade.size.height + shade.padding * 2)
            behind.position = CGPoint(x: up.bounds.midX, y: up.bounds.midY)
            behind.opacity = 0.5
            let front = CALayer(picture: picture?.sharp, scale: scale, center: behind.position)
            up.contents = nil
            [behind, front].forEach(up.addSublayer)
        }
        let down = CALayer(picture: SceneText.picture(text, font: flow.font, color: .white, softness: flow.font.pointSize * 0.02, scale: scale * 0.5)?.soft, scale: scale * 0.5)
        above.addSublayer(up)
        below.addSublayer(down)
        words.append((up, down))
        return true
    }

    func draw(_ moment: SceneMoment, life: LineLife) {
        let out = Ease.inOut(life.leave), squeeze: CGFloat = 0.6
        for (index, word) in words.enumerated() {
            let center = flow.centers[index], start = line.words[index].start, isStill = stage.reducesMotion
            let rise = Ease.spring(Ease.span(moment.time, from: start - 0.16, lasting: 0.7), bounce: 0.1), sung = Ease.span(moment.time, from: start - 0.1, lasting: 0.2)
            let isNow = sung * (1 - Ease.span(moment.time, from: line.words[index].end, lasting: 0.4))
            let bob = isStill ? 0 : CGFloat(sin(moment.time * 1.1 + Double(index) * 0.8)) * flow.font.pointSize * 0.012
            let deep = isStill ? 0 : flow.sizes[index].height * CGFloat(1 - rise + out)
            word.up.position = CGPoint(x: center.x, y: center.y + deep + bob)
            word.up.opacity = Float(sung * (0.8 + 0.2 * isNow) * (1 - out))
            word.down.position = CGPoint(x: center.x + (isStill ? 0 : CGFloat(sin(moment.time * 1.7 + Double(index))) * 3), y: (horizon - center.y + deep - bob) * squeeze)
            word.down.transform = CATransform3DMakeScale(1, -squeeze, 1)
            word.down.opacity = Float(sung * (0.42 + 0.2 * isNow) * (1 - out))
        }
    }
}
