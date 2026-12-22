import AppKit
import SwiftUI

enum PaletteExtractor {
    static func extract(from image: NSImage) -> AlbumPalette {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return .default
        }

        let size = 32
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * size
        var rawData = [UInt8](repeating: 0, count: size * size * bytesPerPixel)

        guard let context = CGContext(
            data: &rawData,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .default
        }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        // 12 hue buckets weighted by vibrancy (saturation * balanced luminance)
        struct Bucket {
            var r: Double = 0
            var g: Double = 0
            var b: Double = 0
            var weight: Double = 0
        }

        var buckets = Array(repeating: Bucket(), count: 12)
        var avgR = 0.0, avgG = 0.0, avgB = 0.0
        var count = 0.0

        for i in stride(from: 0, to: rawData.count, by: 4) {
            let r = Double(rawData[i]) / 255.0
            let g = Double(rawData[i + 1]) / 255.0
            let b = Double(rawData[i + 2]) / 255.0

            avgR += r; avgG += g; avgB += b; count += 1

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let brightness = maxC
            let saturation = maxC > 0.001 ? delta / maxC : 0

            // Ignore near-black, pure-white, or washed-out beige/gray pixels so bold cover colors win
            guard brightness > 0.16, brightness < 0.96, saturation > 0.26 else { continue }

            var hue: Double = 0
            if delta > 0.001 {
                if maxC == r {
                    hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
                } else if maxC == g {
                    hue = ((b - r) / delta) + 2
                } else {
                    hue = ((r - g) / delta) + 4
                }
                hue /= 6.0
                if hue < 0 { hue += 1.0 }
            }

            let bucketIndex = min(11, Int(hue * 12.0))
            // Cube saturation so vivid reds/blues/golds beat large cream/beige paper areas
            let weight = (saturation * saturation * saturation) * (0.35 + 0.65 * brightness)
            buckets[bucketIndex].r += r * weight
            buckets[bucketIndex].g += g * weight
            buckets[bucketIndex].b += b * weight
            buckets[bucketIndex].weight += weight
        }

        let sorted = buckets.enumerated()
            .filter { $0.element.weight > 0.05 }
            .sorted { $0.element.weight > $1.element.weight }

        func vibrantHSB(_ b: Bucket, minSat: Double, minBri: Double, maxBri: Double, hueShift: Double = 0) -> Color {
            let r = min(1.0, b.r / b.weight)
            let g = min(1.0, b.g / b.weight)
            let bl = min(1.0, b.b / b.weight)
            let ns = NSColor(srgbRed: r, green: g, blue: bl, alpha: 1.0)
            var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
            ns.getHue(&h, saturation: &s, brightness: &br, alpha: &a)
            let nh = (Double(h) + hueShift).truncatingRemainder(dividingBy: 1.0)
            let finalH = nh < 0 ? nh + 1.0 : nh
            let finalS = max(minSat, min(0.92, Double(s) * 1.28))
            let finalB = max(minBri, min(maxBri, Double(br) * 1.18))
            return Color(hue: finalH, saturation: finalS, brightness: finalB)
        }

        let primary: Color
        let secondary: Color
        let accent: Color

        if let first = sorted.first {
            primary = vibrantHSB(first.element, minSat: 0.60, minBri: 0.64, maxBri: 0.90)
            let distant = sorted.dropFirst().first {
                let d = abs($0.offset - first.offset)
                return min(d, 12 - d) >= 2
            } ?? sorted.dropFirst().first

            if let dist = distant {
                secondary = vibrantHSB(dist.element, minSat: 0.56, minBri: 0.52, maxBri: 0.84)
            } else {
                secondary = vibrantHSB(first.element, minSat: 0.58, minBri: 0.54, maxBri: 0.82, hueShift: 0.14)
            }

            let third = sorted.dropFirst(2).first {
                let d1 = abs($0.offset - first.offset)
                return min(d1, 12 - d1) >= 3
            } ?? sorted.dropFirst(2).first
            if let th = third {
                accent = vibrantHSB(th.element, minSat: 0.68, minBri: 0.82, maxBri: 1.0)
            } else {
                accent = vibrantHSB(first.element, minSat: 0.70, minBri: 0.85, maxBri: 1.0, hueShift: -0.08)
            }
        } else {
            // Monochrome / minimal covers get a sleek obsidian + electric silver-indigo cinema palette
            primary = Color(hue: 0.62, saturation: 0.52, brightness: 0.78)
            secondary = Color(hue: 0.74, saturation: 0.48, brightness: 0.62)
            accent = Color(hue: 0.56, saturation: 0.35, brightness: 0.96)
        }

        let deep = Color(
            red: max(0.025, (count > 0 ? avgR / count : 0.06) * 0.14),
            green: max(0.025, (count > 0 ? avgG / count : 0.06) * 0.14),
            blue: max(0.038, (count > 0 ? avgB / count : 0.09) * 0.18)
        )

        return AlbumPalette(primary: primary, secondary: secondary, accent: accent, deep: deep)
    }

    static func roundedDockIcon(from artwork: NSImage) -> NSImage {
        let size = NSSize(width: 512, height: 512)
        let output = NSImage(size: size)
        output.lockFocus()

        let insetRect = NSRect(x: 34, y: 34, width: 444, height: 444)
        let path = NSBezierPath(roundedRect: insetRect, xRadius: 96, yRadius: 96)

        // Subtle macOS icon drop shadow
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        shadow.shadowBlurRadius = 18
        shadow.set()
        NSColor.black.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        path.addClip()
        artwork.draw(in: insetRect, from: .zero, operation: .sourceOver, fraction: 1.0)

        // Gloss rim
        NSColor.white.withAlphaComponent(0.22).setStroke()
        path.lineWidth = 4
        path.stroke()

        output.unlockFocus()
        return output
    }
}
