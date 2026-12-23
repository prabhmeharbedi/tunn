import AppKit

/// Every letter is a constellation. Loose stars drift in, line up into the whole line, and light up with the voice.
@MainActor
final class ConstellationScene: LyricScene {
    let root = CALayer()
    private let skyLayer = CALayer(), wordLayer = CALayer()
    private let keeper = SceneLineKeeper<StarLine>()
    private var stage: SceneStage?, sky: NightSky?, art: StarArt?

    func prepare(_ stage: SceneStage) {
        for layer in [skyLayer, wordLayer] {
            layer.sublayers?.forEach { $0.removeFromSuperlayer() }
            root.addSublayer(layer)
        }
        keeper.reset(stage, in: wordLayer)
        self.stage = stage
        guard stage.size.width >= 1, stage.size.height >= 1 else { return sky = nil }
        let art = StarArt(stage)
        self.art = art
        sky = NightSky(stage, art: art, into: skyLayer)
    }

    func draw(_ moment: SceneMoment) {
        guard let stage, let sky, let art else { return }
        // The sky turns a little each time a line leaves.
        let index = keeper.lines.lastIndex { $0.start - LineLife.early <= moment.time } ?? 0
        let turn = keeper.lines.indices.contains(index) ? Double(index) + Ease.inOut(Ease.span(moment.time, from: keeper.lines[index].start - LineLife.early, lasting: 1.4)) : 0
        _ = sky.draw(moment, turn: turn, view: SkyView())
        keeper.draw(moment) { StarLine($1, stage: stage, art: art, seed: "\(stage.songID)\($0)") }
    }
}

@MainActor
private final class StarLine: SceneLineView {
    let layer = CALayer()
    private let line: SceneLine, stage: SceneStage, art: StarArt, seed: String, flow: SceneFlow
    private var words: [StarWord] = []
    private let comet = CALayer()

    init(_ line: SceneLine, stage: SceneStage, art: StarArt, seed: String) {
        (self.line, self.stage, self.art, self.seed) = (line, stage, art, seed)
        let area = stage.safeRect.insetBy(dx: stage.safeRect.width * 0.07, dy: stage.safeRect.height * 0.12)
        flow = SceneFlow(line.words.map(\.text), weight: .bold, design: stage.design, in: area, largest: min(stage.size.width, stage.size.height) * 0.36 * stage.textScale)
        layer.frame = CGRect(origin: .zero, size: stage.size)
        comet.contents = art.flare
        comet.bounds = CGRect(x: 0, y: 0, width: 330 * art.unit, height: 330 * art.unit)
        comet.zPosition = 1
        layer.addSublayer(comet)
    }

    func makeNext() -> Bool {
        if let last = words.last, last.makeNext() { return true }
        guard words.count < flow.centers.count else { return false }
        let index = words.count
        let word = StarWord(line.words[index], font: flow.font, center: flow.centers[index], stage: stage, art: art, seed: "\(seed)-\(index)")
        layer.addSublayer(word.layer)
        words.append(word)
        return true
    }

    func draw(_ moment: SceneMoment, life: LineLife) {
        for (index, word) in words.enumerated() {
            // Letters start to gather when the line comes in, the later words a little later.
            let gather = Ease.span(moment.time, from: min(line.start - 0.2 + Double(index) * 0.07, line.words[index].start - 0.35), lasting: 0.75)
            word.draw(moment, gather: gather, leave: life.leave, isStill: stage.reducesMotion)
        }
        drawComet(moment, life)
    }

    /// The bright star that runs along the word being sung.
    private func drawComet(_ moment: SceneMoment, _ life: LineLife) {
        guard let index = line.wordIndex(at: moment.time), flow.centers.indices.contains(index) else { return comet.isHidden = true }
        let word = line.words[index], center = flow.centers[index], size = flow.sizes[index], part = word.progress(at: moment.time)
        let isBackwards = word.text.unicodeScalars.first.map { (0x590...0x8FF).contains($0.value) } ?? false
        let x = center.x + size.width * CGFloat(isBackwards ? 0.5 - part : part - 0.5)
        comet.isHidden = false
        comet.position = CGPoint(x: x, y: center.y - flow.font.capHeight * 0.55 + sin(part * .pi) * -flow.font.capHeight * 0.18)
        let over = index == line.words.count - 1 ? Ease.span(moment.time, from: word.end, lasting: 0.5) : 0
        comet.opacity = Float((0.75 + 0.25 * moment.beat) * (1 - over) * (1 - life.leave) * min(1, (moment.time - word.start) * 12 + 0.4))
    }
}

