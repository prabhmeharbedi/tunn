import AVFoundation
import AppKit
import MetalKit
import SwiftUI
import Testing
@testable import Tunn

private let snapshots = ProcessInfo.processInfo.environment["TUNN_SNAPSHOTS"].map { URL(fileURLWithPath: $0) }
private let song = TrackInfo(id: "film-test", title: "North Wind", artist: "Example Artist", album: "Demo",
                             duration: 200, artworkURL: nil, source: .spotify)

private func lines(_ entries: [(Double, String)]) -> [LyricLine] {
    entries.enumerated().map { LyricLine(id: $0, startTime: $1.0, endTime: $1.0 + 3, text: $1.1, words: []) }
}

private let verseAndChorus = lines([(12, "I walk along the river"), (40, "Take me back to the water"), (80, "Another quiet verse"),
                                    (120, "Take me back to the water"), (165, "The last line of the song")])

// MARK: - Choosing scenes

@Test func sceneChangesFadeFromTheirStart() {
    let film = SongFilm(scenes: [0, 50].map { FilmScene(start: $0, look: .liquid, energy: 0.5, seed: 0) })
    #expect(film.frame(at: 49.9) == .init(current: 0, next: 0, blend: 0))
    let middle = film.frame(at: 50 + SongFilm.crossfade / 2)
    #expect(middle.current == 0 && middle.next == 1 && abs(middle.blend - 0.5) < 0.001)
    #expect(film.frame(at: 60) == .init(current: 1, next: 1, blend: 0))
    #expect(film.frame(at: -1).current == 0)
}

@Test func filmIsStableAndFollowsLyrics() throws {
    let film = try #require(FilmDirector.film(for: song, lines: verseAndChorus))
    #expect(film == FilmDirector.film(for: song, lines: verseAndChorus))
    #expect(film.scenes.count >= 5 && film.scenes.contains { $0.start == 12 })
    let chorus = film.scenes.filter { $0.energy == 0.9 }
    #expect(chorus.count == 2 && chorus[0].look == chorus[1].look && chorus[0].seed == chorus[1].seed)
    #expect(film.scenes.filter { $0.energy != 0.9 }.allSatisfy { $0.look != chorus[0].look })
    #expect(FilmDirector.film(for: song, lines: [])?.scenes.isEmpty == false)
}

@Test func scenesAreNeverTooShortOrTooMany() throws {
    for duration in [5.0, 9, 31, 200, 3_000] {
        let close = lines(stride(from: 0.5, to: duration, by: 1.7).map { ($0, "Line \($0)") })
        let track = TrackInfo(id: "t", title: "T", artist: "A", album: "", duration: duration, artworkURL: nil, source: .spotify)
        let starts = try #require(FilmDirector.film(for: track, lines: close)).scenes.map(\.start)
        #expect(starts.first == 0 && starts.count <= SongFilm.maxScenes)
        #expect(zip(starts, starts.dropFirst() + [duration]).allSatisfy { $1 - $0 >= SongFilm.minSceneLength })
    }
    let empty = TrackInfo(id: "t", title: "T", artist: "A", album: "", duration: 0, artworkURL: nil, source: .spotify)
    #expect(FilmDirector.film(for: empty, lines: []) == nil)
}

// MARK: - Drawing

/// Covers that are hard to work with: pure white, pure black, and a busy one.
private func testCover(_ name: String) -> NSImage? {
    if name == "none" { return nil }
    return NSImage(size: NSSize(width: 600, height: 600), flipped: false) { rect in
        switch name {
        case "white": NSColor.white.setFill(); rect.fill()
        case "black": NSColor.black.setFill(); rect.fill()
        default:
            NSGradient(colors: [.systemOrange, .systemPink, .systemIndigo])?.draw(in: rect, angle: 60)
            NSColor.black.withAlphaComponent(0.8).setFill()
            NSBezierPath(ovalIn: NSRect(x: 180, y: 150, width: 240, height: 240)).fill()
            NSColor.systemYellow.setFill()
            NSBezierPath(ovalIn: NSRect(x: 330, y: 360, width: 130, height: 130)).fill()
            ("NORTH WIND" as NSString).draw(at: NSPoint(x: 60, y: 40), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 70), .foregroundColor: NSColor.white])
        }
        return true
    }
}

