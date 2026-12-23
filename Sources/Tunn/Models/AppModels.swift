import SwiftUI
import AppKit

enum MusicSource: String, Codable, Equatable {
    case spotify = "Spotify"
    case appleMusic = "Apple Music"
    case none = "None"
}

enum AutomationStatus: String, Equatable {
    case unknown = "Not connected yet"
    case connected = "Connected"
    case notRunning = "Not open"
    case permissionDenied = "Permission Needed"
}

enum AudioTapStatus: String, Equatable {
    case inactive = "Off"
    case active = "Live Beat Sync"
    case fxActive = "Live Audio FX + Sync"
    case silentPermissionSuspected = "Check System Audio Permission"
    case unsupportedOS = "Requires macOS 14.2+"
    case waitingForPlayer = "Waiting for Music"
    case error = "Audio Tap Error"
}

struct TrackInfo: Equatable, Identifiable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let duration: Double
    let artworkURL: String?
    let source: MusicSource

    static let placeholder = TrackInfo(
        id: "idle",
        title: "Nothing Playing",
        artist: "Play a track in Spotify or Apple Music",
        album: "",
        duration: 0,
        artworkURL: nil,
        source: .none
    )
}

struct CatalogTrack: Identifiable, Hashable {
    let id: Int
    let title: String
    let artist: String
    let album: String
    let artworkURL: URL?
    let trackViewURL: URL?
}

struct AlbumPalette: Equatable {
    var primary: Color
    var secondary: Color
    var accent: Color
    var deep: Color

    static let `default` = AlbumPalette(
        primary: Color(red: 0.28, green: 0.56, blue: 0.96),
        secondary: Color(red: 0.72, green: 0.34, blue: 0.88),
        accent: Color(red: 0.96, green: 0.52, blue: 0.38),
        deep: Color(red: 0.07, green: 0.08, blue: 0.14)
    )
}

struct LyricWord: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let startTime: Double
    let endTime: Double
}

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let startTime: Double
    let endTime: Double
    let text: String
    let words: [LyricWord]
}

// MARK: - Lighting Styles

enum EdgeLightStyle: String, CaseIterable, Identifiable, Codable {
    case neon = "Neon Rim"
    case ribbon = "Ribbon"
    case auraWash = "Aura Wash"
    case pulseRim = "Pulse Rim"
    case drift = "Liquid Drift"
    case prismCorners = "Prism Corners"
    case equalizerBars = "Edge Spectrum"
    case comet = "Twin Comets"
    case horizon = "Cinematic Horizon"
    case sideWaves = "Side Curtains"
    case breathingHalo = "Breathing Halo"
    case strobeRush = "Beat Rush"
    case notchCrown = "Notch Crown"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .neon: return "A bright tube of light that flows around the screen and its notch"
        case .ribbon: return "Travelling colour ribbon orbiting your bezel"
        case .auraWash: return "Soft full-frame ambient album bloom"
        case .pulseRim: return "Crisp neon rim that thumps on bass hits"
        case .drift: return "Slow dreamy gradient waves around edges"
        case .prismCorners: return "Four-corner spotlights in album colours"
        case .equalizerBars: return "Live 24-band spectrum glowing along edges"
        case .comet: return "Twin bright light trails chasing the perimeter"
        case .horizon: return "Top & bottom widescreen letterbox glow"
        case .sideWaves: return "Symmetrical reactive glow along left & right"
        case .breathingHalo: return "Calm meditative swell for focus sessions"
        case .strobeRush: return "High-energy flashes triggered by beat onsets"
        case .notchCrown: return "Focused ambient halo hugging the top bezel"
        }
    }
}

// MARK: - Kinetic Lyric Styles

enum LyricStyle: String, CaseIterable, Identifiable, Codable {
    // These fill the whole picture. See `LyricScene`.
    case depth = "Behind the Cover"
    case drift = "Drift"
    case constellation = "Constellation"
    case wheel = "Wheel"
    case wall = "Word Wall"
    case orbit = "Orbit"
    case flight = "Flight"
    case gravity = "Gravity"
    case rain = "Rain"
    case concert = "Concert"
    case sunset = "Sunset"
    case window = "Window"
    case mosaic = "Mosaic"
    case echo = "Echo"
    // These set the lyrics beside the cover.
    case ship3D = "Ship (3D Wall)"
    case messages = "Messages"
    case fisheye = "Fisheye"
    case classicKaraoke = "Classic Karaoke"
    case glassPill = "Glass Pill"
    case editorialSerif = "Editorial Serif"
    case typewriter = "Typewriter"
    case cinematicSubtitles = "Cinema Subtitles"
    case neonGlow = "Neon Bloom"
    case posterEditorial = "Poster Vogue"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .ship3D: return "Words land one by one on a wall that drifts in 3D"
        case .messages: return "Native translucent message bubbles per line"
        case .fisheye: return "Active line magnifies with curved depth falloff"
        case .depth: return "Words pass behind the person on the cover"
        case .drift: return "Big words come out of a blur and ride a slow wave"
        case .constellation: return "Loose stars line up into the words, letter by letter"
        case .wheel: return "Words roll past on a turning drum"
        case .wall: return "Each line builds a poster that fills the screen"
        case .orbit: return "Words circle the record as it turns"
        case .flight: return "Fly through the song, word by word"
        case .gravity: return "Words fall, land and pile up"
        case .rain: return "Words fall like rain on a window"
        case .concert: return "Your lyrics on the big screen, seen from the crowd"
        case .sunset: return "Words rise from the sea in front of a sinking sun"
        case .window: return "The cover shows through huge letters, then you fly in"
        case .mosaic: return "The cover is a wall of tiles that turn to spell words"
        case .echo: return "Each word repeats in rows across the whole screen"
        case .classicKaraoke: return "Apple Music-style smooth word-by-word glow"
        case .glassPill: return "Compact frosted glass pill; click to expand"
        case .editorialSerif: return "High-contrast magazine serif reveal"
        case .typewriter: return "Monospace live strike with cursor pulse"
        case .cinematicSubtitles: return "Clean film-grade captions along the bottom"
        case .neonGlow: return "Chromatic neon bloom pulsing to live bass"
        case .posterEditorial: return "High-fashion oversized italic editorial poster"
        }
    }
}

