import AppKit

/// The lyrics are on the big screen of a stadium. You stand in the crowd.
@MainActor
final class ConcertScene: LyricScene {
    let root = CALayer()
    private let back = CALayer(), screen = CALayer(), art = CALayer(), dots = CALayer(), wordLayer = CALayer(), spill = CALayer()
    private var beams: [(layer: CALayer, home: Double, speed: Double, phase: Double)] = []
    private var crowd: [(layer: CALayer, home: CGFloat, phase: Double)] = []
    private var phones: [(layer: CALayer, home: CGPoint, phase: Double)] = []
    private let keeper = SceneLineKeeper<ConcertLine>()
    private var stage: SceneStage?, unit: CGFloat = 1, artLight = 0.4

    func prepare(_ stage: SceneStage) {
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        for layer in [screen, wordLayer] { layer.sublayers?.forEach { $0.removeFromSuperlayer() } }
        (beams, crowd, phones) = ([], [], [])
        self.stage = stage
        let size = stage.size, safe = stage.safeRect
        guard size.width >= 2, size.height >= 2 else { return }
        root.masksToBounds = true
        unit = max(0.12, min(size.width, size.height) / 950)
        let isTall = size.height > size.width, colors = [stage.palette.primary, stage.palette.accent, stage.palette.secondary].map(StarArt.lifted)
        let box = CGRect(x: safe.minX + safe.width * (isTall ? 0.04 : 0.1), y: safe.minY + safe.height * (isTall ? 0.2 : 0.075), width: safe.width * (isTall ? 0.92 : 0.8), height: safe.height * (isTall ? 0.4 : 0.6))
        makeScreen(box, stage, tint: colors[0])
        for (layer, color) in [(back, colors[0]), (spill, colors[0])] {
            layer.contents = SceneText.draw(CGSize(width: 256, height: 256), scale: 1) { StarArt.glow($0, at: CGPoint(x: 128, y: 128), radius: 128, color, [(0, 0.5), (0.4, 0.2), (1, 0)]) }
        }
        back.frame = box.insetBy(dx: -box.width * 0.4, dy: -box.height * 0.55)
        spill.frame = CGRect(x: box.minX - box.width * 0.15, y: box.maxY - box.height * 0.3, width: box.width * 1.3, height: box.height * 0.75)
        root.addSublayer(back)
        addBeams(size, box, colors)
        [screen, spill].forEach(root.addSublayer)
        addCrowd(size, top: box.maxY, tint: colors[0], scale: stage.scale)
        keeper.reset(stage, in: wordLayer)
    }

    private func makeScreen(_ box: CGRect, _ stage: SceneStage, tint: NSColor) {
        screen.frame = box
        screen.backgroundColor = NSColor(white: 0.015, alpha: 1).cgColor
        screen.borderColor = (NSColor.black.blended(withFraction: 0.4, of: tint) ?? tint).cgColor
        screen.borderWidth = max(1, 2 * unit)
        screen.masksToBounds = true
        let cover = stage.cover?.full ?? WindowPicture.make(stage)
        art.contents = cover
        // Pale covers are turned down, or white words would be lost on them.
        artLight = 0.62 - 0.45 * (cover.map(WindowPicture.light) ?? 0.5)
        art.contentsGravity = .resizeAspectFill
        art.frame = CGRect(origin: .zero, size: box.size)
        dots.frame = art.frame
        // The small lamps a stadium screen is made of.
        let step = max(3, 5 * unit)
        dots.contents = SceneText.draw(box.size, scale: min(stage.scale, 2)) { context in
            context.setFillColor(NSColor.black.withAlphaComponent(0.2).cgColor)
            for x in stride(from: 0, to: box.width, by: step) { context.fill(CGRect(x: x, y: 0, width: step * 0.3, height: box.height)) }
            for y in stride(from: 0, to: box.height, by: step) { context.fill(CGRect(x: 0, y: y, width: box.width, height: step * 0.3)) }
        }
        wordLayer.frame = CGRect(x: -box.minX, y: -box.minY, width: stage.size.width, height: stage.size.height)
        [art, wordLayer, dots].forEach(screen.addSublayer)
    }

