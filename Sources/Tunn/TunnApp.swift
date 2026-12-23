import SwiftUI
import AppKit
import Combine

@MainActor
final class AppCoordinator: ObservableObject {
    let settings: AppSettings = {
        AppSettings.importOldSettings()
        return AppSettings()
    }()
    let music = MusicMonitor()
    let lyrics = LyricsService()
    let audio = AudioSyncEngine()
    let overlays = OverlayWindowManager()
    let hotKeys = GlobalHotKeyManager()
    let playerKeys = PlayerKeys()
    let updates = UpdateChecker()

    private var hasStarted = false
    private var hasStartedServices = false
    private var cancellables: Set<AnyCancellable> = []

    func start(openStudio: @escaping () -> Void) {
        guard !hasStarted else { return }
        hasStarted = true

        music.onTrackChanged = { [weak self] track in
            self?.lyrics.fetchLyrics(for: track)
        }
        if settings.hasCompletedOnboarding { startServices() }
        overlays.setup(settings: settings, music: music, lyrics: lyrics, audio: audio, onOpenStudio: openStudio)

        hotKeys.registerDefaultHotKeys(
            onFullScreen: { [weak self] in self?.overlays.toggleFullScreen() },
            onStandbyLock: { [weak self] in self?.overlays.toggleStandby() },
            onCleanDesktop: { [weak self] in self?.settings.hideDesktopIcons.toggle() },
            onEdgeLight: { [weak self] in self?.settings.edgeLightEnabled.toggle() },
            onParty: { [weak self] in self?.overlays.toggleParty() }
        )
        playerKeys.start(
            isEnabled: { [weak self] in self?.settings.hasCompletedOnboarding == true },
            perform: { [weak self] in self?.perform($0) }
        )
    }

    private func perform(_ command: PlayerCommand) {
        switch command {
        case .playPause: music.togglePlayPause()
        case .next: music.nextTrack()
        case .previous: music.previousTrack()
        case .forward: music.skip(by: Self.skipLength)
        case .back: music.skip(by: -Self.skipLength)
        case .louder: music.changeVolume(by: Self.volumeStep)
        case .quieter: music.changeVolume(by: -Self.volumeStep)
        case .fullScreen: overlays.toggleFullScreen()
        case .party: overlays.toggleParty()
        case .nextStage:
            // Stages are not visible behind a scene.
            if let place = LyricStyle.scenes.firstIndex(of: settings.lyricStyle) {
                settings.lyricStyle = LyricStyle.scenes[(place + 1) % LyricStyle.scenes.count]
            } else {
                settings.stageBackdrop = settings.stageBackdrop.following
            }
        case .nextLyricStyle: settings.lyricStyle = settings.lyricStyle.following
        }
    }

    private static let skipLength = 10.0
    private static let volumeStep = 6

    /// Called once the welcome screen has explained why macOS is about to ask for access.
    func finishOnboarding() {
        settings.hasCompletedOnboarding = true
        startServices()
    }

    private func startServices() {
        guard !hasStartedServices else { return }
        hasStartedServices = true
        music.start(settings: settings)
        audio.bind(settings: settings, musicMonitor: music)
        music.films.bind(settings: settings, music: music, lyrics: lyrics)
        updates.start(settings: settings)

        // These two take effect immediately, not at the next play or pause.
        settings.$keepScreenAwake.dropFirst().removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.music.updateKeepAwake() }
            .store(in: &cancellables)
        settings.$dockAlbumIconEnabled.dropFirst().removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.music.updateDockIcon() }
            .store(in: &cancellables)
    }

    func shutdown() {
        hotKeys.unregisterAll()
        playerKeys.stop()
        updates.stop()
        overlays.lockScreen.stop()
        audio.stopTapAndFX(waitUntilDone: true)
        music.stop()
    }
}

final class TunnDelegate: NSObject, NSApplicationDelegate {
    var onTerminate: (() -> Void)?
    /// Work that has to finish before the app can quit, or nil if there is none.
    var beforeTerminate: (() -> Task<Void, Never>?)?

