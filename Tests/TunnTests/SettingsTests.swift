import Testing
import Foundation
@testable import Tunn

private let currentKey = "Tunn.AppSettings.v5"
private let legacyKey = "Tunn.AppSettings.v4"

@MainActor private func withStore(_ body: (UserDefaults) throws -> Void) throws {
    let name = "TunnTests." + UUID().uuidString
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    try body(store)
}

private func json(_ values: [String: Any]) throws -> Data {
    try JSONSerialization.data(withJSONObject: values)
}

@Test @MainActor func audioEffectsSurviveRelaunch() throws {
    try withStore { store in
        let first = AppSettings(syncDefaults: store)
        first.applyAudioPreset(.concertEcho)
        first.edgeStyle = .comet
        first.setDisplay(7, enabled: false)

        let second = AppSettings(syncDefaults: store)
        #expect(second.audioFXEnabled)
        #expect(second.audioFXPreset == .concertEcho)
        #expect(second.fxReverbWet == 52 && second.fxDelayWet == 34)
        #expect(second.eqBands == first.eqBands)
        #expect(second.edgeStyle == .comet)
        #expect(!second.isDisplayEnabled(7))
    }
}

@Test @MainActor func oneDamagedValueKeepsTheRest() throws {
    try withStore { store in
        store.set(try json([
            "edgeStyle": "A Style From The Future",
            "lyricFontSize": "not a number",
            "eqBands": [1, 2],
            "miniPlayerEnabled": true,
            "wallpaperBlur": 41
        ]), forKey: currentKey)
        let settings = AppSettings(syncDefaults: store)
        #expect(settings.edgeStyle == .neon)
        #expect(settings.lyricFontSize == 34)
        #expect(settings.eqBands.count == AppSettings.eqFrequencies.count)
        #expect(settings.miniPlayerEnabled)
        #expect(settings.wallpaperBlur == 41)
    }
}

/// The first look changed in 1.2: the old default moves once, a style that was picked stays.
@Test @MainActor func oldFirstLookMovesOnce() throws {
    try withStore { store in
        store.set(try json(["lyricStyle": "Classic Karaoke", "edgeStyle": "Twin Comets"]), forKey: currentKey)
        let first = AppSettings(syncDefaults: store)
        #expect(first.lyricStyle == .depth)
        #expect(first.edgeStyle == .comet)
        first.lyricStyle = .classicKaraoke
        #expect(AppSettings(syncDefaults: store).lyricStyle == .classicKaraoke)
    }
}

/// The Music Video stage was removed. Anyone who had it selected gets the default stage and keeps everything else.
@Test @MainActor func removedStageFallsBack() throws {
    try withStore { store in
        store.set(try json(["stageBackdrop": "Music Video", "customVideoPath": "/tmp/a.mp4", "lyricStyle": "Rain"]), forKey: currentKey)
        let settings = AppSettings(syncDefaults: store)
        #expect(settings.stageBackdrop == .liquidSilk && settings.lyricStyle == .rain)
    }
}

@Test @MainActor func upgradeKeepsPreferencesAndSkipsWelcome() throws {
    try withStore { store in
        let fresh = AppSettings(syncDefaults: store)
        #expect(!fresh.hasCompletedOnboarding)
    }
    try withStore { store in
        store.set(try json(["lyricStyle": "Rain", "edgeStyle": "Twin Comets"]), forKey: legacyKey)
        let upgraded = AppSettings(syncDefaults: store)
        #expect(upgraded.hasCompletedOnboarding)
        #expect(upgraded.lyricStyle == .rain && upgraded.edgeStyle == .comet)
        #expect(store.data(forKey: legacyKey) != nil)
    }
}

@Test func tapFollowsSettingsAndPlayer() {
    #expect(AudioTapPlan.make(beatSync: false, effects: false, source: .spotify) == nil)
    #expect(AudioTapPlan.make(beatSync: true, effects: false, source: .spotify)?.usesEffects == false)
    #expect(AudioTapPlan.make(beatSync: false, effects: true, source: .spotify)?.effectsTarget == "com.spotify.client")
    #expect(AudioTapPlan.make(beatSync: true, effects: true, source: .appleMusic)?.effectsTarget == "com.apple.Music")
}

@Test func effectsNeverTouchOtherApps() {
    // With no player there is nothing to process. Falling back to all system audio would alter calls.
    #expect(AudioTapPlan.make(beatSync: false, effects: true, source: .none) == nil)
    #expect(AudioTapPlan.make(beatSync: true, effects: true, source: .none)?.usesEffects == false)
}

@Test func playbackTimeLabels() {
    #expect(PlaybackTime.label(65) == "1:05")
    #expect(PlaybackTime.label(.nan) == "0:00")
    #expect(PlaybackTime.label(-3) == "0:00")
}

@Test @MainActor func settingsFromTheOldNameAreKept() throws {
    let name = "TunnTests." + UUID().uuidString
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    let saved = Data(#"{"hasCompletedOnboarding":true,"lyricStyle":"Rain"}"#.utf8)
    AppSettings.importOldSettings(["LumaVerse.AppSettings.v5": saved, "LumaVerse.sync.song.lyrics": 1.5, "NSWindow Frame": "x"], into: store)
    let settings = AppSettings(syncDefaults: store)
    #expect(settings.hasCompletedOnboarding && settings.lyricStyle == .rain)
    #expect(store.double(forKey: "Tunn.sync.song.lyrics") == 1.5)
    // Only once: later changes are never overwritten.
    settings.lyricStyle = .fisheye
    AppSettings.importOldSettings(["LumaVerse.AppSettings.v5": saved], into: store)
    #expect(AppSettings(syncDefaults: store).lyricStyle == .fisheye)
}
