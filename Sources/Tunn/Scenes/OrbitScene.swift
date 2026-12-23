import AppKit

/// A black record hangs in the dark like a planet and the lyrics are its ring. The whole song is one long tape around
/// the record: the sung word is at the front, and words arrive from and leave to the far side, where the record hides them.
@MainActor
final class OrbitScene: LyricScene {
    let root = CALayer()
    private let record = OrbitRecord(), shade = CALayer(), spark = CALayer()
    private var dots: [CALayer] = []
    private var tape = OrbitTape()
    private var built: [Int: OrbitWord] = [:]
    private var arcs: [Int: Double] = [:]
    private var tints: [NSColor] = []
    private var stage: SceneStage?
    private var shape = OrbitShape(CGRect(x: 0, y: 0, width: 1, height: 1), textScale: 1)

    private static let dotCount = 60
    /// Further round than this a word is behind the record, so it can come and go unseen. It is fully dark a little before.
    private static let horizon = 3.05, darkness = 2.85

    init() {
        root.addSublayer(record.halo)
        root.addSublayer(record.layer)
        root.addSublayer(shade)
        shade.zPosition = 1
        dots = (0..<Self.dotCount).map { _ in
            let dot = CALayer()
            dot.anchorPoint = .zero
            dot.edgeAntialiasingMask = []
            root.addSublayer(dot)
            return dot
        }
        root.addSublayer(spark)
    }

    func prepare(_ stage: SceneStage) {
        self.stage = stage
        built.values.forEach { $0.remove() }
        (built, arcs) = ([:], [:])
        guard stage.safeRect.width > 4, stage.safeRect.height > 4 else { return root.isHidden = true }
        root.isHidden = false
        shape = OrbitShape(stage.safeRect, textScale: stage.textScale)
        tints = [stage.palette.primary, stage.palette.secondary, stage.palette.accent].map(OrbitPaint.lifted)
        tape = OrbitTape(stage)
        record.prepare(stage, shape: shape, tints: tints)

        shade.contents = OrbitPaint.shade(side: 160)
        shade.bounds = CGRect(x: 0, y: 0, width: shape.radius * 2.5, height: shape.fontSize * 2)
        let line = OrbitPaint.line(mixed(tints[2], 0.35))
        for dot in dots {
            dot.contents = line
            dot.bounds = CGRect(x: 0, y: 0, width: 8, height: max(3, shape.fontSize * 0.05))
        }
        spark.contents = OrbitPaint.spark(tints[2], side: 220)
        spark.bounds = CGRect(x: 0, y: 0, width: shape.fontSize * 0.8, height: shape.fontSize * 0.8)
    }

    func draw(_ moment: SceneMoment) {
        guard let stage, !root.isHidden else { return }
        let view = OrbitView(shape, time: stage.reducesMotion ? 0 : moment.time)
        record.draw(moment, view: view, isCalm: stage.reducesMotion)
        shade.position = view.project(angle: 0, height: 0, radius: shape.radius).point
        drawOuterRing(moment, stage: stage, view: view)
        drawWords(moment, stage: stage, view: view)
    }

    // MARK: Words

    private func drawWords(_ moment: SceneMoment, stage: SceneStage, view: OrbitView) {
        guard tape.count > 0 else { return }
        let turn = tape.turn(at: moment.time), middle = Int(floor(turn))
        // Neighbours keep an even gap whatever their size is now, so the tape is laid out from the front to both sides.
        func reach(_ index: Int) -> Double { arc(index, stage: stage) * size(index, at: moment.time, turn: turn) / 2 }
        func step(_ index: Int) -> Double { reach(index) + tape.gap(before: index + 1) + shape.gap + reach(index + 1) }
        let offset = (turn - Double(middle)) * step(middle)
        var places: [(Int, Double)] = []
        var x = -offset, index = middle
        while x - reach(index) > -Self.horizon, places.count < 60 {
            places.append((index, x))
            index -= 1
            x -= step(index)
        }
        x = step(middle) - offset
        index = middle + 1
        while x - reach(index) < Self.horizon, places.count < 90 {
            places.append((index, x))
            x += step(index)
            index += 1
        }
        let shown = Set(places.map(\.0))
        built = built.filter { key, word in
            if !shown.contains(key) { word.remove() }
            return shown.contains(key)
        }
        var hasBuilt = false
        for (index, x) in places {
            // One new word a frame is enough while it cannot be seen, so a fast line never costs a frame.
            if built[index] == nil, abs(x) > Self.darkness {
                if hasBuilt { continue }
                hasBuilt = true
            }
            guard abs(x) < Self.horizon, let word = word(index, stage: stage) else { continue }
            place(word, index: index, x: x, turn: turn, moment: moment, view: view)
        }
    }

