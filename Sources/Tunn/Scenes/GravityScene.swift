import AppKit
import CoreText

/// Words have weight. Each one drops as it is sung, lands on the words before it and stays in the pile. Older lines
/// sink through a black mirror of a floor, and every few lines the floor lets go of everything at once.
@MainActor
final class GravityScene: LyricScene {
    let root = CALayer()
    /// Shows its content a second time upside down, which is the reflection in the floor.
    private let mirror = CAReplicatorLayer(), fade = CAGradientLayer()
    /// Cuts off everything below the floor.
    private let room = CALayer()
    private let light = CALayer(), ink = CALayer(), horizon = CALayer()
    private let sparks = (0..<10).map { _ in CALayer() }

    private var stage: SceneStage?
    private var space = PileSpace(area: .zero)
    private var tints: [NSColor] = [], glows: [CGImage?] = []
    /// Lines that share one pile. A pile never depends on the one before it, so a seek only has to work out one.
    private var chapters: [Range<Int>] = []
    private var piles: [Int: Pile] = [:]
    private var built: [PieceID: PieceView] = [:]
    /// Laying out a pile is enough work for one frame. Pictures wait for the next one.
    private var hasNewPile = false
    private struct PieceID: Hashable { let chapter, piece: Int }

    private static let linesPerPile = 4, longestPile = 18.0, longRest = 5.0
    /// The floor lets go a little harder than gravity pulls, so new words never catch up with old ones.
    private static let trapPull = 105.0, trapTime = 0.6

    init() {
        root.addSublayer(mirror)
        mirror.mask = fade
        mirror.instanceCount = 2
        mirror.addSublayer(room)
        room.masksToBounds = true
        [horizon, light, ink].forEach(room.addSublayer)
        sparks.forEach(light.addSublayer)
    }

    func prepare(_ stage: SceneStage) {
        self.stage = stage
        built.values.forEach { $0.remove() }
        (built, piles) = ([:], [:])
        tints = [stage.palette.primary, stage.palette.secondary, stage.palette.accent].map(Self.lifted)
        space = PileSpace(area: stage.safeRect)
        chapters = Self.chapters(stage.lines)
        layOutRoom(stage)
        warmUp(stage)
        glows = tints.map(Self.glow)
        for spark in sparks { spark.isHidden = true }
        horizon.contents = glows[0]
    }

    /// The first letter of a script and the first symbol make the system load fonts. That must not happen while words fall.
    private func warmUp(_ stage: SceneStage) {
        let scripts = Dictionary(stage.lines.flatMap(\.words).map { (($0.text.unicodeScalars.first?.value ?? 0) >> 7, $0.text) }) { first, _ in first }
        for text in scripts.values {
            _ = SceneText.picture(text, font: Piece.font(Piece.probe, stage), color: .white, softness: 1, scale: 1)
        }
        guard let symbol = stage.lines.lazy.flatMap(\.words).compactMap(\.symbol).first else { return }
        _ = SceneText.symbol(symbol, size: 40, weight: .black, color: .white, scale: 1)
    }

    private func layOutRoom(_ stage: SceneStage) {
        let size = stage.size, floor = space.floor
        let bottom = max(floor + 1, stage.safeRect.maxY)
        mirror.frame = CGRect(origin: .zero, size: size)
        // Reaches above the picture, so its edge never shows when the room is shaken.
        let above = space.unit
        room.frame = CGRect(x: 0, y: -above, width: size.width, height: max(0, floor) + above)
        room.bounds.origin.y = -above
        [light, ink].forEach { $0.frame = CGRect(x: 0, y: 0, width: size.width, height: max(0, floor)) }
        // Turned over around the middle of the picture, then moved so both floors meet.
        mirror.instanceTransform = CATransform3DScale(CATransform3DMakeTranslation(0, 2 * floor - size.height, 0), 1, -1, 1)
        fade.frame = CGRect(x: 0, y: -above, width: size.width, height: size.height + above)
        fade.colors = [1, 1, 0.3, 0].map { NSColor.black.withAlphaComponent($0).cgColor }
        let edge = Double((floor + above) / max(1, size.height + above))
        fade.locations = [0, edge, edge, Double((bottom + above) / max(1, size.height + above))].map { NSNumber(value: $0) }
        horizon.bounds.size = CGSize(width: stage.safeRect.width * 1.1, height: space.unit * 1.5)
        horizon.position = CGPoint(x: stage.safeRect.midX, y: floor)
    }

