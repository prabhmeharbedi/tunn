import AppKit

/// The whole song is set in type around one heavy drum. It turns from word to word and lands with a click.
/// A blade of light lies across its front and works like an inking roller: words below it are blank and grey,
/// the word that has just passed it is white hot, and the words above keep the color.
@MainActor
final class WheelScene: LyricScene {
    let root = CALayer()
    private let shade = CALayer(), dark = CALayer(), rim = CAGradientLayer(), lit = CALayer(), light = CALayer()
    private let haze = CALayer(), line = CALayer(), hot = CALayer(), head = CALayer()
    private var stage: SceneStage?
    private var words: [WheelType] = [], cards: [Int: WheelCard] = [:]
    private var symbols: [String] = [], colors: [NSColor] = [], inks = WheelPaint.Inks()
    private var turn = WheelTurn(), radius = 1.0
    /// The angle at which words are out of sight, and how long the camera's shutter is open in seconds.
    private static let horizon = 1.24, shutter = 1.0 / 60

    init() {
        lit.masksToBounds = true
        rim.colors = [0, 1, 1, 0].map { NSColor.black.withAlphaComponent($0).cgColor }
        rim.locations = [0, 0.13, 0.87, 1]
        dark.mask = rim
        [haze, line, hot, head].forEach(light.addSublayer)
        [shade, dark, light, lit].forEach(root.addSublayer)
    }

    func prepare(_ stage: SceneStage) {
        cards.values.forEach { $0.remove() }
        (cards, words) = ([:], [])
        let area = stage.safeRect
        root.isHidden = area.size.width <= 1 || area.size.height <= 1
        self.stage = root.isHidden ? nil : stage
        guard !root.isHidden else { return }
        // Small enough that the words next to the front one clearly turn away.
        radius = Double(min(area.height * 0.7, area.width * 0.86))
        // Words sink into the dark where the drum turns out of sight, which is 2/3 of its radius from the middle.
        rim.frame = CGRect(x: 0, y: area.midY - CGFloat(radius) * 0.67, width: stage.size.width, height: CGFloat(radius) * 1.34)
        colors = [stage.palette.primary, stage.palette.secondary, stage.palette.accent].map(Self.glowing)
        inks = WheelPaint.inks(colors, ink: stage.palette.ink, width: area.width)
        symbols = Array(Set(stage.lines.flatMap { $0.words.compactMap(\.symbol) }))
        [setType, buildLight].forEach { $0(stage, area) }
    }

    private func setType(_ stage: SceneStage, _ area: CGRect) {
        let tallest = min(area.height * 0.46, area.width * 0.36)
        let font = SceneText.font(size: 100, weight: .heavy, design: stage.design)
        let gap = Double(tallest) * 0.26, lineGap = Double(tallest) * 0.54, lines = stage.lines.filter { !$0.words.isEmpty }
        turn = WheelTurn(stops: [.init(time: -.infinity, pose: Pose(-lineGap / 2 / radius, 0, 0, 0), speed: 12)])
        var arc = 0.0, ready = -Double.infinity, isResting = true
        for (number, line) in lines.enumerated() {
            for (index, word) in line.words.enumerated() {
                var type = WheelType(word, font: font, tallest: tallest * min(1.15, stage.textScale), widest: area.width * 0.78, widestWithSymbol: area.width * 0.85)
                let height = Double(type.size.height), isFirst = index == 0
                if !words.isEmpty { arc += isFirst ? lineGap : gap }
                type.angle = (arc + height / 2) / radius
                arc += height
                if let last = words.indices.last {
                    type.wait = max(0.05, type.angle - words[last].angle)
                    words[last].pitch = type.wait
                }
                words.append(type)
                // The drum has to be there when the word is sung, so it starts a little early. Lines are a heavier turn.
                (ready, isResting) = (max(ready + 0.001, word.start - (isFirst ? (isResting ? 0.3 : 0.2) : 0.12)), false)
                turn.stops.append(.init(time: ready, pose: Pose(type.angle, (height + gap) / 2, Double(type.size.width), 1), speed: isFirst ? 13 : 21))
            }
            // With nothing to sing the drum turns on to the blank between two lines and waits.
            let done = max(ready + 0.4, line.end, line.words.last?.end ?? line.end) + 1.2
            guard number + 1 == lines.count || lines[number + 1].start - done > 1.2 else { continue }
            (ready, isResting) = (done, true)
            turn.stops.append(.init(time: done, pose: Pose((arc + lineGap / 2) / radius, 0, 0, 0), speed: 9))
        }
    }