    private func place(_ word: OrbitWord, index: Int, x: Double, turn: Double, moment: SceneMoment, view: OrbitView) {
        let sung = tape.focus(index, at: moment.time, turn: turn)
        let isPast = x < 0
        let fade = 1 - Ease.inOut((abs(x) - 2.3) / (Self.darkness - 2.3))
        let depth = 0.45 + 0.55 * (cos(x) + 1) / 2
        let rest = (isPast ? 0.4 : 0.5) * depth
        let blur = (isPast ? Ease.inOut((-x - 0.2) / 1.1) : 0.8 * Ease.inOut((x - 0.75) / 1.1)) * (1 - sung)
        word.draw(OrbitWord.Look(
            angle: x * tape.direction, scale: size(index, at: moment.time, turn: turn), rest: rest * fade, lit: fade,
            sung: sung, blur: blur, glow: sung * (0.5 + 0.3 * moment.beat)
        ), view: view)
    }

    private func size(_ index: Int, at time: Double, turn: Double) -> Double { OrbitShape.restSize + (1 - OrbitShape.restSize) * tape.focus(index, at: time, turn: turn) }

    /// How much of the ring a word takes at full size, in radians. Measured once.
    private func arc(_ index: Int, stage: SceneStage) -> Double {
        guard let word = tape.word(index) else { return 0 }
        if let known = arcs[tape.key(index)] { return known }
        let font = SceneText.font(size: shape.fontSize, weight: .heavy, design: stage.design)
        let plain = SceneText.width(word.text, font: font) / shape.pointsPerRadian
        let arc = min(plain, shape.widestWord) + (word.symbol == nil ? 0 : OrbitWord.symbolRoom * shape.fontSize / shape.pointsPerRadian)
        arcs[tape.key(index)] = arc
        return arc
    }

    private func word(_ index: Int, stage: SceneStage) -> OrbitWord? {
        if let done = built[index] { return done }
        guard let word = tape.word(index), !tints.isEmpty else { return nil }
        let made = OrbitWord(word, tint: tints[tape.line(index) % tints.count], shape: shape, stage: stage)
        made.layers.forEach(root.addSublayer)
        built[index] = made
        return made
    }

    // MARK: Progress

    /// One lap for each line. It starts and ends behind the record, so the jump back is never seen.
    private func drawOuterRing(_ moment: SceneMoment, stage: SceneStage, view: OrbitView) {
        let line = stage.lineIndex(at: moment.time).map { stage.lines[$0] }
        let length = max(0.3, (line?.end ?? 0) - (line?.start ?? 0))
        let lap = line.map { Ease.span(moment.time, from: $0.start, lasting: length) } ?? 0
        let isOn = line != nil && lap < 1
        // What the last line lit goes out while the new one starts.
        let ember = line.map { 1 - Ease.inOut((moment.time - (lap < 1 ? $0.start : $0.end)) / 0.7) } ?? 0
        let drop = -shape.fontSize * OrbitShape.ringDrop / shape.nearness, count = Double(dots.count)
        for (index, dot) in dots.enumerated() {
            let from = Self.along(Double(index) / count), until = Self.along(Double(index + 1) / count), behind = lap - from
            let start = (from * 2 - 1) * .pi * tape.direction, end = (until * 2 - 1) * .pi * tape.direction
            let left = min(start, end), right = max(start, end)
            dot.transform = view.strip(from: left, to: right, radius: shape.outerRadius, middle: drop, size: dot.bounds.size, scale: 1 / shape.nearness)
            dot.position = shape.middle
            let isFront = cos((left + right) / 2) > 0
            dot.zPosition = isFront ? 2 : -2
            let isPassed = isOn && behind > 0
            let level = isPassed ? (0.42 + 0.58 * exp(-behind * 7)) * min(1, behind / (until - from)) : max(0, ember) * (line?.start == stage.lines.first?.start && isOn ? 0 : 0.42)
            dot.opacity = Float(max(0.13, level) * (isFront ? 1 : 0.55))
        }
        let head = view.project(angle: (lap * 2 - 1) * .pi * tape.direction, height: drop, radius: shape.outerRadius)
        let flare = head.scale / shape.nearness * (1 + (stage.reducesMotion ? 0 : 0.25 * moment.beat))
        spark.isHidden = !isOn
        spark.position = head.point
        spark.zPosition = head.isFront ? 2.5 : -1.5
        spark.transform = CATransform3DMakeScale(flare, flare, 1)
    }

