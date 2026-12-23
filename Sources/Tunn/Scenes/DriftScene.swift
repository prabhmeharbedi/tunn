import AppKit
import CoreText

/// Words through a camera lens. The word being sung is as big as the screen allows and in focus, older rows fall
/// back out of focus, and a held note opens up until its own light fills the room.
@MainActor
final class DriftScene: LyricScene {
    private struct Placed {
        let word: SceneWord
        /// Middle of the word measured from the middle of its row, and its width with its symbol and the gap after it.
        let home: CGPoint, width: CGFloat, isRightToLeft: Bool
    }
    private struct Row {
        let words: Range<Int>, line: Int
        /// When the camera starts to move here, and when singing stops for a while and nearby rows go out together.
        var turn = 0.0, rest = 0.0
        let size: CGFloat, height: CGFloat
    }
    private struct Spot { var y: CGFloat = 0, scale: CGFloat = 1 }
    private struct Measured { let word: SceneWord; let width, up, down: CGFloat }

    let root = CALayer()
    /// Glows are under all words, so they never tint a letter next to them.
    private let light = CALayer(), ink = CALayer(), ember = CAGradientLayer()
    private var stage: SceneStage?
    private var rows: [Row] = [], words: [Placed] = [], tints: [NSColor] = []
    private var built: [Int: LensWord] = [:]
    private static let lead = 0.08, travel = 0.62, lingers = 1.5, dissolve = 0.9
    /// How much wider a held note gets, and the space between words in font sizes.
    private static let stretch: CGFloat = 0.13, gap: CGFloat = 0.25

