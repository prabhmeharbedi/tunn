import AppKit
import SwiftUI

/// A scene in SwiftUI, for the song that is playing.
struct LyricSceneView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var music: MusicMonitor
    @ObservedObject var lyrics: LyricsService
    let audio: AudioSyncEngine
    let scene: LyricScene.Type
    var insets = NSEdgeInsets()
    var textBoost: CGFloat = 1
    var isAlwaysSeen = false

    @ObservedObject private var covers = SceneCovers.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { geo in
            SceneSurface(
                scene: scene, stage: stage(geo.size), isPlaying: music.isPlaying, isAlwaysSeen: isAlwaysSeen,
                moment: { [settings, music, audio] in
                    SceneMoment(time: music.currentPosition + settings.lyricsOffsetSeconds,
                                beat: audio.beatPulse, bass: audio.bass, energy: audio.energy)
                }
            )
        }
        .onAppear { covers.show(music.artwork) }
        .onChange(of: music.artwork) { covers.show($1) }
        .accessibilityHidden(true)
    }

    private func stage(_ size: CGSize) -> SceneStage {
        SceneStage(
            size: size, scale: max(2, displayScale), songID: music.currentTrack.id,
            title: music.currentTrack.title, artist: music.currentTrack.artist,
            lines: SceneLines.shared.lines(for: lyrics.lines),
            palette: ScenePalette(settings.effectivePalette(from: music.palette)), design: settings.lyricFont.systemDesign,
            textScale: CGFloat(settings.lyricFontSize / AppSettings.normalLyricSize) * textBoost,
            cover: covers.cover, insets: insets, reducesMotion: reduceMotion
        )
    }
}

private struct SceneSurface: NSViewRepresentable {
    let scene: LyricScene.Type
    let stage: SceneStage
    let isPlaying: Bool
    let isAlwaysSeen: Bool
    let moment: () -> SceneMoment

    func makeNSView(context: Context) -> SceneHostView { SceneHostView(frame: .zero) }

    func updateNSView(_ view: SceneHostView, context: Context) {
        view.moment = moment
        view.show(scene, on: stage)
        view.isAlwaysSeen = isAlwaysSeen
        view.isPlaying = isPlaying
        if !isPlaying { view.drawNow() }
    }
}

/// The song's lines with word times and symbols, worked out once for all windows.
@MainActor
final class SceneLines {
    static let shared = SceneLines()
    private var source: [LyricLine] = []
    private var result: [SceneLine] = []

    func lines(for lines: [LyricLine]) -> [SceneLine] {
        guard lines != source else { return result }
        source = lines
        result = Self.make(lines)
        return result
    }

    static func make(_ lines: [LyricLine]) -> [SceneLine] {
        lines.compactMap { line in
            let words = KineticWordTiming.visualWords(for: line)
                .filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
                .map { SceneWord(text: $0.text, start: $0.startTime, end: $0.endTime, symbol: LyricSymbols.symbol(for: $0.text)) }
            return words.isEmpty ? nil : SceneLine(start: line.startTime, end: line.endTime, words: words)
        }
    }
}

/// The playing song's cover, with the person or thing in front cut out once that is ready.
@MainActor
final class SceneCovers: ObservableObject {
    static let shared = SceneCovers()
    @Published private(set) var cover: SceneCover?
    private weak var source: NSImage?
    private var task: Task<Void, Never>?

    func show(_ image: NSImage?) {
        guard image !== source || (image == nil && cover != nil) else { return }
        task?.cancel()
        source = image
        guard let full = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            cover = nil
            return
        }
        cover = SceneCover(full: full)
        task = Task { [weak self] in
            let cutout = await CoverCutout.make(from: full)
            guard !Task.isCancelled, let cutout else { return }
            self?.cover = SceneCover(full: full, cutout: cutout)
        }
    }
}

extension LyricFontChoice {
    var systemDesign: NSFontDescriptor.SystemDesign {
        switch self {
        case .sans: return .default
        case .serif: return .serif
        case .rounded: return .rounded
        case .mono: return .monospaced
        }
    }
}