    /// Shorter pieces at the front, where the eye would see corners.
    private static func along(_ share: Double) -> Double { share + 0.35 * sin(2 * .pi * share) / (2 * .pi) }

    private func mixed(_ color: NSColor, _ white: CGFloat) -> NSColor { color.blended(withFraction: white, of: .white) ?? color }
}

// MARK: - Shape and camera

/// Sizes that follow from the room there is.
struct OrbitShape {
    let middle: CGPoint
    /// Of the tape of words, and of the thin ring outside it.
    let radius: Double, outerRadius: Double, recordRadius: Double
    /// Of the sung word as it is seen, in points.
    let fontSize: Double
    /// How far the camera looks down, in radians.
    let tilt: Double
    let gap: Double
    /// Words stand a little taller than the ring would show them, or a camera that looks down would squash them.
    var stretch: Double { 1 / max(0.3, cos(tilt) - pow(sin(tilt), 2) * nearness / Self.distance) }

    static let distance = 2.3
    /// Of a word that is not sung, next to the sung one.
    static let restSize = 0.47
    /// How far the thin ring hangs under the middle of the sung word, in text sizes.
    static let ringDrop = 0.68
    /// How much bigger things at the front look than things beside the record.
    var nearness: Double { Self.nearness(tilt) }
    var pointsPerRadian: Double { radius * nearness }
    /// In radians. Longer words shrink, or their ends would turn away from the eye.
    let widestWord: Double

    init(_ room: CGRect, textScale: Double) {
        let width = room.width, height = room.height, isTall = height > width
        tilt = isTall ? 0.52 : 0.3
        widestWord = isTall ? 1.15 : 1.3
        let ring = min(width * 0.405, height * 0.72), near = Self.nearness(tilt)
        let disc = min(height * 0.4, ring * (isTall ? 0.98 : 0.74))
        let text = min(height * 0.31, width * (isTall ? 0.25 : 0.215)) * min(1.25, max(0.6, textScale))
        // The front of the ring hangs lower than the record. Both together have to fit, with room for the sway.
        let below = max(disc, sin(tilt + 0.045) * ring * 1.06 * near + text * (Self.ringDrop + 0.12))
        let fit = min(1, height * 0.95 / (disc + below))
        radius = ring * fit
        outerRadius = radius * 1.06
        recordRadius = disc * fit
        fontSize = text * fit
        gap = fontSize * 0.12 / radius
        middle = CGPoint(x: room.midX, y: room.midY + (disc - below) * fit / 2)
    }

    private static func nearness(_ tilt: Double) -> Double { distance / (distance - cos(tilt)) }
}

/// The camera for one frame. It places things on the ring by hand, so flat layers can be put before and behind the record.
struct OrbitView {
    let shape: OrbitShape
    let sway: Double
    private let up: Double, down: Double, rollX: Double, rollY: Double, distance: Double

    init(_ shape: OrbitShape, time: Double) {
        self.shape = shape
        sway = sin(time * 0.33)
        let tilt = shape.tilt + 0.045 * sin(time * 0.27), roll = -0.085 + 0.03 * sin(time * 0.19)
        (up, down, rollX, rollY) = (cos(tilt), sin(tilt), cos(roll), sin(roll))
        distance = shape.radius * OrbitShape.distance
    }

    func project(angle: Double, height: Double, radius: Double) -> (point: CGPoint, scale: Double, isFront: Bool) {
        let x = radius * sin(angle), z = radius * cos(angle)
        let y = z * down - height * up, scale = distance / (distance - z * up - height * down)
        return (CGPoint(x: shape.middle.x + (x * rollX - y * rollY) * scale, y: shape.middle.y + (x * rollY + y * rollX) * scale), scale, z > 0)
    }

    /// Puts a flat strip between two angles of the ring. Strips next to each other share an edge exactly.
    /// Depth is left out of the result: the layer's `zPosition` alone says what is in front.
    func strip(from start: Double, to end: Double, radius: Double, middle: Double, size: CGSize, scale: Double) -> CATransform3D {
        let x0 = radius * sin(start), z0 = radius * cos(start)
        let dx = (radius * sin(end) - x0) / size.width, dz = (radius * cos(end) - z0) / size.width
        let top = middle + size.height / 2 * scale
        let y0 = z0 * down - top * up, dy = dz * down, fall = scale * up
        var place = CATransform3DIdentity
        place.m11 = dx * rollX - dy * rollY
        place.m12 = dx * rollY + dy * rollX
        place.m14 = -dz * up / distance
        place.m21 = -fall * rollY
        place.m22 = fall * rollX
        place.m24 = scale * down / distance
        place.m41 = x0 * rollX - y0 * rollY
        place.m42 = x0 * rollY + y0 * rollX
        place.m44 = 1 - (z0 * up + top * down) / distance
        return place
    }
}