    init() {
        [ember, light, ink].forEach(root.addSublayer)
        (ember.type, ember.startPoint, ember.endPoint) = (.radial, CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1))
        ember.locations = [0, 0.2, 0.45, 0.75, 1]
    }

    func prepare(_ stage: SceneStage) {
        self.stage = stage
        built.values.forEach { $0.remove() }
        built = [:]
        tints = [stage.palette.primary, stage.palette.secondary, stage.palette.accent].map(Self.lifted)
        (rows, words) = Self.layout(stage)
        // The first symbol makes the system load all of them. Better here than while words move.
        if words.contains(where: { $0.word.symbol != nil }) { _ = SceneText.symbol("circle", size: 8, color: .white, scale: 1) }
        [light, ink].forEach { $0.position = CGPoint(x: stage.safeRect.midX, y: stage.safeRect.midY) }
        ember.bounds.size = CGSize(width: min(stage.size.width, stage.size.height) * 0.7, height: min(stage.size.width, stage.size.height) * 0.7)
        ember.colors = [0.9, 0.5, 0.2, 0.05, 0].map { tints[0].withAlphaComponent($0).cgColor }
    }

    func draw(_ moment: SceneMoment) {
        guard let stage else { return }
        let time = moment.time, sway = stage.reducesMotion ? 0 : 1.0
        tilt(stage, time: time, beat: moment.beat, sway: sway)
        poseEmber(stage, moment, sway: sway)
        guard let current = rows.lastIndex(where: { $0.turn <= time }) else {
            keep(Set(rows.first.map { Array($0.words) } ?? []), stage)
            return built.values.forEach { $0.isHidden = true }
        }
        let nextStart = current + 1 < rows.count ? rows[current + 1].turn : .infinity
        // Starts from rest, so the row before does not jump away.
        let moved = Ease.out(pow(Ease.span(time, from: rows[current].turn, lasting: min(Self.travel, nextStart - rows[current].turn)), 1.35))
        let seen = max(0, current - 2)...current
        let soon = current + 1 < rows.count && nextStart - time < 1.2 ? Set(rows[current + 1].words) : []
        keep(soon.union(seen.flatMap { rows[$0].words }), stage)
        soon.forEach { built[$0]?.isHidden = true }
        let before = spots(focus: max(0, current - 1), through: seen, stage), after = spots(focus: current, through: seen, stage)
        for index in seen {
            guard let from = before[index], let to = after[index] else { continue }
            let depth = Double(current - index) - (current > index ? 1 - moved : 0)
            // After a silence there is no row to travel with, so the first one appears at its place.
            let start = index == current && !hasOlder(current) ? to : from, mix = CGFloat(moved)
            let spot = Spot(y: start.y + (to.y - start.y) * mix, scale: start.scale + (to.scale - start.scale) * mix)
            pose(rows[index], at: spot, depth: depth, stage: stage, moment: moment, sway: sway)
        }
    }

    private func tilt(_ stage: SceneStage, time: Double, beat: Double, sway: Double) {
        var view = CATransform3DIdentity
        view.m34 = -1 / max(1, max(stage.size.width, stage.size.height) * 1.1)
        view = CATransform3DRotate(view, CGFloat(sin(time * 0.43) * 0.1 * sway), 0, 1, 0)
        view = CATransform3DRotate(view, CGFloat(cos(time * 0.31) * 0.06 * sway), 1, 0, 0)
        view = CATransform3DScale(view, 1 + CGFloat(beat * sway) * 0.008, 1 + CGFloat(beat * sway) * 0.008, 1)
        [light, ink].forEach { $0.sublayerTransform = view }
    }

    private func hasOlder(_ index: Int) -> Bool { index > 0 && rows[index - 1].rest > rows[index].turn }

    /// Where rows are when one of them is in focus. Older rows are stacked above it, smaller the further back they are.
    private func spots(focus: Int, through seen: ClosedRange<Int>, _ stage: SceneStage) -> [Int: Spot] {
        // A row further back never looks larger than the one in front of it.
        func scale(_ index: Int) -> CGFloat {
            index >= focus ? 1 : min(stage.reducesMotion ? 0.6 : 0.46, 0.55 * rows[index + 1].size / rows[index].size) * (index == focus - 1 ? 1 : 0.6)
        }
        // The row and the one behind it are centered together, but the row in focus never leaves the screen for that.
        let lowest = max(0, (stage.safeRect.height * 0.94 - rows[focus].height) / 2)
        var y = hasOlder(focus) ? min(lowest, rows[focus - 1].height * scale(focus - 1) * 0.5) : 0
        var result = [focus: Spot(y: y)]
        for index in stride(from: focus - 1, through: min(seen.lowerBound, focus), by: -1) where index >= 0 {
            y -= (rows[index + 1].height * scale(index + 1) + rows[index].height * scale(index)) / 2
            result[index] = Spot(y: y, scale: scale(index))
        }
        if focus < seen.upperBound { result[focus + 1] = Spot(y: (result[focus]?.y ?? 0) + (rows[focus].height + rows[focus + 1].height) / 2) }
        return result
    }

    /// A small light far out of focus while nobody sings. It gets small and goes out where the next word comes in.
    private func poseEmber(_ stage: SceneStage, _ moment: SceneMoment, sway: Double) {
        let time = moment.time, area = stage.safeRect, next = stage.lines.first { $0.start + 0.12 > time }?.start ?? .infinity
        let last = stage.lines.last { $0.start + 0.12 <= time }.map { ($0.words.last?.end ?? $0.end) + Self.lingers } ?? -.infinity
        let arrives = last == -.infinity ? 1 : Ease.inOut(Ease.span(time, from: last, lasting: 2.5))
        let leaves = next == .infinity ? 0 : Ease.inOut(Ease.span(time, from: next - 1.4, lasting: 1.5))
        // A short breath between two lines stays black.
        ember.isHidden = next - last <= 4 || arrives <= 0 || leaves >= 1
        ember.position = CGPoint(x: area.midX + CGFloat(sin(time * 0.21) * 0.16 * sway * (1 - leaves)) * area.width,
                                 y: area.midY + CGFloat(cos(time * 0.17) * 0.1 * sway * (1 - leaves)) * area.height)
        let size = CGFloat((1 + (sin(time * 0.8) * 0.06 + moment.bass * 0.08) * sway) * (1 - 0.88 * leaves))
        ember.transform = CATransform3DMakeScale(size, size, 1)
        ember.opacity = Float(arrives * (0.42 + 0.2 * moment.bass + 0.58 * leaves) * (1 - pow(leaves, 16)))
    }

    private func pose(_ row: Row, at spot: Spot, depth: Double, stage: SceneStage, moment: SceneMoment, sway: Double) {
        let time = moment.time, area = stage.safeRect, faded = Ease.inOut(Ease.span(time, from: row.rest + Self.lingers, lasting: Self.dissolve))
        let blur = max(Ease.inOut(depth), min(1, faded * 1.6)), top = area.height / 2 + spot.y - row.height * spot.scale / 2
        let room = Double((top / max(1, row.height * spot.scale * 0.2) + 1).clamped(to: 0...1))
        // Only one row is left behind the sung one. The next is on its way out.
        let strength = (depth <= 1 ? 1 - 0.62 * depth : 0.38 * max(0, 2 - depth)) * (1 - faded) * (depth > 0 ? 1 + (room - 1) * min(1, depth) : 1)
        // Words that are not here yet take no room, so the row stays in the middle. Each place opens just before its word.
        let missing = row.words.dropFirst().map { index -> CGFloat in
            let word = words[index]
            let open = Ease.inOut(Ease.span(time, from: word.word.start - 0.32, lasting: 0.44))
            return word.width * CGFloat(1 - open) * (word.isRightToLeft ? -1 : 1)
        }.reduce(0, +)
        for index in row.words {
            guard let lens = built[index] else { continue }
            let placed = words[index], word = placed.word
            let entrance = Ease.span(time, from: word.start - Self.lead, lasting: min(0.52, max(0.22, word.end - word.start)))
            guard entrance > 0, strength > 0.004 else { lens.isHidden = true; continue }
            let landed = Ease.out(entrance), phase = Double(placed.home.x / max(1, stage.size.width)) * 5 + time * 1.15
            let length = word.end - word.start, held = Self.heldness(length)
            let swell = held * Ease.inOut(Ease.span(time, from: word.start + 0.3, lasting: max(0.6, length - 0.3))) * sway
            let release = Ease.inOut(Ease.span(time, from: word.end + 0.05, lasting: 0.6))
            // A word only steps back for the next one. The last word of a row stays bright until the camera leaves it.
            let isLast = index == row.words.upperBound - 1, light = 1 - release * (isLast ? 0.6 : 1)
            let handed = isLast ? 0 : Ease.inOut(Ease.span(time, from: words[index + 1].word.start, lasting: 0.5))
            // Comes from close to the lens, so it is too big at first.
            let zoom = Double(spot.scale) * (1 + 0.24 * (1 - landed) * sway)
            var point = CGPoint(
                x: (placed.home.x + missing / 2 + CGFloat(1 - landed) * row.size * 0.1 * CGFloat(sway) * (placed.isRightToLeft ? -1 : 1)) * spot.scale,
                y: spot.y + (placed.home.y + CGFloat(sin(phase) * 0.035 * sway + (1 - landed) * 0.16 * sway) * row.size) * spot.scale)
            // Never past the edge, not even on the way in.
            let wide = CGFloat(zoom) * (1 + Self.stretch * CGFloat(swell))
            let reach = max(0, area.width * 0.485 - (placed.width - Self.gap * row.size) * wide / 2)
            point.x = point.x.clamped(to: -reach...reach)
            var turn = CATransform3DMakeRotation(CGFloat(cos(phase) * 0.018 * sway), 0, 0, 1)
            turn = CATransform3DScale(turn, wide, CGFloat(zoom * (1 + 0.045 * swell)), 1)
            lens.pose(.init(
                center: point, transform: turn, entrance: entrance, blur: blur,
                opacity: strength * (1 - 0.3 * handed * (1 - min(1, depth))),
                sheen: Ease.span(time, from: word.start + 0.1, lasting: max(0.75, length * (1 + 0.2 * held))), sheenLeft: 1 - release,
                // Light follows the letters. It must not show a word before it is there.
                glow: Ease.inOut(entrance * 1.6 - 0.6) * light * (0.5 + 0.12 * moment.beat * sway + 0.38 * swell) * (1 - blur),
                echo: landed * light * (1 - blur) * (0.2 + 0.08 * moment.bass * sway + 0.42 * held * Ease.inOut(Ease.span(time, from: word.start + 0.2, lasting: max(0.5, length * 0.6)))),
                symbol: Ease.span(time, from: word.start + 0.06, lasting: 0.5), calm: sway == 0))
        }
    }

    /// 0 for a word that is just said, 1 for a long note.
    private static func heldness(_ length: Double) -> Double { ((length - 0.8) / 0.7).clamped(to: 0...1) }

    /// Keeps the words on screen and the row after them. Pictures for later words are drawn one a frame, so no frame has much to do.
    private func keep(_ wanted: Set<Int>, _ stage: SceneStage) {
        for index in Array(built.keys) where !wanted.contains(index) { built.removeValue(forKey: index)?.remove() }
        for row in rows where wanted.contains(row.words.lowerBound) {
            for index in row.words where built[index] == nil && wanted.contains(index) {
                let font = SceneText.font(size: row.size, weight: .semibold, design: stage.design)
                let lens = LensWord(words[index].word, font: font, ink: stage.palette.ink, tints: [tints[row.line % 3], tints[(row.line + 1) % 3]],
                                    isRightToLeft: words[index].isRightToLeft, scale: stage.scale)
                (built[index], lens.isHidden) = (lens, true)
                light.addSublayer(lens.lightLayer)
                ink.addSublayer(lens.inkLayer)
            }
        }
        built.filter { !$0.value.isReady }.min { $0.key < $1.key }?.value.drawNext()
    }

    private static func layout(_ stage: SceneStage) -> ([Row], [Placed]) {
        let area = stage.safeRect
        guard area.width > 1, area.height > 1 else { return ([], []) }
        let probe: CGFloat = 100, font = SceneText.font(size: probe, weight: .semibold, design: stage.design)
        var rows: [Row] = [], words: [Placed] = []
        for (number, line) in stage.lines.enumerated() {
            let measured = line.words.filter { !$0.text.isEmpty }.map { measure($0, font: font, probe: probe) }
            guard let first = measured.first, let last = measured.last else { continue }
            // Fast lines get more words in a row, or no row would stay long enough to read.
            let pace = (last.word.end - first.word.start) / Double(measured.count)
            let shape = (area.width / area.height * 3.2).clamped(to: 3.1...6.4)
            let split = breaks(measured, limit: shape * (0.34 / max(0.1, pace)).clamped(to: 1...1.8) / max(0.4, stage.textScale))
            let isRightToLeft = line.words.contains { $0.text.unicodeScalars.contains { (0x590...0x8FF).contains($0.value) } }
            for group in split {
                let total = group.map(\.width).reduce(0, +) - gap
                let up = group.map(\.up).max() ?? 0.7, down = group.map(\.down).max() ?? 0
                let tall = area.height * (split.count == 1 && group.count == 1 ? 0.56 : group.count == 1 ? 0.42 : 0.36) * stage.textScale
                let swell = 1 + stretch * CGFloat(group.map { heldness($0.word.end - $0.word.start) }.max() ?? 0)
                let size = max(1, min(area.width * 0.85 / swell / max(0.1, total), min(tall, area.height * 0.6) / max(0.86, up + down)))
                rows.append(Row(words: words.count..<(words.count + group.count), line: number, size: size, height: size * max(1, (up + down) * 1.24)))
                var x = -total / 2
                for item in group {
                    defer { x += item.width }
                    let middle = x + (item.width - gap) / 2
                    words.append(Placed(word: item.word, home: CGPoint(x: (isRightToLeft ? -middle : middle) * size, y: ((up - down) / 2 - LensWord.waist) * size),
                                        width: item.width * size, isRightToLeft: isRightToLeft))
                }
            }
        }
        return (timed(rows, words), words)
    }

    /// Works from the last row to the first, because rows go out together when the last of them is over.
    private static func timed(_ rows: [Row], _ words: [Placed]) -> [Row] {
        var result = rows
        for index in rows.indices.reversed() {
            let start = words[rows[index].words.lowerBound].word.start, end = words[rows[index].words.upperBound - 1].word.end
            // The camera leaves a little early, but a very short last word gets its moment first.
            let before = index > 0 ? words[rows[index].words.lowerBound - 1].word.start : start - 1
            result[index].turn = start - (0.4 * (start - before)).clamped(to: 0.02...0.16)
            let next = index + 1 < rows.count ? result[index + 1] : nil
            result[index].rest = next.map { $0.turn - end > lingers + dissolve ? end : $0.rest } ?? end
        }
        return result
    }

    /// Sizes for a font one point high.
    private static func measure(_ word: SceneWord, font: NSFont, probe: CGFloat) -> Measured {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: word.text, attributes: [.font: font]))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) / probe + (word.symbol == nil ? 0 : LensWord.symbolRoom)
        return Measured(word: word, width: width + gap, up: max(0.5, ink.maxY / probe), down: max(0, -ink.minY / probe))
    }

    /// Splits a line into rows that are about equally full. A held note gets a row for itself.
    private static func breaks(_ words: [Measured], limit: CGFloat) -> [[Measured]] {
        var best = [CGFloat](repeating: .infinity, count: words.count + 1), from = [Int](repeating: 0, count: words.count + 1)
        best[0] = 0
        for end in 1...words.count {
            var width: CGFloat = 0, hasHeld = false
            for start in stride(from: end - 1, through: 0, by: -1) {
                width += words[start].width
                hasHeld = hasHeld || heldness(words[start].word.end - words[start].word.start) > 0.5
                if end - start > 1, width > limit * 1.12 || hasHeld { break }
                let empty = 1 - min(1, width / limit)
                let endsPhrase = words[end - 1].word.text.last.map { ",.;:!?".contains($0) } ?? false
                let cost = best[start] + empty * empty * (hasHeld ? 0 : 1) + 0.06 - (endsPhrase ? 0.12 : 0)
                if cost < best[end] { best[end] = cost; from[end] = start }
            }
        }
        var result: [[Measured]] = [], end = words.count
        while end > 0 { result.insert(Array(words[from[end]..<end]), at: 0); end = from[end] }
        return result
    }

    /// Covers can be dark or grey. Light in a lens is not.
    private static func lifted(_ color: NSColor) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? .white
        let vivid = NSColor(hue: rgb.hueComponent, saturation: min(0.78, rgb.saturationComponent), brightness: 1, alpha: 1).usingColorSpace(.sRGB) ?? .white
        let luma = 0.3 * vivid.redComponent + 0.59 * vivid.greenComponent + 0.11 * vivid.blueComponent
        return vivid.blended(withFraction: max(0, (0.58 - luma) / max(0.01, 1 - luma)), of: .white) ?? vivid
    }
}

