import AppKit
import CoreText

/// Sets a whole line as large as it fits, over as many rows as that takes.
@MainActor
struct SceneFlow {
    let font: NSFont
    /// The middle of every word.
    let centers: [CGPoint]
    let sizes: [CGSize]

    static let empty = SceneFlow(font: .systemFont(ofSize: 10), centers: [], sizes: [])

    private init(font: NSFont, centers: [CGPoint], sizes: [CGSize]) {
        (self.font, self.centers, self.sizes) = (font, centers, sizes)
    }

    init(_ texts: [String], weight: NSFont.Weight, design: NSFontDescriptor.SystemDesign, in area: CGRect, largest: CGFloat, mostRows: Int = 7) {
        guard !texts.isEmpty, area.width > 4, area.height > 4, !area.isNull else { self = .empty; return }
        let sample = SceneText.font(size: 100, weight: weight, design: design)
        let widths = texts.map { max(0.05, SceneText.width($0, font: sample) / 100) }, space: CGFloat = 0.27
        let isTall = texts.contains { $0.unicodeScalars.contains { $0.value > 0x590 && $0.value < 0x2000 } }
        let tall: CGFloat = isTall ? 1.42 : 1.08
        var best: (size: CGFloat, rows: [[Int]]) = (0, [])
        for count in 1...min(texts.count, max(1, mostRows)) {
            let rows = Self.rows(widths, space: space, count: count)
            let widest = rows.map { Self.width($0, widths, space) }.max() ?? 1
            let size = min(largest, area.width / widest, area.height / (CGFloat(rows.count) * tall))
            if size > best.size * 1.02 { best = (size, rows) }
        }
        let size = max(1, best.size), high = size * tall
        let isBackwards = texts[0].unicodeScalars.contains { (0x590...0x8FF).contains($0.value) }
        var centers = [CGPoint](repeating: .zero, count: texts.count)
        for (row, words) in best.rows.enumerated() {
            let wide = Self.width(words, widths, space) * size
            var x = area.midX - wide / 2
            for index in isBackwards ? words.reversed() : words {
                centers[index] = CGPoint(x: x + widths[index] * size / 2, y: area.midY + (CGFloat(row) - CGFloat(best.rows.count - 1) / 2) * high)
                x += (widths[index] + space) * size
            }
        }
        self.init(font: SceneText.font(size: size, weight: weight, design: design), centers: centers, sizes: widths.map { CGSize(width: $0 * size, height: high) })
    }

    private static func width(_ row: [Int], _ widths: [CGFloat], _ space: CGFloat) -> CGFloat {
        row.reduce(0) { $0 + widths[$1] } + space * CGFloat(max(0, row.count - 1))
    }

    /// Breaks the line so that the longest row is as short as possible.
    private static func rows(_ widths: [CGFloat], space: CGFloat, count: Int) -> [[Int]] {
        func fill(_ limit: CGFloat) -> [[Int]] {
            var rows: [[Int]] = [[]], used: CGFloat = 0
            for (index, width) in widths.enumerated() {
                if let last = rows.last, !last.isEmpty, used + space + width > limit { rows.append([]); used = 0 }
                used += width + (used > 0 ? space : 0)
                rows[rows.count - 1].append(index)
            }
            return rows
        }
        var low = widths.max() ?? 0, high = widths.reduce(0, +) + space * CGFloat(widths.count) + 0.01
        for _ in 0..<16 {
            let middle = (low + high) / 2
            if fill(middle).count <= count { high = middle } else { low = middle }
        }
        return fill(high)
    }
}

/// How far a line has come in and gone out. The old line is gone before the new one is there.
struct LineLife {
    let enter: Double, leave: Double
    /// Lines come and go within this time around the start of the next one.
    static let early = 0.5

    init(_ lines: [SceneLine], _ index: Int, at time: Double) {
        let line = lines[index]
        enter = Ease.span(time, from: line.start - 0.2, lasting: 0.35)
        guard index + 1 < lines.count else {
            leave = 0
            return
        }
        let next = lines[index + 1].start, isLongBreak = next - line.end > 10
        leave = Ease.span(time, from: isLongBreak ? line.end + 7 : max(line.start + 0.05, next - Self.early), lasting: 0.34)
    }

    var isVisible: Bool { enter > 0 && leave < 1 }
}

/// One line on the screen. Its pictures are made one at a time, before they are needed.
@MainActor
protocol SceneLineView: AnyObject {
    var layer: CALayer { get }
    /// Returns false when everything is there.
    func makeNext() -> Bool
    func draw(_ moment: SceneMoment, life: LineLife)
}