/// One word: loose stars in a few groups, and the lines that join them.
@MainActor
private final class StarWord {
    let layer = CALayer()
    private let word: SceneWord
    private let figure = CALayer(), glow = CALayer()
    private var groups: [(layer: CALayer, away: CGVector, turn: Double)] = []
    private static let groupCount = 4
    /// Groups of stars that still have to be drawn, so that no single frame has to draw them all.
    private var waiting: [() -> Void] = []

    init(_ word: SceneWord, font: NSFont, center: CGPoint, stage: SceneStage, art: StarArt, seed: String) {
        self.word = word
        layer.position = center
        var random = SceneRandom(seed)
        let scale = stage.scale
        glow.opacity = 0
        if let soft = SceneText.picture(word.text, font: font, color: art.tint, softness: font.pointSize * 0.16, scale: scale * 0.35) {
            glow.contents = soft.soft
            glow.bounds = CGRect(x: 0, y: 0, width: soft.size.width + soft.padding * 2, height: soft.size.height + soft.padding * 2)
        }
        layer.addSublayer(glow)
        guard let shape = SceneText.shape(word.text, font: font) else {
            // Emoji have no edge to put stars on.
            let plain = SceneText.picture(word.text, font: font, color: .white, softness: 0, scale: scale)?.sharp
            figure.contents = plain
            figure.bounds = CGRect(x: 0, y: 0, width: CGFloat(plain?.width ?? 1) / scale, height: CGFloat(plain?.height ?? 1) / scale)
            layer.addSublayer(figure)
            return
        }
        let rings = Self.rings(shape.path, step: font.pointSize * 0.135), unit = max(0.4, font.pointSize / 150)
        let picture = SceneText.draw(shape.size, scale: scale) { context in
            context.addPath(shape.path)
            context.setFillColor(NSColor.white.withAlphaComponent(0.30).cgColor)
            context.fillPath()
            context.setLineJoin(.round)
            for (width, color) in [(5 * unit, art.tint.withAlphaComponent(0.35)), (1.7 * unit, NSColor.white.withAlphaComponent(0.95))] {
                for ring in rings where ring.count > 1 {
                    context.addLines(between: ring)
                    context.closePath()
                }
                context.setLineWidth(width)
                context.setStrokeColor(color.cgColor)
                context.strokePath()
            }
        }
        figure.contents = picture
        figure.bounds = CGRect(origin: .zero, size: shape.size)
        layer.addSublayer(figure)
        addGroups(rings.flatMap { $0 }, size: shape.size, unit: unit, art: art, scale: scale, reach: min(stage.size.width, stage.size.height) * 0.1, random: &random)
    }

    func makeNext() -> Bool {
        guard !waiting.isEmpty else { return false }
        waiting.removeFirst()()
        return true
    }

    private func addGroups(_ stars: [CGPoint], size: CGSize, unit: CGFloat, art: StarArt, scale: CGFloat, reach: CGFloat, random: inout SceneRandom) {
        let room = 14 * unit, whole = CGSize(width: size.width + room * 2, height: size.height + room * 2)
        var parts = [[CGPoint]](repeating: [], count: Self.groupCount)
        for star in stars { parts[Int(random.next(0...Double(Self.groupCount) - 0.01))].append(star) }
        for (index, part) in parts.enumerated() {
            let sizes = part.map { _ in CGFloat(1.5 + 3.2 * pow(random.next(), 3)) * unit }
            let group = CALayer()
            waiting.append { [weak group] in
                group?.contents = SceneText.draw(whole, scale: scale) { context in
                    guard let dot = art.dot else { return }
                    for (star, radius) in zip(part, sizes) {
                        context.draw(dot, in: CGRect(x: star.x + room - radius * 3, y: star.y + room - radius * 3, width: radius * 6, height: radius * 6))
                    }
                }
            }
            group.bounds = CGRect(origin: .zero, size: whole)
            layer.addSublayer(group)
            let angle = (Double(index) + random.next(0.1...0.9)) / Double(Self.groupCount) * 2 * .pi, far = Double(reach) * random.next(0.6...1.5)
            groups.append((group, CGVector(dx: cos(angle) * far, dy: sin(angle) * far), random.next(-0.5...0.5)))
        }
    }

