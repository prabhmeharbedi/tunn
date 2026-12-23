import AppKit

/// The word being sung stands in the middle, and its echo slides past in rows across the whole picture.
@MainActor
final class EchoScene: LyricScene {
    let root = CALayer()
    private let board = CALayer(), center = CALayer()
    private var stage: SceneStage?
    private var words: [SceneWord] = [], ends: [Double] = []
    private var views: [Int: EchoWord] = [:]

    func prepare(_ stage: SceneStage) {
        for layer in [board, center] {
            layer.sublayers?.forEach { $0.removeFromSuperlayer() }
            layer.bounds = CGRect(origin: .zero, size: stage.size)
            layer.position = CGPoint(x: stage.size.width / 2, y: stage.safeRect.midY)
            root.addSublayer(layer)
        }
        root.masksToBounds = true
        // The rows lean, the word itself stays straight and easy to read.
        board.transform = CATransform3DMakeRotation(-0.11, 0, 0, 1)
        views = [:]
        self.stage = stage
        words = stage.lines.flatMap(\.words)
        ends = words.indices.map { index in
            let next = index + 1 < words.count ? words[index + 1].start : .infinity
            return next - words[index].end > 6 ? words[index].end + 3 : next
        }
    }

    func draw(_ moment: SceneMoment) {
        guard let stage, stage.size.width > 4, stage.size.height > 4 else { return }
        let time = moment.time, now = words.lastIndex { $0.start - 0.05 <= time } ?? -1
        for key in views.keys where key < now - 1 || key > now + 1 { views.removeValue(forKey: key)?.remove() }
        for index in (now - 1)...(now + 1) where words.indices.contains(index) {
            if views[index] == nil {
                guard index <= now || words[index].start - time < 1 else { continue }
                views[index] = EchoWord(words[index], end: ends[index], turn: index, stage: stage, board: board, center: center)
            }
            views[index]?.draw(moment)
        }
    }
}

@MainActor
private final class EchoWord {
    private let word: SceneWord, end: Double, turn: Int, stage: SceneStage
    private let hero: CALayer, glow: CALayer
    private var rows: [(layer: CAReplicatorLayer, step: CGFloat, distance: Int)] = []

    init(_ word: SceneWord, end: Double, turn: Int, stage: SceneStage, board: CALayer, center: CALayer) {
        (self.word, self.end, self.turn, self.stage) = (word, end, turn, stage)
        let size = stage.size, text = word.text.uppercased(), scale = stage.scale, least = min(size.width, size.height)
        let sample = SceneText.font(size: 100, weight: .black, design: stage.design), wide = max(0.05, SceneText.width(text, font: sample) / 100)
        let font = SceneText.font(size: max(1, min(least * 0.34 * stage.textScale, stage.safeRect.width * 0.86 / wide)), weight: .black, design: stage.design)
        let picture = SceneText.picture(text, font: font, color: .white, softness: 0, scale: scale)
        let light = SceneText.picture(text, font: font, color: .white, softness: font.pointSize * 0.2, scale: scale * 0.3)
        hero = CALayer(picture: picture?.sharp, scale: scale)
        glow = CALayer(picture: light?.soft, scale: scale * 0.3)
        let colors = [stage.palette.primary, stage.palette.accent, stage.palette.secondary].map(StarArt.lifted)
        let high = least * 0.155, small = SceneText.font(size: high * 0.94, weight: .black, design: stage.design)
        let outline = SceneText.outline(text, font: small, color: .white, width: max(1, high * 0.026), scale: scale)
        let step = SceneText.width(text, font: small) + high * 0.42, reach = hypot(size.width, size.height)
        let count = Int(ceil(reach / step)) + 2, each = Int(ceil(reach / 2 / high))
        for row in -each...each {
            let layer = CAReplicatorLayer(), color = abs(row + turn) % colors.count
            let one = CALayer(picture: outline, scale: scale, center: CGPoint(x: step / 2, y: 0))
            layer.addSublayer(one)
            layer.instanceCount = count
            // One white picture for every color.
            layer.instanceColor = colors[color].cgColor
            layer.instanceTransform = CATransform3DMakeTranslation(step, 0, 0)
            layer.position = CGPoint(x: (size.width - reach) / 2, y: size.height / 2 + CGFloat(row) * high)
            board.addSublayer(layer)
            rows.append((layer, step, row))
        }
        for part in [glow, hero] { part.position = CGPoint(x: size.width / 2, y: size.height / 2); center.addSublayer(part) }
    }

    func remove() {
        rows.forEach { $0.layer.removeFromSuperlayer() }
        [hero, glow].forEach { $0.removeFromSuperlayer() }
    }

    func draw(_ moment: SceneMoment) {
        let time = moment.time, isStill = stage.reducesMotion, size = stage.size, reach = hypot(size.width, size.height), most = Double(rows.last?.distance ?? 1)
        for row in rows {
            // The echo leaves the middle and reaches the edge a moment later.
            let far = Double(abs(row.distance)), delay = far * 0.018
            let here = Ease.inOut(Ease.span(time, from: word.start - 0.02 + delay, lasting: 0.12)) * (1 - Ease.inOut(Ease.span(time, from: end - 0.1 + delay, lasting: 0.08)))
            let isUnderWord = 1 - 0.75 * exp(-pow(far / 1.25, 2)), fall = 1 - 0.62 * far / max(1, most)
            let kick = 1 - Ease.span(time, from: word.start + delay, lasting: 0.5)
            row.layer.isHidden = here <= 0
            row.layer.opacity = Float(here * (0.6 * fall + 0.4 * kick * fall) * isUnderWord)
            let way: CGFloat = row.distance % 2 == 0 ? 1 : -1, slide = isStill ? 0 : CGFloat(time * 46 + 40 * Ease.out(1 - kick)) * way * size.width / 1512
            let shift = (slide.truncatingRemainder(dividingBy: row.step) + row.step).truncatingRemainder(dividingBy: row.step)
            row.layer.position.x = (size.width - reach) / 2 - row.step + shift
        }
        let into = Ease.span(time, from: word.start - 0.03, lasting: 0.28), out = Ease.span(time, from: end - 0.08, lasting: 0.05)
        let near = isStill ? 1 : 1 + 0.35 * pow(1 - Ease.out(into), 2) + 0.02 * moment.beat
        for part in [hero, glow] {
            part.isHidden = into <= 0 || out >= 1
            part.transform = CATransform3DMakeScale(near, near, 1)
        }
        hero.opacity = Float(min(1, into * 6 + 0.15) * (1 - out))
        glow.opacity = Float((0.35 + 0.35 * moment.beat + 0.5 * (1 - into)) * min(1, into * 3) * (1 - out))
    }
}
