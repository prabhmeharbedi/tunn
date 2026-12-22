import Foundation

/// Chooses the scenes from the title and the lyric timing, on this Mac. The same song always gets the same film.
enum FilmDirector {
    private static let targetSceneLength = 26.0
    private static let introGap = 8.0
    private static let chorusEnergy = 0.9

    static func film(for track: TrackInfo, lines: [LyricLine]) -> SongFilm? {
        guard track.duration > SongFilm.minSceneLength else { return nil }
        var random = SeededRandom(seed: track.syncKey + track.title)
        let looks = random.shuffled(FilmLook.allCases)
        let chorusSeed = random.next()
        let verseLooks = Array(looks.dropFirst())
        let repeated = repeatedLines(lines)
        let starts = sceneStarts(duration: track.duration, lines: lines)

        let scenes = starts.enumerated().map { index, start -> FilmScene in
            let end = index + 1 < starts.count ? starts[index + 1] : track.duration
            let sung = lines.filter { $0.startTime >= start && $0.startTime < end }
            // A chorus always returns to the song's main look. Verses move through the others.
            if sung.contains(where: { repeated.contains(normalized($0.text)) }) {
                return FilmScene(start: start, look: looks[0], energy: chorusEnergy, seed: chorusSeed)
            }
            let energy = sung.isEmpty ? 0.3 : 0.42 + start / track.duration * 0.25
            return FilmScene(start: start, look: verseLooks[index % verseLooks.count], energy: energy, seed: random.next())
        }
        return SongFilm(scenes: scenes)
    }

    /// Splits the song about every 26 seconds, moved to the nearest sung line so a change never lands mid-phrase.
    private static func sceneStarts(duration: Double, lines: [LyricLine]) -> [Double] {
        // One scene is kept free for the intro.
        let count = Int((duration / targetSceneLength).rounded()).clamped(to: 1...(SongFilm.maxScenes - 1))
        let step = duration / Double(count)
        let sung = lines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }.map(\.startTime)
        let intro = sung.first.flatMap { $0 >= introGap ? [$0] : nil } ?? []
        let rest = (1..<max(count, 1)).map { index -> Double in
            let ideal = Double(index) * step
            let nearest = sung.min { abs($0 - ideal) < abs($1 - ideal) }
            return nearest.flatMap { abs($0 - ideal) < step * 0.45 ? $0 : nil } ?? ideal
        }
        return (intro + rest).sorted().reduce(into: [0]) { kept, start in
            if start - (kept.last ?? 0) >= SongFilm.minSceneLength, start < duration - SongFilm.minSceneLength { kept.append(start) }
        }
    }

    private static func repeatedLines(_ lines: [LyricLine]) -> Set<String> {
        let counts = Dictionary(lines.map { (normalized($0.text), 1) }, uniquingKeysWith: +)
        return Set(counts.filter { $0.value > 1 && $0.key.count > 8 }.keys)
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().components(separatedBy: CharacterSet.alphanumerics.union(.nonBaseCharacters).inverted)
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// `String.hashValue` changes on every launch, so films use their own stable seed.
struct SeededRandom {
    private var state: UInt64

    init(seed: String) {
        state = seed.utf8.reduce(0xcbf29ce484222325) { ($0 ^ UInt64($1)) &* 0x100000001b3 } | 1
    }

    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state >> 11) / Double(1 << 53)
    }

    mutating func shuffled<T>(_ items: [T]) -> [T] {
        items.map { ($0, next()) }.sorted { $0.1 < $1.1 }.map(\.0)
    }
}