    func draw(_ moment: SceneMoment) {
        guard let stage, space.unit > 0, !tints.isEmpty else { return }
        let time = moment.time, sway = stage.reducesMotion ? 0 : 1.0
        var floorLight = 0.16 + 0.14 * moment.bass * sway, kick = 0.0
        defer {
            horizon.opacity = Float(min(1, floorLight))
            mirror.position = CGPoint(x: stage.size.width / 2, y: stage.size.height / 2 + CGFloat(min(0.16, kick) * sway) * space.unit)
        }
        sparks.forEach { $0.isHidden = true }
        hasNewPile = false
        var shown = Set<PieceID>(), soon: [PieceID] = [], falls: [(pile: Pile, number: Int, trap: Double)] = []
        if let newest = chapters.lastIndex(where: { stage.lines[$0.lowerBound].start - 1.2 <= time }) {
            for number in max(0, newest - 1)...newest {
                let pile = pile(number, stage)
                // Gets a little ahead bit by bit, so no frame has much to do.
                pile.run(to: time + (time - pile.begin).clamped(to: 0...0.25))
                let fallen = number < newest ? time - self.pile(number + 1, stage).begin : 0
                if fallen > 0 { floorLight += 0.6 * exp(-fallen * 3.5) * min(1, fallen / 0.08) }
                guard fallen < Self.trapTime else { continue }
                falls.append((pile, number, 0.5 * Self.trapPull * pow(max(0, fallen), 2)))
                for index in pile.pieces.indices where time < pile.gone[index] {
                    let id = PieceID(chapter: number, piece: index)
                    if let spawn = pile.spawns[index], spawn <= time { shown.insert(id) } else if pile.pieces[index].start - 1 < time { soon.append(id) }
                }
            }
        }
        // Once for both piles: a word that comes soon must not be thrown away and drawn again for every frame.
        keep(shown, soon: soon, stage)
        let hop = max(0, moment.bass - 0.3) * 0.34 * sway
        for (pile, number, trap) in falls {
            let hits = pile.landings.filter { $0.value.time <= time && time - $0.value.time < 0.6 }
            for hit in hits.values {
                let age = time - hit.time
                // The whole room gives way under a heavy word and comes back up.
                kick += hit.strength * hit.weight * 0.13 * min(1, age / 0.03) * exp(-age * 13)
                floorLight += 0.5 * hit.strength * hit.weight * exp(-age * 7)
            }
            for id in shown where id.chapter == number {
                pose(id, in: pile, trap: trap, hop: hop, hits: hits, moment: moment, sway: sway)
            }
        }
    }

    private func pose(_ id: PieceID, in pile: Pile, trap: Double, hop: Double, hits: [Int: Pile.Landing], moment: SceneMoment, sway: Double) {
        guard let view = built[id], let stage, let spawn = pile.spawns[id.piece] else { return }
        let time = moment.time, piece = pile.pieces[id.piece], at = pile.pose(id.piece, at: time)
        let landed = pile.landings[id.piece].map { time - $0.time } ?? -1
        // Lifts everything, the top more than the bottom, so nothing is pushed into the word above it.
        let lift = hop * (0.55 + 0.12 * (PileSpace.height - at.y))
        // A word falls from close to the eye down to the pile, so it is biggest while it is new.
        let near = near(piece, time: time) * sway, big = 1 + near
        let sideways = min(piece.half.x * big + 0.15, space.width / 2)
        let x = near > 0 ? at.x.clamped(to: sideways...(space.width - sideways)) : at.x
        let point = space.point(x, at.y + trap - lift)
        let sung = Ease.span(time, from: spawn, lasting: 0.1) * (1 - Ease.inOut(Ease.span(time, from: piece.rests, lasting: 0.32)))
        let old = Ease.inOut(Ease.span(time, from: piece.retires - 0.2, lasting: 0.6))
        let older = piece.line + 2 < stage.lines.count ? Ease.inOut(Ease.span(time, from: stage.lines[piece.line + 2].start - 0.2, lasting: 0.6)) : 0

        // A soft squash against whatever is under it, and one small stretch back.
        let strength = pile.landings[id.piece]?.strength ?? 0
        let squash = landed < 0 ? 0 : 0.2 * strength * exp(-landed * 9) * cos(landed * 21) * sway * min(1, landed / 0.03)
        let stretch = landed < 0 ? min(0.07, at.speed * 0.0025) * sway : 0
        var shape = CATransform3DMakeRotation(at.angle, 0, 0, 1)
        shape = CATransform3DTranslate(shape, 0, CGFloat(piece.half.y * squash) * space.unit, 0)
        shape = CATransform3DScale(shape, CGFloat(big * (1 + squash * 0.12 - stretch * 0.5)), CGFloat(big * (1 - squash + stretch)), 1)
        view.word.position = point
        view.word.transform = shape
        view.word.opacity = Float(Ease.span(time, from: spawn, lasting: 0.09) * (1 - 0.66 * old - 0.12 * older))
        // A landing throws light on the words around it.
        let lit = hits.filter { $0.key != id.piece }.reduce(0.0) { sum, hit in
            let away = pow(hit.value.x - at.x, 2) * 0.12 + pow(hit.value.y - at.y, 2) * 0.3
            return sum + 0.6 * hit.value.strength * exp(-away - (time - hit.value.time) * 8)
        }
        view.bright.opacity = Float(max(sung, min(0.6, lit) * (1 - 0.6 * old)))

        // Light trails above a falling word, then settles around it for as long as it is sung.
        let trail = CGFloat(landed < 0 ? min(1, at.speed / 30) : exp(-landed * 12) * 0.6)
        view.glow.position = CGPoint(x: point.x, y: point.y - trail * space.unit * 0.9)
        view.glow.transform = CATransform3DScale(CATransform3DMakeRotation(at.angle, 0, 0, 1), CGFloat(big), CGFloat(big) * (1 + trail * 1.9), 1)
        view.glow.opacity = Float(sung * (0.55 + 0.4 * max(0, exp(-max(0, landed) * 5)) + 0.15 * moment.beat * sway))
        view.glow.isHidden = sung <= 0.004

        guard let landing = pile.landings[id.piece], landed >= 0, landed < 0.8, trap == 0 else { return }
        let spark = sparks[id.piece % sparks.count], grown = Ease.out(landed / 0.8)
        let wide = CGFloat(piece.half.x * 2 + 2.5) * space.unit * CGFloat(0.7 + 0.8 * grown)
        spark.isHidden = false
        spark.contents = glows[piece.line % glows.count]
        spark.bounds.size = CGSize(width: wide, height: space.unit * CGFloat(2.2 + 1.8 * grown) * CGFloat(0.6 + strength * 0.6))
        // Goes down with the word if the pile sinks, so no light is left hanging in the air.
        spark.position = space.point(landing.x + (at.x - landing.atX), landing.y + (at.y - landing.atY) - lift)
        spark.opacity = Float(pow(1 - landed / 0.8, 2) * (0.35 + 0.65 * strength))
    }