    func draw(_ moment: SceneMoment) {
        guard let stage else { return }
        let area = stage.safeRect, time = moment.time, sway = stage.reducesMotion ? 0 : 1.0
        let now = turn.pose(at: time), travel = abs(now.x - turn.pose(at: time - Self.shutter * sway).x) * radius
        let center = CGPoint(x: area.midX, y: area.midY), push = CGFloat(1 + (0.012 * moment.bass + 0.006 * sin(time * 0.6)) * sway)
        var lens = CATransform3DIdentity
        lens.m34 = -1 / CGFloat(radius * 1.6)
        let eye = CATransform3DRotate(CATransform3DScale(lens, push, push, 1), CGFloat(sin(time * 0.43) * 0.035 * sway), 0, 1, 0)
        let blade = center.y + CGFloat(now.y * (1 + 0.012 * moment.bass * sway))
        lit.frame = CGRect(x: 0, y: 0, width: stage.size.width, height: max(0, blade))
        keepCards(around: now.x, stage)
        for (index, card) in cards { pose(card, words[index], front: now.x, travel: travel, time: time * sway, center: center, eye: eye) }
        poseLight(now, blade: blade, center: center, moment: moment, sway: sway, area: area)
    }

    private func pose(_ card: WheelCard, _ type: WheelType, front: Double, travel: Double, time: Double, center: CGPoint, eye: CATransform3D) {
        let at = type.angle - front, off = abs(at), fade = 1 - Ease.inOut((off - 0.55) / (Self.horizon - 0.55))
        guard fade > 0 else { return card.hide() }
        // White hot at the blade, then it cools into the color of the light as it moves up and away.
        // The next word waits in the dark, even where the drum's curve lifts its top over the blade.
        let heat = at > 0 ? Ease.inOut((0.94 - at / type.wait) / 0.12) : 1 - Ease.inOut((-at / type.pitch - 0.25) / 0.65)
        let blur = Ease.inOut((off - 0.55) / 0.5), speed = type.smear * Ease.inOut((travel / Double(type.fontSize) - 0.006) / 0.09)
        // A word that is held keeps coming closer, so a long note is never a still picture.
        let swell = 1 + 0.055 * (1 - exp(-max(0, time - type.word.start) * 0.9))
        // The word at the front hides the grey or colored one behind it, which would only show as a fringe.
        let isInked = at < 0, share = fade * (isInked ? 0.85 * (1 - pow(heat, 4)) : 0.48 * Ease.inOut((at - 0.02) / 0.08))
        card.show(at: center, isInked: isInked, dim: share * (1 - blur), far: share * blur, heat: heat, speed: speed) { from, to in
            strip(from: from * swell, to: to * swell, length: to - from, swell: swell, at: at, eye)
        }
    }

    /// Where a level strip of a word goes. `from` and `to` are its edges, measured from the middle of the word.
    /// At the front words are flat and easy to read. As they turn away they bend around the drum.
    private func strip(from: Double, to: Double, length: Double, swell: Double, at angle: Double, _ eye: CATransform3D) -> CATransform3D {
        let bend = Ease.inOut((abs(angle) - 0.05) / 0.4)
        func edge(_ y: Double) -> SIMD2<Double> {
            let flat = SIMD2(sin(angle) * radius + y * cos(angle), (cos(angle) - 1) * radius - y * sin(angle))
            let round = SIMD2(sin(angle + y / radius), cos(angle + y / radius) - 1) * radius
            return flat + (round - flat) * bend
        }
        let top = edge(from), foot = edge(to), down = (foot - top) / max(0.001, length), middle = (top + foot) / 2
        var place = CATransform3DIdentity
        place.m11 = CGFloat(swell)
        (place.m22, place.m23, place.m32, place.m33) = (CGFloat(down.x), CGFloat(down.y), CGFloat(-down.y), CGFloat(down.x))
        (place.m42, place.m43) = (CGFloat(middle.x), CGFloat(middle.y))
        return CATransform3DConcat(place, eye)
    }

