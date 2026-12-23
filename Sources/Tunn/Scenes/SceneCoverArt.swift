import AppKit
import CoreImage

/// Pictures made from a cover for a whole screen.
final class SceneCoverArt {
    /// The cover without its subject, darker, with edges that fade out. Square.
    let plate: CGImage
    /// The cover mirrored to all sides, more blurred and darker further out. See `surroundFrame`.
    let surround: CGImage
    let subject: CGImage?
    /// Black, soft, in the shape of the subject.
    let shadow: CGImage?
    /// White light on the edge of the subject.
    let rim: CGImage?
    let shape: SubjectShape?

    /// Where `surround` goes around a cover that fills 0 to 1.
    static let surroundFrame = CGRect(x: -2, y: -1, width: 5, height: 3)
    private static let surroundPixels: CGFloat = 640

    // MARK: Cache

    private static let lock = NSLock()
    private static var made: [(cover: SceneCover, art: SceneCoverArt)] = []
    private static var underway: [SceneCover] = []

    /// The pictures if they are ready. Otherwise work starts in the background and later calls return them.
    static func ready(for cover: SceneCover) -> SceneCoverArt? {
        if let art = stored(cover) { return art }
        let isNew = lock.withLock { () -> Bool in
            guard !underway.contains(cover) else { return false }
            underway.append(cover)
            return true
        }
        if isNew { DispatchQueue.global(qos: .userInitiated).async { makeNow(cover) } }
        return nil
    }

    /// Takes a few tenths of a second. Not for the main thread.
    static func makeNow(_ cover: SceneCover) {
        guard stored(cover) == nil else { return }
        let art = SceneCoverArt(cover)
        lock.withLock {
            underway.removeAll { $0 == cover }
            guard let art else { return }
            // Two covers, each with and without its cutout.
            made = made.suffix(3) + [(cover, art)]
        }
    }

    private static func stored(_ cover: SceneCover) -> SceneCoverArt? { lock.withLock { made.first { $0.cover == cover }?.art } }

    // MARK: Drawing