// MARK: - Tape

/// All words of the song in a row, and which of them is at the front. Without lyrics it is the title, going round forever.
struct OrbitTape {
    private struct Step { let from: Double, to: Double, amount: Double, before: Double, isEven: Bool }
    private var words: [SceneWord] = []
    private var lines: [Int] = []
    private var gaps: [Double] = []
    private var steps: [Step] = []
    private var loops = false
    private(set) var direction = 1.0

    /// A silence longer than this empties the ring, and this much of the way round is enough to hide a word.
    private static let silence = 4.5, halfWay = 5.6
    private static let start = -1.0

    init() {}

    init(_ stage: SceneStage) {
        for (number, line) in stage.lines.enumerated() {
            for (place, word) in line.words.enumerated() where !word.text.isEmpty {
                let rest = word.start - (words.last?.end ?? -.infinity)
                gaps.append(rest > Self.silence ? Self.halfWay : place == 0 ? 0.24 : 0)
                words.append(word)
                lines.append(number)
            }
        }
        if words.isEmpty {
            loops = true
            let credits = [stage.title, stage.artist].map { $0.split(separator: " ").map(String.init) }
            for (number, part) in credits.enumerated() {
                for (place, text) in part.enumerated() {
                    words.append(SceneWord(text: text, start: 0, end: 0, symbol: nil))
                    lines.append(number)
                    gaps.append(place == 0 ? 0.3 : 0)
                }
            }
        }
        // Words that read from the right travel the other way.
        let turned = words.filter { $0.text.unicodeScalars.contains { (0x590...0x8FF).contains($0.value) || (0xFB1D...0xFEFC).contains($0.value) } }
        direction = turned.count * 2 > words.count ? -1 : 1
        if !loops { plan() }
    }

    var count: Int { words.count }
    func key(_ index: Int) -> Int { loops ? ((index % count) + count) % count : index }
    func word(_ index: Int) -> SceneWord? { loops || words.indices.contains(index) ? words[key(index)] : nil }
    func line(_ index: Int) -> Int { lines[key(index)] }
    /// In radians, on top of a normal space.
    func gap(before index: Int) -> Double { loops || gaps.indices.contains(index) ? gaps[key(index)] : 3.4 }

    /// Every move from word to word is its own ease. In fast lines they overlap and add up to one smooth spin.
    private mutating func plan() {
        var moves: [(from: Double, to: Double, amount: Double, isEven: Bool)] = [(words[0].start - 1.3, words[0].start + 0.12, 0.96, false)]
        for index in words.indices {
            let now = words[index].start, next = index + 1 < count ? max(now, words[index + 1].start) : words[index].end + 60
            // A held word keeps drifting a little, so the picture is never dead.
            moves.append((now, max(now + 0.05, min(next, now + 8)), 0.08, true))
            if index + 1 == count || gaps[index + 1] == Self.halfWay {
                moves.append((words[index].end + 0.3, words[index].end + 2.8, 0.46, false))
                if index + 1 < count { moves.append((next - 1.5, next + 0.12, 0.46, false)) }
            } else {
                let lead = min(0.3, max(0.16, (next - now) * 0.4))
                moves.append((next - lead, next + 0.2, 0.92, false))
            }
        }
        var sum = Self.start
        for move in moves.sorted(by: { $0.to < $1.to }) {
            steps.append(Step(from: move.from, to: move.to, amount: move.amount, before: sum, isEven: move.isEven))
            sum += move.amount
        }
    }

    /// 0 when the first word is at the front, 1 for the second, and everything in between.
    func turn(at time: Double) -> Double {
        if loops {
            let raw = time * 0.55, whole = floor(raw)
            return whole + 0.4 * (raw - whole) + 0.6 * Ease.inOut(raw - whole)
        }
        var low = 0, high = steps.count
        while low < high {
            let half = (low + high) / 2
            if steps[half].to <= time { low = half + 1 } else { high = half }
        }
        guard low < steps.count else { return (steps.last?.before ?? Self.start) + (steps.last?.amount ?? 0) }
        var turn = steps[low].before
        // Ends are in order, and no move is longer than eight seconds, so this stops soon.
        for step in steps[low...] {
            if step.to > time + 8.1 { break }
            guard step.from < time else { continue }
            let done = Ease.span(time, from: step.from, lasting: step.to - step.from)
            turn += step.amount * (step.isEven ? done : Ease.inOut(done))
        }
        return turn
    }

