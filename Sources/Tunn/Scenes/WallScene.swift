import AppKit
import CoreText

/// Every line builds a gig poster printed in one ink: rows of very different sizes, justified to the edges, one word on a solid block.
/// The word being sung is white and turns into the ink once it is over. The camera always holds only what has been sung, as large
/// as it can, so there is never an empty half of a poster to look at.
@MainActor
final class WallScene: LyricScene {
    let root = CALayer()
    private var stage: SceneStage?
    private var sheets: [WallSheet] = []
    private var posters: [Int: WallPoster] = [:]
    private var drafts: [Int: WallJob] = [:]
    /// Posters are made this long before they are seen.
    private static let headStart = 4.0

    func prepare(_ stage: SceneStage) {
        self.stage = stage
        posters.values.forEach { $0.layer.removeFromSuperlayer() }
        drafts.values.forEach { $0.cancel() }
        (posters, drafts) = ([:], [:])
        sheets = WallSheet.all(for: stage)
        root.masksToBounds = true
    }

    func draw(_ moment: SceneMoment) {
        guard let stage, min(stage.safeRect.width, stage.safeRect.height) > 8 else { return }
        for (index, sheet) in sheets.enumerated() {
            let isNear = moment.time > sheet.enter - Self.headStart && moment.time < sheet.exit
            guard isNear else {
                posters[index]?.layer.removeFromSuperlayer()
                (posters[index], drafts[index]) = (nil, nil)
                continue
            }
            let isSeen = moment.time >= sheet.enter
            if posters[index] == nil { posters[index] = poster(sheet, index, stage, isNeeded: isSeen) }
            guard let poster = posters[index] else { continue }
            poster.layer.isHidden = !isSeen
            if isSeen { poster.draw(moment) }
        }
    }

    /// Nil while the poster is still being drawn in the background, unless it is needed now, as after a seek.
    private func poster(_ sheet: WallSheet, _ index: Int, _ stage: SceneStage, isNeeded: Bool) -> WallPoster? {
        let job = drafts[index] ?? {
            let plain = SceneText.font(size: 100, weight: .black, design: stage.design)
            return WallJob { WallDraft(sheet, number: index, stage: stage, plain: plain) }
        }()
        drafts[index] = job
        guard isNeeded || job.isDone, let draft = job.value() else { return nil }
        drafts[index] = nil
        let poster = WallPoster(sheet, draft: draft, stage: stage)
        root.addSublayer(poster.layer)
        return poster
    }
}

/// Text at this size takes several frames to draw, so it is drawn off the main thread.
private final class WallJob: @unchecked Sendable {
    private let group = DispatchGroup()
    private let lock = NSLock()
    private var draft: WallDraft?
    private var isCancelled = false

    init(_ work: @escaping () -> WallDraft) {
        DispatchQueue.global(qos: .userInitiated).async(group: group) {
            guard !self.lock.withLock({ self.isCancelled }) else { return }
            self.draft = work()
        }
    }

    /// Saves the work if it has not begun.
    func cancel() { lock.withLock { isCancelled = true } }

    var isDone: Bool { group.wait(timeout: .now()) == .success }
    func value() -> WallDraft? {
        group.wait()
        return draft
    }
}

/// When a poster arrives and leaves. A handover is one move that both posters share.
struct WallSheet {
    enum Move: Int, CaseIterable { case whip, shear, lift, through, split }

    let words: [SceneWord]
    /// How many words at the end are the artist's name, on the title poster.
    var credits = 0
    var enter: Double
    var settled: Double
    var leave = Double.infinity
    var exit = Double.infinity
    var arrival: Move?
    var departure = Move.whip

    static func all(for stage: SceneStage) -> [WallSheet] {
        var sheets = stage.lines.flatMap(pages).map { WallSheet(words: $0, enter: $0[0].start - 0.5, settled: $0[0].start) }
        if (sheets.first?.settled ?? .infinity) > 3, let title = title(stage) { sheets.insert(title, at: 0) }
        for index in sheets.indices.dropLast() {
            let next = sheets[index + 1].words[0].start, last = sheets[index].words.last?.start ?? next
            let leave = max(min(last + 0.14, next - 0.1), next - 0.3)
            sheets[index].leave = leave
            sheets[index].exit = leave + (next + 0.04 - leave).clamped(to: 0.14...0.34)
            sheets[index].departure = Move(rawValue: index % Move.allCases.count) ?? .whip
            sheets[index + 1].enter = leave
            sheets[index + 1].settled = sheets[index].exit
            sheets[index + 1].arrival = sheets[index].departure
        }
        return sheets
    }

    /// A long line becomes several posters, because many words on one would be small. Each has to stay up long enough to be read.
    private static func pages(_ line: SceneLine) -> [[SceneWord]] {
        let words = line.words
        guard let first = words.first, let last = words.last else { return [] }
        let count = min((words.count + 6) / 7, max(1, Int((last.end - first.start) / 1.1)))
        var pages: [[SceneWord]] = [], from = 0
        for page in 1..<max(1, count) {
            let ideal = Double(words.count * page) / Double(count)
            // Better to break after a comma, and never between "the" and its word.
            func price(_ place: Int) -> Double {
                let before = words[place - 1].text, plain = before.uppercased()
                return abs(Double(place) - ideal) + (before.last.map { ",.;:!?".contains($0) } == true ? -2.5 : 0) + (WallDraft.little.contains(plain) ? 1.6 : 0)
            }
            let places = (from + 2)..<max(from + 2, words.count - 1)
            guard let place = places.min(by: { price($0) < price($1) }) else { break }
            pages.append(Array(words[from..<place]))
            from = place
        }
        return pages + [Array(words[from...])]
    }