/// Holds the views of the lines around the current one.
@MainActor
final class SceneLineKeeper<View: SceneLineView> {
    private(set) var lines: [SceneLine] = []
    private var views: [Int: View] = [:]
    private var parent: CALayer?

    func reset(_ stage: SceneStage, in parent: CALayer) {
        views.values.forEach { $0.layer.removeFromSuperlayer() }
        views = [:]
        self.parent = parent
        lines = Self.withOpening(stage)
    }

    func draw(_ moment: SceneMoment, make: (Int, SceneLine) -> View) {
        let current = lines.lastIndex { $0.start - LineLife.early <= moment.time } ?? 0
        let wanted = (current - 1)...(current + 1)
        for index in views.keys where !wanted.contains(index) { views.removeValue(forKey: index)?.layer.removeFromSuperlayer() }
        for index in wanted where lines.indices.contains(index) {
            let life = LineLife(lines, index, at: moment.time)
            guard life.isVisible else {
                views[index]?.layer.isHidden = true
                if index > current || moment.time < lines[index].start { prepareSoon(index, at: moment.time, make) }
                continue
            }
            let view = view(index, make)
            while view.makeNext() {}
            view.layer.isHidden = false
            view.draw(moment, life: life)
        }
    }

    private func prepareSoon(_ index: Int, at time: Double, _ make: (Int, SceneLine) -> View) {
        guard lines[index].start - time < 3 else { return }
        guard let view = views[index] else { return view(index, make).layer.isHidden = true }
        _ = view.makeNext()
    }

    private func view(_ index: Int, _ make: (Int, SceneLine) -> View) -> View {
        if let view = views[index] { return view }
        let view = make(index, lines[index])
        parent?.addSublayer(view.layer)
        views[index] = view
        return view
    }

    /// The title stands in until the first words are sung.
    private static func withOpening(_ stage: SceneStage) -> [SceneLine] {
        let lines = stage.lines.filter { !$0.words.isEmpty }, title = stage.title.split(separator: " ").prefix(8)
        let first = lines.first?.start ?? .infinity
        guard first > 3, !title.isEmpty else { return lines }
        let words = title.enumerated().map { SceneWord(text: String($1), start: 0.2 + Double($0) * 0.25, end: 0.45 + Double($0) * 0.25, symbol: nil) }
        return [SceneLine(start: 0.2, end: max(2, first - 1), words: words)] + lines
    }
}

extension SceneText {
    /// Only the edge of the letters.
    static func outline(_ text: String, font: NSFont, color: NSColor, width: CGFloat, scale: CGFloat) -> CGImage? {
        guard let shape = shape(text, font: font) else { return picture(text, font: font, color: color, softness: 0, scale: scale)?.sharp }
        return draw(shape.size, scale: scale) { context in
            context.addPath(shape.path)
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(width)
            context.setLineJoin(.round)
            context.strokePath()
        }
    }

    /// The shape of the letters inside the same room as `outline`. Nil for emoji and the like.
    static func shape(_ text: String, font: NSFont) -> (path: CGPath, size: CGSize)? {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        let (size, origin) = canvas(line, font: font), path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run), attributes = CTRunGetAttributes(run) as NSDictionary
            guard count > 0, let used = attributes[kCTFontAttributeName as String] else { continue }
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &places)
            for (glyph, place) in zip(glyphs, places) {
                guard let shape = CTFontCreatePathForGlyph(used as! CTFont, glyph, nil) else { continue }
                path.addPath(shape, transform: CGAffineTransform(translationX: origin.x + place.x, y: origin.y + place.y))
            }
        }
        // Some letters are drawn from parts that overlap. Only the outer edge is wanted.
        return path.isEmpty ? nil : (path.normalized(using: .winding), size)
    }

    /// Room for marks and thick edges. The word is in the middle, as in `picture`.
    private static func canvas(_ line: CTLine, font: NSFont) -> (CGSize, CGPoint) {
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil)), ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let up = max(ascent, ink.isNull ? 0 : ink.maxY), down = max(descent, ink.isNull ? 0 : -ink.minY), room = ceil(font.pointSize * 0.14)
        return (CGSize(width: max(1, width) + room * 2, height: up + down + room * 2), CGPoint(x: room, y: room + down))
    }
}

extension CALayer {
    /// A layer that shows one picture around its middle.
    convenience init(picture: CGImage?, scale: CGFloat, center: CGPoint = .zero) {
        self.init()
        contents = picture
        contentsScale = scale
        bounds = CGRect(x: 0, y: 0, width: CGFloat(picture?.width ?? 1) / scale, height: CGFloat(picture?.height ?? 1) / scale)
        position = center
    }
}
