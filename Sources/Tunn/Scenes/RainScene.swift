import AppKit
import CoreText

/// A window at night, above a wet street. Out-of-focus lights drift together, come into focus and are a word.
/// When its time is over the word runs down the glass.
@MainActor
final class RainScene: LyricScene {
    /// Words that are on the glass together.
    private struct Page {
        let words: Range<Int>, start: Double, end: Double
    }
    private struct Placed {
        let word: SceneWord
        let center: CGPoint
        let size: CGFloat
        let page: Int
        /// When it starts to run down.
        let melts: Double
        /// How many lights make the word. Fast lines share them between more words.
        let lights: Int
        let tint: Int
    }

    let root = CALayer()
    private let window = RainWindow()
    private let shade = CALayer(), lights = CALayer(), wet = CALayer(), ink = CALayer()
    private var stage: SceneStage?
    private var pages: [Page] = [], words: [Placed] = [], built: [Int: RainWord] = [:]
    private var tints: [NSColor] = []

    init() { [window.root, wet, lights, shade, ink].forEach(root.addSublayer) }

    func prepare(_ stage: SceneStage) {
        self.stage = stage
        built.values.forEach { $0.remove() }
        built = [:]
        tints = Self.tints(stage.palette)
        (pages, words) = Self.layout(stage)
        window.prepare(stage, tints: tints)
        // The system reads its symbols from disk the first time. That must not happen while words move.
        _ = tints.first.flatMap { RainArt.shape("drop.fill", $0) }
    }

    func draw(_ moment: SceneMoment) {
        guard let stage else { return }
        let time = moment.time
        window.draw(moment, calm: stage.reducesMotion)
        keep(Set(words.indices.filter { words[$0].word.start - RainWord.lead - 0.6 < time && words[$0].melts + RainWord.runTime > time }), at: time, stage)
        for (index, picture) in built.sorted(by: { $0.key < $1.key }) {
            pose(picture, words[index], time, moment.bass, calm: stage.reducesMotion)
            // Only parts that can be seen are in the tree, which keeps it small.
            for (part, parent) in [(picture.shade, shade), (picture.wet, wet), (picture.lights, lights), (picture.ink, ink)] {
                part.zPosition = CGFloat(index)
                if part.isHidden { if part.superlayer != nil { part.removeFromSuperlayer() } } else if part.superlayer == nil { parent.addSublayer(part) }
            }
        }
    }

    private func pose(_ picture: RainWord, _ placed: Placed, _ time: Double, _ bass: Double, calm: Bool) {
        let page = pages[placed.page], word = placed.word
        // The page makes room before the next words are sharp. Only water keeps running.
        let gone = Ease.inOut(Ease.span(time, from: max(page.end, placed.melts + 0.25) - 0.05, lasting: 0.4))
        picture.pose(.init(time: time - word.start, dim: 0.5 * Ease.inOut(Ease.span(time, from: word.end, lasting: 0.7)),
                           melt: time - placed.melts,
                           fade: (Self.farewell(page.end - page.start) * 1.1).clamped(to: 0.24...0.45), gone: gone, bass: bass, calm: calm))
    }

    /// Older words run down this long before the next page.
    private static func farewell(_ length: Double) -> Double { min(0.5, length * 0.3) }

    /// A word may let go of the glass just before it ends, so it has left when the next one is there.
    private static func tail(_ word: SceneWord) -> Double { min(0.14, (word.end - word.start) * 0.25) }

    /// Draws at most one picture ahead of time per frame, so no single frame has to draw a whole page.
    private func keep(_ wanted: Set<Int>, at time: Double, _ stage: SceneStage) {
        for index in Array(built.keys) where !wanted.contains(index) { built.removeValue(forKey: index)?.remove() }
        var hasDrawn = false
        for index in wanted.sorted() {
            let placed = words[index], isDue = placed.word.start - RainWord.lead <= time
            let picture: RainWord
            if let ready = built[index] {
                picture = ready
            } else {
                guard isDue || !hasDrawn else { continue }
                picture = RainWord(placed.word, size: placed.size, center: placed.center, tint: tints[placed.tint],
                                   lights: placed.lights, stage: stage)
                built[index] = picture
            }
            // After a seek everything on the pane is needed at once, also when the song is paused.
            let needed = placed.melts <= time ? RainWord.steps : placed.word.start - 0.05 <= time ? RainWord.steps - 1 : isDue ? 1 : 0
            while picture.stepsDone < needed { picture.step(); hasDrawn = true }
            if picture.stepsDone < RainWord.steps, !hasDrawn { picture.step(); hasDrawn = true }
        }
    }

    // MARK: Colors

    /// Palette colors as lights: never dark, and never plain grey.
    private static func tints(_ palette: ScenePalette) -> [NSColor] {
        [palette.primary, palette.secondary, palette.accent].enumerated().map { index, color in
            let rgb = color.usingColorSpace(.sRGB) ?? .systemBlue
            let parts = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
            // The hue of a color that is almost black says nothing.
            let isGrey = rgb.saturationComponent < 0.12 || (parts.max() ?? 0) - (parts.min() ?? 0) < 0.07
            let hue = isGrey ? [0.6, 0.56, 0.1][index] : rgb.hueComponent
            return NSColor(colorSpace: .sRGB, hue: hue, saturation: isGrey ? 0.3 : rgb.saturationComponent.clamped(to: 0.35...0.78), brightness: 1, alpha: 1)
        }
    }

    // MARK: Layout

    private struct Measured { let word: SceneWord; let width: CGFloat }