    /// The song's name is the poster before the first line, and the only one for a song without lyrics.
    private static func title(_ stage: SceneStage) -> WallSheet? {
        let name = stage.title.components(separatedBy: " (").first?.components(separatedBy: " - ").first ?? stage.title
        let title = name.split(separator: " ").prefix(8), artist = stage.artist.split(separator: " ").prefix(5)
        guard !title.isEmpty else { return nil }
        let words = (title + artist).enumerated().map { index, text in
            SceneWord(text: String(text), start: 0.2 + Double(index) * 0.22, end: 0.42 + Double(index) * 0.22, symbol: nil)
        }
        return WallSheet(words: words, credits: artist.count, enter: -0.5, settled: 0)
    }
}

/// Letters in the width that fits their place. The system font has nine widths, so nothing has to be stretched much.
struct WallLettering {
    let text: String
    let isRightToLeft: Bool
    private let cuts: [(font: NSFont, box: CGRect)]
    private static let widths: [CGFloat] = [-0.5, -0.4, -0.3, -0.2, -0.1, 0, 0.1, 0.2, 0.3]

    init(_ raw: String, design: NSFontDescriptor.SystemDesign, plain: NSFont) {
        let quiet = CharacterSet(charactersIn: ",.;:\"“”()[]…-–—।")
        let trimmed = raw.trimmingCharacters(in: quiet.union(.whitespaces))
        let text = (trimmed.isEmpty ? raw : trimmed).uppercased()
        self.text = text
        let isLatin = text.unicodeScalars.allSatisfy { $0.value < 0x250 || (0x2000...0x206F).contains($0.value) }
        let fonts = isLatin && design == .default
            ? Self.widths.map { NSFont.systemFont(ofSize: 100, weight: .black, width: .init(rawValue: $0)) }
            : [plain]
        cuts = fonts.map { font in
            let line = Self.line(text, font)
            var ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            // Emoji have no outlines.
            if ink.width < 1 || ink.height < 1 || ink.isInfinite || ink.isNull { ink = CTLineGetBoundsWithOptions(line, []) }
            // Capitals sit on one line. Tails and round letters hang over a little, as in print.
            if isLatin, ink.maxY > font.capHeight * 0.9, ink.maxY < font.capHeight * 1.1 {
                ink = CGRect(x: ink.minX, y: 0, width: ink.width, height: font.capHeight)
            }
            return (font, CGRect(x: ink.minX, y: ink.minY, width: max(4, ink.width), height: max(4, ink.height)))
        }
        let runs = CTLineGetGlyphRuns(Self.line(text, fonts[0])) as? [CTRun]
        isRightToLeft = runs?.first.map { CTRunGetStatus($0).contains(.rightToLeft) } ?? false
    }

    private static func line(_ text: String, _ font: NSFont) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white]))
    }

    private static func aspect(_ box: CGRect) -> CGFloat { box.width / box.height }
    /// Scripts with only one width have to give a little more. Any further and letters look pulled.
    private var stretch: CGFloat { cuts.count > 1 ? 1.1 : 1.24 }
    /// Width for a height of 1, from the narrowest letters to the widest.
    var narrowest: CGFloat { (cuts.map { Self.aspect($0.box) }.min() ?? 1) / stretch }
    var widest: CGFloat {
        // A very wide "I" is only a slab.
        text.count == 1 ? narrowest * 1.5 : (cuts.map { Self.aspect($0.box) }.max() ?? 1) * stretch
    }

    /// Like `SceneText.draw`, but free to run off the main thread.
    static func canvas(_ size: CGSize, scale: CGFloat, _ body: (CGContext) -> Void) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: max(1, Int(ceil(size.width * scale))), height: max(1, Int(ceil(size.height * scale))),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.scaleBy(x: scale, y: scale)
        body(context)
        return context.makeImage()
    }

    /// White letters exactly as large as `size`, with `bleed` around them.
    func picture(_ size: CGSize, bleed: CGFloat, color: NSColor, outline: CGFloat = 0, scale: CGFloat) -> CGImage? {
        let wanted = size.width / max(1, size.height)
        guard let cut = cuts.min(by: { abs(log(Self.aspect($0.box) / wanted)) < abs(log(Self.aspect($1.box) / wanted)) }) else { return nil }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: cut.font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ]))
        return Self.canvas(CGSize(width: size.width + bleed * 2, height: size.height + bleed * 2), scale: scale) { context in
            context.translateBy(x: bleed, y: bleed)
            context.scaleBy(x: size.width / cut.box.width, y: size.height / cut.box.height)
            context.setFillColor(color.cgColor)
            context.setStrokeColor(color.cgColor)
            context.setLineJoin(.round)
            context.setLineWidth(outline * 2 * cut.box.height / size.height)
            context.setTextDrawingMode(outline > 0 ? .stroke : .fill)
            context.textPosition = CGPoint(x: -cut.box.minX, y: -cut.box.minY)
            CTLineDraw(line, context)
            guard outline > 0 else { return }
            // Emptying the inside also hides where the parts of a letter cross.
            context.setBlendMode(.clear)
            context.setTextDrawingMode(.fill)
            context.textPosition = CGPoint(x: -cut.box.minX, y: -cut.box.minY)
            CTLineDraw(line, context)
        }
    }
}