    /// 1 for the word being sung, 0 for all others.
    func focus(_ index: Int, at time: Double, turn: Double) -> Double {
        if loops { return 1 - Ease.inOut((abs(Double(index) - turn) - 0.2) / 0.8) }
        guard words.indices.contains(index) else { return 0 }
        let word = words[index], isLast = index + 1 == count || gaps[index + 1] == Self.halfWay
        let next = isLast ? word.end + 0.4 : max(word.start, words[index + 1].start), length = next - word.start
        let rise = min(0.3, max(0.12, length)), fall = isLast ? 1.4 : min(0.32, max(0.14, length))
        return Ease.inOut((time - word.start + rise * 0.75) / rise) * (1 - Ease.inOut((time - next + fall * 0.6) / fall))
    }
}

// MARK: - A word on the ring

/// A word bent along the ring: thin upright strips of its picture, each placed on its own.
@MainActor
final class OrbitWord {
    struct Look { let angle, scale, rest, lit, sung, blur, glow: Double }
    private struct Ribbon {
        let strips: [CALayer]
        /// Left edge from the middle of the word, and width of all strips, in points.
        let left: Double, width: Double
        /// The haze is under all letters, also those of the next word.
        var lift = 0.0
    }
    static let symbolRoom = 0.84

    private var sharp: Ribbon?, soft: Ribbon?, symbol: Ribbon?
    private let shape: OrbitShape
    var layers: [CALayer] { [soft, symbol, sharp].compactMap { $0 }.flatMap(\.strips) }

    init(_ word: SceneWord, tint: NSColor, shape: OrbitShape, stage: SceneStage) {
        self.shape = shape
        let full = SceneText.font(size: shape.fontSize, weight: .heavy, design: stage.design)
        let shrink = min(1, shape.widestWord * shape.pointsPerRadian / max(1, SceneText.width(word.text, font: full)))
        let font = SceneText.font(size: shape.fontSize * shrink, weight: .heavy, design: stage.design)
        let picture = SceneText.picture(word.text, font: font, color: stage.palette.ink, softness: 0, scale: stage.scale)
        // It is out of focus, so far fewer pixels are plenty.
        let haze = SceneText.picture(word.text, font: font, color: tint, softness: font.pointSize * 0.09, scale: min(stage.scale * 0.5, 80 / shape.fontSize))
        let isRightToLeft = picture?.isRightToLeft ?? false
        let width = picture.map { Double($0.size.width) } ?? 0
        let side = word.symbol == nil ? 0 : Self.symbolRoom * shape.fontSize / 2 * (isRightToLeft ? 1 : -1)
        let step = shape.pointsPerRadian * 0.08
        sharp = picture.flatMap { Self.ribbon($0.sharp, size: $0.size, padding: $0.padding, middle: side, step: step) }
        soft = haze.flatMap { Self.ribbon($0.soft, size: $0.size, padding: $0.padding, middle: side, step: step * 2) }
        soft?.lift = -0.5
        guard let name = word.symbol, let image = SceneText.symbol(name, size: shape.fontSize * 0.56, color: tint, scale: stage.scale) else { return }
        let size = CGSize(width: Double(image.width) / stage.scale, height: Double(image.height) / stage.scale)
        symbol = Self.ribbon(image, size: size, padding: 0, middle: side - (width / 2 + shape.fontSize * 0.5) * (side > 0 ? 1 : -1), step: step)
    }

    func remove() { layers.forEach { $0.removeFromSuperlayer() } }

    func draw(_ look: Look, view: OrbitView) {
        // The light comes up in the whole word at once: strips of different brightness would show their edges.
        let light = look.rest + (look.lit - look.rest) * pow(look.sung, 0.6)
        place(sharp, look, view, opacity: light * (1 - look.blur))
        place(soft, look, view, opacity: max(look.rest * look.blur, look.glow))
        place(symbol, look, view, opacity: light * (1 - look.blur * 0.7))
    }