    private init?(_ cover: SceneCover) {
        guard cover.full.width > 0, cover.full.height > 0 else { return nil }
        // Larger than the cover, so sharpening and grain are finer than its own pixels.
        let side = CGFloat(max(cover.full.width, cover.full.height)).clamped(to: 1500...1900)
        let frame = CGRect(x: 0, y: 0, width: side, height: side)
        let full = CoverCutout.enlarged(cover.full, to: side)
        var subjectMask: CIImage?, hole = full
        if let cutout = cover.cutout {
            let mask = CoverCutout.alpha(CoverCutout.enlarged(cutout, to: side))
            subjectMask = CoverCutout.levels(mask, from: 0.16, to: 0.84)
            // Take away a little more than the subject, so none of its color is left behind.
            let away = mask.clampedToExtent().applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: side * 0.007])
                .applyingGaussianBlur(sigma: side * 0.004).cropped(to: frame)
            hole = CoverCutout.fill(full, where: away.applyingFilter("CIColorInvert"), step: side / 300)
        }
        shape = cover.cutout.flatMap(SubjectShape.init)

        let brightness = CoverCutout.average(hole, over: frame)
        let calm = CoverCutout.calm(hole, brightness: brightness)
        let soft = CIImage(color: .white).cropped(to: CGRect(x: side * 0.1, y: -side, width: side * 0.8, height: side * 1.9))
            .composited(over: CIImage(color: .black)).applyingGaussianBlur(sigma: side * 0.042).cropped(to: frame)
        let faded = CoverCutout.grain(CoverCutout.crisp(calm, side: side), amount: 0.05, frame: frame).applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: frame), kCIInputMaskImageKey: soft,
        ])
        guard let plate = Self.render(faded, frame), let small = Self.render(calm, frame),
              let withSubject = Self.render(CoverCutout.calm(full, brightness: brightness), frame),
              let surround = Self.surround(small, withSubject, shape) else { return nil }
        self.plate = plate
        self.surround = surround

        guard let mask = subjectMask, let cutout = cover.cutout else { subject = nil; shadow = nil; rim = nil; return }
        let clear = CIImage(color: .clear).cropped(to: frame)
        // The cutout has clean colors at its edges. Spread them out so enlarging cannot bring the old background back.
        let color = CoverCutout.fill(CoverCutout.enlarged(cutout, to: side), where: CoverCutout.levels(mask, from: 0.6, to: 1), step: side / 500)
        let rich = CoverCutout.grain(CoverCutout.crisp(color, side: side), amount: 0.045, frame: frame)
        subject = Self.render(rich.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: clear, kCIInputMaskImageKey: mask]), frame)
        shadow = Self.shadow(mask, side: side)
        rim = Self.rim(mask, side: side)
    }

    private static func shadow(_ mask: CIImage, side: CGFloat) -> CGImage? {
        let frame = mask.extent, wide = mask.clampedToExtent()
        let near = wide.applyingGaussianBlur(sigma: side * 0.012), far = wide.applyingGaussianBlur(sigma: side * 0.045)
        let both = near.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: far, kCIInputTimeKey: 0.6]).cropped(to: frame)
        return tinted(.black, by: both, scale: 0.3)
    }

    private static func rim(_ mask: CIImage, side: CGFloat) -> CGImage? {
        let inner = mask.clampedToExtent().applyingGaussianBlur(sigma: side * 0.009).cropped(to: mask.extent).applyingFilter("CIColorInvert")
        let edge = inner.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: mask])
        return tinted(.white, by: CoverCutout.levels(edge, from: 0.04, to: 0.55), scale: 0.6)
    }

    private static func tinted(_ color: CIColor, by mask: CIImage, scale: CGFloat) -> CGImage? {
        let frame = mask.extent
        let image = CIImage(color: color).cropped(to: frame).applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: frame), kCIInputMaskImageKey: mask,
        ])
        return render(image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)), CGRect(x: 0, y: 0, width: floor(frame.width * scale), height: floor(frame.height * scale)))
    }

    private static func render(_ image: CIImage, _ frame: CGRect) -> CGImage? {
        CoverCutout.context.createCGImage(image, from: frame.integral, format: .BGRA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    /// Mirrored neighbors on all sides. A subject that is cut off by the edge of the cover goes on into the mirror.
    private static func surround(_ plain: CGImage, _ withSubject: CGImage, _ shape: SubjectShape?) -> CGImage? {
        let unit = surroundPixels, area = surroundFrame
        guard let context = CGContext(data: nil, width: Int(area.width * unit), height: Int(area.height * unit), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .high
        for column in -2...2 {
            for row in -1...1 {
                let goesOn = row == 0 && ((column < 0 && shape?.touchesLeft == true) || (column > 0 && shape?.touchesRight == true))
                context.saveGState()
                context.translateBy(x: (CGFloat(column) - area.minX + 0.5) * unit, y: (CGFloat(row) - area.minY + 0.5) * unit)
                context.scaleBy(x: column.isMultiple(of: 2) ? 1 : -1, y: row.isMultiple(of: 2) ? 1 : -1)
                let tile = CGRect(x: -unit / 2, y: -unit / 2, width: unit, height: unit)
                context.clip(to: tile)
                // Many covers have a thin line around them. It must not show where the mirrors meet.
                context.draw(goesOn ? withSubject : plain, in: tile.insetBy(dx: -unit * 0.016, dy: -unit * 0.016))
                context.restoreGState()
            }
        }
        guard let tiled = context.makeImage() else { return nil }
        let image = CIImage(cgImage: tiled), wide = image.clampedToExtent()
        // Hardly blurred next to the cover, so its texture goes on, then softer and darker with every step away.
        let steps: [(blur: CGFloat, light: Double, reach: CGFloat)] = [(0.04, -0.7, 0.62), (0.014, -0.4, 0.38), (0.003, -0.1, 0.16)]
        let far = wide.applyingGaussianBlur(sigma: unit * 0.09).applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -1.2])
        let cover = CGRect(x: -area.minX * unit, y: -area.minY * unit, width: unit, height: unit)
        let result = steps.reduce(far) { outer, step in
            let inner = wide.applyingGaussianBlur(sigma: unit * step.blur).applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: step.light])
            let reach = CIImage(color: .white).cropped(to: cover.insetBy(dx: -unit * step.reach, dy: -unit * step.reach))
                .composited(over: CIImage(color: .black)).applyingGaussianBlur(sigma: unit * (0.05 + step.reach * 0.2))
            return inner.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: outer, kCIInputMaskImageKey: reach])
        }
        return render(CoverCutout.grain(result, amount: 0.05, frame: image.extent), image.extent)
    }
}