    private func addBeams(_ size: CGSize, _ box: CGRect, _ colors: [NSColor]) {
        let long = hypot(size.width, size.height) * 0.95
        let pictures = colors.map { color in
            SceneText.draw(CGSize(width: 128, height: 512), scale: 1) { context in
                for x in 0..<128 {
                    let off = abs(Double(x) - 63.5) / 64
                    for part in 0..<64 {
                        // Narrow at the lamp, wide and faint far away.
                        let far = (Double(part) + 0.5) / 64, wide = 0.05 + 0.95 * far, side = max(0, 1 - off / wide)
                        context.setFillColor(color.withAlphaComponent(pow(side, 1.6) * pow(1 - far, 1.25) * 0.75).cgColor)
                        context.fill(CGRect(x: x, y: 512 - (part + 1) * 8, width: 1, height: 8))
                    }
                }
            }
        }
        for index in 0..<10 {
            let layer = CALayer(), isTop = index < 6, across = isTop ? (Double(index) + 0.5) / 6 : (Double(index - 6) + 0.5) / 4
            layer.contents = pictures[index % pictures.count]
            layer.anchorPoint = CGPoint(x: 0.5, y: 0)
            layer.bounds = CGRect(x: 0, y: 0, width: 330 * unit, height: long)
            layer.position = CGPoint(x: size.width * CGFloat(across), y: isTop ? -8 * unit : box.maxY + box.height * 0.12)
            root.addSublayer(layer)
            beams.append((layer, isTop ? (0.5 - across) * 0.7 : .pi + (across - 0.5) * 1.5, 0.35 + Double(index % 4) * 0.13, Double(index) * 1.9))
        }
    }

    private func addCrowd(_ size: CGSize, top: CGFloat, tint: NSColor, scale: CGFloat) {
        for row in 0..<3 {
            var random = SceneRandom("crowd\(row)")
            let head = (22 + CGFloat(row) * 17) * unit, high = size.height - top + head * 3, base = top + (size.height - top) * [0.2, 0.42, 0.7][row]
            let shade = NSColor.black.blended(withFraction: [0.13, 0.06, 0.015][row], of: tint) ?? .black, rim = tint.withAlphaComponent([0.7, 0.5, 0.35][row])
            let whole = CGSize(width: size.width + head * 4, height: high)
            var people: [(x: CGFloat, y: CGFloat, size: CGFloat, arms: Int, lean: CGFloat)] = [], x: CGFloat = 0
            while x < whole.width {
                people.append((x, CGFloat(random.next(-0.5...0.5)) * head, head * CGFloat(random.next(0.88...1.12)), Int(random.next(0...3.4)), CGFloat(random.next(-0.35...0.35))))
                x += head * CGFloat(random.next(1.9...2.7))
            }
            let picture = SceneText.draw(whole, scale: scale) { context in
                for person in people { Self.draw(person, floor: whole.height - head * 3, in: context, fill: shade, rim: rim, unit: self.unit) }
            }
            let layer = CALayer(picture: picture, scale: scale)
            layer.position = CGPoint(x: size.width / 2, y: base - head * 3 + high / 2)
            root.addSublayer(layer)
            crowd.append((layer, layer.position.y, Double(row) * 2.1))
            guard row < 2 else { continue }
            for _ in 0..<9 {
                let phone = CALayer()
                phone.contents = SceneText.draw(CGSize(width: 48, height: 48), scale: 1) {
                    StarArt.glow($0, at: CGPoint(x: 24, y: 24), radius: 24, .white, [(0, 1), (0.13, 0.95), (0.25, 0.3), (1, 0)])
                }
                phone.bounds = CGRect(x: 0, y: 0, width: head * 1.1, height: head * 1.1)
                root.addSublayer(phone)
                phones.append((phone, CGPoint(x: size.width * CGFloat(random.next()), y: base - head * CGFloat(random.next(0.6...2.2))), random.next(0...6)))
            }
        }
    }

    /// Head, shoulders and sometimes raised arms, lit along the top by the screen.
    private static func draw(_ person: (x: CGFloat, y: CGFloat, size: CGFloat, arms: Int, lean: CGFloat), floor: CGFloat, in context: CGContext, fill: NSColor, rim: NSColor, unit: CGFloat) {
        let s = person.size, x = person.x, y = floor + person.y, body = CGMutablePath()
        body.addEllipse(in: CGRect(x: x - s * 0.42, y: y, width: s * 0.84, height: s * 1.05))
        // Neck, round shoulders, and the body down to the floor.
        body.addRect(CGRect(x: x - s * 0.2, y: y - s * 0.4, width: s * 0.4, height: s * 0.7))
        body.addEllipse(in: CGRect(x: x - s * 0.98, y: y - s * 1.75, width: s * 1.96, height: s * 1.7))
        body.addRect(CGRect(x: x - s * 0.98, y: y - s * 40, width: s * 1.96, height: s * 39.1))
        let arms = CGMutablePath()
        for side in [-1.0, 1] where person.arms == 3 || (person.arms == 2 && side > 0) {
            arms.move(to: CGPoint(x: x + s * 0.85 * side, y: y - s * 0.7))
            arms.addLine(to: CGPoint(x: x + s * (1.02 + 0.1 * abs(person.lean)) * side, y: y + s * 0.5))
            arms.addLine(to: CGPoint(x: x + s * (0.8 + person.lean) * side, y: y + s * 1.9))
        }
        let limbs = arms.isEmpty ? arms as CGPath : arms.copy(strokingWithWidth: s * 0.34, lineCap: .round, lineJoin: .round, miterLimit: 1)
        for shape in [limbs, body.normalized(using: .winding)] where !shape.isEmpty {
            context.addPath(shape)
            context.setFillColor(rim.cgColor)
            context.fillPath()
            var down = CGAffineTransform(translationX: 0, y: -max(1.6, 3 * unit))
            guard let inner = shape.copy(using: &down) else { continue }
            context.addPath(inner)
            context.setFillColor(fill.cgColor)
            context.setStrokeColor(fill.cgColor)
            // A little wider, so the light stays on top and does not run down the sides.
            context.setLineWidth(max(0.8, 1.4 * unit))
            context.drawPath(using: .fillStroke)
        }
    }

