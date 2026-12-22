import AppKit
import AVFoundation
import CoreVideo
import Metal

/// Renders a film to a silent MP4. Tunn has no copy of the song, so there is no sound to include.
struct SongFilmExporter {
    enum Format: String, CaseIterable, Identifiable {
        case wide, reel
        var id: String { rawValue }
        var size: (width: Int, height: Int) { self == .wide ? (1920, 1080) : (1080, 1920) }
        var label: String { self == .wide ? "Full video" : "30s vertical clip" }
        /// A clip starts wherever the song is now.
        func range(duration: Double, position: Double) -> ClosedRange<Double> {
            guard self == .reel else { return 0...duration }
            let start = min(max(0, position), max(0, duration - Self.clipLength))
            return start...min(duration, start + Self.clipLength)
        }
        private static let clipLength = 30.0
    }

    enum ExportError: LocalizedError {
        case noGraphics, writer(String)
        var errorDescription: String? {
            switch self {
            case .noGraphics: return "This Mac could not start the renderer."
            case .writer(let reason): return "The video could not be saved. \(reason)"
            }
        }
    }

    static let framesPerSecond = 30
    private static let playbackPace: Float = 0.75

    static func export(_ film: SongFilm, cover: NSImage?, palette: AlbumPalette, format: Format, range: ClosedRange<Double>, to url: URL,
                       progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = SongFilmRenderer(device: device),
              renderer.setCover(cover, palette: palette) else { throw ExportError.noGraphics }
        var textureCache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, device, nil, &textureCache)
        guard let textureCache else { throw ExportError.noGraphics }

        // Written beside the destination first, so a cancelled export never leaves a broken file or replaces a good one.
        let partial = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: partial) }
        let (width, height) = format.size
        let writer = try AVAssetWriter(outputURL: partial, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000]
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferMetalCompatibilityKey as String: true
        ])
        writer.add(input)
        func failure() -> ExportError { .writer(writer.error?.localizedDescription ?? "") }
        guard writer.startWriting() else { throw failure() }
        writer.startSession(atSourceTime: .zero)

        let total = max(1, Int((range.upperBound - range.lowerBound) * Double(framesPerSecond)))
        do {
            for index in 0..<total {
                try Task.checkCancellation()
                while !input.isReadyForMoreMediaData {
                    guard writer.status == .writing else { throw failure() }
                    try await Task.sleep(for: .milliseconds(4))
                }
                guard let pool = adaptor.pixelBufferPool else { throw failure() }
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
                var wrapped: CVMetalTexture?
                guard let buffer else { throw failure() }
                CVMetalTextureCacheCreateTextureFromImage(nil, textureCache, buffer, nil, SongFilmRenderer.pixelFormat, width, height, 0, &wrapped)
                guard let wrapped, let texture = CVMetalTextureGetTexture(wrapped) else { throw ExportError.noGraphics }

                let elapsed = Double(index) / Double(framesPerSecond)
                let position = range.lowerBound + elapsed
                await draw(film, palette: palette, renderer: renderer, texture: texture, position: position, size: CGSize(width: width, height: height))
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(framesPerSecond))) else {
                    throw failure()
                }
                if index % framesPerSecond == 0 { progress(Double(index) / Double(total)) }
            }
        } catch {
            writer.cancelWriting()
            throw error
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw failure() }
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: partial)
        } else {
            try FileManager.default.moveItem(at: partial, to: url)
        }
        progress(1)
    }

    private static func draw(_ film: SongFilm, palette: AlbumPalette, renderer: SongFilmRenderer, texture: MTLTexture, position: Double, size: CGSize) async {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        await withCheckedContinuation { done in
            var submitted = false
            renderer.draw(film, at: position, time: Float(position) * playbackPace, levels: .init(), palette: palette, size: size, pass: pass) { buffer in
                submitted = true
                buffer.addCompletedHandler { _ in done.resume() }
            }
            if !submitted { done.resume() }
        }
    }
}