    private static func layout(_ stage: SceneStage) -> ([Page], [Placed]) {
        let area = stage.safeRect
        guard area.width > 1, area.height > 1 else { return ([], []) }
        let font = SceneText.font(size: 100, weight: .bold, design: stage.design), gap: CGFloat = 0.25
        let shape = area.width / area.height
        let limit = (shape * 4.4).clamped(to: 3.4...8) / max(0.5, stage.textScale), rowsPerPage = shape < 0.9 ? 4 : 2
        var pages: [Page] = [], words: [Placed] = []
        for (number, line) in stage.lines.enumerated() {
            let measured = line.words.filter { !$0.text.isEmpty }.map { Measured(word: $0, width: SceneText.width($0.text, font: font) / 100) }
            guard let last = measured.last else { continue }
            let isRightToLeft = line.words.contains { $0.text.unicodeScalars.contains { (0x590...0x8FF).contains($0.value) } }
            // Fast lines get longer rows, so a page stays long enough to read.
            let pace = (last.word.end - line.start) / Double(measured.count)
            let rows = split(measured, gap: gap, limit: limit * CGFloat((0.26 / max(0.1, pace)).clamped(to: 1...1.7)))
            let lights = Int((64 / max(1, (RainWord.lead + 0.4) / max(0.1, pace))).clamped(to: 6...26))
            let count = Int(ceil(Double(rows.count) / Double(rowsPerPage)))
            let groups = (0..<count).map { Array(rows[($0 * rows.count / count)..<(($0 + 1) * rows.count / count)]) }
            for (turn, group) in groups.enumerated() {
                guard let first = group.first?.first else { continue }
                let nextLine = number + 1 < stage.lines.count ? stage.lines[number + 1].start : .infinity
                let next = turn + 1 < groups.count ? groups[turn + 1].first?.first?.word.start ?? .infinity : nextLine
                let end = min(next, last.word.end + 5), from = words.count
                for (row, y, size) in place(group, gap: gap, area: area, textScale: stage.textScale) {
                    let total = row.map { $0.width + gap }.reduce(-gap, +) * size
                    var x = -total / 2
                    for item in row {
                        let middle = x + item.width * size / 2
                        let melts = min(end - farewell(end - first.word.start), item.word.end + 3)
                        words.append(Placed(word: item.word, center: CGPoint(x: area.midX + (isRightToLeft ? -middle : middle), y: y),
                                            size: size, page: pages.count, melts: max(item.word.end - tail(item.word), melts),
                                            lights: lights, tint: number % 3))
                        x += (item.width + gap) * size
                    }
                }
                pages.append(Page(words: from..<words.count, start: first.word.start, end: end))
            }
        }
        return (pages, words)
    }

    /// Every row is made as wide as the pane allows, like a film title.
    private static func place(_ rows: [[Measured]], gap: CGFloat, area: CGRect, textScale: CGFloat) -> [([Measured], CGFloat, CGFloat)] {
        let leading: CGFloat = 1.06, tallest = area.height * (rows.count == 1 ? 0.5 : 0.4)
        let sizes = rows.map { row in min(area.width * 0.82 / max(0.1, row.map { $0.width + gap }.reduce(-gap, +)), tallest) }
        // A short row next to a long one would shout, so it may only be a little larger.
        let ceiling = (sizes.min() ?? 1) * 1.45
        let even = sizes.map { min($0, ceiling) * min(1, textScale) }
        let fit = min(1, area.height * 0.72 / max(1, even.reduce(0, +) * leading))
        var y = area.midY - even.reduce(0, +) * fit * leading / 2 - area.height * 0.03
        return zip(rows, even).map { row, size in
            let height = size * fit * leading
            defer { y += height }
            return (row, y + height / 2, max(1, size * fit))
        }
    }

    /// Breaks a line into rows of about the same width.
    private static func split(_ words: [Measured], gap: CGFloat, limit: CGFloat) -> [[Measured]] {
        let total = words.map { $0.width + gap }.reduce(0, +)
        let count = max(1, min(words.count, Int(ceil(total / limit)))), goal = total / CGFloat(count)
        var rows: [[Measured]] = [[]], used: CGFloat = 0
        for word in words {
            let middle = used + (word.width + gap) / 2
            if middle > goal * CGFloat(rows.count), rows.last?.isEmpty == false { rows.append([]) }
            rows[rows.count - 1].append(word)
            used += word.width + gap
        }
        return rows
    }
}

/// One word: the lights that become it, the sharp letters, and the water they turn into.
@MainActor
private final class RainWord {
    struct Pose { let time, dim, melt, fade, gone, bass: Double; let calm: Bool }
    private struct Light { let layer: CALayer; let home, away: CGPoint; let turn, size: Double }
    private struct Drop { let bead, trail: CALayer; let from: CGPoint; let speed, delay: Double }

    /// The lights start to gather this long before the word is sung.
    static let lead = 0.75, runTime = 2.8, steps = 4

    let shade = CALayer(), lights = CALayer(), wet = CALayer(), ink = CALayer()
    private(set) var stepsDone = 0

    private let word: SceneWord, font: NSFont, tint: NSColor, scale: CGFloat, em: CGFloat, count: Int
    private let sharp = CALayer(), blurred = CALayer(), glow = CALayer(), dark = CALayer(), stream = CALayer()
    private let sharpMask = CAGradientLayer(), blurMask = CAGradientLayer(), streamMask = CAGradientLayer()
    private var size = CGSize(width: 1, height: 1), isRightToLeft = false
    private var lamps: [Light] = [], drops: [Drop] = [], mold: RainMold?

    init(_ word: SceneWord, size: CGFloat, center: CGPoint, tint: NSColor, lights count: Int, stage: SceneStage) {
        (self.word, self.tint, self.count, scale, em) = (word, tint, count, stage.scale, size)
        font = SceneText.font(size: size, weight: .bold, design: stage.design)
        for layer in [shade, lights, wet, ink] { layer.position = center }
        [dark, glow].forEach(shade.addSublayer)
        [blurred, sharp].forEach(ink.addSublayer)
        wet.addSublayer(stream)
        stream.mask = streamMask
        [shade, wet, ink].forEach { $0.isHidden = true }
    }