/// Finds room for a few huge words, so the subject hides a little of them but never too much.
/// Works on any thread.
struct DepthLayout {
    struct Spot { let word: Int; let text: String; let font: NSFont; let center: CGPoint; let cap: CGFloat }
    struct Plan { let spots: [Spot]; let isInFront: Bool }
    /// A word measured at 100 points.
    private struct Measure {
        let text: String
        let width: CGFloat, top: CGFloat, bottom: CGFloat, up: CGFloat, down: CGFloat
        /// Where each letter starts and ends, as a share of the width, in reading order.
        let letters: [ClosedRange<CGFloat>]
        let isRightToLeft: Bool, isMinor: Bool
    }
    private struct Row { let words: Range<Int>; let size: CGFloat; let rect: CGRect; let baseline: CGFloat; let left: CGFloat }

    private let area: CGRect, cover: CGRect, shape: SubjectShape?
    private let stage: SceneStage
    private static let unit: CGFloat = 100, gap: CGFloat = 30, depthBonus = 1.9
    /// Words that only hold a line together. They never outgrow the words that carry it.
    private static let minor = Set("a an the i to of in on at by my me is am are be was it its and or but so as if out up we he she you your our us they them for from with that this will im".split(separator: " ").map { $0.uppercased() })

    init(stage: SceneStage, shape: SubjectShape?, cover: CGRect) {
        self.stage = stage
        self.shape = shape
        self.cover = cover
        let safe = stage.safeRect, side = min(safe.width, safe.height) * 0.06
        area = safe.insetBy(dx: max(side, safe.width * 0.035), dy: side)
    }

    func plan(_ words: [String], seed: String) -> Plan {
        guard !words.isEmpty, area.width > 4, area.height > 4 else { return Plan(spots: [], isInFront: true) }
        var random = SceneRandom(seed)
        var best: (score: Double, rows: [Row], measures: [Measure], width: NSFont.Width)?
        let isLatin = !words.contains { $0.unicodeScalars.contains { $0.value > 0x024F && !(0x2000...0x206F).contains($0.value) } }
        let widths: [NSFont.Width] = isLatin && stage.design == .default ? [.compressed, .condensed, .standard, .expanded] : [.standard]
        let slots = self.slots()
        for width in widths {
            let measures = words.map { measure($0, width) }
            for breaks in 0..<(1 << min(5, words.count - 1)) {
                let rows = Self.rows(words.count, breaks)
                guard rows.count <= 4 else { continue }
                for slot in slots {
                    for size in [1.0, 0.85, 0.72, 0.6] {
                        for place in [0.0, 0.25, 0.5, 0.75, 1.0] {
                            let set = set(rows, measures, in: slot.rect, align: slot.align, size: size, place: place)
                            let luck = random.next(0.94...1.06)
                            guard let score = score(set, measures, above: (best?.score ?? 0) / luck) else { continue }
                            let total = score * luck
                            if total > best?.score ?? -1 { best = (total, set, measures, width) }
                        }
                    }
                }
            }
        }
        if let best { return Plan(spots: spots(best.rows, best.measures, best.width), isInFront: shape == nil) }
        // No room beside or above the subject. The words go in front of it, low on the screen.
        let measures = words.map { measure($0, .condensed) }
        let rows = set(Self.rows(words.count, 0), measures, in: area, align: 0.5, size: 0.8, place: 1)
        return Plan(spots: spots(rows, measures, .condensed), isInFront: true)
    }

    // MARK: Search

    /// Parts of the screen to try. Those next to the subject reach behind it by different amounts.
    private func slots() -> [(rect: CGRect, align: CGFloat)] {
        var found = [(area, CGFloat(0.5))]
        guard let shape else { return found }
        let box = shape.bounds, left = cover.minX + box.minX * cover.width, wide = box.width * cover.width
        for reach in [0.0, 0.12, 0.24, 0.36, 0.5, 0.7] {
            let end = min(area.maxX, left + wide * CGFloat(reach)), start = max(area.minX, left + wide * CGFloat(1 - reach))
            if end - area.minX > area.width * 0.2 { found.append((CGRect(x: area.minX, y: area.minY, width: end - area.minX, height: area.height), 0)) }
            if area.maxX - start > area.width * 0.2 { found.append((CGRect(x: start, y: area.minY, width: area.maxX - start, height: area.height), 1)) }
        }
        let top = cover.minY + box.minY * cover.height, tall = box.height * cover.height
        for reach in [0.0, 0.1, 0.2, 0.32] {
            let height = min(area.maxY, top + tall * CGFloat(reach)) - area.minY
            if height > area.height * 0.1 { found.append((CGRect(x: area.minX, y: area.minY, width: area.width, height: height), 0.5)) }
        }
        // Open corners that no edge of the subject leads to.
        if box.width > 0.7 {
            for left in [0.0, 0.25, 0.45, 0.6] {
                for height in [0.35, 0.55, 0.8] {
                    found.append((CGRect(x: area.minX + area.width * left, y: area.minY, width: area.width * (1 - left), height: area.height * height), 1))
                }
            }
        }
        return found
    }

