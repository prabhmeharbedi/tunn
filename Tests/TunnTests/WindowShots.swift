import AppKit
import SwiftUI
import Testing
@testable import Tunn

private let shotFolder = ProcessInfo.processInfo.environment["TUNN_WINDOWS"]
private let coverPath = ProcessInfo.processInfo.environment["TUNN_COVER"]

/// Photographs real windows, drawn by macOS behind the desktop picture:
/// TUNN_WINDOWS=/some/folder TUNN_COVER=/a/cover.jpg swift test --filter realWindows
@Test(.enabled(if: shotFolder != nil))
@MainActor func realWindows() async throws {
    let folder = URL(fileURLWithPath: try #require(shotFolder))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let name = "TunnTests." + UUID().uuidString
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    let settings = AppSettings(syncDefaults: store)
    settings.hasCompletedOnboarding = true
    let music = MusicMonitor(), audio = AudioSyncEngine(), overlays = OverlayWindowManager()
    let lyrics = LyricsService(cacheRoot: folder.appendingPathComponent("cache"))
    lyrics.lines = LyricsService.parseLRC(snapshotLyrics, totalDuration: 200).lines
    music.currentTrack = TrackInfo(id: name, title: "North Wind", artist: "Example Artist", album: "Demo", duration: 200, artworkURL: nil, source: .spotify)
    music.isPlaying = true
    // The song stands still at 0, so the lyrics are moved instead.
    settings.lyricsOffsetSeconds = 6.5
    music.artwork = coverPath.flatMap(NSImage.init(contentsOfFile:))
    let laptop = CGSize(width: 1512, height: 982), notch = CGSize(width: 185, height: 32)

    let studio = StudioDashboardView(settings: settings, music: music, lyrics: lyrics, audio: audio, overlays: overlays, updates: UpdateChecker(current: "1.2.0", store: store) { "v1.2.0" })
    for style in LyricStyle.allCases where style.scene != nil {
        settings.lyricStyle = style
        try await photograph(studio, size: CGSize(width: 1240, height: 780), to: folder.appendingPathComponent("studio-\(style).png"))
    }
    for backdrop in LockScreenBackdrop.allCases {
        settings.lyricStyle = backdrop == .black ? .depth : .drift
        settings.lockScreenBackdrop = backdrop
        let lock = LockScreenSceneView(settings: settings, music: music, lyrics: lyrics, stage: LockScreenStage(), audio: audio, hasLogin: true, notch: notch)
        try await photograph(lock, size: laptop, to: folder.appendingPathComponent("lock-\(backdrop).png"))
    }
    settings.lyricStyle = .depth
    let standby = StandbyLockSceneView(settings: settings, music: music, lyrics: lyrics, audio: audio) {}
    try await photograph(standby, size: laptop, to: folder.appendingPathComponent("full-standby.png"))
    settings.lyricStyle = .orbit
    let takeover = FullScreenSceneView(settings: settings, music: music, lyrics: lyrics, audio: audio) {}
    try await photograph(takeover, size: laptop, to: folder.appendingPathComponent("full-screen.png"))
    settings.lyricStyle = .classicKaraoke
    try await photograph(studio, size: CGSize(width: 1240, height: 780), to: folder.appendingPathComponent("full-stages.png"))
    let party = PartySceneView(settings: settings, music: music, lyrics: lyrics, audio: audio)
    try await photograph(party, size: laptop, to: folder.appendingPathComponent("full-party.png"))
    let rim = EdgeLightView(settings: settings, music: music, audio: audio, notch: notch)
    try await photograph(rim, size: laptop, to: folder.appendingPathComponent("rim.png"))
}

@MainActor private func photograph<V: View>(_ view: V, size: CGSize, to url: URL) async throws {
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.isOpaque = false
    window.backgroundColor = .clear
    window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 5)
    window.ignoresMouseEvents = true
    window.collectionBehavior = [.stationary, .ignoresCycle]
    window.contentView = NSHostingView(rootView: view)
    window.setFrame(CGRect(origin: .zero, size: size), display: true)
    window.orderBack(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(for: .seconds(2))
    // The newer way to take a picture asks for permission to record the screen, even for a window of our own.
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    let symbol = try #require(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"))
    let capture = unsafeBitCast(symbol, to: Capture.self)
    let onlyThisWindow: UInt32 = 1 << 3, withoutFrame: UInt32 = 1
    let image = try #require(capture(.null, onlyThisWindow, UInt32(window.windowNumber), withoutFrame)).takeRetainedValue()
    try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: url)
}