    func remove() { [shade, lights, wet, ink].forEach { $0.removeFromSuperlayer() } }

    /// The pictures, one at a time.
    func step() {
        switch stepsDone {
        case 0: addLights()
        case 1: addLetters()
        case 2:
            addSoft(blurred, .white, softness: 0.08, detail: 80)
            addSoft(glow, tint, softness: 0.16, detail: 40)
            addSoft(dark, .black, softness: 0.3, detail: 30)
        default: addWater()
        }
        stepsDone += 1
    }

    private func picture(_ color: NSColor, softness: CGFloat, detail: CGFloat) -> SceneText.Picture? {
        // Blurred pictures have no detail, so few pixels are enough.
        SceneText.picture(word.text, font: font, color: color, softness: em * softness, scale: min(scale, max(0.05, detail / em)))
    }

    private func addSoft(_ layer: CALayer, _ color: NSColor, softness: CGFloat, detail: CGFloat) {
        guard let picture = picture(color, softness: softness, detail: detail) else { return }
        fill(layer, with: picture.soft, padding: picture.padding)
    }

    private func fill(_ layer: CALayer, with image: CGImage, padding: CGFloat) {
        layer.frame = CGRect(origin: .zero, size: size).insetBy(dx: -padding, dy: -padding)
        layer.contents = image
    }

    private func addLetters() {
        guard let picture = SceneText.picture(word.text, font: font, color: .white, softness: 0, scale: scale) else { return }
        fill(sharp, with: picture.sharp, padding: picture.padding)
    }

    /// Simple things that still read when they are only a blur of light.
    private static let shapes = ["heart", "moon", "star", "sparkle", "flame", "drop", "snowflake", "bolt", "leaf"]

    /// Every light sits on the ink of a letter once it is in focus.
    private func addLights() {
        guard let picture = picture(.white, softness: 0, detail: 72) else { return }
        (size, isRightToLeft) = (picture.size, picture.isRightToLeft)
        [shade, lights, wet, ink].forEach { $0.bounds.size = size }
        mold = RainMold(picture)
        guard let mold else { return }
        var random = SceneRandom("\(word.text)\(word.start)")
        // With a cut-out in front of a lens, lights out of focus take its shape.
        let shape = word.symbol.flatMap { name in Self.shapes.contains(where: name.hasPrefix) ? RainArt.shape(name, tint) : nil }
        let discs = [shape ?? RainArt.disc(tint), shape ?? RainArt.disc(tint.blended(withFraction: 0.5, of: .white) ?? tint)]
        let total = min(count, max(5, Int(size.width / em * 9)))
        for index in 0..<total {
            let part = (Double(index) + random.next(0.1...0.9)) / Double(total)
            guard let home = mold.ink(at: part, random.next()) else { continue }
            let layer = CALayer(), away = CGPoint(x: em * CGFloat(random.next(-0.55...0.55)), y: em * CGFloat(random.next(-0.25...0.6)))
            layer.contents = discs[index % 2]
            layer.bounds.size = CGSize(width: em, height: em)
            lights.addSublayer(layer)
            lamps.append(Light(layer: layer, home: home, away: away, turn: isRightToLeft ? 1 - part : part, size: random.next(0.4...0.95)))
        }
    }

    private func addWater() {
        guard let mold else { return }
        var random = SceneRandom("water\(word.text)\(word.start)")
        let color = tint.blended(withFraction: 0.55, of: .white) ?? tint
        if let picture = mold.water(color, fall: em * RainMold.fall, em: em, &random) {
            stream.frame = CGRect(x: -mold.padding, y: -mold.padding, width: size.width + mold.padding * 2, height: size.height + mold.padding * 2 + em * RainMold.fall)
            stream.contents = picture
            streamMask.frame = stream.bounds
            streamMask.colors = [CGColor.clear, CGColor.black, CGColor.black, CGColor.clear]
        }
        let total = max(1, min(count < 14 ? 1 : 5, Int(size.width / em * 1.6)))
        for index in 0..<total {
            // Drops hang from the lowest point of a letter.
            guard let from = mold.edge(at: (Double(index) + random.next(0.15...0.85)) / Double(total)) else { continue }
            let bead = CALayer(), trail = CALayer(), side = em * CGFloat(random.next(0.045...0.1))
            bead.contents = RainArt.bead(tint)
            bead.bounds.size = CGSize(width: side, height: side * 1.25)
            trail.contents = RainArt.trail(tint)
            trail.anchorPoint = CGPoint(x: 0.5, y: 1)
            trail.bounds.size = CGSize(width: side * 0.3, height: 1)
            [trail, bead].forEach(wet.addSublayer)
            drops.append(Drop(bead: bead, trail: trail, from: from, speed: random.next(0.7...1.5), delay: random.next(0...0.4)))
        }
    }

