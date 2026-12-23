import AppKit

/// Big words on a gentle wave. Each one comes out of a blur, and the line before it sinks back into one.
@MainActor
final class DriftScene: LyricScene {
    private struct Placed {
        let word: SceneWord
        let ink: InkWord
        let symbol: CALayer?
        let home: CGPoint
        let row: Int
        /// With its symbol and the gap after it.
        let width: CGFloat
    }
    private struct Block { let layer: CALayer; let words: [Placed]; let rows: Int; let rowHeight: CGFloat }

    let root = CALayer()
    private var stage: SceneStage?
    private var blocks: [Int: Block] = [:]
    private let leaving = 0.34

    func prepare(_ stage: SceneStage) {
        self.stage = stage
        blocks.values.forEach { $0.layer.removeFromSuperlayer() }
        blocks = [:]
    }

    func draw(_ moment: SceneMoment) {
        guard let stage else { return }
        let current = stage.lineIndex(at: moment.time)
        let wanted = current.map { Set([$0 - 1, $0, $0 + 1].filter(stage.lines.indices.contains)) } ?? Set(stage.lines.isEmpty ? [] : [0])
        for index in blocks.keys where !wanted.contains(index) { blocks.removeValue(forKey: index)?.layer.removeFromSuperlayer() }
        for index in wanted where blocks[index] == nil { blocks[index] = build(stage.lines[index], stage) }
        for (index, block) in blocks { pose(block, index: index, current: current, stage: stage, moment: moment) }
    }

    private func pose(_ block: Block, index: Int, current: Int?, stage: SceneStage, moment: SceneMoment) {
        guard let current, index <= current else { return block.layer.isHidden = true }
        let line = stage.lines[index], time = moment.time
        // The next line pushes this one out. After the last word of a verse it fades by itself.
        let nextStart = index + 1 < stage.lines.count ? stage.lines[index + 1].start : .infinity
        let goodbye = min(nextStart - 0.3, max(line.end, line.words.last?.end ?? line.end) + 1.6)
        let gone = Ease.inOut(Ease.span(time, from: goodbye, lasting: leaving))
        block.layer.isHidden = gone >= 1
        guard gone < 1 else { return }

        let sway = stage.reducesMotion ? 0 : 1.0
        let area = stage.safeRect
        // Rows move up as they fill, so the newest words stay in the middle.
        let row = block.words.last { $0.word.start <= time }?.row ?? 0
        let rowStart = block.words.first { $0.row == row }?.word.start ?? line.start
        let rise = Double(max(0, row - 1)) + (row == 0 ? 0 : Ease.out(Ease.span(time, from: rowStart - 0.1, lasting: 0.5)))
        let center = CGPoint(x: area.midX, y: area.midY - CGFloat(rise - (row == 0 ? 0 : 0.35)) * block.rowHeight - CGFloat(gone) * block.rowHeight * 0.9)
        let push = 1 + 0.03 * Ease.span(time, from: line.start, lasting: max(2, line.end - line.start)) + moment.beat * 0.012 * sway

        var tilt = CATransform3DIdentity
        tilt.m34 = -1 / 1400
        tilt = CATransform3DRotate(tilt, CGFloat(sin(time * 0.5) * 0.13 * sway), 0, 1, 0)
        tilt = CATransform3DRotate(tilt, CGFloat(cos(time * 0.37) * 0.07 * sway), 1, 0, 0)
        block.layer.position = center
        block.layer.sublayerTransform = CATransform3DScale(tilt, push, push, 1)
        block.layer.opacity = Float(1 - gone)

        // A row stays in the middle while its words arrive.
        let entrances = block.words.map { Self.entrance($0.word, at: time) }
        var missing: [Int: CGFloat] = [:]
        for (placed, entrance) in zip(block.words, entrances) { missing[placed.row, default: 0] += placed.width * CGFloat(1 - Ease.inOut(entrance)) }

        for (placed, entrance) in zip(block.words, entrances) {
            placed.ink.reveal(entrance)
            let landed = Ease.out(entrance)
            let wave = sin(Double(placed.home.x) / Double(max(1, stage.size.width)) * 5 + time * 1.3) * Double(block.rowHeight) * 0.07 * sway
            let isOldRow = placed.row < row
            let sunk = isOldRow ? Ease.inOut(Ease.span(time, from: rowStart, lasting: 0.5)) : 0
            let sung = Ease.inOut(Ease.span(time, from: placed.word.end, lasting: 0.6))
            let point = CGPoint(x: placed.home.x + (missing[placed.row] ?? 0) / 2 + CGFloat(1 - landed) * block.rowHeight * 0.18, y: placed.home.y + CGFloat(wave))
            placed.ink.layer.position = point
            placed.ink.layer.opacity = Float((1 - 0.22 * sung) * (1 - 0.62 * sunk))
            placed.ink.layer.transform = CATransform3DMakeRotation(CGFloat(cos(Double(placed.home.x) / 260 + time * 1.3) * 0.025 * sway), 0, 0, 1)
            if let symbol = placed.symbol {
                let pop = Ease.spring(Ease.span(time, from: placed.word.start + 0.12, lasting: 0.6))
                symbol.position = CGPoint(x: point.x + placed.ink.size.width / 2 + symbol.bounds.width * 0.72, y: point.y)
                symbol.opacity = placed.ink.layer.opacity * Float(min(1, pop * 2))
                symbol.transform = CATransform3DMakeScale(max(0.001, pop), max(0.001, pop), 1)
            }
        }
    }