/// Finds places for words so that they fill a rectangle, in reading order, with the important ones far larger.
struct WallPlan {
    struct Item {
        var narrowest, widest, share: CGFloat
        /// A picture stays beside its word.
        var isTied = false
    }
    /// What comes between two words.
    private enum Gap: Int { case beside, row, under }
    private struct Cell { var items: [Int]; var low, high: (slope: CGFloat, base: CGFloat) }

    private static let growth: CGFloat = 3
    let items: [Item], size: CGSize
    /// Between rows, and between words side by side.
    let gutter, gap: CGFloat
    private(set) var frames: [CGRect] = []
    private(set) var rows: [Int] = []
    private(set) var height: CGFloat = 0
    private var cost = CGFloat.infinity

    init(_ items: [Item], size: CGSize, gutter: CGFloat, gap: CGFloat, seed: String) {
        self.items = items
        self.size = size
        self.gutter = gutter
        self.gap = gap
        var random = SceneRandom(seed)
        // Starts from several random posters and keeps changing one gap for as long as that helps.
        for start in 0..<(items.count < 2 ? 1 : 7) {
            let likelyBreak = 0.25 + 0.08 * Double(start)
            var gaps = items.dropFirst().map { item -> Gap in item.isTied ? .beside : random.next() < likelyBreak ? .row : random.next() < 0.4 ? .under : .beside }
            var best = arranged(gaps)
            for _ in 0..<(gaps.isEmpty ? 0 : 30 + gaps.count * 9) {
                let place = Int(random.next(0...0.9999) * Double(gaps.count))
                guard !items[place + 1].isTied else { continue }
                let old = gaps[place]
                gaps[place] = Gap(rawValue: (old.rawValue + (random.next() < 0.5 ? 1 : 2)) % 3) ?? .row
                let next = arranged(gaps)
                if next.cost < best.cost { best = next } else { gaps[place] = old }
            }
            if best.cost < cost { (frames, rows, height, cost) = (best.frames, best.rows, best.height, best.cost) }
        }
    }

    private func arranged(_ gaps: [Gap]) -> (frames: [CGRect], rows: [Int], height: CGFloat, cost: CGFloat) {
        var table: [[[Int]]] = [[[0]]]
        for (index, gap) in gaps.enumerated() {
            let row = table.count - 1, cell = table[row].count - 1
            switch gap {
            case .row: table.append([[index + 1]])
            case .beside: table[row].append([index + 1])
            case .under: table[row][cell].append(index + 1)
            }
        }
        let cells = table.map { $0.map(cell) }
        let between = cells.map { row in CGFloat(row.count - 1) * gap }
        let least = zip(cells, between).map { row, gap in
            max(1, (size.width - gap - row.map(\.high.base).reduce(0, +)) / row.map(\.high.slope).reduce(0, +))
        }
        let most = zip(cells, between).map { row, gap in
            max(1, (size.width - gap - row.map(\.low.base).reduce(0, +)) / row.map(\.low.slope).reduce(0, +))
        }
        let wanted = table.map { row in row.joined().map { items[$0].share }.reduce(0, +) }
        let room = size.height - gutter * CGFloat(table.count - 1)
        var heights = Self.share(room, wanted: wanted, least: least, most: zip(least, most).map { max($0, $1) })
        let used = heights.reduce(0, +)
        let excess = max(0, used / max(1, room) - 1), lack = max(0, 1 - used / max(1, room))
        if excess > 0 { heights = heights.map { $0 * max(1, room) / used } }

        var frames = [CGRect](repeating: .zero, count: items.count), rows = [Int](repeating: 0, count: items.count), y: CGFloat = 0
        for (number, row) in cells.enumerated() {
            let height = heights[number]
            let low = row.map { max(1, $0.low.slope * height + $0.low.base) }, high = row.map { max(1, $0.high.slope * height + $0.high.base) }
            let widths = Self.share(size.width - gap * CGFloat(row.count - 1), wanted: row.map { $0.items.map { items[$0].share }.reduce(0, +) },
                                    least: low, most: zip(low, high).map { max($0, $1) })
            var x = max(0, (size.width - widths.reduce(0, +) - gap * CGFloat(row.count - 1)) / 2)
            for (cell, width) in zip(row, widths) {
                let tall = Self.share(height - gutter * CGFloat(cell.items.count - 1), wanted: cell.items.map { items[$0].share },
                                      least: cell.items.map { width / items[$0].widest }, most: cell.items.map { width / items[$0].narrowest })
                var top = y
                for (item, part) in zip(cell.items, tall) {
                    frames[item] = CGRect(x: x, y: top, width: width, height: part)
                    rows[item] = number
                    top += part + gutter
                }
                x += width + gap
            }
            y += height + gutter
        }
        return (frames, rows, y - gutter, price(frames, heights, table) + excess * 60 + lack * 25)
    }

    private func cell(_ members: [Int]) -> Cell {
        let base = -gutter * CGFloat(members.count - 1)
        let low = 1 / members.map { 1 / items[$0].narrowest }.reduce(0, +), high = 1 / members.map { 1 / items[$0].widest }.reduce(0, +)
        return Cell(items: members, low: (low, low * base), high: (high, high * base))
    }