    private static func rows(_ count: Int, _ breaks: Int) -> [Range<Int>] {
        var rows: [Range<Int>] = [], start = 0
        for index in 0..<count where index == count - 1 || (index < 5 && breaks & (1 << index) != 0) {
            rows.append(start..<(index + 1))
            start = index + 1
        }
        return rows
    }

    /// Every row is as wide as the slot allows, like type on a poster.
    private func set(_ rows: [Range<Int>], _ measures: [Measure], in slot: CGRect, align: CGFloat, size: Double, place: Double) -> [Row] {
        let tallest = area.height * 0.46 * min(1.2, stage.textScale)
        var sizes = rows.map { row -> (size: CGFloat, width: CGFloat, top: CGFloat, bottom: CGFloat) in
            let width = measures[row].map(\.width).reduce(0, +) + Self.gap * CGFloat(row.count - 1)
            let top = measures[row].map(\.top).max() ?? 70, bottom = measures[row].map(\.bottom).min() ?? 0
            return (min(slot.width / max(1, width), tallest / max(1, top - bottom)), width, top, bottom)
        }
        let lead = zip(rows, sizes).filter { !measures[$0.0].allSatisfy(\.isMinor) }.map(\.1.size).max() ?? .infinity
        sizes = zip(rows, sizes).map { row, item in
            measures[row].allSatisfy(\.isMinor) ? (min(item.size, lead), item.width, item.top, item.bottom) : item
        }
        let space = sizes.map { ($0.top - $0.bottom) * $0.size }.reduce(0, +) / CGFloat(max(1, rows.count)) * 0.17
        let tall = sizes.map { ($0.top - $0.bottom) * $0.size }.reduce(0, +) + space * CGFloat(rows.count - 1)
        let fit = min(1, slot.height / max(1, tall)) * CGFloat(size)
        var y = slot.minY + (slot.height - tall * fit) * CGFloat(place)
        return zip(rows, sizes).map { row, item in
            let scale = item.size * fit, width = item.width * scale, height = (item.top - item.bottom) * scale
            let rect = CGRect(x: slot.minX + (slot.width - width) * align, y: y, width: width, height: height)
            y += height + space * fit
            return Row(words: row, size: scale, rect: rect, baseline: rect.minY + item.top * scale, left: rect.minX)
        }
    }

    /// Big and mostly visible is good. Nil if a word would be hard to read.
    private func score(_ rows: [Row], _ measures: [Measure], above least: Double) -> Double? {
        let room = Double(area.width * area.height)
        let smallest = rows.map(\.rect.height).min() ?? 0
        // Small rows next to huge ones are fine, tiny ones are not.
        let tiny = 0.35 + 0.65 * Double(min(1, smallest / (area.height * 0.13)))
        // Most tries cannot win even if nothing is hidden. Looking at the mask is the slow part.
        let most = rows.map { Double($0.rect.width * $0.rect.height) }.reduce(0, +) / room
        guard pow(most, 0.6) * tiny * Self.depthBonus > least else { return nil }
        var ink = 0.0, depth = 0.0
        // An I with a whole row to itself looks forgotten.
        let lonely = rows.count > 1 && rows.contains { $0.words.count == 1 && measures[$0.words.lowerBound].letters.count == 1 } ? 0.6 : 1
        for row in rows {
            for (index, rect) in frames(row, measures) {
                let hidden = hidden(rect, letters: measures[index].letters)
                guard hidden <= Self.allowed(measures[index].letters.count) else { return nil }
                if hidden > 0.04 { depth = max(depth, min(1, hidden * 9)) }
                ink += Double(rect.width * rect.height) * (1 - hidden) * (measures[index].isMinor ? 0.45 : 1)
            }
        }
        return pow(ink / room, 0.6) * tiny * lonely * (1 + (Self.depthBonus - 1) * depth)
    }