    /// How much closer to the eye a falling word is. Very fast words stay flat, or they would cover each other.
    private func near(_ piece: Piece, time: Double) -> Double {
        let calm = ((piece.end - piece.start - 0.14) / 0.2).clamped(to: 0...1), room = space.width * 0.94 / (piece.half.x * 2) - 1
        let ahead = ((piece.start - time) / 0.42).clamped(to: 0...1)
        return min(0.55, max(0, room)) * calm * pow(ahead, 1.3)
    }

    private func pile(_ number: Int, _ stage: SceneStage) -> Pile {
        if let pile = piles[number] { return pile }
        let pile = Pile(lines: chapters[number], stage: stage, space: space)
        hasNewPile = true
        piles = piles.filter { abs($0.key - number) <= 1 }.merging([number: pile]) { $1 }
        return pile
    }

    /// Builds what is on screen now, and at most one word that comes soon, so no single frame has to draw a whole line.
    private func keep(_ shown: Set<PieceID>, soon: [PieceID], _ stage: SceneStage) {
        let wanted = shown.union(soon)
        for id in Array(built.keys) where !wanted.contains(id) { built.removeValue(forKey: id)?.remove() }
        for id in Array(shown.filter { built[$0] == nil }) + ((hasNewPile ? nil : soon.first { built[$0] == nil }).map { [$0] } ?? []) {
            guard let piece = piles[id.chapter]?.pieces[id.piece] else { continue }
            let tint = tints[piece.line % tints.count]
            let view = PieceView(piece, tint: tint, stage: stage, unit: space.unit)
            light.addSublayer(view.glow)
            ink.addSublayer(view.word)
            built[id] = view
        }
        for (id, view) in built where view.isHidden == shown.contains(id) { view.isHidden.toggle() }
    }

    private static func chapters(_ lines: [SceneLine]) -> [Range<Int>] {
        var result: [Range<Int>] = [], from = 0
        for index in lines.indices.dropFirst() {
            let rest = lines[index].start - (lines[index - 1].words.last?.end ?? lines[index - 1].start)
            let words = lines[from...index].map(\.words.count).reduce(0, +)
            guard index - from >= linesPerPile || words > 42 || rest > longRest || lines[index].start - lines[from].start > longestPile else { continue }
            result.append(from..<index)
            from = index
        }
        return lines.isEmpty ? [] : result + [from..<lines.count]
    }

    /// Covers can be dark or grey. Light is not.
    private static func lifted(_ color: NSColor) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? .white
        let vivid = NSColor(hue: rgb.hueComponent, saturation: min(0.8, rgb.saturationComponent), brightness: 1, alpha: 1).usingColorSpace(.sRGB) ?? .white
        let luma = 0.3 * vivid.redComponent + 0.59 * vivid.greenComponent + 0.11 * vivid.blueComponent
        return vivid.blended(withFraction: max(0, (0.52 - luma) / max(0.01, 1 - luma)), of: .white) ?? vivid
    }

    private static func glow(_ color: NSColor) -> CGImage? {
        SceneText.draw(CGSize(width: 256, height: 256), scale: 1) { context in
            let colors = [0.95, 0.42, 0.1, 0].map { color.withAlphaComponent($0).cgColor } as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 0.28, 0.62, 1]) else { return }
            let middle = CGPoint(x: 128, y: 128)
            context.drawRadialGradient(gradient, startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 128, options: [])
        }
    }
}

/// The layers of one word. Their middle is the middle of the ink, which is what falls and turns.
@MainActor
private final class PieceView {
    let word = CALayer(), bright = CALayer(), glow = CALayer()
    var isHidden = true { didSet { word.isHidden = isHidden; if isHidden { glow.isHidden = true } else { load() } } }
    private var art: WordArt?

    init(_ piece: Piece, tint: NSColor, stage: SceneStage, unit: CGFloat) {
        let size = piece.size * unit, middle = CGPoint(x: 0.5, y: 0.5)
        let wide = CGSize(width: CGFloat(piece.half.x) * 2 * unit, height: CGFloat(piece.half.y) * 2 * unit)
        art = WordArt(piece.text, font: Piece.font(size, stage), white: stage.palette.ink, tint: tint, scale: stage.scale)
        word.allowsGroupOpacity = false
        word.isHidden = true
        glow.isHidden = true
        word.bounds.size = wide
        // A symbol stands behind the last letter, so the letters are not in the middle of the piece.
        let side: CGFloat = piece.isRightToLeft ? -1 : 1, letters = wide.width / 2 - side * piece.badge.width * unit / 2
        glow.anchorPoint = middle
        bright.position = CGPoint(x: letters, y: wide.height / 2)
        shade.position = bright.position
        glowShift = letters - wide.width / 2
        [shade, bright].forEach(word.addSublayer)
        glow.addSublayer(light)
        guard let name = piece.symbol, let image = SceneText.symbol(name, size: size, weight: .black, color: tint, scale: stage.scale) else { return }
        let badge = CALayer(), box = piece.badge.box
        badge.contents = image
        badge.bounds.size = CGSize(width: box.width * unit, height: box.height * unit)
        badge.position = CGPoint(x: wide.width / 2 + side * (wide.width - box.width * unit) / 2, y: wide.height / 2)
        word.addSublayer(badge)
    }