    /// Low when every word has the area it deserves, nothing is too small to read, and rows differ.
    private func price(_ frames: [CGRect], _ heights: [CGFloat], _ table: [[[Int]]]) -> CGFloat {
        let shares = items.map(\.share).reduce(0, +), area = size.width * size.height
        var cost: CGFloat = 0
        for (item, frame) in zip(items, frames) {
            let miss = log(max(1, frame.width * frame.height) / area) - log(item.share / shares)
            cost += miss * miss * (0.4 + item.share / shares * 3)
            cost += max(0, 0.13 - frame.height / size.height) * 90
        }
        // The camera shows only what has been sung, so the words so far should have the shape of the whole picture, too.
        var sung = CGRect.null, inked: CGFloat = 0
        for frame in frames.dropLast() {
            sung = sung.union(frame)
            inked += frame.width * frame.height
            let span = max(sung.width / size.width, sung.height / size.height, 0.2)
            cost += max(0, 1 - inked / (span * span * area)) * Self.growth
        }
        for (a, b) in zip(heights, heights.dropFirst()) { cost += max(0, 0.6 - abs(log(a / b))) * 3 }
        for cell in table.joined() { cost += CGFloat(max(0, cell.count - 3)) * 3 }
        // A stack only looks like one beside something big.
        for row in table where row.count == 1 && row[0].count > 1 { cost += 4 }
        // Two stacks side by side can be read across, which mixes up the words.
        for row in table { cost += CGFloat(max(0, row.filter { $0.count > 1 }.count - 1)) * 14 }
        return cost / CGFloat(max(1, items.count)) * 4
    }

    /// Splits `total` as wanted, but keeps every part inside its limits.
    private static func share(_ total: CGFloat, wanted: [CGFloat], least: [CGFloat], most: [CGFloat]) -> [CGFloat] {
        func parts(_ k: CGFloat) -> [CGFloat] { wanted.indices.map { min(max(wanted[$0] * k, least[$0]), most[$0]) } }
        if least.reduce(0, +) >= total { return least }
        if most.reduce(0, +) <= total { return most }
        var low: CGFloat = 0, high: CGFloat = 1
        while parts(high).reduce(0, +) < total, high < 1e7 { high *= 4 }
        for _ in 0..<15 {
            let middle = (low + high) / 2
            if parts(middle).reduce(0, +) < total { low = middle } else { high = middle }
        }
        return parts(high)
    }
}

/// A word's place on the poster, how it gets there, and its pictures.
struct WallTile {
    enum Entry { case rise, drop, fromLeft, fromRight, grow, widen }
    let word: Int
    let start, length: Double
    let frame, ink: CGRect
    let row: Int
    let entry: Entry
    let lettering: WallLettering
    var symbol: String?
    var block: CGColor?
    /// What the letters are drawn in, and what they turn into after they are sung.
    var color = NSColor.white
    var after: NSColor?
    var isEcho = false, isKey = false
    var face, printed: CGImage?

    /// Room around the letters for tails and round edges.
    var bleed: CGFloat { symbol == nil ? ceil(ink.height * 0.05) + 1 : 0 }

    mutating func drawPictures(scale: CGFloat, outline: CGFloat) {
        guard symbol == nil else { return }
        face = lettering.picture(ink.size, bleed: bleed, color: color, outline: isEcho ? outline : 0, scale: scale)
        guard let face, !isEcho, block == nil else { return }
        printed = after.flatMap { ink in
            WallLettering.canvas(CGSize(width: face.width, height: face.height), scale: 1) { context in
                let all = CGRect(x: 0, y: 0, width: face.width, height: face.height)
                context.draw(face, in: all)
                context.setBlendMode(.sourceIn)
                context.setFillColor(ink.cgColor)
                context.fill(all)
            }
        }
    }

}

/// Everything about a poster that takes time to work out: where each word goes, what it looks like, and what the camera sees.
struct WallDraft {
    /// `span` is how much of the poster is in the picture: 1 is all of it. Moving evenly between two spans keeps
    /// everything that is in both pictures in sight on the way.
    struct View { var span: CGFloat; var center: CGPoint }

    let area: CGRect, unit: CGFloat
    private(set) var tiles: [WallTile] = []
    private(set) var views: [View] = []
    private let sheet: WallSheet, stage: SceneStage, number: Int
    private static let closest: CGFloat = 4
    static let little: Set<String> = [
        "A", "AN", "THE", "AND", "OR", "BUT", "OF", "TO", "IN", "ON", "AT", "IS", "IT", "IT'S", "I", "I'M", "MY", "ME", "WE", "US", "YOU", "YOUR",
        "HE", "SHE", "HER", "HIS", "FOR", "WITH", "SO", "AS", "BE", "BY", "IF", "THAT", "THIS", "ARE", "AM", "WAS", "DO", "UP", "OUT", "FROM", "JUST", "TILL", "UNTIL"
    ]