/// One at a time: compiling the same shader many times at once can leave every test thread waiting.
@Suite(.serialized) struct FilmDrawing {
    /// Checks that every look draws a real picture that lyrics can be read on. Set TUNN_SNAPSHOTS to a folder to save the frames,
    /// and TUNN_COVER to try a real cover.
    @Test(arguments: ["busy", "none", "white", "black"])
    func everyLookRenders(coverName: String) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = try #require(SongFilmRenderer(device: device))
        let real = ProcessInfo.processInfo.environment["TUNN_COVER"].flatMap { NSImage(contentsOfFile: $0) }
        #expect(renderer.setCover(coverName == "busy" ? real ?? testCover("busy") : testCover(coverName), palette: .default))
        let width = 1440, height = 603
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: SongFilmRenderer.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        for look in FilmLook.allCases {
            let film = SongFilm(scenes: [FilmScene(start: 0, look: look, energy: 0.7, seed: 0.37)])
            let texture = try #require(device.makeTexture(descriptor: descriptor))
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            var submitted: MTLCommandBuffer?
            renderer.draw(film, at: 9, time: 12, levels: .init(bass: 0.4, mids: 0.3, highs: 0.3, beat: 0.4), palette: .default,
                          size: CGSize(width: width, height: height), pass: pass) { submitted = $0 }
            let command = try #require(submitted)
            command.waitUntilCompleted()
            #expect(command.error == nil)
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            texture.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            let greens = stride(from: 1, to: pixels.count, by: 404).map { Double(pixels[$0]) }
            let mean = greens.reduce(0, +) / Double(greens.count)
            #expect(mean < 150, "\(look) on \(coverName) is too bright for white lyrics: \(mean)")
            #expect(mean > 12, "\(look) on \(coverName) is too dark: \(mean)")
            guard let snapshots else { continue }
            print("GPU ms", coverName, look, (command.gpuEndTime - command.gpuStartTime) * 1000, "mean", mean)
            let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
            let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            let image = try #require(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
            try FileManager.default.createDirectory(at: snapshots, withIntermediateDirectories: true)
            try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                .write(to: snapshots.appendingPathComponent("Film-\(coverName)-\(look).png"))
        }
    }

    /// Every look has to move forever without a visible cut. One frame that changes far more than its neighbors is a cut.
    @Test(arguments: FilmLook.allCases)
    func looksNeverJump(look: FilmLook) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = try #require(SongFilmRenderer(device: device))
        #expect(renderer.setCover(testCover("busy"), palette: .default))
        let width = 240, height = 100
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: SongFilmRenderer.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        for seed in [0.2, 0.8] {
            let film = SongFilm(scenes: [FilmScene(start: 0, look: look, energy: 0.9, seed: seed)])
            var last: [UInt8] = [], changes: [Double] = []
            for frame in 0..<500 {
                var submitted: MTLCommandBuffer?
                renderer.draw(film, at: 9, time: 180 + Float(frame) * 0.04, levels: .init(), palette: .default,
                              size: CGSize(width: width, height: height), pass: pass) { submitted = $0 }
                try #require(submitted).waitUntilCompleted()
                var pixels = [UInt8](repeating: 0, count: width * height * 4)
                texture.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
                if !last.isEmpty {
                    let sum = stride(from: 1, to: pixels.count, by: 4).reduce(0) { $0 + abs(Int(pixels[$1]) - Int(last[$1])) }
                    changes.append(Double(sum) / Double(width * height))
                }
                last = pixels
            }
            let usual = changes.sorted()[changes.count / 2], worst = changes.max() ?? 0
            #expect(worst < usual * 2.5 + 0.5, "\(look) jumps: usual change \(usual), worst \(worst)")
        }
    }
}

// MARK: - Saving as video

@Test func exportRanges() {
    #expect(SongFilmExporter.Format.wide.range(duration: 200, position: 90) == 0...200)
    #expect(SongFilmExporter.Format.reel.range(duration: 200, position: 90) == 90...120)
    #expect(SongFilmExporter.Format.reel.range(duration: 200, position: 195) == 170...200)
    #expect(SongFilmExporter.Format.reel.range(duration: 20, position: 5) == 0...20)
}

/// Set TUNN_SNAPSHOTS to a folder to keep the videos.
@Test(arguments: SongFilmExporter.Format.allCases)
func filmExportsPlayableVideo(format: SongFilmExporter.Format) async throws {
    guard MTLCreateSystemDefaultDevice() != nil else { return }
    let saved = snapshots
    let folder = (saved ?? FileManager.default.temporaryDirectory).appendingPathComponent("export-\(format.rawValue)-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { if saved == nil { try? FileManager.default.removeItem(at: folder) } }
    let url = folder.appendingPathComponent("film-\(format.rawValue).mp4")
    try Data("old".utf8).write(to: url)
    let film = try #require(FilmDirector.film(for: song, lines: []))
    let started = Date()
    try await SongFilmExporter.export(film, cover: nil, palette: .default, format: format, range: 60...64, to: url) { _ in }
    print("export \(format.rawValue): 4 s of video in \(Date().timeIntervalSince(started)) s")
    let asset = AVURLAsset(url: url)
    let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
    let size = try await track.load(.naturalSize)
    let length = try await asset.load(.duration).seconds
    #expect(Int(size.width) == format.size.width && Int(size.height) == format.size.height && abs(length - 4) < 0.1)

    // A cancelled export leaves the finished file alone and no partial file behind.
    let task = Task { try await SongFilmExporter.export(film, cover: nil, palette: .default, format: format, range: 0...200, to: url) { _ in } }
    try await Task.sleep(for: .milliseconds(300))
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    let kept = try await AVURLAsset(url: url).load(.duration).seconds
    #expect(abs(kept - 4) < 0.1)
    let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix(".") && $0.hasSuffix(".mp4") }
    #expect(leftovers.isEmpty)
}