    private func poseLight(_ now: Pose, blade: CGFloat, center: CGPoint, moment: SceneMoment, sway: Double, area: CGRect) {
        let time = moment.time, type = words.last { $0.word.start <= time }
        // Each word strikes a flash from the blade.
        let glow = now.w.clamped(to: 0...1), strike = type.map { exp(($0.word.start - time) * 5.5) } ?? 0
        [haze, line, hot].forEach { $0.position = CGPoint(x: center.x, y: blade) }
        haze.opacity = Float(min(1, 0.32 + 0.3 * glow + 0.3 * strike + 0.14 * moment.bass * sway))
        line.opacity = Float(0.55 + 0.35 * glow)
        hot.transform = CATransform3DMakeScale((CGFloat(max(0, now.z)) * 1.14 + area.width * 0.06) / max(1, hot.bounds.width), CGFloat(1 + 0.7 * strike), 1)
        hot.opacity = Float(min(1, glow * (0.72 + 0.4 * strike)))
        // The scanning head runs under the word while it is sung.
        let run = type?.word.progress(at: time) ?? 0, across = (type?.size.width ?? 0) * (type?.isRightToLeft == true ? -1 : 1)
        head.position = CGPoint(x: center.x + CGFloat(run - 0.5) * across, y: blade)
        head.opacity = Float(sin(run * .pi) * glow)
    }

    /// Has what is in sight, and what comes next so that its pictures are ready before it does.
    private func keepCards(around angle: Double, _ stage: SceneStage) {
        let near = (angle - Self.horizon)...(angle + Self.horizon + 1.6)
        cards.keys.filter { !near.contains(words[$0].angle) }.forEach { cards.removeValue(forKey: $0)?.remove() }
        for (index, word) in words.enumerated() where cards[index] == nil && near.contains(word.angle) {
            let card = WheelCard(word, inks: inks, scale: stage.scale)
            dark.addSublayer(card.dark)
            lit.addSublayer(card.lit)
            cards[index] = card
        }
        // One symbol a frame until all of the song's are ready.
        if let name = symbols.popLast() { _ = WheelPaint.symbol(name) }
    }

    private func buildLight(_ stage: SceneStage, _ area: CGRect) {
        let w = area.width, h = area.height
        func set(_ layer: CALayer, _ size: CGSize, pixels: CGFloat, _ colors: [NSColor], across: WheelPaint.Stops, down: WheelPaint.Stops) {
            layer.bounds = CGRect(origin: .zero, size: size)
            layer.contents = WheelPaint.glow(size, scale: min(stage.scale, pixels / max(1, size.width)), colors: colors, across: across, down: down)
        }
        let bright = colors.map { $0.blended(withFraction: 0.35, of: .white) ?? $0 }
        let taper: WheelPaint.Stops = [(0, 0), (0.1, 0.35), (0.3, 1), (0.7, 1), (0.9, 0.35), (1, 0)]
        let edge: WheelPaint.Stops = [(0, 0), (0.3, 0.1), (0.42, 0.4), (0.46, 1), (0.54, 1), (0.58, 0.4), (0.7, 0.1), (1, 0)]
        // Almost all of the light goes up, onto the word.
        set(haze, CGSize(width: w * 1.1, height: h * 0.9), pixels: 700, colors, across: [(0, 0), (0.2, 0.5), (0.5, 1), (0.8, 0.5), (1, 0)],
            down: [(0, 0), (0.2, 0.05), (0.36, 0.2), (0.46, 0.5), (0.498, 0.95), (0.502, 0.4), (0.53, 0.16), (0.62, 0.03), (0.75, 0), (1, 0)])
        set(line, CGSize(width: w, height: max(1.5, h * 0.0028)), pixels: 4000, colors, across: taper, down: [(0, 1), (1, 1)])
        set(hot, CGSize(width: w * 0.5, height: h * 0.05), pixels: 1400, bright, across: taper, down: edge)
        set(head, CGSize(width: w * 0.24, height: h * 0.07), pixels: 600, [.white, .white], across: [(0, 0), (0.35, 0.12), (0.47, 0.8), (0.53, 0.8), (0.65, 0.12), (1, 0)], down: edge)
        // Only shows over a cover or a desktop: a pool of dark for the words to stand on, with no edge to be seen.
        func pool(_ depth: Double) -> WheelPaint.Stops { stride(from: 0.0, through: 1, by: 0.05).map { (CGFloat($0), CGFloat(depth * Ease.inOut(min($0, 1 - $0) / 0.24))) } }
        set(shade, CGSize(width: w * 1.16, height: h * 1.16), pixels: 240, [.black, .black], across: pool(0.82), down: pool(1))
        shade.position = CGPoint(x: area.midX, y: area.midY)
    }