    private func place(_ ribbon: Ribbon?, _ look: Look, _ view: OrbitView, opacity: Double) {
        guard let ribbon else { return }
        let scale = look.scale / shape.nearness, count = Double(ribbon.strips.count)
        let start = look.angle + ribbon.left * scale / shape.radius, step = ribbon.width / count * scale / shape.radius
        for (index, strip) in ribbon.strips.enumerated() {
            let from = start + Double(index) * step, facing = cos(from + step / 2)
            // Letters seen from the side are only noise.
            let level = opacity * (0.1 + 0.9 * Ease.inOut(abs(facing) / 0.5))
            strip.isHidden = level < 0.004
            guard !strip.isHidden else { continue }
            strip.opacity = Float(level)
            strip.position = shape.middle
            strip.transform = view.strip(from: from, to: from + step, radius: shape.radius, middle: 0, size: strip.bounds.size, scale: scale * shape.stretch)
            strip.zPosition = (facing > 0 ? 3 : -1) + ribbon.lift
        }
    }

    private static func ribbon(_ image: CGImage, size: CGSize, padding: Double, middle: Double, step: Double) -> Ribbon {
        let whole = CGSize(width: size.width + padding * 2, height: size.height + padding * 2)
        let count = min(24, max(2, Int(ceil(whole.width / step))))
        let strips = (0..<count).map { index in
            let strip = CALayer()
            strip.anchorPoint = .zero
            strip.contents = image
            strip.contentsRect = CGRect(x: Double(index) / Double(count), y: 0, width: 1 / Double(count), height: 1)
            strip.bounds = CGRect(x: 0, y: 0, width: whole.width / Double(count), height: whole.height)
            strip.edgeAntialiasingMask = []
            strip.minificationFilter = .trilinear
            return strip
        }
        return Ribbon(strips: strips, left: middle - whole.width / 2, width: whole.width)
    }
}

// MARK: - Record

/// The vinyl and its light stand still. Only the label turns, which is how a real record looks.
@MainActor
final class OrbitRecord {
    let layer = CALayer(), halo = CALayer()
    private let vinyl = CALayer(), shine = CALayer(), label = CALayer(), hole = CALayer()
    /// 33 and a third turns a minute.
    private static let turnsPerSecond = 100.0 / 180, labelShare = 0.46

    init() {
        [vinyl, shine, label, hole].forEach(layer.addSublayer)
        halo.zPosition = -3
        label.minificationFilter = .trilinear
    }

    func prepare(_ stage: SceneStage, shape: OrbitShape, tints: [NSColor]) {
        let radius = shape.recordRadius, side = radius * 2, box = CGRect(x: 0, y: 0, width: side, height: side)
        // Grooves are soft, so on very large screens fewer pixels look the same and are ready much sooner.
        let scale = min(stage.scale, 1700 / side)
        layer.bounds = box
        layer.position = shape.middle
        for part in [vinyl, shine] { part.frame = box }
        vinyl.contents = OrbitPaint.vinyl(radius, tint: tints[0], scale: scale)
        shine.contents = OrbitPaint.shine(radius, tints: tints, scale: scale)
        halo.contents = OrbitPaint.glow(tints[0], side: 256)
        halo.bounds = CGRect(x: 0, y: 0, width: side * 1.75, height: side * 1.75)
        halo.position = shape.middle
        label.bounds = CGRect(x: 0, y: 0, width: side * Self.labelShare, height: side * Self.labelShare)
        label.position = CGPoint(x: radius, y: radius)
        label.contents = OrbitPaint.label(stage, side: label.bounds.width, tints: tints)
        hole.frame = label.frame
        hole.contents = OrbitPaint.hole(label.bounds.width, scale: stage.scale)
    }

    func draw(_ moment: SceneMoment, view: OrbitView, isCalm: Bool) {
        var pose = CATransform3DIdentity
        pose.m34 = -1 / (view.shape.radius * OrbitShape.distance)
        pose = CATransform3DRotate(pose, 0.22 * view.sway + 0.12, 0, 1, 0)
        pose = CATransform3DRotate(pose, 0.2, 1, 0, 0)
        // Without its depth, or Core Animation would cut the record and the ring where they cross.
        (pose.m13, pose.m23, pose.m33, pose.m43) = (0, 0, 1, 0)
        layer.transform = pose
        let turn = (moment.time * Self.turnsPerSecond * (isCalm ? 0.12 : 1)).truncatingRemainder(dividingBy: 1)
        label.transform = CATransform3DMakeRotation(turn * 2 * .pi, 0, 0, 1)
        // The lamp stays where it is while the record leans, so the streaks slip a little.
        shine.transform = CATransform3DMakeRotation(-0.22 * view.sway, 0, 0, 1)
        shine.opacity = Float(0.85 + 0.15 * moment.beat)
        halo.opacity = Float(0.42 + 0.2 * moment.bass)
    }
}