    init(_ sheet: WallSheet, number: Int, stage: SceneStage, plain: NSFont) {
        (self.sheet, self.stage, self.number) = (sheet, stage, number)
        let safe = stage.safeRect, margin = min(safe.width, safe.height) * 0.05
        let fill = stage.textScale.clamped(to: 0.6...1)
        area = safe.insetBy(dx: margin + (safe.width - margin * 2) * (1 - fill) / 2, dy: margin + (safe.height - margin * 2) * (1 - fill) / 2)
        unit = min(area.width, area.height)
        tiles = makeTiles(plain)
        views = makeViews()
        drawPictures()
    }

    private mutating func drawPictures() {
        let views = views, scale = stage.scale, outline = max(0.75, unit * 0.0042)
        tiles.withUnsafeMutableBufferPointer { tiles in
            DispatchQueue.concurrentPerform(iterations: tiles.count) { index in
                // Words that are first seen close up need more detail.
                let zoom = views.indices.contains(tiles[index].word) ? 1 / views[tiles[index].word].span : 1
                let longest = max(tiles[index].ink.width, tiles[index].ink.height) * scale
                tiles[index].drawPictures(scale: scale * min(zoom, max(0.5, 3000 / max(1, longest))), outline: outline)
            }
        }
    }

    private func makeTiles(_ plain: NSFont) -> [WallTile] {
        let words = sheet.words, letters = words.map { WallLettering($0.text, design: stage.design, plain: plain) }
        let isSung = { (index: Int) in index < words.count - self.sheet.credits }
        let weights = zip(words, letters).enumerated().map { index, pair -> Double in
            let isLittle = !isSung(index) || Self.little.contains(pair.1.text.replacingOccurrences(of: "’", with: "'"))
            return (isLittle ? 0.13 : 1) * (0.7 + min(1.4, pair.0.end - pair.0.start)) * (0.65 + 0.07 * Double(min(8, pair.1.text.count)))
        }
        // A word with a picture, and one late in the line, carries more of the meaning.
        let pull = weights.enumerated().map { $1 * (words[$0].symbol == nil ? 1 : 1.35) * (1 + 0.25 * Double($0) / Double(weights.count)) }
        let key = pull.indices.max { pull[$0] < pull[$1] } ?? 0
        let pictured = words[key].symbol != nil ? key : pull.indices.filter { words[$0].symbol != nil }.max { pull[$0] < pull[$1] }
        let pad: CGFloat = 0.07, inks = [stage.palette.accent, stage.palette.secondary, stage.palette.primary]
        let color = Self.glowing(inks[number % inks.count])
        // Black on a block, an "I" is only a hole.
        let hasBlock = letters[key].narrowest > 0.4
        var items: [WallPlan.Item] = [], owners: [(word: Int, symbol: String?)] = []
        for (index, letter) in letters.enumerated() {
            let edge = index == key && hasBlock ? pad : 0
            items.append(.init(narrowest: letter.narrowest * (1 - edge * 2) + edge * 2, widest: letter.widest * (1 - edge * 2) + edge * 2,
                               share: CGFloat(pow(weights[index], 1.25) * (index == key ? 4 : 1))))
            owners.append((index, nil))
            if index == pictured, let symbol = words[index].symbol {
                items.append(.init(narrowest: 0.72, widest: 1.7, share: CGFloat(weights[index] * 0.7), isTied: true))
                owners.append((index, symbol))
            }
        }
        let gutter = unit * 0.02
        // A single held word starts as the whole poster. Then the camera steps back and finds it on a wall of its own echoes.
        let isHeld = words.count == 1 && words[0].end - words[0].start > 0.8
        let isRinged = isHeld && area.width > area.height && letters[key].narrowest < 3 && area.width / (letters[key].widest * (1 - pad * 2) + pad * 2) < area.height * 0.84
        let room = isRinged ? CGSize(width: area.width * 0.62, height: area.height * 0.56) : area.size
        let plan = WallPlan(items, size: room, gutter: gutter, gap: unit * 0.056, seed: words.map(\.text).joined(separator: " ") + "\(number)")
        let isMirrored = letters.filter(\.isRightToLeft).count * 2 > letters.count
        // Words that cannot fill the height are repeated above and below as outlines.
        let spare = room.height - plan.height, single = area.width / letters[key].widest
        let echoes = !isRinged && spare > area.height * 0.16 ? max(1, Int((spare / (single * 1.35 + gutter)).rounded())) : 0
        let above = echoes / 2, echoHeight = echoes > 0 ? spare / CGFloat(echoes) - gutter : 0
        let top = echoes > 0 ? CGFloat(above) * (echoHeight + gutter) : (area.height - plan.height) / 2, left = (area.width - room.width) / 2
        var random = SceneRandom(words.map(\.text).joined())

        var tiles = zip(owners, plan.frames).enumerated().map { index, place -> WallTile in
            let (owner, frame) = place, word = words[owner.word], isKey = owner.word == key
            var spot = frame.offsetBy(dx: left, dy: top)
            if isMirrored { spot.origin.x = area.width - spot.maxX }
            let isBlock = isKey && hasBlock || owner.symbol != nil
            let inner = isBlock ? spot.insetBy(dx: spot.height * pad, dy: spot.height * pad) : spot
            let lettering = letters[owner.word]
            let width = min(inner.width, inner.height * lettering.widest)
            let ink = owner.symbol == nil ? CGRect(x: inner.midX - width / 2, y: inner.minY, width: width, height: inner.height) : inner
            let isWide = spot.width > spot.height * 2.2
            let entry: WallTile.Entry = isKey ? .rise : random.next() < 0.4 ? (isWide ? .widen : .grow) : random.next() < 0.5 ? (isWide ? .rise : .fromLeft) : (isWide ? .drop : .fromRight)
            return WallTile(word: owner.word, start: word.start + (owner.symbol == nil ? 0 : 0.1),
                        length: ((word.end - word.start) * 0.9).clamped(to: 0.2...0.46), frame: spot, ink: ink, row: plan.rows[index] + above, entry: entry,
                        lettering: lettering, symbol: owner.symbol, block: isBlock ? color.cgColor : nil,
                        color: isBlock ? NSColor(white: 0.03, alpha: 1) : .white, after: isBlock ? nil : color, isKey: isKey)
        }
        func echo(_ frame: CGRect, row: Int, distance: Double, entry: WallTile.Entry) {
            tiles.append(WallTile(word: key, start: words[key].start + 0.09 * distance, length: 0.4, frame: frame, ink: frame,
                                  row: row, entry: entry, lettering: letters[key], color: color, isEcho: true))
        }
        let live = (plan.rows.max() ?? 0) + 1
        func echoRow(y: CGFloat, height: CGFloat, row: Int, distance: Int, entry: WallTile.Entry) {
            let gap = gutter + height * 0.12
            let across = min(9, max(1, Int((area.width + gap) / (height * letters[key].narrowest * 1.15 + gap))))
            let width = min((area.width + gap) / CGFloat(across) - gap, height * letters[key].widest)
            let start = (area.width - (width + gap) * CGFloat(across) + gap) / 2
            for column in 0..<across {
                echo(CGRect(x: start + (width + gap) * CGFloat(column), y: y, width: width, height: height),
                     row: row, distance: Double(distance) + Double(column) * 0.5, entry: entry)
            }
        }
        for number in 0..<echoes {
            let isAbove = number < above, distance = isAbove ? above - number : number - above + 1
            let y = isAbove ? CGFloat(number) * (echoHeight + gutter) : top + plan.height + gutter + CGFloat(number - above) * (echoHeight + gutter)
            echoRow(y: y, height: echoHeight, row: isAbove ? number : live + number, distance: distance, entry: isAbove ? .rise : .drop)
        }
        if isRinged, let middle = tiles.first(where: \.isKey)?.frame {
            let gap = gutter * 1.6, tall = middle.minY - gap, wide = middle.minX - gap
            echoRow(y: 0, height: tall, row: 0, distance: 2, entry: .rise)
            echoRow(y: middle.maxY + gap, height: tall, row: 0, distance: 2, entry: .drop)
            let fair = wide / sqrt(letters[key].narrowest * letters[key].widest)
            let count = max(1, min(6, Int(((middle.height + gap) / (fair + gap)).rounded())))
            let height = (middle.height + gap) / CGFloat(count) - gap, width = min(wide, height * letters[key].widest)
            for number in 0..<count {
                let y = middle.minY + CGFloat(number) * (height + gap), distance = 1 + Double(number) * 0.5
                echo(CGRect(x: 0, y: y, width: width, height: height), row: 0, distance: distance, entry: .fromRight)
                echo(CGRect(x: area.width - width, y: y, width: width, height: height), row: 0, distance: distance, entry: .fromLeft)
            }
        }
        // A single short word is too narrow for the poster, so it is repeated at both sides.
        let filled = tiles.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        if live == 1, echoes == 0, !isRinged, filled.width < area.width * 0.72 {
            let gap = gutter * 1.6, side = filled.minX, count = max(1, min(4, Int(side / (filled.height * letters[key].narrowest * 1.3 + gap))))
            let width = side / CGFloat(count) - gap
            for number in 0..<(width > 2 ? count : 0) {
                let x = CGFloat(number) * (width + gap), distance = Double(count - number)
                echo(CGRect(x: x, y: filled.minY, width: width, height: filled.height), row: 0, distance: distance, entry: .fromRight)
                echo(CGRect(x: area.width - x - width, y: filled.minY, width: width, height: filled.height), row: 0, distance: distance, entry: .fromLeft)
            }
        }
        return tiles
    }