    func draw(_ moment: SceneMoment, gather: Double, leave: Double, isStill: Bool) {
        let sung = Ease.span(moment.time, from: word.start - 0.04, lasting: 0.22)
        let isNow = sung * (1 - Ease.span(moment.time, from: word.end, lasting: 0.6)), out = Ease.inOut(leave)
        let loose = isStill ? 0 : pow(1 - Ease.out(gather), 1.5) + out * 0.8
        for group in groups {
            group.layer.position = CGPoint(x: group.away.dx * loose, y: group.away.dy * loose)
            group.layer.transform = CATransform3DScale(CATransform3DMakeRotation(group.turn * loose, 0, 0, 1), 1 + loose * 0.5, 1 + loose * 0.5, 1)
            group.layer.opacity = Float(min(1, gather * 2) * (0.62 + 0.38 * sung) * (1 - out))
        }
        // The lines wait faintly, so the eye can read ahead.
        figure.opacity = Float(((0.16 * Ease.inOut(gather)) + sung * 0.84) * (1 - Ease.inOut(leave * 1.8)))
        glow.opacity = Float((0.22 * sung + isNow * (0.6 + 0.3 * moment.beat)) * (1 - out))
        let lift = isStill ? 1 : 1 + 0.045 * isNow
        layer.transform = CATransform3DMakeScale(lift, lift, 1)
    }

    /// Points along the edge of every letter, at about the same distance, corners first.
    private static func rings(_ path: CGPath, step: CGFloat) -> [[CGPoint]] {
        var rings: [[CGPoint]] = [], last = CGPoint.zero
        func add(_ length: CGFloat, _ at: (CGFloat) -> CGPoint) {
            let parts = max(1, Int((length / step).rounded()))
            for part in 1...parts {
                let point = at(CGFloat(part) / CGFloat(parts))
                guard let before = rings.last?.last, before.far(from: point) > step * 0.35 else { continue }
                rings[rings.count - 1].append(point)
            }
        }
        path.applyWithBlock { element in
            let p = element.pointee.points, from = last
            switch element.pointee.type {
            case .moveToPoint: rings.append([p[0]]); last = p[0]
            case .addLineToPoint:
                let to = p[0]
                add(from.far(from: to)) { CGPoint(x: from.x + (to.x - from.x) * $0, y: from.y + (to.y - from.y) * $0) }
                last = to
            case .addQuadCurveToPoint:
                let c = p[0], to = p[1]
                add((from.far(from: c) + c.far(from: to) + from.far(from: to)) / 2) { t in
                    let u = 1 - t
                    return CGPoint(x: u * u * from.x + 2 * u * t * c.x + t * t * to.x, y: u * u * from.y + 2 * u * t * c.y + t * t * to.y)
                }
                last = to
            case .addCurveToPoint:
                let a = p[0], b = p[1], to = p[2]
                add((from.far(from: a) + a.far(from: b) + b.far(from: to) + from.far(from: to)) / 2) { t in
                    let u = 1 - t, k = [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t]
                    return CGPoint(x: k[0] * from.x + k[1] * a.x + k[2] * b.x + k[3] * to.x, y: k[0] * from.y + k[1] * a.y + k[2] * b.y + k[3] * to.y)
                }
                last = to
            default: break
            }
        }
        return rings
    }
}

private extension CGPoint {
    func far(from other: CGPoint) -> CGFloat { hypot(x - other.x, y - other.y) }
}
