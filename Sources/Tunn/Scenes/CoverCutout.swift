import CoreImage
import CoreImage.CIFilterBuiltins
import Vision

/// Lifts the person or thing in front of a cover off its background.
enum CoverCutout {
    /// A subject smaller than this is a detail, and a larger one leaves no room for words behind it.
    private static let usefulShare = 0.04...0.80
    private static let mostDoubt = 0.2
    static let context = CIContext(options: [
        .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        .workingFormat: CIFormat.RGBAh, .cacheIntermediates: false,
    ])

    /// The subject on a clear background, as large as the cover. Nil if nothing clearly stands in front.
    static func make(from cover: CGImage) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            let cutout = lift(cover)
            // The large pictures are made now as well, so the subject and the background change together.
            SceneCoverArt.makeNow(SceneCover(full: cover, cutout: cutout))
            return cutout
        }.value
    }

    private static func lift(_ cover: CGImage) -> CGImage? {
        guard cover.width > 32, cover.height > 32, let raw = foreground(cover) ?? person(cover) else { return nil }
        let picture = CIImage(cgImage: cover), frame = picture.extent
        let share = average(raw, over: frame)
        // Where the answer is "maybe" over a large part, the subject would look like torn paper.
        let doubt = average(levels(raw, from: 0.08, to: 0.12), over: frame) - average(levels(raw, from: 0.88, to: 0.92), over: frame)
        guard doubt < share * mostDoubt else { return nil }
        let mask = refine(raw, along: picture)
        guard usefulShare.contains(average(mask, over: frame)) else { return nil }
        // Pixels on the edge are half background. Taking their color from inside the subject removes the pale outline.
        let inside = levels(mask, from: 0.72, to: 0.98)
        let color = fill(picture, where: inside, step: frame.width / 400)
        let cut = color.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: frame), kCIInputMaskImageKey: mask,
        ])
        return context.createCGImage(cut, from: frame, format: .BGRA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    private static func foreground(_ cover: CGImage) -> CIImage? {
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: cover)
        guard (try? handler.perform([request])) != nil, let found = request.results?.first, !found.allInstances.isEmpty,
              let buffer = try? found.generateScaledMaskForImage(forInstances: found.allInstances, from: handler) else { return nil }
        return scaled(CIImage(cvPixelBuffer: buffer), to: cover)
    }

    private static func person(_ cover: CGImage) -> CIImage? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        guard (try? VNImageRequestHandler(cgImage: cover).perform([request])) != nil, let found = request.results?.first else { return nil }
        return scaled(CIImage(cvPixelBuffer: found.pixelBuffer), to: cover)
    }

    private static func scaled(_ mask: CIImage, to cover: CGImage) -> CIImage {
        let x = CGFloat(cover.width) / max(1, mask.extent.width), y = CGFloat(cover.height) / max(1, mask.extent.height)
        // The mask is one channel. Copy it to all of them.
        return mask.transformed(by: CGAffineTransform(scaleX: x, y: y)).applyingFilter("CIColorMatrix", parameters: [
            "inputGVector": CIVector(x: 1, y: 0, z: 0, w: 0), "inputBVector": CIVector(x: 1, y: 0, z: 0, w: 0),
        ])
    }

    /// Moves the edge of the mask to the edges in the picture, then pulls it in by a hair.
    private static func refine(_ mask: CIImage, along picture: CIImage) -> CIImage {
        let frame = picture.extent
        let guided = mask.clampedToExtent().applyingFilter("CIGuidedFilter", parameters: [
            "inputGuideImage": picture.clampedToExtent(), "inputRadius": max(2, frame.width / 260), "inputEpsilon": 0.0006,
        ]).cropped(to: frame)
        let usable = guided.extent.width >= frame.width ? guided : mask
        let smooth = usable.clampedToExtent().applyingGaussianBlur(sigma: frame.width / 1100).cropped(to: frame)
        return levels(smooth, from: 0.24, to: 0.80)
    }

    // MARK: Tools that the full-screen pictures use too

    /// Stretches brightness so `from` becomes black and `to` becomes white.
    static func levels(_ image: CIImage, from: CGFloat, to: CGFloat) -> CIImage {
        let gain = 1 / (to - from), bias = -from * gain
        return image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: gain, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: gain, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: gain, w: 0), "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0),
        ]).applyingFilter("CIColorClamp")
    }

    /// Keeps the picture where the mask is white and spreads its colors over the rest.
    static func fill(_ picture: CIImage, where mask: CIImage, step: CGFloat) -> CIImage {
        let frame = picture.extent, clear = CIImage(color: .clear).cropped(to: frame)
        let kept = picture.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: clear, kCIInputMaskImageKey: mask])
        // Blurring a picture with clear parts and stacking the results reaches further with every step.
        return [1, 3, 9, 27, 81].reduce(kept) { result, reach in
            let spread = kept.clampedToExtent().applyingGaussianBlur(sigma: step * CGFloat(reach)).cropped(to: frame)
            // Brings thin color back to full strength.
            let strong = (0..<3).reduce(spread) { image, _ in image.composited(over: image) }
            return result.composited(over: strong)
        }.composited(over: CIImage(color: .black).cropped(to: frame))
    }

    /// Average brightness from 0 to 1.
    static func average(_ image: CIImage, over frame: CGRect) -> Double {
        let mean = image.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: frame)])
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(mean, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8,
                       colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return (Double(pixel[0]) * 0.3 + Double(pixel[1]) * 0.59 + Double(pixel[2]) * 0.11) / 255
    }
}