    /// Palette colors can be dark or grey. On black an accent has to glow.
    private static func glowing(_ color: NSColor) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? .white
        let isGrey = rgb.saturationComponent < 0.12
        let bright = NSColor(hue: rgb.hueComponent, saturation: isGrey ? rgb.saturationComponent : rgb.saturationComponent.clamped(to: 0.45...0.8), brightness: 1, alpha: 1)
        let light = 0.21 * bright.redComponent + 0.72 * bright.greenComponent + 0.07 * bright.blueComponent
        return bright.blended(withFraction: max(0, 0.5 - light), of: .white) ?? bright
    }

    /// The camera holds everything sung so far as large as it can, and steps back as the poster grows.
    private func makeViews() -> [View] {
        let whole = View(span: 1, center: CGPoint(x: area.width / 2, y: area.height / 2))
        var sung = CGRect.null
        return sheet.words.indices.map { index in
            tiles.filter { $0.word == index && !$0.isEcho }.forEach { sung = sung.union($0.frame) }
            guard !stage.reducesMotion, !sung.isNull, sung.width > 0, sung.height > 0 else { return whole }
            return View(span: max(1 / Self.closest, sung.width / area.width, sung.height / area.height).clamped(to: 0...1), center: CGPoint(x: sung.midX, y: sung.midY))
        }
    }
}

