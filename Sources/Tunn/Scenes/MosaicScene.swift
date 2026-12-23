import AppKit

/// The cover is a wall of tiles that turn over to spell the words, like cards held up in a stadium.
@MainActor
final class MosaicScene: LyricScene {
    let root = CALayer()
    private let wall = CALayer(), gaps = CALayer()
    private var stage: SceneStage?, columns = 0, rows = 0
    private var cards: [Card] = []
    /// Colors of the cover, one per tile: dim behind the words and bright in them.
    private var dim: [SIMD3<Float>] = [], bright: [SIMD3<Float>] = [], order: [Float] = []
    private var shapes: [Int: [Float]] = [:]

    /// Words that are shown together, because one alone would be gone too fast.
    private struct Card { let texts: [String]; let start: Double; let end: Double }
    private static let turning = 0.42

    func prepare(_ stage: SceneStage) {
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        self.stage = stage
        shapes = [:]
        cards = Self.cards(stage)
        let size = stage.size, tile = max(2, min(size.width, size.height) / 58)
        columns = max(1, Int((size.width / tile).rounded()))
        rows = max(1, Int((size.height / tile).rounded()))
        makeColors(stage)
        for layer in [wall, gaps] { layer.frame = CGRect(origin: .zero, size: size); root.addSublayer(layer) }
        wall.magnificationFilter = .nearest
        gaps.contents = makeGaps(size, scale: stage.scale)
    }

    func draw(_ moment: SceneMoment) {
        guard let stage, !dim.isEmpty else { return }
        let time = moment.time, now = cards.lastIndex { $0.start <= time } ?? -1
        let new = shape(now), old = shape(now - 1)
        if cards.indices.contains(now + 1), cards[now + 1].start - time < 1 { _ = shape(now + 1) }
        for key in shapes.keys where key < now - 1 || key > now + 1 { shapes[key] = nil }
        let age = now >= 0 ? time - cards[now].start : 0
        let over = now >= 0 && now + 1 < cards.count && cards[now + 1].start - cards[now].end > 8 ? time - cards[now].end - 5 : -1
        var bytes = [UInt8](repeating: 255, count: columns * rows * 4)
        let isStill = stage.reducesMotion, beat = Float(isStill ? 0 : moment.beat), wave = Float(isStill ? 0 : 1)
        let ring = Float(age * 60)
        for row in 0..<rows {
            for column in 0..<columns {
                let index = row * columns + column
                // Each tile turns at its own moment. Halfway it is on its edge and dark.
                let turn = Float(age / Self.turning) * 1.7 - order[index] * 0.7
                let before = old?[index] ?? 0, after = new?[index] ?? 0, isTurning = before != after
                var lit = turn >= 0.5 ? after : before
                if over > 0 { lit *= max(0, 1 - Float(over)) }
                let edge: Float = isTurning && turn > 0 && turn < 1 ? abs(turn - 0.5) * 2 : 1
                let shimmer = 1 + wave * 0.16 * sin(Float(column) * 0.31 + Float(row) * 0.23 - Float(time) * 2.1)
                let x = Float(column) - Float(columns) / 2, y = Float(row) - Float(rows) / 2
                // A ripple runs out from the middle with every new word.
                let far = (x * x + y * y).squareRoot() - ring, ripple = wave * max(0, 1 - abs(far) / 5) * max(0, 1 - Float(age) * 1.1)
                let quiet = dim[index] * (shimmer + ripple * 1.8 + beat * 0.25)
                let color = (quiet + (bright[index] * (1 + beat * 0.08) - quiet) * lit) * (0.12 + 0.88 * edge) * 255
                bytes[index * 4] = UInt8(color.x.clamped(to: 0...255))
                bytes[index * 4 + 1] = UInt8(color.y.clamped(to: 0...255))
                bytes[index * 4 + 2] = UInt8(color.z.clamped(to: 0...255))
            }
        }
        wall.contents = image(bytes)
    }

