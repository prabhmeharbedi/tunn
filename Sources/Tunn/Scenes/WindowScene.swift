import AppKit
import CoreImage

/// Huge letters are windows into the cover. When the line is over you fly through them into the picture.
@MainActor
final class WindowScene: LyricScene {
    let root = CALayer()
    private let flood = CALayer(), wordLayer = CALayer()
    private let keeper = SceneLineKeeper<WindowLine>()
    private var stage: SceneStage?, picture: CGImage?

    func prepare(_ stage: SceneStage) {
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        wordLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
        root.masksToBounds = true
        keeper.reset(stage, in: wordLayer)
        self.stage = stage
        picture = WindowPicture.make(stage)
        flood.contents = picture
        flood.contentsGravity = .resizeAspectFill
        flood.masksToBounds = true
        flood.frame = CGRect(origin: .zero, size: stage.size)
        root.addSublayer(flood)
        root.addSublayer(wordLayer)
    }

    func draw(_ moment: SceneMoment) {
        guard let stage else { return }
        let time = moment.time, lines = keeper.lines
        // The picture fills the screen between two lines, then the dark comes back.
        var amount = 0.0
        if let next = lines.firstIndex(where: { $0.start > time - 0.45 }), next > 0, !stage.reducesMotion, lines[next].start - lines[next - 1].end < 10 {
            let start = lines[next].start
            amount = Ease.inOut(Ease.span(time, from: start - 0.34, lasting: 0.18)) * (1 - Ease.inOut(Ease.span(time, from: start - 0.14, lasting: 0.55)))
        }
        flood.isHidden = amount <= 0
        flood.opacity = Float(amount)
        let near = stage.reducesMotion ? 1 : 1.12 + 0.05 * sin(time * 0.21)
        flood.transform = CATransform3DMakeScale(near, near, 1)
        keeper.draw(moment) { WindowLine($1, stage: stage, picture: picture) }
    }
}

@MainActor
private final class WindowLine: SceneLineView {
    let layer = CALayer()
    private let line: SceneLine, stage: SceneStage, flow: SceneFlow
    private let edges = CALayer(), view = CALayer(), art = CALayer(), holes = CALayer(), flashes = CALayer()
    private var words: [(edge: CALayer, hole: CALayer, flash: CALayer)] = []

    init(_ line: SceneLine, stage: SceneStage, picture: CGImage?) {
        (self.line, self.stage) = (line, stage)
        let whole = CGRect(origin: .zero, size: stage.size), area = stage.safeRect.insetBy(dx: stage.safeRect.width * 0.045, dy: stage.safeRect.height * 0.07)
        flow = SceneFlow(line.words.map { $0.text.uppercased() }, weight: .black, design: stage.design, in: area, largest: min(stage.size.width, stage.size.height) * 0.62 * stage.textScale)
        art.contents = picture
        art.contentsGravity = .resizeAspectFill
        for part in [layer, edges, view, art, holes, flashes] { part.frame = whole }
        view.addSublayer(art)
        view.mask = holes
        [edges, view, flashes].forEach(layer.addSublayer)
    }

    func makeNext() -> Bool {
        guard words.count < flow.centers.count else { return false }
        let index = words.count, text = line.words[index].text.uppercased(), center = flow.centers[index], scale = stage.scale
        let edge = CALayer(picture: SceneText.outline(text, font: flow.font, color: NSColor.white.withAlphaComponent(0.5), width: max(1, flow.font.pointSize * 0.008), scale: scale), scale: scale, center: center)
        let full = SceneText.picture(text, font: flow.font, color: .white, softness: 0, scale: scale)?.sharp
        let hole = CALayer(picture: full, scale: scale, center: center), flash = CALayer(picture: full, scale: scale, center: center)
        edges.addSublayer(edge)
        holes.addSublayer(hole)
        flashes.addSublayer(flash)
        words.append((edge, hole, flash))
        return true
    }

    func draw(_ moment: SceneMoment, life: LineLife) {
        let time = moment.time, isStill = stage.reducesMotion, size = stage.size
        let near = isStill ? 1 : 1.12 + 0.05 * sin(time * 0.21) + 0.012 * moment.bass
        art.transform = CATransform3DMakeScale(near, near, 1)
        for (index, word) in words.enumerated() {
            let sung = Ease.span(time, from: line.words[index].start - 0.03, lasting: 0.2), pop = isStill ? 1 : 0.94 + 0.06 * Ease.spring(Ease.span(time, from: line.words[index].start - 0.03, lasting: 0.5))
            word.hole.opacity = Float(sung)
            // Lights up white, then the picture shows through.
            word.flash.opacity = Float(sung * (1 - Ease.inOut(Ease.span(time, from: line.words[index].start + 0.05, lasting: 0.4))) * 0.95)
            word.edge.opacity = Float(life.enter * (1 - sung))
            for part in [word.hole, word.flash, word.edge] { part.transform = CATransform3DMakeScale(pop, pop, 1) }
        }
        let out = life.leave, fly = isStill ? 1 : 1 + pow(out, 3) * 11, target = flow.centers.last ?? CGPoint(x: size.width / 2, y: size.height / 2)
        // Everything grows around the last word, as if the camera went through it.
        var move = CATransform3DMakeTranslation((target.x - size.width / 2) * (1 - fly), (target.y - size.height / 2) * (1 - fly), 0)
        move = CATransform3DScale(move, fly, fly, 1)
        for part in [holes, edges, flashes] { part.transform = move }
        layer.opacity = Float(1 - Ease.span(out, from: 0.6, lasting: 0.4))
    }
}

/// The cover, bright enough that dark ones still make readable letters.
@MainActor
enum WindowPicture {
    static func make(_ stage: SceneStage) -> CGImage? {
        guard let cover = stage.cover?.full else { return gradient(stage) }
        let image = CIImage(cgImage: cover), context = CIContext(options: [.workingColorSpace: NSNull()])
        let light = light(of: cover)
        // Lifts the shadows most, so bright parts keep their detail.
        let better = image.applyingFilter("CIGammaAdjust", parameters: ["inputPower": light < 0.5 ? max(0.42, log(0.5) / log(max(0.02, light))) : 1])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.25, kCIInputContrastKey: 1.0, kCIInputBrightnessKey: 0.06])
        return context.createCGImage(better, from: image.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) ?? cover
    }

    /// 0 is black and 1 is white.
    static func light(of cover: CGImage) -> Double {
        let image = CIImage(cgImage: cover), average = image.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: image.extent)])
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: NSNull()]).render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return (0.3 * Double(pixel[0]) + 0.59 * Double(pixel[1]) + 0.11 * Double(pixel[2])) / 255
    }

    private static func gradient(_ stage: SceneStage) -> CGImage? {
        SceneText.draw(CGSize(width: 64, height: 64), scale: 1) { context in
            let colors = [stage.palette.primary, stage.palette.accent, stage.palette.secondary].map { StarArt.lifted($0).cgColor } as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: nil) else { return }
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 64, y: 64), options: [])
        }
    }
}