/// One line's poster: every word's place is known from the start, and each lands in it when it is sung.
@MainActor
final class WallPoster {
    private struct Piece {
        let tile: WallTile
        let cell = CALayer(), face = CALayer(), printed = CALayer(), bar = CALayer()
    }

    let layer = CALayer()
    private let sheet: WallSheet, stage: SceneStage, area: CGRect, unit: CGFloat, views: [WallDraft.View]
    private let board = CALayer()
    private let rowLayers: [CALayer]
    private let pieces: [Piece]
    /// Each word's own tile, without its echoes and symbol.
    private let firsts: [Int: WallTile]
    private let hasEchoes: Bool

    init(_ sheet: WallSheet, draft: WallDraft, stage: SceneStage) {
        (self.sheet, self.stage, area, unit, views) = (sheet, stage, draft.area, draft.unit, draft.views)
        pieces = draft.tiles.map { Piece(tile: $0) }
        firsts = Dictionary(draft.tiles.filter { !$0.isEcho }.map { ($0.word, $0) }, uniquingKeysWith: { first, _ in first })
        hasEchoes = draft.tiles.contains(where: \.isEcho)
        rowLayers = (0...(draft.tiles.map(\.row).max() ?? 0)).map { _ in CALayer() }
        layer.frame = CGRect(origin: .zero, size: stage.size)
        board.bounds = CGRect(origin: .zero, size: area.size)
        board.position = CGPoint(x: area.midX, y: area.midY)
        layer.addSublayer(board)
        for row in rowLayers {
            row.frame = board.bounds
            board.addSublayer(row)
        }
        pieces.forEach(addLayers)
    }

    private func addLayers(_ piece: Piece) {
        let tile = piece.tile, bleed = tile.bleed
        piece.cell.frame = tile.frame.insetBy(dx: -unit * 0.008, dy: -unit * 0.008)
        let ink = tile.ink.offsetBy(dx: -piece.cell.frame.minX, dy: -piece.cell.frame.minY)
        piece.bar.frame = tile.frame.offsetBy(dx: -piece.cell.frame.minX, dy: -piece.cell.frame.minY)
        piece.bar.backgroundColor = tile.block
        piece.face.frame = ink.insetBy(dx: -bleed, dy: -bleed)
        piece.face.contents = tile.face
        if let symbol = tile.symbol {
            piece.face.contents = SceneText.symbol(symbol, size: min(ink.width, ink.height) * 0.8, weight: .black, color: tile.color, scale: stage.scale)
            piece.face.contentsGravity = .resizeAspect
        }
        piece.printed.frame = piece.face.frame
        piece.printed.contents = tile.printed
        if tile.block != nil { piece.cell.addSublayer(piece.bar) }
        piece.cell.addSublayer(piece.face)
        if tile.printed != nil { piece.cell.addSublayer(piece.printed) }
        rowLayers[tile.row].addSublayer(piece.cell)
    }

    func draw(_ moment: SceneMoment) {
        let time = moment.time
        moveCamera(moment)
        pieces.forEach { draw($0, time) }
        handOver(time)
    }

    private func draw(_ piece: Piece, _ time: Double) {
        let tile = piece.tile
        let x = Ease.span(time, from: tile.start - 0.07, lasting: tile.length), isIn = x > 0
        piece.cell.isHidden = !isIn
        guard isIn else { return }
        piece.cell.masksToBounds = x < 1
        piece.cell.opacity = Float(brightness(tile, time))
        // A block sweeps in first and its word follows.
        let ink = tile.block == nil ? x : ((x - 0.14) / 0.86).clamped(to: 0...1)
        let go = 1 - pow(1 - ink, 4), away = CGFloat(1 - go)
        if tile.block != nil {
            let full = tile.frame.offsetBy(dx: -piece.cell.frame.minX, dy: -piece.cell.frame.minY)
            piece.bar.frame = CGRect(x: full.minX, y: full.minY, width: full.width * CGFloat(1 - pow(1 - min(1, x / 0.4), 4)), height: full.height)
        }
        var move = CATransform3DIdentity
        if !stage.reducesMotion {
            switch tile.entry {
            case .rise: move = CATransform3DMakeTranslation(0, piece.cell.bounds.height * away, 0)
            case .drop: move = CATransform3DMakeTranslation(0, -piece.cell.bounds.height * away, 0)
            case .fromLeft: move = CATransform3DMakeTranslation(-piece.cell.bounds.width * away, 0, 0)
            case .fromRight: move = CATransform3DMakeTranslation(piece.cell.bounds.width * away, 0, 0)
            // The letters stand up from the bottom of their row, or open out from the side they are read from.
            case .grow: move = CATransform3DScale(CATransform3DMakeTranslation(0, tile.ink.height * away / 2, 0), 1, max(0.01, 1 - away), 1)
            case .widen:
                let side: CGFloat = tile.lettering.isRightToLeft ? 1 : -1
                move = CATransform3DScale(CATransform3DMakeTranslation(tile.ink.width * away / 2 * side, 0, 0), max(0.01, 1 - away), 1, 1)
            }
        }
        piece.face.transform = move
        let printed = tile.printed == nil ? 0 : done(tile, time)
        piece.face.isHidden = printed >= 1
        piece.face.opacity = Float(stage.reducesMotion ? go : 1)
        piece.printed.isHidden = printed <= 0
        piece.printed.opacity = Float(printed)
        piece.printed.transform = move
    }