    private static let longestWait: Duration = .seconds(6)

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let work = MainActor.assumeIsolated({ beforeTerminate?() }) else { return .terminateNow }
        Task { @MainActor in
            // A bridge that stopped answering must not keep the app open.
            await work.wait(atMost: Self.longestWait)
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Two copies would fight over the shortcuts, the overlays and the sound.
    func applicationWillFinishLaunching(_ notification: Notification) {
        guard let id = Bundle.main.bundleIdentifier,
              let other = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .first(where: { $0 != .current && !$0.isTerminated }) else { return }
        other.activate()
        exit(0)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationWillTerminate(_ notification: Notification) {
        onTerminate?()
    }
}

@main
struct TunnApp: App {
    @NSApplicationDelegateAdaptor(TunnDelegate.self) private var delegate
    @StateObject private var coordinator = AppCoordinator()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Tunn Studio", id: "studio") {
            StudioDashboardView(
                settings: coordinator.settings,
                music: coordinator.music,
                lyrics: coordinator.lyrics,
                audio: coordinator.audio,
                overlays: coordinator.overlays,
                updates: coordinator.updates,
                onFinishOnboarding: { coordinator.finishOnboarding() }
            )
            .onAppear {
                let coord = coordinator
                delegate.onTerminate = { [weak coord] in
                    // The process exits right after this returns, so a Task would never run.
                    MainActor.assumeIsolated { coord?.shutdown() }
                }
                delegate.beforeTerminate = { [weak coord] in
                    guard let party = coord?.overlays.party else { return nil }
                    party.stop()
                    // Also true just after a party, while the lights are still being put back.
                    guard party.hue.isShowUnfinished else { return nil }
                    return Task { await party.hue.stopShowAndWait() }
                }
                coordinator.start {
                    openWindow(id: "studio")
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 980, height: 660)

        MenuBarExtra("Tunn", systemImage: "sparkles") {
            Text(coordinator.music.currentTrack.source == .none
                 ? "Tunn — Idle"
                 : "\(coordinator.music.currentTrack.title) — \(coordinator.music.currentTrack.artist)")
                .font(.caption)

            Divider()

            Button(coordinator.music.isPlaying ? "Pause" : "Play") {
                coordinator.music.togglePlayPause()
            }
            Button("Next Track") { coordinator.music.nextTrack() }
            Button("Previous Track") { coordinator.music.previousTrack() }

            Divider()

            Menu("Lyric Style") { LyricStylePicker(settings: coordinator.settings) }
            if LockScreenStage.isSupported {
                Toggle("Lyrics on the Lock Screen", isOn: Binding(
                    get: { coordinator.settings.lockScreenEnabled },
                    set: { coordinator.settings.lockScreenEnabled = $0 }
                ))
            }

            Divider()

            Toggle("Edge Lighting (⌃⌥E)", isOn: Binding(
                get: { coordinator.settings.edgeLightEnabled },
                set: { coordinator.settings.edgeLightEnabled = $0 }
            ))
            Toggle("Lyrics on the Desktop", isOn: Binding(
                get: { coordinator.settings.lyricsEnabled },
                set: { coordinator.settings.lyricsEnabled = $0 }
            ))
            Toggle("Desktop Mini-Player", isOn: Binding(
                get: { coordinator.settings.miniPlayerEnabled },
                set: { coordinator.settings.miniPlayerEnabled = $0 }
            ))
            Toggle("Live Song Wallpaper", isOn: Binding(
                get: { coordinator.settings.wallpaperEnabled },
                set: { coordinator.settings.wallpaperEnabled = $0 }
            ))
            Toggle("Clean Desktop / Hide Icons (⌃⌥D)", isOn: Binding(
                get: { coordinator.settings.hideDesktopIcons },
                set: { coordinator.settings.hideDesktopIcons = $0 }
            ))

            Divider()

            Button("Full-Screen Album (⌃⌥Space)") { coordinator.overlays.toggleFullScreen() }
            Button("Party Mode (⌃⌥P)") { coordinator.overlays.toggleParty() }
            Button(coordinator.settings.lockScreenEnabled && LockScreenStage.isSupported ? "Lock With Lyrics (⌃⌥L)" : "Standby Scene (⌃⌥L)") {
                coordinator.overlays.toggleStandby()
            }

            Divider()

            UpdateMenuItem(updates: coordinator.updates)
            Button("Open Tunn Studio...") {
                openWindow(id: "studio")
                NSApp.activate(ignoringOtherApps: true)
            }
            Button("Quit Tunn") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
