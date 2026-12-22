import Testing
import SwiftUI
import AppKit
@testable import Tunn

private let snapshotDirectory = ProcessInfo.processInfo.environment["TUNN_SNAPSHOTS"]

/// Writes PNGs for visual review: TUNN_SNAPSHOTS=/some/folder swift test --filter settingsScreens
@Test(.enabled(if: snapshotDirectory != nil))
@MainActor func settingsScreens() async throws {
    let folder = URL(fileURLWithPath: try #require(snapshotDirectory))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let name = "TunnTests." + UUID().uuidString
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }

    let settings = AppSettings(syncDefaults: store)
    settings.applyAudioPreset(.concertEcho)
    settings.miniPlayerEnabled = true
    settings.stageBackdrop = .songFilm
    settings.lyricsEnabled = true
    settings.lyricLayerMode = .floating
    let music = MusicMonitor()
    let lyrics = LyricsService(cacheRoot: folder.appendingPathComponent("cache"))
    let audio = AudioSyncEngine()
    let overlays = OverlayWindowManager()
    let updates = UpdateChecker(current: "1.1.0", store: store) { "v1.2.0" }
    await updates.check()

    // Offscreen capture cannot draw Liquid Glass, so each tab is drawn on a plain background.
    for isLight in [false, true] {
        let theme = SettingsTheme(palette: .default, isLight: isLight)
        let tabs: [(SettingsTab, AnyView)] = [
            (.look, AnyView(LookSettingsView(settings: settings, music: music, lyrics: lyrics, theme: theme))),
            (.glow, AnyView(GlowSettingsView(settings: settings, theme: theme))),
            (.sound, AnyView(SoundSettingsView(settings: settings, audio: audio, theme: theme))),
            (.desktop, AnyView(DesktopSettingsView(settings: settings, overlays: overlays, theme: theme))),
            (.party, AnyView(PartySettingsView(settings: settings, party: overlays.party, hue: overlays.party.hue, theme: theme))),
            (.app, AnyView(GeneralSettingsView(settings: settings, music: music, audio: audio, updates: updates, theme: theme)))
        ]
        for (tab, content) in tabs {
            let page = VStack(alignment: .leading, spacing: 14) { content }
                .padding(16)
                .toggleStyle(SettingsToggleStyle())
                .frame(width: 336, height: 1250, alignment: .top)
                .background(isLight ? Color(white: 0.95) : Color(white: 0.08))
                .environment(\.colorScheme, isLight ? .light : .dark)
            try await write(page, size: CGSize(width: 336, height: 1250),
                            to: folder.appendingPathComponent("\(tab.rawValue)-\(isLight ? "light" : "dark").png"))
        }
    }
    let secrets = SecretStore(service: name)
    defer { try? secrets.remove() }
    let hue = HueController(store: secrets, configuration: {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeBridge.self]
        return config
    }, search: { [] })
    hue.setup(settings: settings, music: music, audio: audio)
    hue.pair(typed: "192.168.1.20")
    let lights = HueSettingsCard(settings: settings, hue: hue, theme: SettingsTheme(palette: .default, isLight: false))
        .padding(16).toggleStyle(SettingsToggleStyle()).background(Color(white: 0.08)).environment(\.colorScheme, .dark)
    try await write(lights, size: CGSize(width: 336, height: 460), to: folder.appendingPathComponent("Hue-paired.png")) {
        for _ in 0..<200 where hue.targets.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(200))
    }
    let welcome = OnboardingView(settings: settings, music: music, onFinish: {})
    try await write(welcome, size: CGSize(width: 980, height: 660), to: folder.appendingPathComponent("Welcome.png"))
}

private let snapshotLyrics = """
[00:01.00]मेरे साथ चलो
[00:04.00]तेरी आँखों में दिखता है सारा जहाँ मेरा, ओ मेरे दिलदार
[00:09.00]ਤੇਰੇ ਬਿਨਾਂ ਜੀਣਾ ਨਹੀਂ ਮੈਨੂੰ
[00:13.00]Walking home beneath the city lights with you tonight, my love
[00:18.00]Stay
[00:21.00]तेरे संग बीते हर पल
[00:25.00]The last line of the song
"""

/// Every kind of stage at common screen shapes, with short and long lines in three scripts.
@Test(.enabled(if: snapshotDirectory != nil), arguments: ["wide", "ultrawide", "tall", "laptop"])
@MainActor func stageLayouts(screen: String) async throws {
    let sizes = ["wide": CGSize(width: 1920, height: 1080), "ultrawide": CGSize(width: 3440, height: 1440),
                 "tall": CGSize(width: 900, height: 1500), "laptop": CGSize(width: 980, height: 660)]
    let size = try #require(sizes[screen])
    let folder = URL(fileURLWithPath: try #require(snapshotDirectory))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let name = "TunnTests." + UUID().uuidString
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    let settings = AppSettings(syncDefaults: store)
    let music = MusicMonitor()
    let lyrics = LyricsService(cacheRoot: folder.appendingPathComponent("cache"))
    lyrics.lines = LyricsService.parseLRC(snapshotLyrics, totalDuration: 200).lines
    music.currentTrack = TrackInfo(id: name, title: "North Wind", artist: "Example Artist", album: "Demo", duration: 200, artworkURL: nil, source: .spotify)
    music.isPlaying = true
    music.playbackPosition = 6.5
    func shoot(_ label: String) async throws {
        let stage = StageContentView(settings: settings, music: music, lyrics: lyrics, audio: AudioSyncEngine(), layout: settings.stageLayout)
            .padding(.horizontal, max(28, size.width * 0.04)).padding(.top, 84).padding(.bottom, 100)
            .frame(width: size.width, height: size.height)
            .background(Color(red: 0.08, green: 0.10, blue: 0.22))
            .environment(\.colorScheme, .dark)
        try await write(stage, size: size, to: folder.appendingPathComponent("stage-\(screen)-\(label).png"))
    }
    for layout in StageLayoutMode.allCases {
        settings.stageLayout = layout
        try await shoot("\(layout)")
    }
    settings.stageLayout = .splitStage
    let sung = lyrics.lines, song = music.currentTrack
    lyrics.lines = []
    lyrics.statusMessage = "No synced lyrics for this recording yet"
    try await shoot("noLyrics")
    music.currentTrack = .placeholder
    try await shoot("nothingPlaying")
    (lyrics.lines, music.currentTrack) = (sung, song)
    settings.stageBackdrop = .vinylStage
    try await shoot("vinyl")
    guard screen == "wide" else { return }
    settings.edgeLightEnabled = false
    for stage in [StageBackdropMode.pureBlack, .vinylStage] {
        settings.stageBackdrop = stage
        let party = PartySceneView(settings: settings, music: music, lyrics: lyrics, audio: AudioSyncEngine()).frame(width: size.width, height: size.height)
        try await write(party, size: size, to: folder.appendingPathComponent("party-\(stage)-start.png"))
        try await write(party, size: size, to: folder.appendingPathComponent("party-\(stage)-lyrics.png")) { try await Task.sleep(for: .seconds(7.5)) }
    }
    settings.stageBackdrop = .liquidSilk
    for style in LyricStyle.allCases {
        settings.lyricStyle = style
        try await shoot("style-\(style)")
    }
}

@MainActor private func write<V: View>(_ view: V, size: CGSize, to url: URL, prepare: () async throws -> Void = {}) async throws {
    let host = NSHostingView(rootView: view)
    host.sizingOptions = []
    host.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(250))
    try await prepare()
    let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: image)
    try #require(image.representation(using: .png, properties: [:])).write(to: url)
}