    private func image(_ bytes: [UInt8]) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Which tiles belong to the letters, from 0 to 1.
    private func shape(_ index: Int) -> [Float]? {
        guard cards.indices.contains(index), let stage else { return nil }
        if let made = shapes[index] { return made }
        let tile = stage.size.width / CGFloat(columns), safe = stage.safeRect
        // One tile is one point here, with the origin at the top left.
        let area = CGRect(x: safe.minX / tile, y: safe.minY / tile, width: safe.width / tile, height: safe.height / tile).insetBy(dx: safe.width / tile * 0.055, dy: safe.height / tile * 0.07)
        let flow = SceneFlow(cards[index].texts, weight: .heavy, design: stage.design, in: area, largest: CGFloat(min(rows, columns)) * 0.62, mostRows: 4)
        let picture = SceneText.draw(CGSize(width: columns, height: rows), scale: 1) { context in
            for (text, center) in zip(cards[index].texts, flow.centers) {
                guard let word = SceneText.picture(text, font: flow.font, color: .white, softness: 0, scale: 1)?.sharp else { continue }
                context.draw(word, in: CGRect(x: (center.x - CGFloat(word.width) / 2).rounded(), y: (CGFloat(rows) - center.y - CGFloat(word.height) / 2).rounded(), width: CGFloat(word.width), height: CGFloat(word.height)))
            }
        }
        let made = Self.pixels(picture, columns, rows).map { (($0.w - 0.25) * 2).clamped(to: 0...1) }
        shapes[index] = made
        return made
    }

    private func makeColors(_ stage: SceneStage) {
        let count = columns * rows, picture = WindowPicture.make(stage)
        let small = SceneText.draw(CGSize(width: columns, height: rows), scale: 1) { context in
            guard let picture else { return }
            context.interpolationQuality = .high
            let ratio = max(CGFloat(columns) / CGFloat(picture.width), CGFloat(rows) / CGFloat(picture.height)), wide = CGFloat(picture.width) * ratio, high = CGFloat(picture.height) * ratio
            context.draw(picture, in: CGRect(x: (CGFloat(columns) - wide) / 2, y: (CGFloat(rows) - high) / 2, width: wide, height: high))
        }
        let colors = Self.pixels(small, columns, rows)
        var random = SceneRandom(stage.songID + "tiles")
        dim = colors.map { color in
            // Dark, but richer than the cover, so the wall never looks grey.
            let own = SIMD3(color.x, color.y, color.z), grey = SIMD3<Float>(repeating: own.sum() / 3)
            return (grey + (own - grey) * 2.1).clamped(lowerBound: .zero, upperBound: .one) * own.max() * (0.38 + 0.12 * Float(random.next()))
        }
        // Bright tiles are mostly white with a breath of the cover, so every word can be read.
        bright = colors.map { color in
            let own = SIMD3(color.x, color.y, color.z), most = max(0.05, own.max())
            return SIMD3(repeating: 0.70) + own / most * 0.30
        }
        order = (0..<count).map { index in
            let along = (Float(index % columns) / Float(columns) + Float(index / columns) / Float(rows) * 0.5) / 1.5
            return along * 0.75 + Float(random.next()) * 0.25
        }
    }

    private func makeGaps(_ size: CGSize, scale: CGFloat) -> CGImage? {
        let wide = size.width / CGFloat(columns), high = size.height / CGFloat(rows), gap = max(0.6, wide * 0.085)
        return SceneText.draw(size, scale: scale) { context in
            context.setFillColor(NSColor.black.cgColor)
            context.fill(CGRect(origin: .zero, size: size))
            context.setBlendMode(.clear)
            for row in 0..<rows {
                for column in 0..<columns {
                    let tile = CGRect(x: CGFloat(column) * wide, y: CGFloat(row) * high, width: wide, height: high).insetBy(dx: gap, dy: gap)
                    context.addPath(CGPath(roundedRect: tile, cornerWidth: min(tile.width, tile.height) * 0.22, cornerHeight: min(tile.width, tile.height) * 0.22, transform: nil))
                }
            }
            context.fillPath()
        }
    }

    private static func pixels(_ image: CGImage?, _ columns: Int, _ rows: Int) -> [SIMD4<Float>] {
        var bytes = [UInt8](repeating: 0, count: columns * rows * 4)
        if let image, let space = CGColorSpace(name: CGColorSpace.sRGB),
           let context = CGContext(data: &bytes, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
        }
        return (0..<(columns * rows)).map { SIMD4(Float(bytes[$0 * 4]), Float(bytes[$0 * 4 + 1]), Float(bytes[$0 * 4 + 2]), Float(bytes[$0 * 4 + 3])) / 255 }
    }

    /// Short words share a card until there is time to read them.
    private static func cards(_ stage: SceneStage) -> [Card] {
        stage.lines.flatMap { line -> [Card] in
            var cards: [Card] = [], held: [SceneWord] = []
            func close() {
                guard let first = held.first, let last = held.last else { return }
                cards.append(Card(texts: held.map { $0.text.uppercased() }, start: first.start - 0.12, end: last.end))
                held = []
            }
            for (index, word) in line.words.enumerated() {
                held.append(word)
                let next = index + 1 < line.words.count ? line.words[index + 1].start : .infinity
                if next - (held.first?.start ?? 0) >= 0.7 || held.count == 6 { close() }
            }
            close()
            return cards
        }
    }
}