    /// Covers can be dark or grey. Light is always light.
    private static func glowing(_ color: NSColor) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? .white
        return NSColor(hue: rgb.hueComponent, saturation: min(0.78, rgb.saturationComponent), brightness: max(0.96, rgb.brightnessComponent), alpha: 1)
    }
}

/// What a turn changes, in this order: the angle at the front, half the height of the word there, its width, and the light.
private typealias Pose = SIMD4<Double>

/// How the drum turns. Every stop pushes it like a spring that is a little too weak to stop dead. The pushes add up,
/// so quick words run into each other smoothly, and any moment can be worked out by itself.
private struct WheelTurn {
    struct Stop { let time: Double, pose: Pose, speed: Double }
    var stops: [Stop] = []
    private static let damping = 0.66, settled = 2.0

    func pose(at time: Double) -> Pose {
        guard var index = stops.lastIndex(where: { $0.time <= time }) else { return stops.first?.pose ?? Pose(time * 0.05, 0, 0, 0) }
        var result = stops[index].pose
        // Goes back from where the drum is headed, and takes off what is left of each push. That is below 0 as it overshoots.
        while index > 0, time - stops[index].time < Self.settled {
            let stop = stops[index], since = time - stop.time
            let ring = stop.speed * (1 - Self.damping * Self.damping).squareRoot(), fall = Self.damping * stop.speed
            result -= (stop.pose - stops[index - 1].pose) * exp(-fall * since) * (cos(ring * since) + fall / ring * sin(ring * since))
            index -= 1
        }
        return result
    }
}

/// A word measured and sized for the drum. Its box is the ink itself, so every word stands on the blade.
private struct WheelType {
    /// Its place on the drum, and the angles from the last word and to the next one. It heats up and cools down over these.
    var angle = 0.0, wait = 0.6, pitch = 0.6
    /// How much of the smear a word gets. In very fast lines the drum never rests, and words must be read as they pass.
    let smear: Double
    let word: SceneWord, line: CTLine, fontSize: CGFloat, zoom: CGFloat, isRightToLeft: Bool, isColored: Bool
    /// `size` is that of the ink, with the symbol. `origin` is where the text starts, seen from the lower left corner, and `zoom` how much larger it is than `line`.
    let size: CGSize, origin: CGPoint, symbolBox: CGRect?
    init(_ word: SceneWord, font: NSFont, tallest: CGFloat, widest: CGFloat, widestWithSymbol: CGFloat) {
        self.word = word
        smear = ((word.end - word.start) / 0.3).clamped(to: 0.4...0.9)
        line = CTLineCreateWithAttributedString(NSAttributedString(string: word.text, attributes: [.font: font, .foregroundColor: NSColor.white]))
        let whole = CTLineGetBoundsWithOptions(line, [])
        var ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        // Emoji have no outline to measure.
        if ink.isNull || ink.width < whole.width * 0.5 { ink = CGRect(x: 0, y: whole.minY, width: max(1, whole.width), height: max(1, whole.height)) }
        let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
        isRightToLeft = runs.first.map { CTRunGetStatus($0).contains(.rightToLeft) } ?? false
        isColored = runs.contains { ((CTRunGetAttributes($0) as NSDictionary)[kCTFontAttributeName] as? NSFont)?.fontName.contains("Emoji") == true }
        // The symbol is as tall as a capital letter, and words without one need the extra room.
        let side = word.symbol == nil ? 0 : font.capHeight, gap = side * 0.32
        if side > 0 { ink = ink.union(CGRect(x: ink.minX, y: 0, width: ink.width, height: side)) }
        let ratio = min(tallest / font.pointSize, widest / ink.width, widestWithSymbol / (ink.width + side + gap), tallest * 1.2 / max(1, ink.height))
        (fontSize, zoom) = (font.pointSize * ratio, ratio)
        size = CGSize(width: (ink.width + side + gap) * ratio, height: ink.height * ratio)
        origin = CGPoint(x: ((isRightToLeft ? side + gap : 0) - ink.minX) * ratio, y: -ink.minY * ratio)
        // Level with the middle of the capitals, not of the tails below the line.
        let middle = font.capHeight / 2 - ink.minY
        symbolBox = side > 0 ? CGRect(x: (isRightToLeft ? 0 : ink.width + gap) * ratio, y: (middle - side / 2) * ratio, width: side * ratio, height: side * ratio) : nil
    }
}