    private func build(_ line: SceneLine, _ stage: SceneStage) -> Block {
        let area = stage.safeRect
        let isShort = line.words.map(\.text.count).reduce(0, +) < 14
        let size = min(area.width * 0.125, area.height * 0.21) * stage.textScale * (isShort ? 1.25 : 1)
        let font = SceneText.font(size: size, weight: .semibold, design: stage.design)
        let gap = size * 0.27, rowHeight = size * 1.28, limit = area.width * 0.8
        let layer = CALayer()
        layer.anchorPoint = .zero

        typealias Item = (word: SceneWord, ink: InkWord, symbol: CALayer?, width: CGFloat)
        let items: [Item] = line.words.compactMap { word in
            guard let ink = InkWord(word.text, font: Self.fitted(font, to: word.text, limit: limit), color: stage.palette.ink, scale: stage.scale) else { return nil }
            let symbol = word.symbol.flatMap { SceneText.symbol($0, size: size * 0.62, color: Self.tint(stage.palette), scale: stage.scale) }.map { image in
                let mark = CALayer()
                mark.contents = image
                mark.bounds = CGRect(x: 0, y: 0, width: CGFloat(image.width) / stage.scale, height: CGFloat(image.height) / stage.scale)
                return mark
            }
            return (word, ink, symbol, ink.size.width + (symbol.map { $0.bounds.width * 1.25 } ?? 0))
        }
        var rows: [[Item]] = [[]], width: CGFloat = 0
        for item in items {
            if width + item.width > limit, !(rows.last ?? []).isEmpty { rows.append([]); width = 0 }
            rows[rows.count - 1].append(item)
            width += item.width + gap
        }
        var random = SceneRandom(line.words.map(\.text).joined())
        let placed = rows.enumerated().flatMap { index, row -> [Placed] in
            let total = row.map(\.width).reduce(0, +) + gap * CGFloat(max(0, row.count - 1))
            var x = -total / 2 + (rows.count > 1 ? CGFloat(random.next(-0.05...0.05)) * area.width : 0)
            return row.map { item in
                defer { x += item.width + gap }
                return Placed(word: item.word, ink: item.ink, symbol: item.symbol,
                              home: CGPoint(x: x + item.ink.size.width / 2, y: CGFloat(index) * rowHeight), row: index, width: item.width + gap)
            }
        }
        for item in placed {
            layer.addSublayer(item.ink.layer)
            item.symbol.map(layer.addSublayer)
        }
        root.addSublayer(layer)
        return Block(layer: layer, words: placed, rows: rows.count, rowHeight: rowHeight)
    }

    private static func entrance(_ word: SceneWord, at time: Double) -> Double {
        Ease.span(time, from: word.start - 0.06, lasting: min(0.5, max(0.26, word.end - word.start)))
    }

    private static func fitted(_ font: NSFont, to text: String, limit: CGFloat) -> NSFont {
        let width = SceneText.width(text, font: font)
        return width <= limit ? font : NSFont(descriptor: font.fontDescriptor, size: font.pointSize * limit / width) ?? font
    }

    private static func tint(_ palette: ScenePalette) -> NSColor { palette.accent.blended(withFraction: 0.35, of: .white) ?? palette.ink }
}