/// One word with every focus it can have: sharp, a little soft, very soft, and as pure light.
@MainActor
private final class LensWord {
    struct Pose {
        var center: CGPoint, transform: CATransform3D
        var entrance, blur, opacity, sheen, sheenLeft, glow, echo, symbol: Double, calm: Bool
    }

    /// Room for a symbol with the space before it, and the middle of the letters above the baseline, in font sizes.
    static let symbolRoom: CGFloat = 0.8, waist: CGFloat = 0.34
    let inkLayer = CALayer(), lightLayer = CALayer()
    var isHidden = false { didSet { inkLayer.isHidden = isHidden; lightLayer.isHidden = isHidden } }

    private let sharp = CALayer(), near = CALayer(), far = CALayer(), glow = CALayer(), echo = CALayer()
    private let mark = CALayer(), softMark = CALayer(), sheen = CAGradientLayer(), sharpMask = CAGradientLayer(), nearMask = CAGradientLayer()
    /// Pictures that are still to be drawn.
    private var drawings: [() -> Void] = []
    var isReady: Bool { drawings.isEmpty }
    init(_ word: SceneWord, font: NSFont, ink: NSColor, tints: [NSColor], isRightToLeft: Bool, scale: CGFloat) {
        let size = font.pointSize
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: word.text, attributes: [.font: font]))
        var descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, &descent, nil))
        let bottom = max(descent, -CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).minY) + size * Self.waist
        let shift = word.symbol == nil ? 0 : size * Self.symbolRoom / 2 * (isRightToLeft ? 1 : -1)

        func fill(_ layer: CALayer, _ color: NSColor, blur: CGFloat) {
            // Neither blur nor huge letters need every pixel of a 5K screen, and small pictures cost far less.
            let softness = size * blur, pixels = min(scale, blur == 0 ? 640 / size : max(0.05, 5 / softness))
            guard let picture = SceneText.picture(word.text, font: font, color: color, softness: softness, scale: pixels) else { return }
            let image = blur == 0 ? picture.sharp : picture.soft
            let box = CGSize(width: CGFloat(image.width) / pixels, height: CGFloat(image.height) / pixels)
            layer.contents = image
            layer.frame = CGRect(origin: CGPoint(x: shift - picture.size.width / 2 - picture.padding, y: bottom + picture.padding - box.height), size: box)
        }
        let letters = CALayer(), faint = Self.dimmed(tints[0])
        drawings = [
            { [sharp, sheen, sharpMask] in
                fill(sharp, ink, blur: 0)
                (sheen.frame, sharpMask.frame, letters.frame, letters.contents) = (sharp.frame, sharp.bounds, sharp.bounds, sharp.contents)
            },
            { [near, nearMask] in fill(near, ink, blur: 0.12); nearMask.frame = near.bounds },
            { [far] in fill(far, ink, blur: 0.03) }, { [glow] in fill(glow, faint, blur: 0.15) }, { [echo] in fill(echo, faint, blur: 0.3) }
        ]
        sheen.mask = letters
        // Mostly one color for each line. Two far apart look like a logo, not like light.
        let turned = tints[0].blended(withFraction: 0.22, of: tints[1]) ?? tints[0]
        sheen.colors = [turned.withAlphaComponent(0), turned, tints[0], tints[0].withAlphaComponent(0)].map(\.cgColor)
        for gradient in [sheen, sharpMask, nearMask] {
            (gradient.startPoint, gradient.endPoint) = (CGPoint(x: isRightToLeft ? 1 : 0, y: 0.5), CGPoint(x: isRightToLeft ? 0 : 1, y: 0.5))
        }
        sharpMask.colors = [NSColor.black.cgColor, NSColor.clear.cgColor]
        // The blur is a band that runs through the word. Letters it has left are clean.
        nearMask.colors = [0.2, 1, 0.4, 0].map { NSColor.black.withAlphaComponent($0).cgColor }
        [echo, glow].forEach(lightLayer.addSublayer)
        [far, near, sharp, sheen].forEach(inkLayer.addSublayer)
        [inkLayer, lightLayer].forEach { $0.allowsGroupOpacity = false }
        guard let name = word.symbol else { return }
        let middle = shift + (width / 2 + size * (Self.symbolRoom / 2 + 0.07)) * (isRightToLeft ? -1 : 1)
        [softMark, mark].forEach(inkLayer.addSublayer)
        drawings.append { [weak self] in self?.drawMark(name, size: size, middle: middle, tint: tints[0].blended(withFraction: 0.18, of: .white) ?? tints[0], scale: scale) }
    }

    func drawNext() { if !drawings.isEmpty { drawings.removeFirst()() } }

    /// Dim orange and yellow look brown, so faint light leans to red.
    private static func dimmed(_ color: NSColor) -> NSColor {
        guard (0.02...0.2).contains(color.hueComponent) else { return color }
        return NSColor(hue: 0.985, saturation: color.saturationComponent, brightness: 1, alpha: 1).usingColorSpace(.sRGB) ?? color
    }

    func remove() { inkLayer.removeFromSuperlayer(); lightLayer.removeFromSuperlayer() }

    func pose(_ pose: Pose) {
        while !isReady { drawNext() }
        isHidden = false
        for layer in [inkLayer, lightLayer] { (layer.position, layer.transform, layer.opacity) = (pose.center, pose.transform, Float(pose.opacity)) }
        reveal(pose.entrance, blur: pose.blur)
        (glow.opacity, echo.opacity) = (Float(pose.glow), Float(pose.echo))
        // The same word far behind, so large and soft that only its light is left.
        let size = CGFloat(pose.calm ? 2 : 1.7 + 0.5 * pose.echo)
        echo.transform = CATransform3DMakeScale(size, size, 1)
        sheen.isHidden = pose.sheen <= 0 || pose.sheen >= 1 || pose.blur >= 1
        if !sheen.isHidden {
            let head = pose.sheen * 1.9
            sheen.locations = [head - 0.9, head - 0.55, head - 0.3, head].map { NSNumber(value: $0) }
            sheen.opacity = Float(Ease.inOut(pose.entrance * 1.5 - 0.5) * (1 - pose.blur) * pose.sheenLeft)
        }
        poseMark(pose)
    }

    /// Letters come into focus from the first to the last. Then the whole word can go out of focus again.
    private func reveal(_ amount: Double, blur: Double) {
        let isDone = amount >= 1
        (near.isHidden, far.isHidden, sharp.isHidden) = (isDone, blur <= 0, blur >= 1)
        (far.opacity, sharp.opacity) = (Float(blur), Float(1 - blur * blur))
        (sharp.mask, near.mask) = isDone ? (nil, nil) : (sharpMask, nearMask)
        guard !isDone else { return }
        // Both edges run past the end, so the last letter is fully sharp when the move is over.
        let edge = 0.4, front = amount * (1 + edge * 2)
        sharpMask.locations = [front - edge * 2, front - edge].map { NSNumber(value: $0) }
        nearMask.locations = [front - edge * 1.7, front - edge, front - edge * 0.5, front + edge * 0.2].map { NSNumber(value: $0) }
        near.opacity = Float((1 - Ease.inOut((amount - 0.55) / 0.45)) * (1 - blur))
    }

    private func drawMark(_ name: String, size: CGFloat, middle: CGFloat, tint: NSColor, scale: CGFloat) {
        guard let image = SceneText.symbol(name, size: size * 0.5, color: tint, scale: scale) else { return }
        let blur = size * 0.13, room = blur * 2.5, pixels = min(scale, 6 / max(0.1, blur))
        let box = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale), wide = CGSize(width: box.width + room * 2, height: box.height + room * 2)
        let fit = min(1, size * 0.62 / max(1, box.width), size * 0.68 / max(1, box.height))
        let soft = SceneText.draw(wide, scale: pixels) { context in
            let away = wide.width * 2
            context.setShadow(offset: CGSize(width: away * pixels, height: 0), blur: blur * 2 * pixels, color: tint.cgColor)
            context.draw(image, in: CGRect(x: room - away, y: room, width: box.width, height: box.height))
        }
        for (layer, picture, area) in [(softMark, soft, wide), (mark, image, box)] {
            (layer.contents, layer.position) = (picture, CGPoint(x: middle, y: 0))
            layer.bounds.size = CGSize(width: area.width * fit, height: area.height * fit)
        }
    }

    /// A symbol starts as a spot of light far out of focus.
    private func poseMark(_ pose: Pose) {
        let focus = Ease.inOut(pose.symbol), size = CGFloat(pose.calm ? 1 : 1.3 - 0.3 * Ease.out(pose.symbol))
        [mark, softMark].forEach { $0.transform = CATransform3DMakeScale(size, size, 1) }
        mark.opacity = Float(focus * (1 - 0.8 * pose.blur))
        softMark.opacity = Float(min(1, pose.symbol * 4) * (1 - 0.65 * focus + 0.3 * pose.blur))
    }
}