/// The layers of one word.
@MainActor
private final class WheelCard {
    /// One picture of the word, or two of the same size to change between, cut into level strips so that it can bend.
    @MainActor final class Part {
        private(set) var layers: [CALayer] = []
        private let pictures: [WheelPicture]
        private var shown = -1
        private let size: CGSize, count: Int
        var isDouble: Bool { pictures.count > 1 }

        init(_ size: CGSize, pad: CGFloat, strips count: Int, _ paints: [@Sendable (CGFloat) -> CGImage?]) {
            (self.size, self.count) = (CGSize(width: size.width + pad * 2, height: size.height + pad * 2), count)
            pictures = paints.map { paint in WheelPicture { paint(pad) } }
            layers = (0..<count).map { index in
                let layer = CALayer()
                layer.bounds = CGRect(x: 0, y: 0, width: self.size.width, height: self.size.height / CGFloat(count))
                layer.contentsRect = CGRect(x: 0, y: CGFloat(index) / CGFloat(count), width: 1, height: 1 / CGFloat(count))
                layer.edgeAntialiasingMask = []
                return layer
            }
        }

        func show(_ index: Int, opacity: Double, at center: CGPoint, _ place: (Double, Double) -> CATransform3D) {
            let isHidden = opacity <= 0.004
            layers.forEach { $0.isHidden = isHidden }
            guard !isHidden else { return }
            if shown != index {
                let image = pictures[index].image()
                layers.forEach { $0.contents = image }
                shown = index
            }
            let height = Double(size.height) / Double(count), top = -Double(size.height) / 2
            for (number, layer) in layers.enumerated() {
                layer.position = center
                layer.transform = place(top + height * Double(number), top + height * Double(number + 1))
                layer.opacity = Float(opacity)
            }
        }
    }

    /// Below the blade the word is dark, above it lit.
    let dark = CALayer(), lit = CALayer()
    /// Far away, near, the glow, the smear of a turn, and the word itself. The first two are grey or inked.
    private let parts: [Part]

    init(_ type: WheelType, inks: WheelPaint.Inks, scale: CGFloat) {
        let em = type.fontSize, full = min(scale, 2000 / max(1, type.size.width)), paint = WheelPaint(type: type, inks: inks, mark: type.word.symbol.flatMap(WheelPaint.symbol))
        // Blurred pictures hold no detail, so small ones do. Very large screens get by with a little less than every pixel.
        @Sendable func scaled(_ pixels: CGFloat) -> CGFloat { min(scale, pixels / em) }
        parts = [
            Part(type.size, pad: em * 0.2, strips: 6, [false, true].map { inked in { paint.soft(em * 0.045, inked: inked, pad: $0, scale: scaled(80)) } }),
            Part(type.size, pad: em * 0.1, strips: 6, [false, true].map { inked in { paint.soft(em * 0.008, inked: inked, pad: $0, scale: scaled(170)) } }),
            Part(type.size, pad: em * 0.5, strips: 1, [{ paint.soft(em * 0.13, inked: true, pad: $0, scale: scaled(50)) }]),
            Part(type.size, pad: em * 0.3, strips: 6, [{ paint.streak(reach: em * 0.2, pad: $0, scale: scaled(72)) }]),
            Part(type.size, pad: em * 0.04, strips: 6, [{ paint.lit(pad: $0, scale: full) }]),
        ]
        for (index, part) in parts.enumerated() { part.layers.forEach((index < 2 ? dark : lit).addSublayer) }
    }