    /// The word being sung is white. The ink soaks in when the next one starts.
    private func done(_ tile: WallTile, _ time: Double) -> Double {
        guard tile.word + 1 < sheet.words.count else { return 0 }
        return Ease.inOut(Ease.span(time, from: sheet.words[tile.word + 1].start - 0.04, lasting: 0.26))
    }

    /// Posters that stay up through a long gap step back a little.
    private func brightness(_ tile: WallTile, _ time: Double) -> Double {
        let last = sheet.words[sheet.words.count - 1], rest = 1 - 0.2 * Ease.inOut(Ease.span(time, from: last.end + 3, lasting: 2))
        return tile.isEcho ? (0.8 + 0.2 * exp(-3 * max(0, time - tile.start))) * rest : rest
    }

    private func moveCamera(_ moment: SceneMoment) {
        guard var view = views.first, !stage.reducesMotion else { return }
        let time = moment.time, middle = CGPoint(x: area.width / 2, y: area.height / 2)
        var lean = CGPoint.zero, focus = middle, hit = 0.0
        for (index, word) in sheet.words.enumerated() {
            let x = Ease.span(time, from: word.start - 0.26, lasting: 0.44), step = CGFloat(1 - pow(1 - x, 3) * (1 + 3 * x))
            guard x > 0 else { break }
            if index > 0 {
                view.span += (views[index].span - views[index - 1].span) * step
                view.center.x += (views[index].center.x - views[index - 1].center.x) * step
                view.center.y += (views[index].center.y - views[index - 1].center.y) * step
            }
            guard let tile = firsts[index] else { continue }
            lean.x += (tile.frame.midX - focus.x) * step
            lean.y += (tile.frame.midY - focus.y) * step
            focus = CGPoint(x: tile.frame.midX, y: tile.frame.midY)
            let since = time - word.start - 0.04
            if since > 0 { hit += (tile.isKey ? 0.022 : 0.011) * exp(-8 * since) * (1 - exp(-45 * since)) }
        }
        if hasEchoes, let last = sheet.words.last {
            let back = CGFloat(Ease.inOut(Ease.span(time, from: last.start + 0.2, lasting: (last.end - last.start).clamped(to: 0.7...2.2))))
            view.span += (1 - view.span) * back
            view.center.x += (middle.x - view.center.x) * back
            view.center.y += (middle.y - view.center.y) * back
        }
        let zoom = 1 / max(0.1, view.span) * CGFloat(1 + min(0.025, hit) + moment.bass * 0.003)
        let sway = sin(time * 0.7) * 0.02
        var move = CATransform3DIdentity
        move.m34 = -1 / (max(area.width, area.height) * 1.5)
        // The poster tips towards the word that lands.
        move = CATransform3DRotate(move, lean.x / area.width * 0.15 + sway, 0, 1, 0)
        move = CATransform3DRotate(move, lean.y / area.height * 0.13, 1, 0, 0)
        move = CATransform3DScale(move, zoom, zoom, 1)
        board.transform = CATransform3DTranslate(move, middle.x - view.center.x, middle.y - view.center.y, 0)
    }

    /// Tears the last poster away and brings this one in. Both use the same clock, so they never cross.
    private func handOver(_ time: Double) {
        // The next poster fades in at the very end of a move it does not share, so that move has to be over by then.
        let isShared = sheet.departure == .whip || sheet.departure == .lift
        let out = pow(Ease.span(time, from: sheet.leave, lasting: (sheet.exit - sheet.leave) * (isShared ? 1 : 0.84)), 2.2)
        let into = Ease.span(time, from: sheet.enter, lasting: sheet.settled - sheet.enter)
        var opacity = 1.0, scale = 1.0, shift = CGPoint.zero
        let pushed = pow(into, 2.2) - 1, width = stage.size.width * 1.15, height = stage.size.height * 1.15
        if stage.reducesMotion {
            layer.opacity = Float(min(Ease.span(into, from: 0.55, lasting: 0.45), 1 - Ease.span(out, from: 0, lasting: 0.4)))
            return
        }
        switch sheet.arrival {
        case .whip: shift.x = -width * pushed
        case .lift: shift.y = -height * pushed
        default: opacity = Ease.span(into, from: 0.84, lasting: 0.16)
        }
        if out > 0 {
            switch sheet.departure {
            case .whip: shift.x = -width * out
            case .lift: shift.y = -height * out
            case .through: (scale, opacity) = (1 + 6 * out, 1 - Ease.span(out, from: 0.35, lasting: 0.6))
            case .shear, .split: break
            }
        }
        for (index, row) in rowLayers.enumerated() {
            let isFirst = sheet.departure == .shear ? index % 2 == 0 : index * 2 < rowLayers.count, way = CGFloat(isFirst ? -out : out)
            row.transform = sheet.departure == .shear ? CATransform3DMakeTranslation(way * width, 0, 0)
                : sheet.departure == .split ? CATransform3DMakeTranslation(0, way * height, 0) : CATransform3DIdentity
        }
        layer.opacity = Float(opacity)
        layer.transform = CATransform3DScale(CATransform3DMakeTranslation(shift.x, shift.y, 0), scale, scale, 1)
    }
}