    func pose(_ pose: Pose) {
        let length = (word.end - word.start).clamped(to: 0.14...0.42), runs = max(0, pose.melt), dries = Ease.inOut(runs / pose.fade)
        let focus = Ease.span(pose.time, from: -0.12, lasting: length), landed = Ease.out(focus)
        gather(pose, length: length)
        wipe(focus)
        let zoom = CGFloat(pose.calm ? 1 : 1.05 - 0.05 * landed)
        ink.isHidden = focus <= 0 || dries >= 1
        ink.transform = CATransform3DMakeScale(zoom, zoom, 1)
        // It goes out of focus the way it came, and sinks while it does.
        let sinks = Ease.inOut(runs / pose.fade)
        sharp.opacity = Float((1 - pose.dim) * (1 - Ease.inOut(runs / (pose.fade * 0.4))))
        if runs > 0 {
            blurred.isHidden = false
            blurred.mask = nil
            blurred.opacity = Float((1 - pose.dim) * Ease.inOut(runs / 0.12) * (1 - sinks))
            let sag = pose.calm ? 0 : CGFloat(sinks) * 0.5
            blurred.transform = CATransform3DTranslate(CATransform3DMakeScale(1, 1 + sag, 1), 0, size.height * sag * 0.3, 0)
        } else {
            blurred.transform = CATransform3DIdentity
        }
        shade.isHidden = focus <= 0 || runs >= 1.2
        dark.opacity = Float(0.8 * landed * (1 - dries))
        glow.opacity = Float(landed * (0.75 - pose.dim + 0.15 * pose.bass) * (1 - Ease.inOut(runs / 0.9)))
        wet.isHidden = runs <= 0 || runs >= Self.runTime
        if !wet.isHidden { run(runs, stays: 1 - pose.gone, calm: pose.calm) }
    }

    /// The focus pull: large pale discs shrink and brighten until each is a point on a letter.
    private func gather(_ pose: Pose, length: Double) {
        lights.isHidden = pose.time < -Self.lead || pose.time > length + 0.2
        guard !lights.isHidden else { return }
        for lamp in lamps {
            let late = lamp.turn * length * 0.7, time = pose.time - late
            let near = Ease.inOut(Ease.span(time, from: -Self.lead, lasting: Self.lead)), spread = pose.calm ? 0 : pow(1 - near, 1.4)
            let shows = Ease.inOut((time + Self.lead) / 0.35) * (1 - Ease.inOut((time - 0.02) / 0.2))
            let side = CGFloat(0.09 + lamp.size * pow(1 - near, 1.3))
            lamp.layer.position = CGPoint(x: lamp.home.x + lamp.away.x * CGFloat(spread), y: lamp.home.y + lamp.away.y * CGFloat(spread))
            lamp.layer.transform = CATransform3DMakeScale(side, side, 1)
            lamp.layer.opacity = Float(shows * (0.24 + 0.76 * near * near))
        }
    }

    /// Letters come into focus from the first to the last, like a hand that wipes the pane.
    private func wipe(_ amount: Double) {
        let isDone = amount >= 1
        blurred.isHidden = isDone
        sharp.mask = isDone ? nil : sharpMask
        blurred.mask = isDone ? nil : blurMask
        guard amount > 0, !isDone else { return }
        // Both edges run past the end, so the last letter is sharp when the hand is there.
        let edge = 0.32, front = amount * (1 + edge * 2)
        for (mask, part, start) in [(sharpMask, sharp, front - edge * 2), (blurMask, blurred, front - edge)] {
            mask.frame = part.bounds
            mask.startPoint = CGPoint(x: isRightToLeft ? 1 : 0, y: 0.5)
            mask.endPoint = CGPoint(x: isRightToLeft ? 0 : 1, y: 0.5)
            mask.colors = [CGColor.black, CGColor.clear]
            mask.locations = [NSNumber(value: start), NSNumber(value: start + edge)]
        }
        blurred.opacity = Float(1 - Ease.inOut((amount - 0.7) / 0.3))
    }

    private func run(_ time: Double, stays: Double, calm: Bool) {
        let whole = Double(max(1, stream.bounds.height)), letters = Double(size.height + em * 0.2) / whole
        // The letters empty from the top while the water below them grows.
        let top = calm ? -0.3 : Ease.inOut(time / 1.1) * 1.1 - 0.3, front = calm ? letters : letters * 0.75 + Ease.out(time / 1.6) * (1.2 - letters * 0.75)
        streamMask.locations = [top, top + 0.3, max(top + 0.3, front - 0.2), max(top + 0.3, front)].map { NSNumber(value: $0) }
        stream.opacity = Float(Ease.inOut(time / 0.2) * (1 - Ease.inOut((time - 0.35) / 1.2)) * (0.2 + 0.55 * stays))
        for drop in drops {
            let t = max(0, time - drop.delay), push = Double(em) * (calm ? 0.2 : 1) * drop.speed
            let down = CGFloat(push * (0.12 * t + 0.75 * t * t)), shows = Float(Ease.inOut(t / 0.2) * (1 - Ease.inOut((time - 1.5) / 1.3)))
            drop.bead.position = CGPoint(x: drop.from.x, y: drop.from.y + down)
            drop.bead.opacity = shows
            drop.trail.position = drop.bead.position
            drop.trail.transform = CATransform3DMakeScale(1, max(0.01, min(down, em * 1.6)), 1)
            drop.trail.opacity = shows * 0.6
        }
    }
}

/// Where a word has ink, so light and water can follow its letters in any script.
private struct RainMold {
    /// Water runs this far below a word, in letter heights.
    static let fall: CGFloat = 1.3
    let padding: CGFloat
    private let wide: Int, high: Int, scale: CGFloat, alpha: [UInt8]