    func hide() { [dark, lit].forEach { $0.isHidden = true } }
    func remove() { [dark, lit].forEach { $0.removeFromSuperlayer() } }

    /// - Parameter place: where a strip of the word between two heights is.
    func show(at center: CGPoint, isInked: Bool, dim: Double, far: Double, heat: Double, speed: Double, _ place: (Double, Double) -> CATransform3D) {
        [dark, lit].forEach { $0.isHidden = false }
        for (part, opacity) in zip(parts, [far, dim, heat * 0.4, heat * speed, heat * (1 - 0.94 * pow(speed, 3))]) {
            part.show(isInked && part.isDouble ? 1 : 0, opacity: opacity, at: center, place)
        }
    }
}

/// A picture that is drawn once, in the background. If it is needed sooner, whoever asks draws it or waits for it,
/// so what is on the screen never depends on how fast that was.
private final class WheelPicture: @unchecked Sendable {
    private static let queue = DispatchQueue(label: "tunn.wheel.pictures", qos: .userInitiated)
    private let lock = NSLock()
    private var paint: (() -> CGImage?)?, made: CGImage?

    init(_ paint: @escaping () -> CGImage?) {
        self.paint = paint
        Self.queue.async { [weak self] in _ = self?.image() }
    }

    func image() -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        if let paint { (made, self.paint) = (paint(), nil) }
        return made
    }
}

/// Draws the drum's pictures.
private struct WheelPaint: @unchecked Sendable {
    typealias Stops = [(at: CGFloat, alpha: CGFloat)]
    /// Small pictures of the colors across the stage, plain and with white falling in from the top.
    struct Inks { var width: CGFloat = 1; var plain: CGImage?; var lit: CGImage? }
    let type: WheelType, inks: Inks, mark: CGImage?
    @MainActor private static var symbols: [String: CGImage] = [:]

    /// These are kept, because AppKit takes longer to draw one than all the rest of the picture.
    @MainActor static func symbol(_ name: String) -> CGImage? {
        if let known = symbols[name] { return known }
        let mark = SceneText.symbol(name, size: 256, color: .white, scale: 1)
        symbols[name] = mark
        return mark
    }

    static func inks(_ colors: [NSColor], ink: NSColor, width: CGFloat) -> Inks {
        let size = CGSize(width: 256, height: 128), even: Stops = [(0, 1), (1, 1)], plain = glow(size, scale: 1, colors: colors, across: even, down: even)
        let white = glow(size, scale: 1, colors: [ink, ink], across: even, down: [(0, 1), (0.6, 1), (0.8, 0.7), (1, 0.15)])
        return Inks(width: width, plain: plain, lit: canvas(size, scale: 1) { context in
            for image in [plain, white] { image.map { context.draw($0, in: CGRect(origin: .zero, size: size)) } }
        })
    }

    /// White on top and the color of the blade at the foot, as if the light came from below. The symbol is all color.
    func lit(pad: CGFloat, scale: CGFloat) -> CGImage? {
        draw(pad, scale) { context, canvas in
            shapes(context, pad)
            light(context, canvas, pad)
        }
    }