    func draw(_ moment: SceneMoment) {
        guard let stage, stage.size.width >= 2, stage.size.height >= 2 else { return }
        let time = moment.time, isStill = stage.reducesMotion, sway = isStill ? 0 : 1.0
        for beam in beams {
            let angle = beam.home + sway * 0.34 * sin(time * beam.speed + beam.phase)
            beam.layer.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
            beam.layer.opacity = Float(0.34 + 0.14 * sin(time * 0.9 + beam.phase * 2) * sway + 0.4 * moment.beat * sway)
        }
        let near = isStill ? 1 : 1.08 + 0.04 * sin(time * 0.23)
        art.transform = CATransform3DMakeScale(near, near, 1)
        art.opacity = Float(artLight + 0.08 * moment.beat)
        back.opacity = Float(0.7 + 0.3 * moment.bass)
        spill.opacity = Float(0.45 + 0.35 * moment.beat)
        for (index, row) in crowd.enumerated() {
            // People jump with the beat, the rows a little apart.
            let jump = sway * (moment.beat * (index % 2 == 0 ? 9 : 6) + 2.5 * sin(time * 1.6 + row.phase))
            row.layer.position.y = row.home - CGFloat(jump) * unit
        }
        for phone in phones {
            phone.layer.position = CGPoint(x: phone.home.x + CGFloat(sin(time * 1.3 + phone.phase) * sway) * 9 * unit, y: phone.home.y - CGFloat(moment.beat * sway) * 6 * unit)
            phone.layer.opacity = Float(0.65 + 0.3 * sin(time * 0.8 + phone.phase * 3))
        }
        let box = screen.frame
        keeper.draw(moment) { ConcertLine($1, stage: stage, box: box) }
    }
}

@MainActor
private final class ConcertLine: SceneLineView {
    let layer = CALayer()
    private let line: SceneLine, stage: SceneStage, flow: SceneFlow, tint: NSColor
    private var words: [(sharp: CALayer, glow: CALayer)] = []

    init(_ line: SceneLine, stage: SceneStage, box: CGRect) {
        (self.line, self.stage) = (line, stage)
        tint = StarArt.lifted(stage.palette.primary)
        flow = SceneFlow(line.words.map { $0.text.uppercased() }, weight: .black, design: stage.design, in: box.insetBy(dx: box.width * 0.045, dy: box.height * 0.09), largest: box.height * 0.6 * stage.textScale, mostRows: 5)
    }

    func makeNext() -> Bool {
        guard words.count < flow.centers.count else { return false }
        let index = words.count, scale = stage.scale, text = line.words[index].text.uppercased()
        let sharp = CALayer(picture: SceneText.picture(text, font: flow.font, color: .white, softness: 0, scale: scale)?.sharp, scale: scale, center: flow.centers[index])
        let glow = CALayer(picture: SceneText.picture(text, font: flow.font, color: tint, softness: flow.font.pointSize * 0.14, scale: scale * 0.35)?.soft, scale: scale * 0.35, center: flow.centers[index])
        [glow, sharp].forEach(layer.addSublayer)
        words.append((sharp, glow))
        return true
    }

    func draw(_ moment: SceneMoment, life: LineLife) {
        for (index, word) in words.enumerated() {
            let part = line.words[index], sung = Ease.span(moment.time, from: part.start - 0.04, lasting: 0.12), after = Ease.span(moment.time, from: part.end, lasting: 0.35)
            let pop = stage.reducesMotion ? 1 : 1 + 0.07 * sung * (1 - Ease.out(Ease.span(moment.time, from: part.start, lasting: 0.4)))
            // Words to come wait dimly, so the crowd can sing along.
            word.sharp.opacity = Float((0.17 + 0.83 * sung - 0.22 * after) * life.enter * (1 - life.leave))
            word.glow.opacity = Float((sung * (1 - after * 0.75)) * (0.75 + 0.25 * moment.beat) * (1 - life.leave))
            for piece in [word.sharp, word.glow] { piece.transform = CATransform3DMakeScale(pop, pop, 1) }
        }
    }
}
