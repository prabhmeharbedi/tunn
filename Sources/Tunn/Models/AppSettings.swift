import SwiftUI

// MARK: - Persistent App Settings

@MainActor
final class AppSettings: ObservableObject {
    static let eqFrequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let eqLabels: [String] = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]

    // No player or audio access is requested until the welcome screen is finished.
    @Published var hasCompletedOnboarding: Bool = false { didSet { save() } }
    @Published var checksForUpdates: Bool = true { didSet { save() } }

    // Lighting (glows around Tunn app window; whole-monitor glow is separate opt-in)
    @Published var edgeLightEnabled: Bool = true { didSet { save() } }
    @Published var wholeScreenEdgeLight: Bool = false { didSet { save() } }
    @Published var edgeStyle: EdgeLightStyle = .neon { didSet { save() } }
    static let normalEdgeThickness = 28.0
    @Published var edgeThickness: Double = normalEdgeThickness { didSet { save() } }
    @Published var edgeBlur: Double = 26 { didSet { save() } }
    @Published var edgeOpacity: Double = 0.85 { didSet { save() } }
    @Published var edgeSpeed: Double = 1.0 { didSet { save() } }
    @Published var beatSyncEnabled: Bool = true { didSet { save() } }
    @Published var beatSensitivity: Double = 1.25 { didSet { save() } }
    @Published var useCustomPalette: Bool = false { didSet { save() } }
    @Published var customPrimaryHex: String = "#4B8BF5" { didSet { save() } }
    @Published var customSecondaryHex: String = "#C155E8" { didSet { save() } }
    @Published var disabledDisplayIDs: Set<UInt32> = [] { didSet { save() } }

    // Stage (In-App)
    @Published var stageBackdrop: StageBackdropMode = .liquidSilk { didSet { save() } }
    @Published var stageLayout: StageLayoutMode = .splitStage { didSet { save() } }
    @Published var appearanceMode: AppAppearanceMode = .dark { didSet { save() } }
    // Only the selected song's lyric timing is live.
    private var trackKey: String?
    private var restoringSync = false
    private let syncDefaults: UserDefaults

    private func saveCorrection(_ field: String, _ seconds: Double) {
        guard !restoringSync, let key = trackKey else { return }
        let name = "Tunn.sync.\(key).\(field)"
        if abs(seconds) < 0.0001 { syncDefaults.removeObject(forKey: name) }
        else { syncDefaults.set(seconds, forKey: name) }
    }

    func selectTrack(_ track: TrackInfo) {
        restoringSync = true
        defer { restoringSync = false }
        trackKey = track.source == .none ? nil : track.syncKey
        lyricsOffsetSeconds = syncDefaults.double(forKey: "Tunn.sync.\(track.syncKey).lyrics")
    }

    @Published var stageCoverScale: Double = 1.0 { didSet { save() } }

    // Party Mode. An empty screen name means the app chooses.
    @Published var partyScreen: String = "" { didSet { save() } }
    @Published var partyChangesLook: Bool = true { didSet { save() } }
    @Published var hueEnabled: Bool = true { didSet { save() } }
    @Published var hueTarget: String = "" { didSet { save() } }
    @Published var hueBrightness: Double = 0.8 { didSet { save() } }
    @Published var huePulses: Bool = true { didSet { save() } }

    // Lyrics (Desktop overlay off by default — live lyrics render inside Tunn Stage!)
    @Published var lyricsEnabled: Bool = false { didSet { save() } }
    @Published var lyricStyle: LyricStyle = .depth { didSet { save() } }
    @Published var lyricFont: LyricFontChoice = .sans { didSet { save() } }
    static let normalLyricSize = 34.0
    @Published var lyricFontSize: Double = normalLyricSize { didSet { save() } }
    @Published var lyricPlacement: LyricPlacement = .bottom { didSet { save() } }
    @Published var lyricLayerMode: LyricLayerMode = .desktop { didSet { save() } }
    @Published var lyricsClickThrough: Bool = true { didSet { save() } }
    @Published var lyricsOffsetSeconds: Double = 0 { didSet { saveCorrection("lyrics", lyricsOffsetSeconds) } }

    // Desktop & Wallpaper (opt-in so nothing clutters your workspace by default)
    @Published var miniPlayerEnabled: Bool = false { didSet { save() } }
    @Published var miniPlayerStyle: MiniPlayerStyle = .glassCard { didSet { save() } }
    @Published var wallpaperEnabled: Bool = false { didSet { save() } }
    @Published var wallpaperBlur: Double = 24 { didSet { save() } }
    @Published var hideDesktopIcons: Bool = false { didSet { save() } }
    @Published var dockAlbumIconEnabled: Bool = true { didSet { save() } }
    @Published var keepScreenAwake: Bool = true { didSet { save() } }

    // Standby / Lock Scene
    @Published var standbyShowClock: Bool = true { didSet { save() } }
    @Published var standbyShowAlbum: Bool = true { didSet { save() } }
    @Published var standbyMinimalBlack: Bool = false { didSet { save() } }

    // Lock screen. Off until someone asks for it.
    @Published var lockScreenEnabled: Bool = false { didSet { save() } }
    @Published var lockScreenBackdrop: LockScreenBackdrop = .black { didSet { save() } }
    @Published var lockScreenControls: Bool = true { didSet { save() } }

    // Audio FX
    @Published var audioFXEnabled: Bool = false { didSet { save() } }
    @Published var audioFXPreset: AudioFXPreset = .off { didSet { save() } }
    @Published var fxPitchCents: Float = 0 { didSet { save() } }       // -1200 ... +1200
    @Published var fxReverbWet: Float = 0 { didSet { save() } }        // 0 ... 100
    @Published var fxDelayWet: Float = 0 { didSet { save() } }         // 0 ... 100
    @Published var fxSpatial8DEnabled: Bool = false { didSet { save() } }
    @Published var fxSpatial8DSpeed: Float = 0.25 { didSet { save() } }
    @Published var eqBands: [Float] = Array(repeating: 0, count: 10) { didSet { save() } }

    private var isLoading = false
    private static let defaultsKey = "Tunn.AppSettings.v5"
    private static let legacyDefaultsKey = "Tunn.AppSettings.v4"

    init(syncDefaults: UserDefaults = .standard) {
        self.syncDefaults = syncDefaults
        load()
    }

    /// The app was called LumaVerse before its first release. Brings its settings and per-song timing over once.
    static func importOldSettings(_ old: [String: Any]? = UserDefaults.standard.persistentDomain(forName: "com.lumaverse.app"),
                                  into defaults: UserDefaults = .standard) {
        guard let old, defaults.data(forKey: defaultsKey) == nil else { return }
        for (key, value) in old where key.hasPrefix("LumaVerse.") {
            defaults.set(value, forKey: "Tunn." + key.dropFirst("LumaVerse.".count))
        }
    }

    func applyAudioPreset(_ preset: AudioFXPreset) {
        audioFXPreset = preset
        switch preset {
        case .off:
            audioFXEnabled = false
            fxPitchCents = 0
            fxReverbWet = 0
            fxDelayWet = 0
            fxSpatial8DEnabled = false
            eqBands = Array(repeating: 0, count: 10)
        case .slowedReverb:
            audioFXEnabled = true
            fxPitchCents = -240
            fxReverbWet = 42
            fxDelayWet = 12
            fxSpatial8DEnabled = false
            eqBands = [2.5, 2.0, 1.0, 0, -0.5, -1.0, -1.5, -2.0, -2.5, -3.0]
        case .nightcore:
            audioFXEnabled = true
            fxPitchCents = 320
            fxReverbWet = 12
            fxDelayWet = 0
            fxSpatial8DEnabled = false
            eqBands = [1.5, 1.0, 0, 0, 0.5, 1.5, 2.0, 2.5, 2.0, 1.5]
        case .spatial8D:
            audioFXEnabled = true
            fxPitchCents = 0
            fxReverbWet = 28
            fxDelayWet = 14
            fxSpatial8DEnabled = true
            fxSpatial8DSpeed = 0.24
            eqBands = [2.0, 1.5, 0.5, 0, 0, 0.5, 1.0, 1.5, 1.0, 0.5]
        case .bassBoost:
            audioFXEnabled = true
            fxPitchCents = 0
            fxReverbWet = 6
            fxDelayWet = 0
            fxSpatial8DEnabled = false
            eqBands = [7.5, 6.5, 4.5, 2.0, 0, -0.5, 0, 1.0, 1.5, 1.0]
        case .concertEcho:
            audioFXEnabled = true
            fxPitchCents = 0
            fxReverbWet = 52
            fxDelayWet = 34
            fxSpatial8DEnabled = false
            eqBands = [1.5, 1.0, 0.5, 0, 0.5, 1.0, 1.5, 2.0, 1.5, 1.0]
        case .custom:
            audioFXEnabled = true
        }
    }

    func isDisplayEnabled(_ displayID: UInt32) -> Bool {
        !disabledDisplayIDs.contains(displayID)
    }

    func setDisplay(_ displayID: UInt32, enabled: Bool) {
        if enabled {
            disabledDisplayIDs.remove(displayID)
        } else {
            disabledDisplayIDs.insert(displayID)
        }
    }

    func effectivePalette(from albumPalette: AlbumPalette) -> AlbumPalette {
        guard useCustomPalette else { return albumPalette }
        let p = Color(hex: customPrimaryHex) ?? albumPalette.primary
        let s = Color(hex: customSecondaryHex) ?? albumPalette.secondary
        return AlbumPalette(primary: p, secondary: s, accent: p.opacity(0.9), deep: Color(red: 0.06, green: 0.06, blue: 0.10))
    }

    // MARK: - Persistence

    /// One row per saved preference. Each value is decoded on its own, so an unknown or damaged
    /// entry falls back to its default without discarding every other preference.
    private struct Field {
        let key: String
        let encode: (AppSettings) -> Any?
        let decode: (AppSettings, Any) -> Void
    }

    private static func field<T: Codable>(_ key: String, _ path: ReferenceWritableKeyPath<AppSettings, T>) -> Field {
        Field(
            key: key,
            encode: { settings in
                guard let data = try? JSONEncoder().encode(settings[keyPath: path]) else { return nil }
                return try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
            },
            decode: { settings, raw in
                guard let data = try? JSONSerialization.data(withJSONObject: raw, options: .fragmentsAllowed),
                      let value = try? JSONDecoder().decode(T.self, from: data) else { return }
                settings[keyPath: path] = value
            }
        )
    }

    private static let fields: [Field] = [
        field("hasCompletedOnboarding", \.hasCompletedOnboarding),
        field("checksForUpdates", \.checksForUpdates),
        field("edgeLightEnabled", \.edgeLightEnabled),
        field("wholeScreenEdgeLight", \.wholeScreenEdgeLight),
        field("edgeStyle", \.edgeStyle),
        field("edgeThickness", \.edgeThickness),
        field("edgeBlur", \.edgeBlur),
        field("edgeOpacity", \.edgeOpacity),
        field("edgeSpeed", \.edgeSpeed),
        field("beatSyncEnabled", \.beatSyncEnabled),
        field("beatSensitivity", \.beatSensitivity),
        field("useCustomPalette", \.useCustomPalette),
        field("customPrimaryHex", \.customPrimaryHex),
        field("customSecondaryHex", \.customSecondaryHex),
        field("disabledDisplayIDs", \.disabledDisplayIDs),
        field("stageBackdrop", \.stageBackdrop),
        field("stageLayout", \.stageLayout),
        field("appearanceMode", \.appearanceMode),
        field("stageCoverScale", \.stageCoverScale),
        field("partyScreen", \.partyScreen),
        field("partyChangesLook", \.partyChangesLook),
        field("hueEnabled", \.hueEnabled),
        field("hueTarget", \.hueTarget),
        field("hueBrightness", \.hueBrightness),
        field("huePulses", \.huePulses),
        field("lyricsEnabled", \.lyricsEnabled),
        field("lyricStyle", \.lyricStyle),
        field("lyricFont", \.lyricFont),
        field("lyricFontSize", \.lyricFontSize),
        field("lyricPlacement", \.lyricPlacement),
        field("lyricLayerMode", \.lyricLayerMode),
        field("lyricsClickThrough", \.lyricsClickThrough),
        field("miniPlayerEnabled", \.miniPlayerEnabled),
        field("miniPlayerStyle", \.miniPlayerStyle),
        field("wallpaperEnabled", \.wallpaperEnabled),
        field("wallpaperBlur", \.wallpaperBlur),
        field("hideDesktopIcons", \.hideDesktopIcons),
        field("dockAlbumIconEnabled", \.dockAlbumIconEnabled),
        field("keepScreenAwake", \.keepScreenAwake),
        field("standbyShowClock", \.standbyShowClock),
        field("standbyShowAlbum", \.standbyShowAlbum),
        field("standbyMinimalBlack", \.standbyMinimalBlack),
        field("lockScreenEnabled", \.lockScreenEnabled),
        field("lockScreenBackdrop", \.lockScreenBackdrop),
        field("lockScreenControls", \.lockScreenControls),
        field("audioFXEnabled", \.audioFXEnabled),
        field("audioFXPreset", \.audioFXPreset),
        field("fxPitchCents", \.fxPitchCents),
        field("fxReverbWet", \.fxReverbWet),
        field("fxDelayWet", \.fxDelayWet),
        field("fxSpatial8DEnabled", \.fxSpatial8DEnabled),
        field("fxSpatial8DSpeed", \.fxSpatial8DSpeed),
        field("eqBands", \.eqBands)
    ]

    private func save() {
        guard !isLoading else { return }
        let pairs = Self.fields.compactMap { field in field.encode(self).map { (field.key, $0) } }
        let values = Dictionary(uniqueKeysWithValues: pairs)
        guard let data = try? JSONSerialization.data(withJSONObject: values) else { return }
        syncDefaults.set(data, forKey: Self.defaultsKey)
    }

    private func load() {
        let current = syncDefaults.data(forKey: Self.defaultsKey)
        let legacy = current == nil ? syncDefaults.data(forKey: Self.legacyDefaultsKey) : nil
        guard let data = current ?? legacy,
              let values = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        isLoading = true
        defer { isLoading = false }
        for field in Self.fields {
            if let raw = values[field.key] { field.decode(self, raw) }
        }
        if eqBands.count != Self.eqFrequencies.count {
            eqBands = Array(repeating: 0, count: Self.eqFrequencies.count)
        }
        // The first look changed in 1.2. Anyone still on the old one moves to the new one, once.
        if values["lockScreenEnabled"] == nil {
            if lyricStyle == .classicKaraoke { lyricStyle = .depth }
            if edgeStyle == .ribbon { edgeStyle = .neon }
        }
        // Someone upgrading from 1.0 already granted access, so skip the welcome screen.
        if legacy != nil { hasCompletedOnboarding = true }
    }
}