    init?(_ picture: SceneText.Picture) {
        let image = picture.sharp
        guard let data = image.dataProvider?.data as Data?, image.width > 1, image.height > 1, data.count >= image.bytesPerRow * image.height else { return nil }
        (wide, high, padding) = (image.width, image.height, picture.padding)
        scale = CGFloat(image.width) / (picture.size.width + picture.padding * 2)
        let row = image.bytesPerRow, across = image.width
        var found = [UInt8](repeating: 0, count: across * image.height)
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            for y in 0..<image.height { for x in 0..<across { found[y * across + x] = bytes[y * row + x * 4 + 3] } }
        }
        alpha = found
    }

    private func column(_ part: Double) -> Int {
        let edge = Double(padding * scale)
        return Int(edge + part * (Double(wide) - edge * 2)).clamped(to: 0...(wide - 1))
    }

    private func point(_ x: Int, _ y: Int) -> CGPoint { CGPoint(x: CGFloat(x) / scale - padding, y: CGFloat(y) / scale - padding) }

    /// A point on a letter. `part` goes from the left of the word to its right. Looks around when there is a gap.
    func ink(at part: Double, _ depth: Double) -> CGPoint? {
        let middle = column(part)
        for away in 0..<(wide / 3 + 1) {
            for x in [middle - away, middle + away] where x >= 0 && x < wide {
                let filled = (0..<high).filter { alpha[$0 * wide + x] > 140 }
                if !filled.isEmpty { return point(x, filled[Int(depth * Double(filled.count - 1))]) }
            }
        }
        return nil
    }

    /// The lowest point of the letter at this place.
    func edge(at part: Double) -> CGPoint? { ink(at: part, 1) }

    /// Thin streams that start on the letters. Between them there is nothing, so the word is soon not a word any more.
    func water(_ color: NSColor, fall: CGFloat, em: CGFloat, _ random: inout SceneRandom) -> CGImage? {
        let tall = high + Int(fall * scale), unit = Double(em * scale)
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        var weight = [Double](repeating: 0, count: wide), x = random.next(0...0.06) * unit
        while x < Double(wide) {
            let force = 0.12 + 0.88 * pow(random.next(), 2), thin = unit * random.next(0.008...0.034)
            for near in max(0, Int(x - thin * 3))..<max(1, min(wide, Int(x + thin * 3) + 1)) where near < wide {
                weight[near] = max(weight[near], force * exp(-pow((Double(near) - x) / thin, 2)))
            }
            x += random.next(0.04...0.2) * unit
        }
        var bytes = [UInt8](repeating: 0, count: wide * tall * 4)
        let ink = [rgb.blueComponent, rgb.greenComponent, rgb.redComponent, 1].map(Double.init)
        for x in 0..<wide where weight[x] > 0.02 {
            let keeps = exp(-1 / max(1, weight[x] * unit * 0.55)), shine = min(1, weight[x] * 1.6)
            var flow = 0.0
            for y in 0..<tall {
                flow = max(y < high ? Double(alpha[y * wide + x]) * Ease.inOut((Double(y) / Double(high) - 0.3) / 0.45) : 0, flow * keeps)
                guard flow > 1 else { continue }
                for part in 0..<4 { bytes[(y * wide + x) * 4 + part] = UInt8(flow * shine * ink[part]) }
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: wide, height: tall, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: wide * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// The street outside, the rain and the wet glass.
@MainActor
private final class RainWindow {
    private struct Car { let lights: [CALayer]; let isComing: Bool; let lane, period, phase: Double }
    private struct Sheet { let layers: [CALayer]; let speed: Double }
    private struct Streak { let layer: CALayer; let speed: Double }
    private struct Runner { let bead, trail: CALayer; let period, phase: Double }

    let root = CALayer()
    private let base = CAGradientLayer(), far = CALayer(), near = CALayer(), traffic = CALayer(), rain = CALayer(), glass = CALayer()
    private var cars: [Car] = [], sheets: [Sheet] = [], streaks: [Streak] = [], runners: [Runner] = []
    private var size = CGSize.zero, unit: CGFloat = 1

    init() { [base, far, traffic, near, rain, glass].forEach(root.addSublayer) }

    func prepare(_ stage: SceneStage, tints: [NSColor]) {
        size = stage.size
        unit = max(1, min(size.width, size.height))
        [traffic, rain, glass].forEach { $0.sublayers = nil }
        (cars, sheets, streaks, runners) = ([], [], [], [])
        guard size.width > 1, size.height > 1, tints.count == 3 else { return }
        let frame = CGRect(origin: .zero, size: size)
        [base, traffic, glass].forEach { $0.frame = frame }
        // Larger than the pane, so its edge never shows when it drifts.
        for layer in [far, near] {
            layer.bounds.size = CGSize(width: size.width * 1.1, height: size.height * 1.1)
            layer.position = CGPoint(x: frame.midX, y: frame.midY)
        }
        base.colors = [0.86, 0.78, 0.92].map { NSColor.black.withAlphaComponent($0).cgColor }
        far.contents = RainArt.street(tints, far.bounds.size)
        near.contents = RainArt.lamps(tints, near.bounds.size)
        addCars(tints)
        addRain()
        glass.contents = RainArt.glass(tints, size, scale: stage.scale)
        addRunners(tints)
    }

    private func addCars(_ tints: [NSColor]) {
        var random = SceneRandom("cars")
        let white = RainArt.disc(tints[2].blended(withFraction: 0.72, of: .white) ?? .white), tail = RainArt.disc(tints[1])
        let shine = [RainArt.glow(tints[2].blended(withFraction: 0.5, of: .white) ?? .white), RainArt.glow(tints[1])]
        for index in 0..<6 {
            let isComing = index % 2 == 0
            let lights = (0..<2).map { _ -> CALayer in
                let light = CALayer(), mirror = CALayer()
                light.bounds.size = CGSize(width: unit, height: unit)
                light.contents = isComing ? white : tail
                // The same light on the wet street.
                mirror.contents = shine[isComing ? 0 : 1]
                mirror.frame = CGRect(x: -unit * 0.15, y: unit * 0.1, width: unit * 1.3, height: unit * 6)
                mirror.opacity = 0.55
                light.addSublayer(mirror)
                traffic.addSublayer(light)
                return light
            }
            cars.append(Car(lights: lights, isComing: isComing, lane: isComing ? -random.next(0.1...0.2) : random.next(0.12...0.3),
                            period: random.next(9...15), phase: Double(index) / 6 + random.next(0...0.1)))
        }
    }

    private func addRain() {
        let long = hypot(size.width, size.height) * 1.1
        rain.bounds.size = CGSize(width: long, height: long)
        rain.position = CGPoint(x: size.width / 2, y: size.height / 2)
        // The wind leans the rain a little.
        rain.transform = CATransform3DMakeRotation(0.09, 0, 0, 1)
        for (index, speed) in [0.62, 0.86].enumerated() {
            let picture = RainArt.rain(CGSize(width: long, height: long), unit: unit, seed: "rain\(index)", near: index == 1)
            let layers = (0..<2).map { _ -> CALayer in
                let layer = CALayer()
                layer.contents = picture
                layer.anchorPoint = .zero
                layer.bounds.size = rain.bounds.size
                layer.opacity = index == 0 ? 0.6 : 0.9
                rain.addSublayer(layer)
                return layer
            }
            sheets.append(Sheet(layers: layers, speed: speed))
        }
        var random = SceneRandom("near")
        let picture = RainArt.trail(.white)
        for _ in 0..<8 {
            let layer = CALayer()
            layer.contents = picture
            layer.bounds.size = CGSize(width: unit * CGFloat(random.next(0.0016...0.0032)), height: unit * CGFloat(random.next(0.16...0.34)))
            layer.opacity = Float(random.next(0.1...0.24))
            rain.addSublayer(layer)
            streaks.append(Streak(layer: layer, speed: random.next(1.5...2.2)))
        }
    }

    private func addRunners(_ tints: [NSColor]) {
        var random = SceneRandom("runners")
        for index in 0..<7 {
            let bead = CALayer(), trail = CALayer(), side = unit * CGFloat(random.next(0.014...0.026))
            bead.contents = RainArt.bead(tints[index % 3])
            bead.bounds.size = CGSize(width: side, height: side * 1.3)
            trail.contents = RainArt.wake(tints[index % 3])
            trail.anchorPoint = CGPoint(x: 0.5, y: 1)
            trail.bounds.size = CGSize(width: side * 1.2, height: unit * 0.42)
            [trail, bead].forEach(glass.addSublayer)
            runners.append(Runner(bead: bead, trail: trail, period: random.next(8...17), phase: random.next(0...40)))
        }
    }

    func draw(_ moment: SceneMoment, calm: Bool) {
        let time = moment.time, sway = calm ? 0 : 1.0, middle = CGPoint(x: size.width / 2, y: size.height / 2)
        // Near lights pass faster than far ones, as if the camera drifts along the window.
        let drift = CGFloat(sin(time * 0.11) * sway) * size.width
        far.position = CGPoint(x: middle.x + drift * 0.01, y: middle.y)
        near.position = CGPoint(x: middle.x + drift * 0.034, y: middle.y)
        traffic.position = far.position
        far.opacity = Float(0.86 + 0.14 * moment.bass * sway)
        near.opacity = Float(0.8 + 0.08 * sin(time * 0.7) + 0.12 * moment.bass * sway)
        drawCars(time, calm: calm)
        drawRain(time * (calm ? 0.5 : 1))
        drawRunners(time * (calm ? 0.5 : 1))
    }

    private func drawCars(_ time: Double, calm: Bool) {
        let end = RainArt.horizon(size)
        for car in cars {
            let part = Self.wrap(time * (calm ? 0.4 : 1) / car.period + car.phase)
            // Even speed on the street means faster and faster in the picture.
            let deep = car.isComing ? 1 - part : part, close = 1 / (0.55 + deep * 9)
            let shows = Ease.inOut(part / 0.14) * (1 - Ease.inOut((part - 0.88) / 0.12))
            for (index, light) in car.lights.enumerated() {
                let side = car.lane + (index == 0 ? -0.035 : 0.035)
                light.position = CGPoint(x: end.x + CGFloat(side * close) * size.width, y: end.y + CGFloat(0.13 * close) * size.height)
                let zoom = CGFloat(0.012 + 0.055 * close)
                light.transform = CATransform3DMakeScale(zoom, zoom, 1)
                light.opacity = Float(shows * (0.9 - 0.35 * min(1, close)))
            }
        }
    }

    private func drawRain(_ time: Double) {
        let long = Double(rain.bounds.height)
        for sheet in sheets {
            let y = Self.wrap(time * sheet.speed) * long
            for (index, layer) in sheet.layers.enumerated() { layer.position = CGPoint(x: 0, y: y - Double(index) * long) }
        }
        for (index, streak) in streaks.enumerated() {
            let along = time * streak.speed + Double(index) * 0.37, turn = floor(along)
            streak.layer.position = CGPoint(x: Self.chance(turn, index) * long, y: (Self.wrap(along) * 1.4 - 0.2) * long)
        }
    }

    private func drawRunners(_ time: Double) {
        for (index, runner) in runners.enumerated() {
            let along = (time + runner.phase) / runner.period, turn = floor(along), part = Self.wrap(along)
            // It sticks, then slips.
            let down = part + 0.028 * sin(part * 2 * .pi * 5)
            let x = Self.chance(turn, index + 50) * Double(size.width) + sin(down * 11 + Double(index)) * Double(unit) * 0.004
            let point = CGPoint(x: x, y: (down * 1.5 - 0.04) * Double(size.height))
            runner.bead.position = point
            runner.trail.position = point
        }
    }

    private static func wrap(_ value: Double) -> Double { value - floor(value) }
    /// The same number between 0 and 1 for the same turn and place.
    private static func chance(_ turn: Double, _ index: Int) -> Double { wrap(sin(turn * 12.9898 + Double(index) * 78.233) * 43_758.5453) }
}

/// Pictures drawn once: lights, drops and rain.
@MainActor
private enum RainArt {
    private static let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 96
        return cache
    }()

    private static func kept(_ name: String, _ color: NSColor, _ make: () -> CGImage?) -> CGImage? {
        let key = "\(name)|\(color.redComponent)|\(color.greenComponent)|\(color.blueComponent)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = make() else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    private static func gradient(_ stops: [(NSColor, CGFloat)]) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.0.cgColor) as CFArray, locations: stops.map(\.1))
    }

    /// Large pictures are drawn with fewer pixels, so a 5K screen does not cost hundreds of megabytes.
    private static func scale(_ size: CGSize, wanted: CGFloat, pixels: CGFloat) -> CGFloat {
        min(wanted, sqrt(pixels / max(1, size.width * size.height)))
    }

    /// Where the street ends, from the top left.
    static func horizon(_ size: CGSize) -> CGPoint { CGPoint(x: size.width * 0.6, y: size.height * 0.76) }

    // MARK: Lights

    /// A light out of focus: an even disc, a little brighter at its rim.
    static func disc(_ color: NSColor) -> CGImage? {
        kept("disc", color.usingColorSpace(.sRGB) ?? .white) {
            SceneText.draw(CGSize(width: 192, height: 192), scale: 1) { context in
                let middle = CGPoint(x: 96, y: 96), rim = color.blended(withFraction: 0.3, of: .white) ?? color
                guard let fill = gradient([(color.withAlphaComponent(0.5), 0), (color.withAlphaComponent(0.56), 0.7), (rim.withAlphaComponent(0.74), 0.88),
                                           (color.withAlphaComponent(0.3), 0.95), (color.withAlphaComponent(0), 1)]) else { return }
                context.drawRadialGradient(fill, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 96, options: [])
            }
        }
    }

    /// A light with no edge at all.
    static func glow(_ color: NSColor) -> CGImage? {
        kept("glow", color.usingColorSpace(.sRGB) ?? .white) {
            SceneText.draw(CGSize(width: 64, height: 64), scale: 1) { context in
                let middle = CGPoint(x: 32, y: 32)
                guard let fill = gradient([(color.withAlphaComponent(0.7), 0), (color.withAlphaComponent(0.24), 0.4), (color.withAlphaComponent(0), 1)]) else { return }
                context.drawRadialGradient(fill, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 32, options: [])
            }
        }
    }

    static func shape(_ name: String, _ color: NSColor) -> CGImage? {
        kept("shape-\(name)", color.usingColorSpace(.sRGB) ?? .white) {
            guard let symbol = SceneText.symbol(name, size: 90, color: color.withAlphaComponent(0.85), scale: 1) else { return nil }
            let side = CGFloat(max(symbol.width, symbol.height)) + 12
            return SceneText.draw(CGSize(width: side, height: side), scale: 1) { context in
                context.draw(symbol, in: CGRect(x: (side - CGFloat(symbol.width)) / 2, y: (side - CGFloat(symbol.height)) / 2, width: CGFloat(symbol.width), height: CGFloat(symbol.height)))
            }
        }
    }

    /// Lights add up where they cross, as they do in a lens. That keeps the colors clean.
    private static func stamp(_ image: CGImage?, in context: CGContext, _ x: CGFloat, _ y: CGFloat, wide: CGFloat, tall: CGFloat? = nil, _ strength: Double) {
        guard let image else { return }
        let tall = tall ?? wide
        context.setAlpha(CGFloat(strength))
        context.draw(image, in: CGRect(x: x - wide / 2, y: y - tall / 2, width: wide, height: tall))
    }

    /// The far end of the street: windows and shops, their glow in the fog, and the wet road.
    static func street(_ colors: [NSColor], _ size: CGSize) -> CGImage? {
        SceneText.draw(size, scale: scale(size, wanted: 1, pixels: 1_200_000)) { context in
            var random = SceneRandom("wet street")
            let end = horizon(size), y = size.height - end.y, unit = min(size.width, size.height)
            let all = colors + [colors[2].blended(withFraction: 0.6, of: .white) ?? .white], discs = all.map(disc), glows = all.map(glow)
            context.setBlendMode(.plusLighter)
            stamp(glows[0], in: context, end.x - size.width * 0.3, y, wide: size.width * 1.1, tall: size.height * 0.75, 0.3)
            stamp(glows[1], in: context, end.x + size.width * 0.1, y, wide: size.width * 0.8, tall: size.height * 0.5, 0.4)
            stamp(glows[2], in: context, end.x, y, wide: unit * 0.6, tall: unit * 0.3, 0.45)
            for index in 0..<64 {
                let away = pow(random.next(), 1.5), side = index % 2 == 0 ? -1.0 : 1, color = Int(random.next(0...3.99))
                let x = end.x + size.width * CGFloat(side * away * (side < 0 ? 0.66 : 0.46)), lift = random.next(0...1)
                let wide = unit * CGFloat(0.008 + 0.034 * away * random.next(0.5...1) + 0.006 * random.next())
                let strength = random.next(0.35...0.95)
                stamp(discs[color], in: context, x, y + unit * CGFloat(0.004 + lift * lift * (0.03 + 0.16 * away)), wide: wide, strength)
                if index % 3 == 0 { stamp(glows[color], in: context, x, y - unit * 0.12, wide: wide * 1.7, tall: unit * CGFloat(random.next(0.2...0.44)), strength * 0.55) }
            }
        }
    }

    /// Two rows of street lamps that come closer, larger and paler.
    static func lamps(_ colors: [NSColor], _ size: CGSize) -> CGImage? {
        SceneText.draw(size, scale: scale(size, wanted: 1, pixels: 900_000)) { context in
            let end = horizon(size), y = size.height - end.y, unit = min(size.width, size.height)
            let warm = disc(colors[2]), cool = [disc(colors[0]), disc(colors[1])], shine = [glow(colors[0]), glow(colors[1]), glow(colors[2])]
            context.setBlendMode(.plusLighter)
            var random = SceneRandom("lamps")
            for side in [-1.0, 1] {
                for step in 0..<6 {
                    let close = 1 / (0.85 + (Double(5 - step) + random.next(-0.3...0.3)) * 0.62), x = end.x + size.width * CGFloat(side * 0.36 * close)
                    let up = y + size.height * CGFloat(0.13 * close), wide = unit * CGFloat(0.02 + 0.1 * close), picture = step % 2 == 0 ? warm : cool[side < 0 ? 0 : 1]
                    stamp(picture, in: context, x, up, wide: wide, 0.9 - 0.5 * close)
                    let color = step % 2 == 0 ? 2 : side < 0 ? 0 : 1
                    stamp(shine[color], in: context, x, y - size.height * CGFloat(0.1 * close + 0.02), wide: wide * 1.2, tall: size.height * CGFloat(0.12 + 0.24 * close), 0.4)
                }
            }
        }
    }

    // MARK: Water

    /// A drop is clear: dark where it bends the night, with the street as a thin bright edge below.
    static func bead(_ color: NSColor) -> CGImage? {
        kept("bead", color.usingColorSpace(.sRGB) ?? .white) {
            let side: CGFloat = 96, light = color.blended(withFraction: 0.72, of: .white) ?? color
            return SceneText.draw(CGSize(width: side, height: side), scale: 1) { context in
                context.addEllipse(in: CGRect(x: 3, y: 3, width: side - 6, height: side - 6))
                context.clip()
                context.setFillColor(NSColor.black.withAlphaComponent(0.5).cgColor)
                context.fill(CGRect(x: 0, y: 0, width: side, height: side))
                // Light everywhere except in a circle that sits a little high, so a crescent stays.
                if let edge = gradient([(light.withAlphaComponent(0), 0), (light.withAlphaComponent(0.05), 0.62), (light.withAlphaComponent(0.4), 0.82), (light.withAlphaComponent(0.95), 1)]) {
                    let middle = CGPoint(x: side * 0.46, y: side * 0.66)
                    context.drawRadialGradient(edge, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: side * 0.64, options: [])
                }
                context.setFillColor(NSColor.white.withAlphaComponent(0.85).cgColor)
                context.fillEllipse(in: CGRect(x: side * 0.3, y: side * 0.68, width: side * 0.13, height: side * 0.1))
            }
        }
    }

    /// The still drops on the pane.
    static func glass(_ colors: [NSColor], _ size: CGSize, scale wanted: CGFloat) -> CGImage? {
        SceneText.draw(size, scale: scale(size, wanted: wanted, pixels: 4_000_000)) { context in
            var random = SceneRandom("glass")
            let unit = min(size.width, size.height), beads = colors.map(bead)
            context.interpolationQuality = .medium
            for _ in 0..<Int(min(300, 30 + unit * 0.26)) {
                let side = unit * CGFloat(0.003 + 0.022 * pow(random.next(), 5))
                stamp(beads[Int(random.next(0...2.99))], in: context, CGFloat(random.next()) * size.width, CGFloat(random.next()) * size.height,
                      wide: side, tall: side * CGFloat(random.next(0.9...1.3)), random.next(0.25...0.75))
            }
        }
    }

    /// Fades out toward the top.
    static func trail(_ color: NSColor) -> CGImage? {
        kept("trail", color.usingColorSpace(.sRGB) ?? .white) {
            SceneText.draw(CGSize(width: 8, height: 128), scale: 1) { context in
                let light = color.blended(withFraction: 0.5, of: .white) ?? color
                for x in 0..<8 {
                    let side = 1 - pow(abs(CGFloat(x) - 3.5) / 4, 2)
                    guard let fill = gradient([(light.withAlphaComponent(0.9 * side), 0), (light.withAlphaComponent(0), 1)]) else { return }
                    context.saveGState()
                    context.clip(to: CGRect(x: x, y: 0, width: 1, height: 128))
                    context.drawLinearGradient(fill, start: .zero, end: CGPoint(x: 0, y: 128), options: [])
                    context.restoreGState()
                }
            }
        }
    }

    /// The path of a drop: a thin shine, and small drops that stayed behind.
    static func wake(_ color: NSColor) -> CGImage? {
        SceneText.draw(CGSize(width: 32, height: 512), scale: 1) { context in
            var random = SceneRandom("wake\(color.hueComponent)"), drop = bead(color)
            stamp(trail(color), in: context, 16, 256, wide: 11, tall: 512, 0.3)
            for _ in 0..<16 {
                let y = 30 + 450 * pow(random.next(), 1.3), side = CGFloat(random.next(4...11)) * CGFloat(1 - y / 700)
                stamp(drop, in: context, 16 + CGFloat(random.next(-7...7)), CGFloat(y), wide: side, tall: side * 1.2, 0.9 - y / 620)
            }
        }
    }

    static func rain(_ size: CGSize, unit: CGFloat, seed: String, near: Bool) -> CGImage? {
        SceneText.draw(size, scale: scale(size, wanted: 1, pixels: 2_200_000)) { context in
            var random = SceneRandom(seed)
            context.setLineCap(.round)
            for _ in 0..<(near ? 90 : 220) {
                let long = unit * CGFloat(random.next(0.03...0.07) * (near ? 1.6 : 1)), x = CGFloat(random.next()) * size.width, y = CGFloat(random.next()) * (size.height - long)
                context.setStrokeColor(NSColor.white.withAlphaComponent(CGFloat(random.next(0.06...0.26))).cgColor)
                context.setLineWidth(max(0.5, unit * (near ? 0.0015 : 0.0009)))
                context.strokeLineSegments(between: [CGPoint(x: x, y: y), CGPoint(x: x, y: y + long)])
            }
        }
    }
}
