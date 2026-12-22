import Foundation

/// How a scene shows the album cover.
enum FilmLook: Int32, CaseIterable {
    /// The cover melted into slow paint.
    case liquid
    /// The cover behind ribbed glass.
    case flutedGlass
    /// The cover folded into a turning star.
    case kaleidoscope
    /// The cover on a wall of lights that swell with the music.
    case dots
    /// Covers inside covers, flying toward you.
    case tunnel
}

struct FilmScene: Equatable {
    let start: Double
    let look: FilmLook
    /// 0 is calm, 1 is the peak of the song.
    let energy: Double
    /// Changes the shape and direction of a look. A chorus keeps the same seed every time it returns.
    let seed: Double
}

/// The scenes for one song, in order. The first one starts at 0.
struct SongFilm: Equatable {
    let scenes: [FilmScene]

    static let maxScenes = 20
    static let minSceneLength = 4.0
    static let crossfade = 2.4

    struct Frame: Equatable {
        let current: Int
        let next: Int
        let blend: Double
    }

    /// Each new scene fades in from its own start time, so changes land on a sung line.
    func frame(at position: Double) -> Frame {
        let index = scenes.lastIndex { $0.start <= position } ?? 0
        let age = position - scenes[index].start
        guard index > 0, age < Self.crossfade else { return Frame(current: index, next: index, blend: 0) }
        let t = (age / Self.crossfade).clamped(to: 0...1)
        return Frame(current: index - 1, next: index, blend: t * t * (3 - 2 * t))
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