    private let shade = CALayer(), light = CALayer()
    private let glowShift: CGFloat

    /// Takes over the pictures when the word is first seen. They are nearly always done by then.
    private func load() {
        guard let pictures = art?.pictures() else { return }
        art = nil
        for (layer, picture) in [(bright, pictures.white), (shade, pictures.shaded), (light, pictures.glow)] {
            layer.contents = picture.image
            layer.bounds.size = picture.size
        }
        light.position = CGPoint(x: glowShift, y: 0)
    }

    func remove() { word.removeFromSuperlayer(); glow.removeFromSuperlayer() }
}

/// The pictures of one word, drawn away from the main thread: a big word on a 5K screen takes longer than a frame.
private final class WordArt: @unchecked Sendable {
    struct Picture { let image: CGImage, size: CGSize }
    typealias Pictures = (white: Picture, shaded: Picture, glow: Picture)

    private static let queue = DispatchQueue(label: "tunn.gravity.words", qos: .userInteractive, attributes: .concurrent)
    private let done = DispatchGroup()
    private var drawn: Pictures?

    init(_ text: String, font: NSFont, white: NSColor, tint: NSColor, scale: CGFloat) {
        let pale = tint.blended(withFraction: 0.55, of: .white) ?? tint
        done.enter()
        Self.queue.async { [self] in
            drawn = Self.draw(text, font, white, tint, pale, scale)
            done.leave()
        }
    }

    /// Waits if it has to, so a picture never depends on how fast the Mac is.
    func pictures() -> Pictures? {
        done.wait()
        return drawn
    }

    private static func draw(_ text: String, _ font: NSFont, _ white: NSColor, _ tint: NSColor, _ pale: NSColor, _ scale: CGFloat) -> Pictures? {
        func line(_ color: NSColor) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])) }
        let plain = line(white), colored = line(tint), ink = CTLineGetBoundsWithOptions(plain, .useGlyphPathBounds)
        /// The ink is always in the middle of the picture.
        func picture(_ room: CGFloat, _ scale: CGFloat, _ body: (CGContext, CGPoint, CGSize) -> Void) -> Picture? {
            let pixels = CGSize(width: ceil((ink.width + room * 2) * scale), height: ceil((ink.height + room * 2) * scale))
            guard pixels.width >= 1, pixels.height >= 1, let context = CGContext(
                data: nil, width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else { return nil }
            let size = CGSize(width: pixels.width / scale, height: pixels.height / scale)
            context.scaleBy(x: scale, y: scale)
            body(context, CGPoint(x: size.width / 2 - ink.midX, y: size.height / 2 - ink.midY), size)
            return context.makeImage().map { Picture(image: $0, size: size) }
        }
        let softness = font.pointSize * 0.2, coarse = min(scale, max(0.05, 5 / max(0.1, softness)))
        guard let bright = picture(2, scale, { context, origin, _ in
            context.textPosition = origin
            CTLineDraw(plain, context)
        }), let shaded = picture(2, scale, { context, origin, size in
            // A word at rest catches the light on its upper edge and has the full color at its foot.
            context.textPosition = origin
            CTLineDraw(plain, context)
            context.setBlendMode(.sourceIn)
            guard let shade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [tint.cgColor, pale.cgColor] as CFArray, locations: [0.05, 0.95]) else { return }
            context.drawLinearGradient(shade, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }), let glow = picture(softness * 2.8, coarse, { context, origin, size in
            // Only the shadow lands on the picture. The word is drawn beside it.
            let away = size.width * 2
            context.setShadow(offset: CGSize(width: away * coarse, height: 0), blur: softness * 2 * coarse, color: tint.cgColor)
            context.textPosition = CGPoint(x: origin.x - away, y: origin.y)
            CTLineDraw(colored, context)
        }) else { return nil }
        return (bright, shaded, glow)
    }
}

/// One thing in the pile. Lengths are in `PileSpace` units.
private struct Piece {
    let text: String, line: Int
    /// A small picture that falls as a part of the word, how large it is, and the width it adds with its gap.
    let symbol: String?, badge: (width: CGFloat, box: CGSize), isRightToLeft: Bool
    let start, end: Double
    /// When the next word takes the light. The last word of a line keeps it until the next line.
    let rests: Double
    /// When it gets dark and starts to sink.
    let retires: Double
    let size: CGFloat
    let half: SIMD2<Double>
    let x: Double, angle: Double, spin: Double

    /// Words are measured once at this size.
    static let probe: CGFloat = 100

    @MainActor
    static func font(_ size: CGFloat, _ stage: SceneStage) -> NSFont {
        SceneText.font(size: size, weight: .black, design: stage.design == .default ? .rounded : stage.design)
    }