    private static func allowed(_ letters: Int) -> Double {
        switch letters {
        case ...2: return 0.06
        case 3: return 0.13
        case 4...5: return 0.19
        default: return 0.27
        }
    }

    /// The share of a word that cannot be read. 1 if a letter is lost that the word needs.
    private func hidden(_ rect: CGRect, letters: [ClosedRange<CGFloat>]) -> Double {
        guard let shape, cover.width > 0 else { return 0 }
        let box = CGRect(x: (rect.minX - cover.minX) / cover.width, y: (rect.minY - cover.minY) / cover.height, width: rect.width / cover.width, height: rect.height / cover.height)
        let area = shape.coverage(box)
        guard area > 0.01 else { return 0 }
        let lost = letters.map { letter -> Double in
            let half = CGRect(x: box.minX + letter.lowerBound * box.width, y: box.minY, width: (letter.upperBound - letter.lowerBound) * box.width, height: box.height / 2)
            // People read the upper half of a letter.
            return shape.coverage(half) * 0.6 + shape.coverage(half.offsetBy(dx: 0, dy: half.height)) * 0.4
        }
        // NAME without its last strokes is NAMI, and without its first letter a word is a riddle.
        guard (lost.first ?? 0) < 0.25, (lost.last ?? 0) < 0.33, (lost.max() ?? 0) < (letters.count > 6 ? 0.66 : 0.55),
              lost.filter({ $0 > 0.3 }).count <= max(1, letters.count / 5) else { return 1 }
        return area
    }

    private func frames(_ row: Row, _ measures: [Measure]) -> [(Int, CGRect)] {
        var x = row.left
        return (measures.contains(where: \.isRightToLeft) ? Array(row.words.reversed()) : Array(row.words)).map { index in
            let item = measures[index]
            defer { x += (item.width + Self.gap) * row.size }
            return (index, CGRect(x: x, y: row.baseline - item.top * row.size, width: item.width * row.size, height: (item.top - item.bottom) * row.size))
        }
    }

    // MARK: Type

    private func spots(_ rows: [Row], _ measures: [Measure], _ width: NSFont.Width) -> [Spot] {
        rows.flatMap { row in
            frames(row, measures).map { index, rect in
                let item = measures[index]
                // The word's picture goes from the top of its line to the bottom, not only around its letters.
                let y = row.baseline + (item.down - item.up) / 2 * row.size
                return Spot(word: index, text: item.text, font: font(Self.unit * row.size, width), center: CGPoint(x: rect.midX, y: y), cap: rect.height)
            }
        }.sorted { $0.word < $1.word }
    }

    private func font(_ size: CGFloat, _ width: NSFont.Width) -> NSFont {
        stage.design == .default ? NSFont.systemFont(ofSize: size, weight: .heavy, width: width) : {
            let base = NSFont.systemFont(ofSize: size, weight: .heavy)
            return base.fontDescriptor.withDesign(stage.design).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        }()
    }

    private func measure(_ word: String, _ width: NSFont.Width) -> Measure {
        // Posters have no commas.
        let trimmed = word.trimmingCharacters(in: CharacterSet(charactersIn: ",.;:\"()").union(.whitespaces))
        let text = (trimmed.isEmpty ? word : trimmed).uppercased(), font = font(Self.unit, width)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let advance = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let isPlain = !text.unicodeScalars.contains { $0.value > 0x024F && !(0x2000...0x206F).contains($0.value) }
        return Measure(text: text, width: max(1, advance), top: isPlain ? font.capHeight : max(1, ink.maxY), bottom: isPlain ? 0 : min(0, ink.minY),
                       up: max(ascent, ink.maxY), down: max(descent, -ink.minY), letters: Self.letters(text, line, advance),
                       isRightToLeft: text.unicodeScalars.contains { (0x0590...0x08FF).contains($0.value) },
                       isMinor: Self.minor.contains(text.filter(\.isLetter)))
    }

    private static func letters(_ text: String, _ line: CTLine, _ width: CGFloat) -> [ClosedRange<CGFloat>] {
        text.indices.map { index in
            let end = text.index(after: index)
            let sides = [index, end].map { (CTLineGetOffsetForStringIndex(line, $0.utf16Offset(in: text), nil) / max(1, width)).clamped(to: 0...1) }
            return min(sides[0], sides[1])...max(sides[0], sides[1])
        }
    }
}
