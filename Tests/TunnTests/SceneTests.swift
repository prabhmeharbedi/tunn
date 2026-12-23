import AppKit
import Testing
@testable import Tunn

private func line(_ start: Double, _ end: Double, _ words: [String]) -> SceneLine {
    let step = (end - start) / Double(max(1, words.count))
    return SceneLine(start: start, end: end, words: words.enumerated().map { index, text in
        SceneWord(text: text, start: start + Double(index) * step, end: start + Double(index + 1) * step, symbol: index == 1 ? "heart.fill" : nil)
    })
}

/// Everything a real song can throw at a scene.
@Suite @MainActor struct SceneTests {
    private static let hard = [
        line(0.5, 1, ["Hey"]),
        line(1, 3.4, (0..<20).map { "word\($0)" }),
        line(3.4, 5, ["Supercalifragilisticexpialidocious-and-then-some-more", "yes"]),
        line(5, 7, ["ਤੇਰੇ", "ਬਿਨਾਂ", "ਜੀਣਾ"]),
        line(7, 9, ["मेरे", "साथ", "चलो"]),
        line(9, 11, ["حبيبي", "يا", "نور"]),
        line(31, 33, ["After", "a", "long", "break"])
    ]
    private static let sizes = [CGSize(width: 1512, height: 982), CGSize(width: 1080, height: 1920), CGSize(width: 150, height: 54), CGSize(width: 3, height: 2)]

    private func stage(_ lines: [SceneLine], size: CGSize, cover: SceneCover? = nil, calm: Bool = false) -> SceneStage {
        SceneStage(size: size, scale: 1, songID: "test", title: "", artist: "", lines: lines, palette: ScenePalette(.default), cover: cover, reducesMotion: calm)
    }

    private func cover() throws -> SceneCover {
        let picture = SceneText.draw(CGSize(width: 300, height: 300), scale: 1) { context in
            context.setFillColor(NSColor.systemTeal.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
        }
        return SceneCover(full: try #require(picture), cutout: nil)
    }

    @Test(arguments: LyricStyle.scenes) func survivesAnySong(style: LyricStyle) throws {
        let type = try #require(style.scene)
        for size in Self.sizes {
            for lines in [Self.hard, [], [SceneLine(start: 0, end: 0, words: [])]] {
                let scene = type.init()
                scene.root.frame = CGRect(origin: .zero, size: size)
                scene.draw(SceneMoment(time: 1))
                scene.prepare(stage(lines, size: size, cover: size.width > 1000 ? try cover() : nil, calm: size.width < 200))
                for time in [-3, 0, 0.5, 0.9, 1.7, 3.5, 6, 8, 10, 20, 31.5, 33, 500, 2.2, -1] { scene.draw(SceneMoment(time: time, beat: 1, bass: 1, energy: 1)) }
            }
        }
    }

    /// Jumping to a moment shows the same as playing up to it.
    @Test(arguments: LyricStyle.scenes) func seekingMatchesPlaying(style: LyricStyle) throws {
        let type = try #require(style.scene)
        let stage = stage(Self.hard, size: Self.sizes[0])
        let played = type.init(), jumped = type.init()
        for scene in [played, jumped] {
            scene.root.frame = CGRect(origin: .zero, size: stage.size)
            scene.prepare(stage)
        }
        for frame in 0..<600 { played.draw(SceneMoment(time: Double(frame) / 60)) }
        played.draw(SceneMoment(time: 6.4))
        jumped.draw(SceneMoment(time: 6.4))
        #expect(Self.visible(played.root) == Self.visible(jumped.root))
    }

    /// Layers of lines that are over must go away.
    @Test(arguments: LyricStyle.scenes) func doesNotGrowDuringASong(style: LyricStyle) throws {
        let type = try #require(style.scene)
        let lines = (0..<90).map { line(Double($0) * 2, Double($0) * 2 + 2, ["These", "are", "the", "words", "number", "\($0)"]) }
        let scene = type.init()
        scene.root.frame = CGRect(origin: .zero, size: Self.sizes[0])
        scene.prepare(stage(lines, size: Self.sizes[0]))
        var most = 0
        for step in 0..<360 {
            scene.draw(SceneMoment(time: Double(step) / 2))
            most = max(most, Self.count(scene.root))
        }
        #expect(most < 700)
    }

    private static func count(_ layer: CALayer) -> Int { 1 + (layer.sublayers ?? []).map(count).reduce(0, +) }

    /// Where every visible picture is, rounded, in any order.
    private static func visible(_ layer: CALayer, opacity: Float = 1) -> [String] {
        let opacity = opacity * layer.opacity
        guard !layer.isHidden, opacity > 0.004 else { return [] }
        let t = layer.transform
        let own = layer.contents == nil ? [] : [[layer.position.x, layer.position.y, t.m11, t.m12, t.m21, t.m22, t.m41, t.m42].map { String(format: "%.2f", $0 + 0.0) }.joined(separator: ",") + String(format: "|%.2f", opacity)]
        return (own + (layer.sublayers ?? []).flatMap { visible($0, opacity: opacity) }).sorted()
    }

    @Test func wordsKeepTheirOrderAndTimes() {
        let lines = SceneLines.make(LyricsService.parseLRC(sceneDemoLyrics, totalDuration: 30).lines)
        #expect(lines.count == 8)
        #expect(lines[2].words.map(\.text) == ["Stay"])
        for line in lines { #expect(zip(line.words, line.words.dropFirst()).allSatisfy { $0.start < $1.start }) }
    }

    @Test func indicWordsAreDrawnWhole() throws {
        let font = SceneText.font(size: 60, weight: .bold, design: .default)
        let picture = try #require(SceneText.picture("ਤੇਰੇ", font: font, color: .white, softness: 6, scale: 1))
        #expect(picture.size.height > 60 && !picture.isRightToLeft)
        #expect(try #require(SceneText.picture("حبيبي", font: font, color: .white, softness: 6, scale: 1)).isRightToLeft)
    }

    @Test func floatingLyricsNeverHideTheDesktop() {
        #expect(LyricStyle.allCases.allSatisfy { !$0.floating.hidesWhatIsBehind })
    }
}