    private func light(_ context: CGContext, _ canvas: CGSize, _ pad: CGFloat) {
        // Emoji keep their own colors. The upper half is white already.
        if !type.isColored { fill(context, canvas, with: inks.lit, only: CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height * 0.5)) }
        guard let box = type.symbolBox else { return }
        fill(context, canvas, with: inks.plain, only: CGRect(x: box.minX + pad - type.fontSize * 0.1, y: 0, width: box.width + type.fontSize * 0.2, height: canvas.height))
    }

    func soft(_ softness: CGFloat, inked: Bool, pad: CGFloat, scale: CGFloat) -> CGImage? {
        draw(pad, scale) { context, canvas in
            // Only the shadow lands on the picture. The shapes are drawn outside it.
            let away = canvas.width * 2
            context.saveGState()
            context.setShadow(offset: CGSize(width: away * scale, height: 0), blur: softness * 2 * scale, color: .white)
            context.translateBy(x: -away, y: 0)
            shapes(context, pad)
            context.restoreGState()
            if inked { fill(context, canvas, with: inks.plain) }
        }
    }

    /// The word smeared up and down, as a camera would see it while the drum turns.
    func streak(reach: CGFloat, pad: CGFloat, scale: CGFloat) -> CGImage? {
        guard var smear = draw(pad, scale, { context, _ in shapes(context, pad) }) else { return nil }
        // Laying the picture over itself, twice as far apart each time, takes 10 steps instead of 32.
        for step in [0.5, 0.25, 0.125, 0.0625, 0.0625] {
            smear = draw(pad, scale) { context, canvas in
                context.setBlendMode(.plusLighter)
                context.setAlpha(0.5)
                for side in [-1.0, 1] { context.draw(smear, in: CGRect(x: 0, y: side * step * reach, width: canvas.width, height: canvas.height)) }
            } ?? smear
        }
        return draw(pad, scale) { context, canvas in
            context.draw(smear, in: CGRect(origin: .zero, size: canvas))
            light(context, canvas, pad)
        }
    }

    private func draw(_ pad: CGFloat, _ scale: CGFloat, _ body: (CGContext, CGSize) -> Void) -> CGImage? {
        let canvas = CGSize(width: type.size.width + pad * 2, height: type.size.height + pad * 2)
        return Self.canvas(canvas, scale: scale) { context in
            // Pictures are whole pixels wide. Without this a small one would sit a little to the left of a large one.
            context.scaleBy(x: ceil(canvas.width * scale) / (canvas.width * scale), y: ceil(canvas.height * scale) / (canvas.height * scale))
            body(context, canvas)
        }
    }

    /// The same as `SceneText.draw`, for any thread.
    private static func canvas(_ size: CGSize, scale: CGFloat, _ body: (CGContext) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: max(1, Int(ceil(size.width * scale))), height: max(1, Int(ceil(size.height * scale))), bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.scaleBy(x: scale, y: scale)
        body(context)
        return context.makeImage()
    }

    private func shapes(_ context: CGContext, _ pad: CGFloat) {
        context.saveGState()
        context.translateBy(x: pad + type.origin.x, y: pad + type.origin.y)
        context.scaleBy(x: type.zoom, y: type.zoom)
        context.textPosition = .zero
        CTLineDraw(type.line, context)
        context.restoreGState()
        guard let mark, let box = type.symbolBox?.offsetBy(dx: pad, dy: pad) else { return }
        let fit = min(box.width / CGFloat(mark.width), box.height / CGFloat(mark.height)) / 2
        context.draw(mark, in: CGRect(x: box.midX, y: box.midY, width: 0, height: 0).insetBy(dx: -CGFloat(mark.width) * fit, dy: -CGFloat(mark.height) * fit))
    }

    /// The same color at the same place as on the blade below. Stretching a small picture is much faster than a gradient.
    private func fill(_ context: CGContext, _ canvas: CGSize, with image: CGImage?, only part: CGRect? = nil) {
        guard let image else { return }
        context.saveGState()
        context.clip(to: part ?? CGRect(origin: .zero, size: canvas))
        context.setBlendMode(.sourceIn)
        context.draw(image, in: CGRect(x: (canvas.width - inks.width) / 2, y: 0, width: inks.width, height: canvas.height))
        context.restoreGState()
    }

    /// Colors from left to right that fade by both lists of stops, the second one from the top down.
    static func glow(_ size: CGSize, scale: CGFloat, colors: [NSColor], across: Stops, down: Stops) -> CGImage? {
        canvas(size, scale: scale) { context in
            let end = CGPoint(x: size.width, y: 0), top = CGPoint(x: 0, y: size.height)
            let fades = [across, down].map { $0.map { NSColor.black.withAlphaComponent($0.alpha) } }
            for (colors, places, from, to) in [(colors, nil, CGPoint.zero, end), (fades[0], across.map(\.at), .zero, end), (fades[1], down.map(\.at), top, .zero)] {
                guard let gradient = CGGradient(colorsSpace: nil, colors: colors.map(\.cgColor) as CFArray, locations: places) else { continue }
                context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                context.setBlendMode(.destinationIn)
            }
        }
    }
}
