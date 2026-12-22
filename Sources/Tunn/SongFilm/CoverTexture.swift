import AppKit
import MetalKit
import SwiftUI

/// Prepares the album cover for the film shader. A song without a cover gets a picture in the album colors.
enum CoverTexture {
    private static let side = 512
    private static let darkest = 0.06

    static func make(_ cover: NSImage?, palette: AlbumPalette, device: MTLDevice) -> MTLTexture? {
        guard let image = square(cover, palette: palette) else { return nil }
        do {
            return try MTKTextureLoader(device: device).newTexture(cgImage: image, options: [
                .SRGB: false, .generateMipmaps: true,
                .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue)
            ])
        } catch {
            NSLog("Tunn: the album cover could not be loaded for Song Film: \(error)")
            return nil
        }
    }

    private static func square(_ cover: NSImage?, palette: AlbumPalette) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let length = CGFloat(side)
        if let image = cover?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let scale = length / CGFloat(min(image.width, image.height))
            let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: (length - size.width) / 2, y: (length - size.height) / 2, width: size.width, height: size.height))
            // An almost black cover has no colors of its own to show, so it gets the album colors as light.
            if brightness(of: context) < darkest {
                context.setBlendMode(.screen)
                drawColors(palette, in: context, space: space)
            }
        } else {
            drawColors(palette, in: context, space: space)
        }
        return context.makeImage()
    }

    /// The average brightness of a sample of the pixels, from 0 to 1.
    private static func brightness(of context: CGContext) -> Double {
        guard let data = context.data else { return 1 }
        let bytes = data.bindMemory(to: UInt8.self, capacity: context.bytesPerRow * context.height)
        let samples = stride(from: 0, to: context.height, by: 8).flatMap { y in
            stride(from: 0, to: context.width, by: 8).map { x -> Double in
                let pixel = bytes + y * context.bytesPerRow + x * 4
                return Double(pixel[0]) * 0.299 + Double(pixel[1]) * 0.587 + Double(pixel[2]) * 0.114
            }
        }
        return samples.reduce(0, +) / Double(max(samples.count, 1)) / 255
    }

    private static func drawColors(_ palette: AlbumPalette, in context: CGContext, space: CGColorSpace) {
        let length = CGFloat(side)
        context.setFillColor(NSColor(palette.deep).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: length, height: length))
        let spots: [(color: Color, x: CGFloat, y: CGFloat, radius: CGFloat)] = [
            (palette.primary, 0.25, 0.75, 0.6), (palette.secondary, 0.8, 0.6, 0.5), (palette.accent, 0.45, 0.2, 0.4)
        ]
        for spot in spots {
            let color = NSColor(spot.color)
            guard let gradient = CGGradient(colorsSpace: space, colors: [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray, locations: nil)
            else { continue }
            let center = CGPoint(x: spot.x * length, y: spot.y * length)
            context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: spot.radius * length, options: [])
        }
    }
}