/// Pictures that are drawn once.
@MainActor
enum OrbitPaint {
    static func lifted(_ color: NSColor) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? .white
        let vivid = NSColor(hue: rgb.hueComponent, saturation: min(0.8, rgb.saturationComponent), brightness: 1, alpha: 1).usingColorSpace(.sRGB) ?? .white
        let luma = 0.3 * vivid.redComponent + 0.59 * vivid.greenComponent + 0.11 * vivid.blueComponent
        return vivid.blended(withFraction: max(0, (0.52 - luma) / max(0.01, 1 - luma)), of: .white) ?? vivid
    }

    static func glow(_ color: NSColor, side: Double) -> CGImage? {
        SceneText.draw(CGSize(width: side, height: side), scale: 1) { context in
            radial(context, side / 2, [(color, 0.8, 0), (color, 0.6, 0.25), (color, 0.32, 0.48), (color, 0.11, 0.7), (color, 0.025, 0.86), (color, 0, 1)])
        }
    }

    /// Dark room behind the front words, so the streaks and the rim do not show through the dim ones.
    static func shade(side: Double) -> CGImage? {
        SceneText.draw(CGSize(width: side, height: side), scale: 1) { context in
            radial(context, side / 2, [(.black, 0.86, 0), (.black, 0.8, 0.4), (.black, 0.45, 0.7), (.black, 0, 1)])
        }
    }

    static func spark(_ color: NSColor, side: Double) -> CGImage? {
        SceneText.draw(CGSize(width: side, height: side), scale: 1) { context in
            radial(context, side / 2, [(.white, 1, 0), (.white, 1, 0.07), (color, 0.7, 0.13), (color, 0.2, 0.27), (color, 0.05, 0.55), (color, 0, 1)])
        }
    }

    static func line(_ color: NSColor) -> CGImage? {
        SceneText.draw(CGSize(width: 8, height: 12), scale: 1) { context in
            for (inset, alpha) in [(2.0, 0.25), (3, 0.5), (4, 1)] {
                context.setFillColor(color.withAlphaComponent(alpha).cgColor)
                context.fill(CGRect(x: 0, y: inset, width: 8, height: 12 - inset * 2))
            }
        }
    }

    static func vinyl(_ radius: Double, tint: NSColor, scale: Double) -> CGImage? {
        SceneText.draw(CGSize(width: radius * 2, height: radius * 2), scale: scale) { context in
            let middle = CGPoint(x: radius, y: radius)
            context.addEllipse(in: CGRect(x: 1, y: 1, width: radius * 2 - 2, height: radius * 2 - 2))
            context.clip()
            context.setFillColor(CGColor(srgbRed: 0.022, green: 0.022, blue: 0.028, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2))
            var random = SceneRandom("grooves")
            let gap = max(1.6, radius / 130)
            for ring in stride(from: radius * 0.45, to: radius * 0.965, by: gap) {
                context.setStrokeColor(CGColor(gray: 1, alpha: random.next(0.015...0.085)))
                context.setLineWidth(gap * 0.45)
                context.strokeEllipse(in: CGRect(x: middle.x - ring, y: middle.y - ring, width: ring * 2, height: ring * 2))
            }
            // The rim catches the light of the glow behind the record.
            radial(context, radius, [(tint, 0, 0), (tint, 0, 0.955), (tint, 0.1, 0.98), (tint, 0.34, 0.995), (tint, 0.3, 1)])
        }
    }

    /// Core Graphics has no gradient that goes round, so this small one is worked out pixel by pixel.
    private static func fans(_ tints: [NSColor]) -> CGImage? {
        let side = 360
        return SceneText.draw(CGSize(width: side, height: side), scale: 1) { context in
            guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self), tints.count > 1 else { return }
            let parts = tints.map { [$0.blueComponent, $0.greenComponent, $0.redComponent].map(Double.init) }
            for row in 0..<side {
                for column in 0..<side {
                    let angle = atan2(Double(side) / 2 - Double(row) - 0.5, Double(column) + 0.5 - Double(side) / 2) - 0.86
                    let off = angle - (angle / .pi).rounded() * .pi
                    let core = exp(-pow(off / 0.085, 2)), alpha = 0.58 * core + 0.32 * exp(-pow(off / 0.32, 2))
                    let color = off < 0 ? parts[0] : parts[1], spot = row * context.bytesPerRow + column * 4
                    for part in 0..<3 { pixels[spot + part] = UInt8((color[part] + (1 - color[part]) * core) * alpha * 255) }
                    pixels[spot + 3] = UInt8(alpha * 255)
                }
            }
        }
    }

    /// Two fans of light from the middle, broken up by the grooves and split into color at their edges.
    static func shine(_ radius: Double, tints: [NSColor], scale: Double) -> CGImage? {
        SceneText.draw(CGSize(width: radius * 2, height: radius * 2), scale: scale) { context in
            let middle = CGPoint(x: radius, y: radius), box = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
            context.addEllipse(in: CGRect(x: radius * 0.03, y: radius * 0.03, width: radius * 1.94, height: radius * 1.94))
            context.clip()
            context.interpolationQuality = .high
            guard let light = fans(tints) else { return }
            context.draw(light, in: box)
            context.setBlendMode(.destinationOut)
            var random = SceneRandom("shine")
            let gap = max(1.6, radius / 130)
            for ring in stride(from: radius * 0.43, to: radius * 0.97, by: gap) {
                context.setStrokeColor(CGColor(gray: 0, alpha: random.next(0.1...0.75)))
                context.setLineWidth(gap * 0.8)
                context.strokeEllipse(in: CGRect(x: middle.x - ring, y: middle.y - ring, width: ring * 2, height: ring * 2))
            }
            // Bare bands between songs.
            for share in [0.58, 0.74, 0.86] {
                context.setStrokeColor(CGColor(gray: 0, alpha: 0.85))
                context.setLineWidth(radius * 0.009)
                context.strokeEllipse(in: CGRect(x: middle.x - radius * share, y: middle.y - radius * share, width: radius * share * 2, height: radius * share * 2))
            }
            // The edge flares where the streaks meet it.
            context.setBlendMode(.normal)
            context.resetClip()
            for share in [1.0, 0.988] { context.addEllipse(in: box.insetBy(dx: radius * (1 - share), dy: radius * (1 - share))) }
            context.clip(using: .evenOdd)
            for _ in 0..<3 { context.draw(light, in: box) }
        }
    }

    static func label(_ stage: SceneStage, side: Double, tints: [NSColor]) -> CGImage? {
        SceneText.draw(CGSize(width: side, height: side), scale: stage.scale) { context in
            let box = CGRect(x: 0, y: 0, width: side, height: side)
            context.addEllipse(in: box.insetBy(dx: 1, dy: 1))
            context.clip()
            context.interpolationQuality = .high
            if let cover = stage.cover?.full {
                let grow = side / Double(max(1, min(cover.width, cover.height)))
                let size = CGSize(width: Double(cover.width) * grow, height: Double(cover.height) * grow)
                context.draw(cover, in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
                return
            }
            let colors = [tints[2], tints[1], tints[0]].map(\.cgColor) as CFArray
            if let fill = CGGradient(colorsSpace: nil, colors: colors, locations: nil) {
                context.drawLinearGradient(fill, start: CGPoint(x: 0, y: side), end: CGPoint(x: side, y: 0), options: [])
            }
            let font = SceneText.font(size: side * 0.3, weight: .black, design: stage.design)
            let letter = stage.title.first.map { String($0).uppercased() } ?? "♪"
            guard let picture = SceneText.picture(letter, font: font, color: NSColor(white: 0.04, alpha: 1), softness: 0, scale: stage.scale) else { return }
            let size = CGSize(width: picture.size.width + picture.padding * 2, height: picture.size.height + picture.padding * 2)
            context.draw(picture.sharp, in: CGRect(x: (side - size.width) / 2, y: side * 0.76 - size.height / 2, width: size.width, height: size.height))
        }
    }

    /// What stays still on top of the label: a sheen, the pressed edge and the hole for the pin.
    static func hole(_ side: Double, scale: Double) -> CGImage? {
        SceneText.draw(CGSize(width: side, height: side), scale: scale) { context in
            context.addEllipse(in: CGRect(x: 0, y: 0, width: side, height: side))
            context.clip()
            radial(context, side / 2, [(.black, 0, 0), (.black, 0.05, 0.8), (.black, 0.6, 1)])
            let pin = side * 0.017
            context.setFillColor(CGColor(gray: 0.02, alpha: 1))
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.35))
            context.setLineWidth(max(0.5, side * 0.005))
            let spot = CGRect(x: side / 2 - pin, y: side / 2 - pin, width: pin * 2, height: pin * 2)
            context.fillEllipse(in: spot)
            context.strokeEllipse(in: spot)
        }
    }

    private static func radial(_ context: CGContext, _ radius: Double, _ stops: [(NSColor, Double, Double)]) {
        let colors = stops.map { $0.0.withAlphaComponent($0.1).cgColor } as CFArray
        guard let fill = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: stops.map { CGFloat($0.2) }) else { return }
        let middle = CGPoint(x: radius, y: radius)
        context.drawRadialGradient(fill, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: radius, options: [])
    }
}
