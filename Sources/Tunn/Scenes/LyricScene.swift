import AppKit
import SwiftUI

/// A full-picture lyric animation. The same scene runs in the window, on the desktop and over the lock screen.
///
/// `draw` must work out everything from `stage` and the moment it is given and remember nothing between calls,
/// so seeking, pausing and drawing single frames offscreen always give the same picture.
@MainActor
protocol LyricScene: AnyObject {
    init()
    /// Origin at the top left, as large as `SceneStage.size`.
    var root: CALayer { get }
    /// Called for a new song, size, color or font, before the next `draw`.
    func prepare(_ stage: SceneStage)
    /// Called for every frame. Implicit animations are off.
    func draw(_ moment: SceneMoment)
}

struct SceneWord: Equatable {
    let text: String
    let start: Double
    let end: Double
    /// The name of an SF Symbol that fits the word, if there is one.
    let symbol: String?

    /// 0 before the word is sung, 1 after it.
    func progress(at time: Double) -> Double { ((time - start) / max(0.06, end - start)).clamped(to: 0...1) }
}

struct SceneLine: Equatable {
    let start: Double
    let end: Double
    let words: [SceneWord]

    /// The word being sung, or the last one that was. Nil before the first.
    func wordIndex(at time: Double) -> Int? { words.lastIndex { $0.start <= time } }
}

struct ScenePalette: Equatable {
    var primary: NSColor
    var secondary: NSColor
    var accent: NSColor
    /// For words on a dark picture. Always light enough to read.
    var ink = NSColor.white

    init(_ palette: AlbumPalette) {
        primary = NSColor(palette.primary).usingColorSpace(.sRGB) ?? .systemBlue
        secondary = NSColor(palette.secondary).usingColorSpace(.sRGB) ?? .systemPurple
        accent = NSColor(palette.accent).usingColorSpace(.sRGB) ?? .systemOrange
    }
}

/// The cover, and the person or thing in front of it on a clear background if one was found. Both are the same size.
struct SceneCover: Equatable {
    let full: CGImage
    var cutout: CGImage?
}

struct SceneStage: Equatable {
    var size: CGSize
    /// Pixels per point.
    var scale: CGFloat
    var songID: String
    var title: String
    var artist: String
    var lines: [SceneLine]
    var palette: ScenePalette
    var design: NSFontDescriptor.SystemDesign = .default
    /// The user's text size: 1 is normal.
    var textScale: CGFloat = 1
    var cover: SceneCover?
    /// Parts of the picture that something else covers, such as the clock and password on the lock screen.
    var insets = NSEdgeInsets()
    var reducesMotion = false

    /// Where words may go.
    var safeRect: CGRect {
        CGRect(x: insets.left, y: insets.top, width: size.width - insets.left - insets.right, height: size.height - insets.top - insets.bottom)
    }

    /// The last line that has started. It may have ended already.
    func lineIndex(at time: Double) -> Int? { lines.lastIndex { $0.start <= time } }

    static func == (a: SceneStage, b: SceneStage) -> Bool {
        a.size == b.size && a.scale == b.scale && a.songID == b.songID && a.title == b.title && a.artist == b.artist
            && a.lines == b.lines && a.palette == b.palette
            && a.design == b.design && a.textScale == b.textScale && a.cover == b.cover && NSEdgeInsetsEqual(a.insets, b.insets)
            && a.reducesMotion == b.reducesMotion
    }
}

struct SceneMoment {
    /// Position in the song in seconds, with the user's timing correction added.
    var time: Double
    /// 0 to 1.
    var beat: Double = 0
    var bass: Double = 0
    var energy: Double = 0
}

enum Ease {
    static func out(_ t: Double) -> Double { 1 - pow(1 - t.clamped(to: 0...1), 3) }
    static func inOut(_ t: Double) -> Double {
        let x = t.clamped(to: 0...1)
        return x * x * (3 - 2 * x)
    }
    /// Goes a little past 1 and settles.
    static func spring(_ t: Double, bounce: Double = 0.22) -> Double {
        guard t > 0 else { return 0 }
        guard t < 1 else { return 1 }
        return 1 - exp(-6.5 * t) * cos(t * .pi * (1.4 + bounce * 6)) * (1 - t)
    }
    /// How far `time` is through a move that starts at `start`.
    static func span(_ time: Double, from start: Double, lasting length: Double) -> Double {
        ((time - start) / max(0.001, length)).clamped(to: 0...1)
    }
}

/// The same number for the same words every time, for placing things in a way that looks random.
struct SceneRandom {
    private var state: UInt64

    init(_ seed: String) { state = seed.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } }

    mutating func next(_ range: ClosedRange<Double> = 0...1) -> Double {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return range.lowerBound + Double(z >> 11) / Double(1 << 53) * (range.upperBound - range.lowerBound)
    }
}