/// Grading for pictures that fill the screen.
extension CoverCutout {
    static func enlarged(_ image: CGImage, to side: CGFloat) -> CIImage {
        let picture = CIImage(cgImage: image)
        let x = side / picture.extent.width, y = side / picture.extent.height
        return picture.clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: y, kCIInputAspectRatioKey: x / y])
            .cropped(to: CGRect(x: 0, y: 0, width: side, height: side))
    }

    /// A grey picture of how solid each point is.
    static func alpha(_ image: CIImage) -> CIImage {
        let fromAlpha = CIVector(x: 0, y: 0, z: 0, w: 1), none = CIVector(x: 0, y: 0, z: 0, w: 0)
        return image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": fromAlpha, "inputGVector": fromAlpha, "inputBVector": fromAlpha, "inputAVector": none,
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ])
    }

    /// Darker and a little greyer. A bright cover is turned down much more than a dark one, which may even gain some light.
    static func calm(_ image: CIImage, brightness: Double) -> CIImage {
        let gain = CGFloat((0.36 / max(0.05, brightness)).clamped(to: 0.4...1.12))
        // Turning a pale picture down makes it look grey, so it keeps more of its color.
        let color = gain < 0.8 ? 1.22 : 0.9
        return image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: color, kCIInputContrastKey: gain < 0.8 ? 1.14 : 1.04])
            // Cooler too, like a day scene that film makers turn into night. Dimmed cream would look like mud.
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: gain * (gain < 0.8 ? 0.78 : 1), y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: gain * (gain < 0.8 ? 0.93 : 1), z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: gain * (gain < 0.8 ? 1.24 : 1), w: 0),
            ])
    }

    static func crisp(_ image: CIImage, side: CGFloat) -> CIImage {
        let frame = image.extent
        return image.clampedToExtent()
            .applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: side * 0.02, kCIInputIntensityKey: 0.12])
            .applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: side * 0.0014, kCIInputIntensityKey: 0.2])
            .cropped(to: frame)
    }

    static func grain(_ image: CIImage, amount: CGFloat, frame: CGRect) -> CIImage {
        guard let noise = CIFilter(name: "CIRandomGenerator")?.outputImage else { return image }
        let grey = CIVector(x: amount, y: 0, z: 0, w: 0), none = CIVector(x: 0, y: 0, z: 0, w: 0)
        let film = noise.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": grey, "inputGVector": grey, "inputBVector": grey, "inputAVector": none,
            "inputBiasVector": CIVector(x: -amount / 2, y: -amount / 2, z: -amount / 2, w: 0),
        ]).applyingGaussianBlur(sigma: 0.6).cropped(to: frame)
        return film.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: image]).applyingFilter("CIColorClamp")
    }
}

/// Where the subject of a cover is, for finding room for words around it.
struct SubjectShape: Equatable {
    /// Around the subject. The cover goes from 0 to 1 and starts at the top left.
    let bounds: CGRect
    let touchesLeft: Bool, touchesRight: Bool, touchesTop: Bool, touchesBottom: Bool
    private static let side = 160
    /// Sums of the mask above and to the left of each cell, so any rectangle can be measured with four lookups.
    private let sums: [Float]

