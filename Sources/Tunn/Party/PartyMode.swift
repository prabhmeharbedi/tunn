import AppKit
import Combine
import SwiftUI

/// Shows the song across a whole screen, usually a TV, and lets Hue lights follow it.
@MainActor
final class PartyMode: ObservableObject {
    enum Phase: Equatable {
        case off
        case on(screen: String)
        /// The chosen TV is off or unplugged. The party returns when it does.
        case waiting(screen: String)
    }

    @Published private(set) var phase: Phase = .off
    @Published private(set) var screens: [PartyScreen] = []

    let hue: HueController
    var isOn: Bool { phase != .off }

    private var window: FullSceneWindow?
    private var shownScreen: UInt32?
    /// The TV that Automatic found. The party waits for it instead of moving to the Mac's own screen.
    private var foundTV: String?
    private var lookBefore: Look?
    private var lookFromParty: Look?
    private var awake: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    private var subscriptions: Set<AnyCancellable> = []
    private var settings: AppSettings?
    private var makeScene: (() -> NSView)?

    /// The stages that look best from across a room.
    static let looks: [StageBackdropMode] = [.songFilm, .liquidSilk, .vinylStage, .audioNebula, .prismPulse]

    init(hue: HueController? = nil) {
        self.hue = hue ?? HueController()
    }

    func setup(settings: AppSettings, music: MusicMonitor, lyrics: LyricsService, audio: AudioSyncEngine) {
        self.settings = settings
        hue.setup(settings: settings, music: music, audio: audio)
        makeScene = { NSHostingView(rootView: PartySceneView(settings: settings, music: music, lyrics: lyrics, audio: audio)) }
        screens = PartyScreen.connected
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
        settings.$partyScreen.dropFirst().removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.foundTV = nil
                self?.showOnBestScreen()
            }
            .store(in: &subscriptions)
        music.$currentTrack.map(\.id).removeDuplicates().dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.changeLook() }
            .store(in: &subscriptions)
    }

    func toggle() { isOn ? stop() : start() }

    func start() {
        guard !isOn, let settings else { return }
        lookBefore = Look(settings)
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Party Mode")
        phase = .waiting(screen: settings.partyScreen)
        showOnBestScreen()
        hue.startShow()
    }

    func stop() {
        guard isOn else { return }
        closeWindow()
        phase = .off
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        // Only undo what the party changed.
        if let settings, let lookBefore, Look(settings) == lookFromParty { lookBefore.apply(to: settings) }
        lookBefore = nil
        lookFromParty = nil
        foundTV = nil
        hue.stopShow()
    }

    private func screensChanged() {
        screens = PartyScreen.connected
        showOnBestScreen()
    }

    private func showOnBestScreen() {
        guard isOn, let settings, let makeScene else { return }
        let current = shownScreen ?? NSScreen.main.map(OverlayWindowManager.displayID)
        guard let target = PartyScreen.pick(named: settings.partyScreen, from: screens, current: current),
              foundTV == nil || target.isLikelyTV,
              let screen = NSScreen.screens.first(where: { OverlayWindowManager.displayID(for: $0) == target.id }) else {
            closeWindow()
            phase = .waiting(screen: foundTV ?? settings.partyScreen)
            return
        }
        if window == nil {
            let window = FullSceneWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .screenSaver
            window.backgroundColor = .black
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.onEscape = { [weak self] in self?.stop() }
            window.contentView = makeScene()
            self.window = window
        }
        window?.setFrame(screen.frame, display: true)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        shownScreen = target.id
        if settings.partyScreen.isEmpty, target.isLikelyTV { foundTV = target.name }
        phase = .on(screen: target.name)
    }

    private func closeWindow() {
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
        shownScreen = nil
    }

    private func changeLook() {
        guard isOn, let settings, settings.partyChangesLook else { return }
        // Someone who watches scenes gets the next scene, and someone who watches stages the next stage.
        if settings.lyricStyle.scene != nil {
            settings.lyricStyle = Self.next(after: settings.lyricStyle, in: LyricStyle.scenes)
        } else {
            settings.stageBackdrop = Self.next(after: settings.stageBackdrop, in: Self.looks)
        }
        lookFromParty = Look(settings)
    }

    private static func next<T: Equatable>(after current: T, in list: [T]) -> T {
        list[list.firstIndex(of: current).map { ($0 + 1) % list.count } ?? 0]
    }

    /// What the party changes from song to song.
    private struct Look: Equatable {
        let stage: StageBackdropMode
        let style: LyricStyle

        @MainActor init(_ settings: AppSettings) { (stage, style) = (settings.stageBackdrop, settings.lyricStyle) }

        @MainActor func apply(to settings: AppSettings) { (settings.stageBackdrop, settings.lyricStyle) = (stage, style) }
    }
}