    /// Where the letters really are, from the start of the baseline.
    static func ink(_ text: String, _ font: NSFont) -> CGRect {
        CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font])), .useGlyphPathBounds)
    }

    /// Capitals make solid blocks that rest on each other without holes. A comma would only be a stone under the word.
    static func block(_ text: String) -> String {
        let bare = text.trimmingCharacters(in: CharacterSet(charactersIn: ",.;:\"“”()…-–—")).uppercased()
        return bare.contains { $0.isLetter || $0.isNumber } ? bare : ""
    }
}

/// The world is ten units high from the top of the room to the floor, so it falls the same way on every screen.
private struct PileSpace {
    static let height = 10.0
    let unit: CGFloat, left: CGFloat, top: CGFloat, floor: CGFloat, width: Double

    init(area: CGRect) {
        let tall = max(0, area.height) * 0.86
        (unit, left, top) = (tall / CGFloat(Self.height), area.minX, area.minY)
        floor = area.minY + tall
        width = unit > 0 ? Double(area.width / unit) : 0
    }

    func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: left + CGFloat(x) * unit, y: top + CGFloat(y) * unit) }
}

/// A few lines of words as heavy boxes. Runs in fixed steps from its own beginning and writes down every pose, so a time
/// always looks the same no matter what was asked before.
private final class Pile {
    struct Landing { let time, x, y, atX, atY, strength, weight: Double }
    struct Pose { let x, y: Double, angle: CGFloat, speed: Double }
    private struct Body {
        var at = SIMD2(0.0, 0.0), speed = SIMD2(0.0, 0.0), angle = 0.0, spin = 0.0
        var half = SIMD2(0.5, 0.5), lightness = 1.0, ease = 1.0
        var isHere = false
        var across = SIMD2(1.0, 0.0), down = SIMD2(0.0, 1.0)
        /// How far it reaches from its middle, sideways and up.
        var reach: SIMD2<Double> { abs(across) * half.x + abs(down) * half.y }
        mutating func turn() { across = SIMD2(cos(angle), sin(angle)); down = SIMD2(-across.y, across.x) }
    }
    private struct Contact {
        let key, a, b: Int
        let normal, armA, armB: SIMD2<Double>
        var push = 0.0, grip = 0.0
        let massPush, massGrip, target: Double
    }

    private static let step = 1 / 120.0, gravity = 55.0, entry = 9.0, settle = 3.5
    private static let friction = 0.45, bounce = 0.24, slop = 0.012, seam = 0.035, margin = 0.15, rounds = 9

    let begin: Double
    private(set) var pieces: [Piece] = []
    private(set) var spawns: [Double?] = []
    /// When a piece is all the way under the floor.
    private(set) var gone: [Double] = []
    private(set) var landings: [Int: Landing] = [:]
    private let width: Double, finish: Double
    private var bodies: [Body] = [], contacts: [Contact] = []
    private var poses: [[SIMD4<Float>]] = []
    private var steps = 0
    private var next = 0

    @MainActor
    init(lines: Range<Int>, stage: SceneStage, space: PileSpace) {
        width = space.width
        pieces = lines.flatMap { Pile.layOut(stage.lines[$0], number: $0, stage: stage, space: space) }
        spawns = pieces.map { _ in nil }
        gone = pieces.map { _ in .infinity }
        let first = pieces.first
        begin = (first?.start ?? stage.lines[lines.lowerBound].start) - Pile.fallTime(PileSpace.height - (first?.half.y ?? 1) - min(1, first?.half.y ?? 1))
        finish = (pieces.map(\.start).max() ?? begin) + Pile.settle
        bodies = pieces.map { piece in
            var body = Body()
            // A little room at the ends keeps two words apart when they lie side by side.
            body.half = piece.half + SIMD2(Double(piece.size) * 0.075, Pile.seam)
            // Loose from sudden kicks: thin words get the inertia of a wider one, or they would spin like coins.
            let mass = max(0.3, piece.half.x * piece.half.y * 4)
            body.lightness = 1 / mass
            body.ease = 3 / (mass * (pow(max(piece.half.x, 0.6), 2) + pow(piece.half.y, 2)))
            (body.at, body.angle) = (SIMD2(piece.x, 0), piece.angle)
            body.turn()
            // A tall word comes in over the edge of the picture, or it would have no way left to fall.
            body.at.y = min(body.reach.y + 0.05, 1)
            return body
        }
    }

    func pose(_ index: Int, at time: Double) -> Pose {
        guard let last = poses.last else { return Pose(x: 0, y: 0, angle: 0, speed: 0) }
        let frame = max(0, (time - begin) / (Pile.step * 2)), low = min(Int(frame), poses.count - 1)
        let from = poses[low][index], to = low + 1 < poses.count ? poses[low + 1][index] : last[index]
        let mix = from + (to - from) * Float(min(1, frame - Double(low)))
        return Pose(x: Double(mix.x), y: Double(mix.y), angle: CGFloat(mix.z), speed: Double(mix.w))
    }

    func run(to time: Double) {
        while begin + Double(steps) * Pile.step <= min(time, finish) + Pile.step * 2 { advance() }
    }

    private static func fallTime(_ distance: Double) -> Double { ((entry * entry + 2 * gravity * max(0.2, distance)).squareRoot() - entry) / gravity }