enum LyricFontChoice: String, CaseIterable, Identifiable, Codable {
    case sans = "SF Pro"
    case serif = "New York Serif"
    case rounded = "SF Rounded"
    case mono = "SF Mono"

    var id: String { rawValue }

    var design: Font.Design {
        switch self {
        case .sans: return .default
        case .serif: return .serif
        case .rounded: return .rounded
        case .mono: return .monospaced
        }
    }
}

enum LyricPlacement: String, CaseIterable, Identifiable, Codable {
    case center = "Center"
    case top = "Top"
    case bottom = "Bottom"
    case left = "Left"
    case right = "Right"

    var id: String { rawValue }
}

enum LyricLayerMode: String, CaseIterable, Identifiable, Codable {
    case desktop = "Desktop (Behind Apps)"
    case floating = "Floating Above Apps"

    var id: String { rawValue }
}

enum StageBackdropMode: String, CaseIterable, Identifiable, Codable {
    case gallery = "Gallery"
    case liquidSilk = "Liquid Silk"
    case prismPulse = "Prism GPU"
    case audioNebula = "Nebula"
    case songFilm = "Song Film"
    case vinylStage = "Vinyl"
    case motionArtwork = "Cover"
    case pureBlack = "OLED"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .gallery: return "square.filled.on.square"
        case .liquidSilk: return "sparkles"
        case .prismPulse: return "rays"
        case .audioNebula: return "waveform.path.ecg"
        case .songFilm: return "wand.and.stars"
        case .vinylStage: return "opticaldisc"
        case .motionArtwork: return "photo.artframe"
        case .pureBlack: return "circle.fill"
        }
    }

    /// What people see. The raw values are saved in settings and must not change.
    var label: String {
        switch self {
        case .prismPulse: return "Prism"
        case .motionArtwork: return "Blurred Cover"
        case .pureBlack: return "Black"
        default: return rawValue
        }
    }

    /// These stages keep white text and dark controls even in the light theme.
    var isAlwaysDark: Bool { [.songFilm, .pureBlack].contains(self) }
}

enum StageLayoutMode: String, CaseIterable, Identifiable, Codable {
    case splitStage = "Split Stage"
    case cinema = "Cinema"
    case centerLyrics = "Lyrics Focus"
    case albumShowcase = "Cover Art"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .splitStage: return "Cover and Lyrics"
        case .centerLyrics: return "Lyrics Only"
        case .albumShowcase: return "Cover Only"
        case .cinema: return rawValue
        }
    }

    var icon: String {
        switch self {
        case .splitStage: return "rectangle.split.2x1"
        case .cinema: return "play.rectangle"
        case .centerLyrics: return "text.quote"
        case .albumShowcase: return "square.stack.3d.up"
        }
    }
}

enum AppAppearanceMode: String, CaseIterable, Identifiable, Codable {
    case dark = "Dark"
    case light = "Light"
    case oled = "OLED"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .dark: return "moon.fill"
        case .light: return "sun.max.fill"
        case .oled: return "circle.lefthalf.filled"
        }
    }
}

enum MiniPlayerStyle: String, CaseIterable, Identifiable, Codable {
    case glassCard = "Glass Card"
    case vinyl = "Vinyl Turntable"
    case compactBar = "Compact Bar"
    case albumPill = "Album Pill"

    var id: String { rawValue }
}

enum AudioFXPreset: String, CaseIterable, Identifiable, Codable {
    case off = "Off (Pass-through)"
    case slowedReverb = "Deep + Reverb"
    case nightcore = "Bright + High"
    case spatial8D = "8D Spatial Audio"
    case bassBoost = "Bass Boost"
    case concertEcho = "Concert Echo"
    case custom = "Custom EQ / FX"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Off"
        case .spatial8D: return "8D Sound"
        case .custom: return "Custom"
        default: return rawValue
        }
    }

    /// A live stream cannot be slowed down or sped up without drifting away from the player,
    /// so these presets change pitch and tone while the tempo stays the same.
    var subtitle: String {
        switch self {
        case .off: return "Original sound, untouched"
        case .slowedReverb: return "Lower pitch and a large hall. Tempo is unchanged"
        case .nightcore: return "Higher pitch and brighter tone. Tempo is unchanged"
        case .spatial8D: return "Slow left-to-right movement with light reverb"
        case .bassBoost: return "Lifts everything below 250 Hz"
        case .concertEcho: return "Long reverb with a distinct echo"
        case .custom: return "Your own pitch, reverb, echo and EQ"
        }
    }
}

// MARK: - Color Hex Helpers

extension Color {
    init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }

    func toHex() -> String {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? NSColor.systemBlue
        let r = Int(round(ns.redComponent * 255))
        let g = Int(round(ns.greenComponent * 255))
        let b = Int(round(ns.blueComponent * 255))
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }
}
