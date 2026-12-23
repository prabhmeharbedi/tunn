import AppKit
import Metal
import QuartzCore
import Testing
@testable import Tunn

/// Draws single frames of a scene without a window.
@MainActor
final class SceneRenderer {
    private let renderer: CARenderer
    private let texture: MTLTexture
    private let container = CALayer()
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let scene: LyricScene

    init(_ type: LyricScene.Type, stage: SceneStage, background: NSColor = .black) throws {
        let width = Int(stage.size.width * stage.scale), height = Int(stage.size.height * stage.scale)
        let device = try #require(MTLCreateSystemDefaultDevice())
        let look = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        look.usage = [.renderTarget, .shaderRead]
        look.storageMode = .shared
        texture = try #require(device.makeTexture(descriptor: look))
        renderer = CARenderer(mtlTexture: texture, options: [kCARendererColorSpace: Self.sRGB])
        scene = type.init()
        scene.root.isGeometryFlipped = true
        scene.root.frame = CGRect(origin: .zero, size: stage.size)
        container.frame = CGRect(x: 0, y: 0, width: width, height: height)
        container.backgroundColor = background.cgColor
        container.sublayerTransform = CATransform3DMakeScale(stage.scale, stage.scale, 1)
        scene.root.anchorPoint = .zero
        scene.root.position = .zero
        // The scale is applied around the middle of the container.
        container.anchorPoint = .zero
        container.position = .zero
        container.addSublayer(scene.root)
        renderer.layer = container
        renderer.bounds = container.bounds
        scene.prepare(stage)
    }

    func frame(_ moment: SceneMoment) throws -> CGImage {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scene.draw(moment)
        CATransaction.commit()
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        // The GPU may still be drawing.
        let queue = try #require(texture.device.makeCommandQueue())
        let wait = try #require(queue.makeCommandBuffer())
        wait.commit()
        wait.waitUntilCompleted()
        Thread.sleep(forTimeInterval: 0.02)
        let row = texture.width * 4
        var bytes = [UInt8](repeating: 0, count: row * texture.height)
        texture.getBytes(&bytes, bytesPerRow: row, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        let context = try #require(CGContext(
            data: &bytes, width: texture.width, height: texture.height, bitsPerComponent: 8, bytesPerRow: row,
            space: Self.sRGB,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        let picture = try #require(context.makeImage())
        // The texture's first row is the bottom of the picture.
        let size = CGSize(width: picture.width, height: picture.height)
        return try #require(SceneText.draw(size, scale: 1) { context in
            context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height))
            context.draw(picture, in: CGRect(origin: .zero, size: size))
        })
    }
}

private let environment = ProcessInfo.processInfo.environment

let sceneDemoLyrics = """
[00:01.00]City lights are calling out my name tonight
[00:04.20]I keep my heart wide open
[00:06.60]Stay
[00:08.40]ਤੇਰੇ ਬਿਨਾਂ ਜੀਣਾ ਨਹੀਂ ਮੈਨੂੰ
[00:11.40]Dancing in the rain until the morning finds us, baby don't let go
[00:16.00]मेरे साथ चलो
[00:18.50]Walking on the moon with you
[00:21.50]We never looked back at the fire
"""

@MainActor func sceneDemoStage(size: CGSize = CGSize(width: 1512, height: 982), scale: CGFloat = 1, cover: SceneCover? = nil) -> SceneStage {
    SceneStage(
        size: size, scale: scale, songID: "demo", title: "North Wind", artist: "Example Artist",
        lines: SceneLines.make(LyricsService.parseLRC(sceneDemoLyrics, totalDuration: 30).lines),
        palette: ScenePalette(AlbumPalette(primary: .init(red: 0.55, green: 0.30, blue: 0.98), secondary: .init(red: 0.98, green: 0.28, blue: 0.62),
                                           accent: .init(red: 1, green: 0.55, blue: 0.35), deep: .black)), cover: cover)
}

/// Pictures of a scene for checking by eye:
/// TUNN_SCENE=Drift TUNN_TIMES=1.2,1.5,2 TUNN_SNAPSHOTS=/folder [TUNN_COVER=/cover.jpg] [TUNN_SIZE=1512x982] swift test --filter sceneStills
@Test(.enabled(if: environment["TUNN_SCENE"] != nil && environment["TUNN_SNAPSHOTS"] != nil))
@MainActor func sceneStills() async throws {
    let name = environment["TUNN_SCENE"] ?? ""
    let match = LyricStyle.allCases.first { "\($0)".lowercased() == name.lowercased() }
    let style = try #require(match)
    let type = try #require(style.scene)
    let folder = URL(fileURLWithPath: try #require(environment["TUNN_SNAPSHOTS"]))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let size = (environment["TUNN_SIZE"] ?? "1512x982").split(separator: "x").compactMap { Double($0) }
    var cover: SceneCover?
    if let path = environment["TUNN_COVER"], let full = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
        cover = SceneCover(full: full, cutout: await CoverCutout.make(from: full))
    }
    let renderer = try SceneRenderer(type, stage: sceneDemoStage(size: CGSize(width: size[0], height: size[1]), cover: cover))
    let times = (environment["TUNN_TIMES"] ?? "1.3,1.8,2.6,3.6,4.4,5.4,6.8,9.6,13,17").split(separator: ",").compactMap { Double($0) }
    for time in times {
        // A beat twice a second, so the pictures show how a scene answers the music.
        let beat = pow(1 - (time * 2).truncatingRemainder(dividingBy: 1), 3)
        let picture = try renderer.frame(SceneMoment(time: time, beat: beat, bass: beat * 0.8, energy: 0.5))
        let data = try #require(NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:]))
        try data.write(to: folder.appendingPathComponent(String(format: "%@-%05.2f.png", name, time)))
    }
}