    private func advance() {
        if steps % 2 == 0 { poses.append(bodies.map { SIMD4(Float($0.at.x), Float($0.at.y), Float($0.angle), Float($0.speed.y)) }) }
        let now = begin + Double(steps) * Pile.step
        steps += 1
        dropNext(now)
        let top = bodies.filter { $0.isHere && abs($0.speed.y) < 3 }.map { $0.at.y - $0.reach.y }.min() ?? PileSpace.height
        // Sinks faster when the pile gets high, and comes to rest before the simulation ends.
        let sink = (isBlocked(now) ? 14 : 0.75 + max(0, 5.6 - top) * 2.2) * min(1, max(0, (finish - now) / 1.2))
        var floors = [Double](repeating: PileSpace.height + Pile.seam, count: bodies.count)
        for index in bodies.indices where bodies[index].isHere {
            let isOld = pieces[index].retires < now
            bodies[index].speed.y += Pile.gravity * Pile.step
            // Like a toy that cannot fall over: a word may lean, but not stand on its head.
            let lean = bodies[index].angle
            let limit = 0.3, over = max(0, abs(lean) - limit) * (lean < 0 ? -1 : 1)
            bodies[index].spin += (-over * 420 - (pieces[index].half.x < 1.7 * pieces[index].half.y ? lean * 80 : 0)) * Pile.step
            bodies[index].spin *= 0.985
            bodies[index].speed.x *= 0.995
            if isOld { floors[index] = max(PileSpace.height + Pile.seam, bodies[index].at.y + bodies[index].reach.y) + sink * Pile.step }
        }
        contacts = findContacts(floors, now)
        solve()
        for index in bodies.indices where bodies[index].isHere {
            bodies[index].at += bodies[index].speed * Pile.step
            bodies[index].angle += bodies[index].spin * Pile.step
            bodies[index].turn()
            guard bodies[index].at.y - bodies[index].reach.y > PileSpace.height + 0.1 else { continue }
            bodies[index].isHere = false
            gone[index] = now
        }
    }

    /// Lets the next word go early enough to land when it is sung.
    private func dropNext(_ now: Double) {
        guard next < pieces.count else { return }
        let piece = pieces[next], low = bodies[next].at.y + bodies[next].reach.y, top = topBelowNext()
        guard now >= piece.start - Pile.fallTime(top - low), top > bodies[next].reach.y * 2 || now > piece.start + 0.15 else { return }
        bodies[next].isHere = true
        bodies[next].speed = SIMD2(0, Pile.entry)
        bodies[next].spin = piece.spin
        spawns[next] = now
        next += 1
    }

    /// The highest point right under the place where the next word starts.
    private func topBelowNext() -> Double {
        let body = bodies[next], left = body.at.x - body.reach.x, right = body.at.x + body.reach.x
        return bodies.filter { $0.isHere && $0.at.x + $0.reach.x > left && $0.at.x - $0.reach.x < right }.map { $0.at.y - $0.reach.y }.min() ?? PileSpace.height
    }

    /// Whether the pile is so high that the next word would have no room to fall. Old words then make room quickly.
    private func isBlocked(_ now: Double) -> Bool {
        guard next < pieces.count, now > pieces[next].start - 0.7 else { return false }
        return topBelowNext() < bodies[next].reach.y * 2 + 1.6
    }

    // MARK: Contacts

    private func findContacts(_ floors: [Double], _ now: Double) -> [Contact] {
        var found: [Contact] = [], old = 0
        found.reserveCapacity(contacts.count + 16)
        func add(_ key: Int, _ a: Int, _ b: Int, _ normal: SIMD2<Double>, _ point: SIMD2<Double>, _ gap: Double) {
            let one = bodies[a], armA = point - one.at, armB = b < 0 ? .zero : point - bodies[b].at
            let side = SIMD2(-normal.y, normal.x)
            func mass(_ along: SIMD2<Double>) -> Double {
                let other = b < 0 ? 0 : bodies[b].lightness + bodies[b].ease * pow(cross(armB, along), 2)
                return 1 / (one.lightness + one.ease * pow(cross(armA, along), 2) + other)
            }
            let approach = -dot(speed(b, armB) - speed(a, armA), normal)
            // Stops exactly at the surface, or bounces off it when it comes in fast.
            var target = gap > 0 ? -gap / Pile.step : min(3, max(0, -gap - Pile.slop) * 0.2 / Pile.step)
            if approach * Pile.step > gap, approach > 7 {
                target = max(target, approach * Pile.bounce)
                let hit = b >= 0 && bodies[b].speed.y > bodies[a].speed.y ? b : a
                if landings[hit] == nil { landings[hit] = Landing(time: now + Pile.step, x: bodies[hit].at.x, y: bodies[hit].at.y + bodies[hit].reach.y, atX: bodies[hit].at.x, atY: bodies[hit].at.y, strength: min(1, approach / 24), weight: min(1, pieces[hit].half.x * pieces[hit].half.y / 1.6)) }
            }
            var contact = Contact(key: key, a: a, b: b, normal: normal, armA: armA, armB: armB, massPush: mass(normal), massGrip: mass(side), target: target)
            while old < contacts.count, contacts[old].key < key { old += 1 }
            if old < contacts.count, contacts[old].key == key { (contact.push, contact.grip) = (contacts[old].push, contacts[old].grip) }
            found.append(contact)
        }
        for a in bodies.indices where bodies[a].isHere {
            let one = bodies[a], reach = one.reach
            for b in bodies.indices.dropFirst(a + 1) where bodies[b].isHere {
                let apart = abs(bodies[b].at - one.at) - reach - bodies[b].reach
                if max(apart.x, apart.y) < 0.3 { touch(a, b, add) }
            }
            let planes: [(SIMD2<Double>, Double)] = [(SIMD2(0, 1), floors[a]), (SIMD2(-1, 0), -Pile.margin), (SIMD2(1, 0), width - Pile.margin)]
            for (number, plane) in planes.enumerated() where plane.1 - dot(one.at, plane.0) - dot(reach, abs(plane.0)) < 0.3 {
                for corner in 0..<4 {
                    let point = one.at + one.across * (corner & 1 == 0 ? -one.half.x : one.half.x) + one.down * (corner & 2 == 0 ? -one.half.y : one.half.y)
                    let gap = plane.1 - dot(point, plane.0)
                    if gap < 0.3 { add((a << 12 | (1000 + number)) << 4 | corner, a, -1, plane.0, point, gap) }
                }
            }
        }
        return found
    }