    init?(_ cutout: CGImage) {
        let n = Self.side
        var pixels = [UInt8](repeating: 0, count: n * n * 4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cutout, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return nil }
        let alpha = (0..<(n * n)).map { Float(pixels[$0 * 4 + 3]) / 255 }
        let columns = (0..<n).map { x in (0..<n).reduce(Float(0)) { $0 + alpha[$1 * n + x] } }
        let rows = (0..<n).map { y in alpha[(y * n)..<((y + 1) * n)].reduce(0, +) }
        let few = Float(n) * 0.02
        guard let left = columns.firstIndex(where: { $0 > few }), let right = columns.lastIndex(where: { $0 > few }),
              let top = rows.firstIndex(where: { $0 > few }), let bottom = rows.lastIndex(where: { $0 > few }) else { return nil }
        let cell = 1 / CGFloat(n), edge = Float(n) * 0.06
        bounds = CGRect(x: CGFloat(left) * cell, y: CGFloat(top) * cell, width: CGFloat(right - left + 1) * cell, height: CGFloat(bottom - top + 1) * cell)
        touchesLeft = columns[1] > edge
        touchesRight = columns[n - 2] > edge
        touchesTop = rows[1] > edge
        touchesBottom = rows[n - 2] > edge
        var sums = [Float](repeating: 0, count: (n + 1) * (n + 1))
        for y in 0..<n {
            var row: Float = 0
            for x in 0..<n {
                row += alpha[y * n + x]
                sums[(y + 1) * (n + 1) + x + 1] = sums[y * (n + 1) + x + 1] + row
            }
        }
        self.sums = sums
    }

    /// The share of a rectangle that the subject covers, in the same units as `bounds`.
    func coverage(_ rect: CGRect) -> Double {
        let n = Self.side
        func cell(_ value: CGFloat) -> Int { Int((value * CGFloat(n)).rounded()).clamped(to: 0...n) }
        let x0 = cell(rect.minX), x1 = cell(rect.maxX), y0 = cell(rect.minY), y1 = cell(rect.maxY)
        guard x1 > x0, y1 > y0 else { return 0 }
        func sum(_ x: Int, _ y: Int) -> Float { sums[y * (n + 1) + x] }
        let covered = Double(sum(x1, y1) - sum(x0, y1) - sum(x1, y0) + sum(x0, y0))
        return covered / max(1, Double(rect.width * rect.height) * Double(n * n))
    }
}

extension SubjectShape {
    /// The cover's place on the screen, and the edges where the subject has to dissolve.
    static func place(_ shape: SubjectShape?, on size: CGSize) -> (frame: CGRect, fades: Set<CGRectEdge>) {
        // A little more than the screen, for the moves of the camera.
        let over = min(size.width, size.height) * 0.03
        let isTall = size.width < size.height * 1.1
        // A picture that is subject from side to side fills the screen, or its cut edges would show.
        if let shape, !isTall, shape.bounds.width > 0.86 || (shape.touchesLeft && shape.touchesRight) {
            let side = size.width + over * 2
            // Its upper edge is what words can stand behind.
            let y = (size.height * 0.34 - shape.bounds.minY * side).clamped(to: (size.height + over - side)...(-over))
            return (CGRect(x: -over, y: y, width: side, height: side), [])
        }
        guard let shape else {
            let side = isTall ? max(size.width * 1.1, size.height * 0.78) : size.height * 1.3
            return (CGRect(x: (size.width - side) / 2, y: isTall ? (size.height - side) * 0.5 : (size.height - side) * 0.4, width: side, height: side), [])
        }
        let box = shape.bounds
        let side = isTall ? (size.width * 0.94 / box.width).clamped(to: (size.width * 1.08)...max(size.width * 1.08, size.height * 1.05))
            : (size.height * 0.9 / box.height).clamped(to: (size.height * 1.06)...(size.height * 1.3))
        let y = shape.touchesBottom || isTall || box.maxY > 0.9 ? size.height + over - side
            : (size.height * 0.55 - box.midY * side).clamped(to: (size.height + over - side)...(-over))
        var x = size.width * 0.5 - box.midX * side
        var fades = Set<CGRectEdge>()
        if isTall {
            x = x.clamped(to: (size.width + over - side)...max(size.width + over - side, -over))
            if shape.touchesTop, y > 0 { fades.insert(.minYEdge) }
        } else if shape.touchesRight != shape.touchesLeft {
            // The cut edge goes to the edge of the screen, where a cut looks natural.
            x = shape.touchesRight ? size.width + over - side : -over
        } else {
            // A wide subject steps aside so the words have a side of their own. A narrow one stays in the middle.
            if box.width * side > size.width * 0.34 { x = size.width * (box.midX >= 0.5 ? 0.66 : 0.34) - box.midX * side } else {
                // If it stands far to one side it stays there. Otherwise a lot of empty mirror would show on the other.
                let near = size.width * 0.06, far = size.width - side - near
                x = x.clamped(to: min(near, far)...max(near, far))
            }
        }
        return (CGRect(x: x, y: y, width: side, height: side), fades)
    }
}
