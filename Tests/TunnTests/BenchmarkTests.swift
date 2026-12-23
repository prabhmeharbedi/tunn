import AppKit
import Darwin
import SwiftUI
import Testing
@testable import Tunn

private let requested = ProcessInfo.processInfo.environment["TUNN_BENCH"]

/// Instructions run by this process. Unlike processor time, other apps barely change it.
private func processInstructions() -> Double {
    var info = rusage_info_current()
    _ = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_CURRENT, $0) }
    }
    return Double(info.ri_instructions)
}

/// Without a real app loop, SwiftUI animates as fast as it can instead of once per screen refresh.
/// Started from a timer, because a loop started from the main queue would block that queue.
@MainActor private func runAppLoop() {
    NSApplication.shared.setActivationPolicy(.accessory)
    RunLoop.main.add(Timer(timeInterval: 0, repeats: false) { _ in MainActor.assumeIsolated { NSApp.run() } }, forMode: .common)
}

@MainActor private func stopAppLoop() {
    NSApp.stop(nil)
    // The loop only notices after the next event.
    if let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                      context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(event, atStart: true) }
}

/// Offscreen captures leave out glass, Metal and 3D turns. This saves what the window server really shows of the test's own window.
@MainActor private func saveWindow(_ window: NSWindow, to url: URL) throws {
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    let symbol = try #require(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"))
    let capture = unsafeBitCast(symbol, to: Capture.self)
    let onlyThisWindow: UInt32 = 1 << 3, withoutFrame: UInt32 = 1 << 0
    let image = try #require(capture(.null, onlyThisWindow, UInt32(window.windowNumber), withoutFrame)?.takeRetainedValue())
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: url)
}

/// Prints the billions of processor instructions per second a stage needs at 3440×1300 while a song plays:
/// TUNN_BENCH="Song Film/Ship (3D Wall),Liquid Silk/Classic Karaoke" scripts/test.sh --filter stageCost
/// TUNN_BENCH_HIDDEN=1 measures the same with the window out of sight, which should cost almost nothing.
@Test(.enabled(if: requested != nil)) @MainActor func stageCost() async throws {
    let name = "TunnTests." + UUID().uuidString
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    let lineCount = Int(ProcessInfo.processInfo.environment["TUNN_BENCH_LINES"] ?? "") ?? 60
    let lines: [String] = (0..<lineCount).map { (index: Int) -> String in
        let seconds = index * 3
        let time = String(format: "[%02d:%02d.00]", seconds / 60, seconds % 60)
        return time + "तेरी आँखों में दिखता है सारा जहाँ number \(index)"
    }
    let raw = lines.joined(separator: "\n")
    runAppLoop()
    defer { stopAppLoop() }
    for item in try #require(requested).split(separator: ",") {
        let parts = item.split(separator: "/").map(String.init)
        let settings = AppSettings(syncDefaults: store)
        settings.stageBackdrop = try #require(StageBackdropMode(rawValue: parts[0]))
        settings.lyricStyle = try #require(LyricStyle(rawValue: parts[1]))
        settings.edgeLightEnabled = parts.count > 2
        settings.hasCompletedOnboarding = true
        let music = MusicMonitor()
        let lyrics = LyricsService(cacheRoot: FileManager.default.temporaryDirectory.appendingPathComponent(name))
        lyrics.lines = LyricsService.parseLRC(raw, totalDuration: 200).lines
        music.currentTrack = TrackInfo(id: name, title: "North Wind", artist: "Example Artist", album: "", duration: 200, artworkURL: nil, source: .spotify)
        music.isPlaying = true
        music.artwork = ProcessInfo.processInfo.environment["TUNN_COVER"].flatMap { NSImage(contentsOfFile: $0) }
        let audio = AudioSyncEngine()
        music.films.bind(settings: settings, music: music, lyrics: lyrics)
        let view = StudioDashboardView(settings: settings, music: music, lyrics: lyrics, audio: audio, overlays: OverlayWindowManager(), updates: UpdateChecker())
        let size = CGSize(width: 3440, height: 1300)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // Nearly invisible and click-through, but still drawn, so it does not get in the way.
        window.alphaValue = ProcessInfo.processInfo.environment["TUNN_SNAPSHOTS"] == nil ? 0.02 : 1
        window.ignoresMouseEvents = true
        window.contentView = NSHostingView(rootView: view)
        window.setFrame(CGRect(origin: NSScreen.main?.frame.origin ?? .zero, size: size), display: true)
        if window.alphaValue == 1 { window.orderBack(nil) } else { window.orderFrontRegardless() }
        let started = CACurrentMediaTime()
        let ticker = Timer(timeInterval: 1.0 / 30, repeats: true) { _ in
            MainActor.assumeIsolated {
                let now = CACurrentMediaTime() - started
                if WindowVisibility.isVisible(window) { music.playbackPosition = 20 + now }
                audio.bass = 0.4 + 0.4 * sin(now * 6)
                audio.beatPulse = max(0, sin(now * 12))
            }
        }
        RunLoop.main.add(ticker, forMode: .common)
        let isHidden = ProcessInfo.processInfo.environment["TUNN_BENCH_HIDDEN"] != nil
        if isHidden { try await Task.sleep(for: .seconds(1)); window.orderOut(nil) }
        // Every change to what is on screen ends in a layout pass, so this counts the frames SwiftUI makes.
        var frames = 0
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { _, _ in frames += 1 }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        try await Task.sleep(for: .seconds(2))
        frames = 0
        let before = processInstructions(), clock = CACurrentMediaTime()
        try await Task.sleep(for: .seconds(6))
        let cost = (processInstructions() - before) / 1e9 / (CACurrentMediaTime() - clock)
        print(String(format: "BENCH %@: %.2f billion instructions/s, %.0f run loop turns/s", String(item), cost, Double(frames) / (CACurrentMediaTime() - clock)))
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        if let folder = ProcessInfo.processInfo.environment["TUNN_SNAPSHOTS"] {
            try saveWindow(window, to: URL(fileURLWithPath: folder).appendingPathComponent("window-\(item.replacingOccurrences(of: "/", with: "-")).png"))
        }
        ticker.invalidate()
        window.contentView = nil
        window.close()
    }
}