    /// Two boxes: finds the side that keeps them furthest apart, then the ends of the facing side that are near it.
    private func touch(_ a: Int, _ b: Int, _ add: (Int, Int, Int, SIMD2<Double>, SIMD2<Double>, Double) -> Void) {
        let pair = [bodies[a], bodies[b]], between = pair[1].at - pair[0].at
        var best = (gap: -Double.infinity, side: 0)
        for side in 0..<4 {
            let own = pair[side / 2], other = pair[1 - side / 2], axis = side % 2 == 0 ? own.across : own.down
            let gap = abs(dot(between, axis)) - own.half[side % 2] - abs(dot(other.across, axis)) * other.half.x - abs(dot(other.down, axis)) * other.half.y
            // Keeps to the first good side, so a resting word does not flip between two answers.
            if gap > best.gap + 0.015 { best = (gap, side) }
        }
        guard best.gap < 0.3 else { return }
        let own = pair[best.side / 2], other = pair[1 - best.side / 2], isAcross = best.side % 2 == 0
        let axis = isAcross ? own.across : own.down, along = isAcross ? own.down : own.across
        let away = best.side < 2 ? between : -between, normal = dot(away, axis) < 0 ? -axis : axis
        let facesAcross = abs(dot(other.across, normal)) > abs(dot(other.down, normal))
        let facing = facesAcross ? other.across : other.down, edge = facesAcross ? other.down * other.half.y : other.across * other.half.x
        let middle = other.at - facing * (dot(facing, normal) < 0 ? -1 : 1) * (facesAcross ? other.half.x : other.half.y)
        var ends = [middle - edge, middle + edge]
        if dot(edge, along) < 0 { ends.swapAt(0, 1) }
        let limit = isAcross ? own.half.y : own.half.x, from = dot(ends[0] - own.at, along), to = dot(ends[1] - own.at, along)
        guard to > -limit, from < limit, to - from > 1e-6 else { return }
        let line = ends[1] - ends[0]
        let clipped = [ends[0] + line * max(0, (-limit - from) / (to - from)), ends[1] - line * max(0, (to - limit) / (to - from))]
        for (number, point) in clipped.enumerated() {
            let gap = dot(point - own.at, normal) - (isAcross ? own.half.x : own.half.y)
            guard gap < 0.3 else { continue }
            add((a << 12 | b) << 4 | best.side << 1 | number, a, b, best.side < 2 ? normal : -normal, point - normal * gap / 2, gap)
        }
    }

    private func solve() {
        for contact in contacts { apply(contact, contact.normal * contact.push + SIMD2(-contact.normal.y, contact.normal.x) * contact.grip) }
        for _ in 0..<Pile.rounds {
            for index in contacts.indices {
                var contact = contacts[index]
                let side = SIMD2(-contact.normal.y, contact.normal.x)
                let slide = dot(speed(contact.b, contact.armB) - speed(contact.a, contact.armA), side)
                // Walls are smooth, so no word hangs on one.
                let most = contact.b < 0 && contact.normal.y == 0 ? 0 : Pile.friction * contact.push, grip = min(most, max(-most, contact.grip - slide * contact.massGrip))
                apply(contact, side * (grip - contact.grip))
                contact.grip = grip
                let apart = dot(speed(contact.b, contact.armB) - speed(contact.a, contact.armA), contact.normal)
                let push = max(0, contact.push + (contact.target - apart) * contact.massPush)
                apply(contact, contact.normal * (push - contact.push))
                contact.push = push
                contacts[index] = contact
            }
        }
    }

    private func apply(_ contact: Contact, _ impulse: SIMD2<Double>) {
        bodies[contact.a].speed -= impulse * bodies[contact.a].lightness
        bodies[contact.a].spin -= cross(contact.armA, impulse) * bodies[contact.a].ease
        guard contact.b >= 0 else { return }
        bodies[contact.b].speed += impulse * bodies[contact.b].lightness
        bodies[contact.b].spin += cross(contact.armB, impulse) * bodies[contact.b].ease
    }

    private func speed(_ index: Int, _ arm: SIMD2<Double>) -> SIMD2<Double> {
        index < 0 ? .zero : bodies[index].speed + SIMD2(-arm.y, arm.x) * bodies[index].spin
    }

    // MARK: Layout

