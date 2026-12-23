import AppKit
import CoreText

/// Pictures of words. Drawing text once and moving the picture is far cheaper than drawing it for every frame.
@MainActor
enum SceneText {
    struct Picture {
        let sharp: CGImage
        let soft: CGImage
        /// Size of the word itself, in points.
        let size: CGSize
        /// Clear room around the word on every side of both pictures, in points.
        let padding: CGFloat
        let isRightToLeft: Bool
    }

    private final class Box { let picture: Picture; init(_ picture: Picture) { self.picture = picture } }
    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.totalCostLimit = 96 * 1024 * 1024
        return cache
    }()

    static func font(size: CGFloat, weight: NSFont.Weight, design: NSFontDescriptor.SystemDesign, italic: Bool = false) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        var descriptor = base.fontDescriptor.withDesign(design) ?? base.fontDescriptor
        if italic { descriptor = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.italic)) }
        return NSFont(descriptor: descriptor, size: size) ?? base
    }

    static func width(_ text: String, font: NSFont) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(line(text, font: font, color: .white), nil, nil, nil))
    }

    /// - Parameter softness: blur of the soft picture, in points.
    static func picture(_ text: String, font: NSFont, color: NSColor, softness: CGFloat, scale: CGFloat) -> Picture? {
        let rgb = color.usingColorSpace(.sRGB) ?? .white
        let key = "\(text)|\(font.fontName)|\(font.pointSize)|\(rgb.redComponent),\(rgb.greenComponent),\(rgb.blueComponent),\(rgb.alphaComponent)|\(softness)|\(scale)" as NSString
        if let hit = cache.object(forKey: key) { return hit.picture }
        let line = line(text, font: font, color: rgb)
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        // Scripts with marks above and below need more room than the font says.
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let up = max(ascent, ink.maxY), down = max(descent, -ink.minY)
        let size = CGSize(width: max(1, width), height: up + down)
        let padding = ceil(softness * 2.6 + font.pointSize * 0.12)
        let origin = CGPoint(x: padding, y: padding + down)
        let canvas = CGSize(width: size.width + padding * 2, height: size.height + padding * 2)
        guard let sharp = draw(canvas, scale: scale, { context in
            context.textPosition = origin
            CTLineDraw(line, context)
        }), let soft = softness <= 0 ? sharp : draw(canvas, scale: scale, { context in
            // Only the shadow lands on the picture. The text is drawn outside it.
            let away = canvas.width * 2
            context.setShadow(offset: CGSize(width: away * scale, height: 0), blur: softness * 2 * scale, color: rgb.cgColor)
            context.textPosition = CGPoint(x: origin.x - away, y: origin.y)
            CTLineDraw(line, context)
        }) else { return nil }
        let isRightToLeft = (CTLineGetGlyphRuns(line) as? [CTRun])?.first.map { CTRunGetStatus($0).contains(.rightToLeft) } ?? false
        let picture = Picture(sharp: sharp, soft: soft, size: size, padding: padding, isRightToLeft: isRightToLeft)
        cache.setObject(Box(picture), forKey: key, cost: sharp.bytesPerRow * sharp.height * 2)
        return picture
    }

    /// An SF Symbol in one color.
    static func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight = .bold, color: NSColor, scale: CGFloat) -> CGImage? {
        let look = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
            .applying(.init(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look) else { return nil }
        return draw(image.size, scale: scale) { context in
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            image.draw(in: CGRect(origin: .zero, size: image.size))
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    static func draw(_ size: CGSize, scale: CGFloat, _ body: (CGContext) -> Void) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: max(1, Int(ceil(size.width * scale))), height: max(1, Int(ceil(size.height * scale))),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.scaleBy(x: scale, y: scale)
        body(context)
        return context.makeImage()
    }

    private static func line(_ text: String, font: NSFont, color: NSColor) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
    }
}

/// One word that appears out of a blur from its first letter to its last.
@MainActor
final class InkWord {
    let layer = CALayer()
    /// Size of the word without the room for its blur. `layer.bounds` is this size and its middle is the anchor.
    let size: CGSize

    private let sharp = CALayer(), soft = CALayer()
    private let sharpMask = CAGradientLayer(), softMask = CAGradientLayer()
    private let isRightToLeft: Bool
    private var shown = -1.0

    init?(_ text: String, font: NSFont, color: NSColor, softness: CGFloat? = nil, scale: CGFloat) {
        guard let picture = SceneText.picture(text, font: font, color: color, softness: softness ?? font.pointSize * 0.13, scale: scale) else { return nil }
        size = picture.size
        isRightToLeft = picture.isRightToLeft
        layer.bounds = CGRect(origin: .zero, size: size)
        let frame = layer.bounds.insetBy(dx: -picture.padding, dy: -picture.padding)
        for (part, image, mask) in [(soft, picture.soft, softMask), (sharp, picture.sharp, sharpMask)] {
            part.frame = frame
            part.contents = image
            part.contentsScale = scale
            mask.frame = part.bounds
            mask.startPoint = CGPoint(x: 0, y: 0.5)
            mask.endPoint = CGPoint(x: 1, y: 0.5)
            layer.addSublayer(part)
        }
        reveal(0)
    }

    /// - Parameter amount: 0 is not there yet, 1 is sharp from end to end.
    func reveal(_ amount: Double) {
        let amount = amount.clamped(to: 0...1)
        guard amount != shown else { return }
        shown = amount
        layer.isHidden = amount <= 0
        let isDone = amount >= 1
        soft.isHidden = isDone
        sharp.mask = isDone ? nil : sharpMask
        soft.mask = isDone ? nil : softMask
        guard amount > 0, !isDone else { return }
        // Both edges run past the end, so the last letter is fully sharp when the move is over.
        let edge = 0.34, front = amount * (1 + edge * 2)
        wipe(sharpMask, solidUntil: front - edge * 2, clearFrom: front - edge)
        wipe(softMask, solidUntil: front - edge, clearFrom: front)
        soft.opacity = Float(1 - Ease.inOut((amount - 0.7) / 0.3))
    }

    private func wipe(_ mask: CAGradientLayer, solidUntil: Double, clearFrom: Double) {
        let solid = NSColor.black.cgColor, clear = NSColor.clear.cgColor
        let from = NSNumber(value: isRightToLeft ? 1 - clearFrom : solidUntil), to = NSNumber(value: isRightToLeft ? 1 - solidUntil : clearFrom)
        mask.colors = isRightToLeft ? [clear, solid] : [solid, clear]
        mask.locations = [from, to]
    }
}