    /// Words fall next to each other in reading order, in rows that cover the room, so the pile can still be read.
    @MainActor
    private static func layOut(_ line: SceneLine, number: Int, stage: SceneStage, space: PileSpace) -> [Piece] {
        let words = line.words.map { ($0, Piece.block($0.text)) }.filter { !$0.1.isEmpty }
        guard !words.isEmpty, space.width > 0 else { return [] }
        let probe = Piece.probe, font = Piece.font(probe, stage), gap = 0.2
        var random = SceneRandom("\(stage.songID)|\(number)")
        // Little words are little, so the words that matter are the big stones. Held notes are always big.
        let inks = words.map { Piece.ink($0.1, font) }
        let looks = words.enumerated().map { place, word -> Double in
            let held = ((word.0.end - word.0.start - 0.45) / 0.6).clamped(to: 0...1)
            return words.count == 1 ? 1 : (words[place].1.count <= 3 ? random.next(0.78...0.98) : random.next(1.08...1.45)) * (1 - held) + 1.45 * held
        }
        // Only a very long word gets smaller, not the whole line with it.
        let scales = zip(looks, inks).map { min($0, 7.2 * Double(probe) / max(1, Double($1.width))) }
        let bare = zip(scales, inks).map { CGSize(width: $1.width * $0, height: $1.height * $0) }
        let badges = zip(words, scales).map { word, scale -> CGSize in
            guard let look = word.0.symbol.flatMap({ NSImage(systemSymbolName: $0, accessibilityDescription: nil) })?.size, look.height > 0, look.width > 0 else { return .zero }
            let tall = min(0.76, 0.95 * look.height / look.width) * scale * probe
            return CGSize(width: tall * look.width / look.height, height: tall)
        }
        let boxes = zip(bare, badges).map { CGSize(width: $0.width + ($1.width > 0 ? $1.width + 0.14 * probe : 0), height: $0.height) }
        let widths = boxes.map { Double($0.width / probe) + gap }
        let total = widths.reduce(0, +), most = 26.0, widest = widths.max() ?? 1, tallest = Double((boxes.map(\.height).max() ?? probe) / probe)
        // The whole line fills about the lowest third, and one word alone may be taller than that.
        let fill = (5.7 * space.width * 0.84 / (min(total, most) * max(0.8, tallest * 1.12))).squareRoot()
        // One thin letter alone would be a pillar, not a word.
        let hero = widest < tallest ? 2.6 : 3.9
        let size = max(0.05, min(fill, (words.count == 1 ? hero : 3) / tallest, words.count == 1 ? 5.2 : 3.6) * Double(stage.textScale).clamped(to: 0.6...1.3)).clamped(to: 0...(space.width * 0.86 / widest))
        let room = space.width * 0.94 / size
        // A line sinks just before the next one, and sooner for one big word, which needs the room. Of a very long line the first words go sooner, so all can be big.
        let lastWord = words.last?.0.start ?? line.start
        let nextLine = number + 1 < stage.lines.count ? min(stage.lines[number + 1].start, max(lastWord + 0.3, stage.lines[number + 1].start - (stage.lines[number + 1].words.count == 1 ? 0.8 : 0.55))) : .infinity
        let kept = max(6, Int(Double(words.count) * most / total))
        let isRightToLeft = words[0].1.unicodeScalars.contains { (0x590...0x8FF).contains($0.value) }

        let lineEnd = max(lastWord + 0.3, number + 1 < stage.lines.count ? stage.lines[number + 1].start - 0.25 : .infinity)

        var rows: [[Int]] = [[]], used = 0.0
        let rowCount = max(1, (total / room).rounded(.up)), share = min(room, total / rowCount * 1.12)
        for index in words.indices {
            if used + widths[index] > (used == 0 ? .infinity : used < share * 0.6 ? room : share) { rows.append([]); used = 0 }
            rows[rows.count - 1].append(index)
            used += widths[index]
        }
        var result: [Piece] = []
        for row in rows {
            let wide = row.map { widths[$0] }.reduce(0, +), spare = max(0, room - wide)
            let open = min(spare / Double(row.count + 1), 0.5)
            var x = (space.width / size - wide - open * Double(row.count - 1)) / 2 + random.next(-0.3...0.3) * (words.count == 1 ? 0.35 : 1) * max(0, spare - open * Double(row.count + 1))
            for index in row {
                let (word, text) = words[index], half = SIMD2(Double(boxes[index].width), Double(boxes[index].height)) / Double(probe) / 2 * size
                let middle = x * size + half.x + gap * size / 2, unit = CGFloat(size) / probe, badge = badges[index]
                result.append(Piece(text: text, line: number, symbol: badge.width > 0 ? word.symbol : nil,
                                    badge: ((boxes[index].width - bare[index].width) * unit, CGSize(width: badge.width * unit, height: badge.height * unit)), isRightToLeft: isRightToLeft,
                                    start: word.start, end: word.end, rests: index == words.count - 1 ? lineEnd : max(word.end, word.start + 0.18),
                                    retires: index + kept < words.count ? min(nextLine, words[index + kept].0.start) : nextLine, size: CGFloat(size * scales[index]),
                                    half: SIMD2(max(half.x, 0.02), max(half.y, 0.02)), x: isRightToLeft ? space.width - middle : middle,
                                    angle: random.next(-0.13...0.13), spin: random.next(-0.9...0.9)))
                x += widths[index]
                x += open
            }
        }
        return result
    }
}

private func dot(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x * b.x + a.y * b.y }
private func cross(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x * b.y - a.y * b.x }
private func abs(_ a: SIMD2<Double>) -> SIMD2<Double> { SIMD2(Swift.abs(a.x), Swift.abs(a.y)) }
