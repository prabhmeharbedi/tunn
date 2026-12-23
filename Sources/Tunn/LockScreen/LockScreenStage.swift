import AppKit
import Combine
import SwiftUI

/// A window over the lock screen. It counts as visible although macOS says that it is covered.
final class LockScreenPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Shows the song over the lock screen while the Mac is locked and music plays.
@MainActor
final class LockScreenStage: ObservableObject {
    static let previewLength: Duration = .seconds(9)
    /// How long the scene stays out of the way after a key press or a movement of the pointer.
    private static let stepAside = 6.0
    private static let checksPerSecond = 5.0

    /// True while someone is about to type a password.
    @Published private(set) var isSteppingAside = false
    @Published private(set) var isPreviewing = false
    private(set) var isLocked = false

    private var panels: [LockScreenPanel] = []
    private var observers: [NSObjectProtocol] = []
    private var watcher: Timer?
    private var lastTouch = -Double.infinity
    private var shownAt = 0.0
    private var pointer = NSPoint.zero
    private var activity: NSObjectProtocol?
    private var previewTask: Task<Void, Never>?
    private var isScreenSaverOn = false
    private var cancellables: Set<AnyCancellable> = []

    private weak var settings: AppSettings?
    private weak var music: MusicMonitor?
    private weak var lyrics: LyricsService?
    private weak var audio: AudioSyncEngine?

    static var isSupported: Bool { LockScreenSpace.isAvailable }

    func setup(settings: AppSettings, music: MusicMonitor, lyrics: LyricsService, audio: AudioSyncEngine) {
        (self.settings, self.music, self.lyrics, self.audio) = (settings, music, lyrics, audio)
        let center = DistributedNotificationCenter.default()
        func on(_ name: String, _ action: @escaping @MainActor (LockScreenStage) -> Void) {
            observers.append(center.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self.map(action) }
            })
        }
        on("com.apple.screenIsLocked") { $0.isLocked = true; $0.update() }
        on("com.apple.screenIsUnlocked") { $0.isLocked = false; $0.isScreenSaverOn = false; $0.update() }
        // A screen saver has the screen to itself.
        on("com.apple.screensaver.didstart") { $0.isScreenSaverOn = true; $0.update() }
        on("com.apple.screensaver.didstop") { $0.isScreenSaverOn = false; $0.update() }
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.rebuild() }
            .store(in: &cancellables)
        music.$isPlaying.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.update() }.store(in: &cancellables)
        settings.$lockScreenEnabled.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.update() }.store(in: &cancellables)
    }

    /// Shows the scene for a moment without locking anything.
    func preview() {
        guard Self.isSupported else { return }
        previewTask?.cancel()
        isPreviewing = true
        update()
        previewTask = Task { [weak self] in
            try? await Task.sleep(for: Self.previewLength)
            guard !Task.isCancelled else { return }
            self?.isPreviewing = false
            self?.update()
        }
    }

    /// Locks the Mac with the song on the lock screen.
    func lockMac() -> Bool { LockScreenSpace.lockMac() }

    func stop() {
        observers.forEach(DistributedNotificationCenter.default().removeObserver)
        observers = []
        cancellables = []
        previewTask?.cancel()
        hide()
    }

    static func shouldShow(isEnabled: Bool, isLocked: Bool, isPlaying: Bool, isScreenSaverOn: Bool, isPreviewing: Bool) -> Bool {
        isPreviewing || (isEnabled && isLocked && isPlaying && !isScreenSaverOn)
    }

    private func update() {
        guard let settings, let music else { return }
        let shows = Self.isSupported && Self.shouldShow(
            isEnabled: settings.lockScreenEnabled, isLocked: isLocked, isPlaying: music.isPlaying,
            isScreenSaverOn: isScreenSaverOn, isPreviewing: isPreviewing
        )
        if shows, panels.isEmpty { show() } else if !shows, !panels.isEmpty { hide() }
    }

    private func rebuild() {
        guard !panels.isEmpty else { return }
        hide()
        update()
    }

    private func show() {
        guard let settings, let music, let lyrics, let audio else { return }
        // macOS slows down apps whose windows it believes to be covered.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Lyrics on the lock screen")
        shownAt = CACurrentMediaTime()
        pointer = NSEvent.mouseLocation
        lastTouch = -.infinity
        isSteppingAside = false
        let screens = NSScreen.screens.filter { settings.isDisplayEnabled(OverlayWindowManager.displayID(for: $0)) }
        for screen in screens {
            // The clock and the password are on the first display.
            let isMain = screen == NSScreen.screens.first
            let scene = LockScreenSceneView(
                settings: settings, music: music, lyrics: lyrics, stage: self, audio: audio, hasLogin: isMain, notch: screen.notchSize
            )
            panels.append(makePanel(screen.frame, isClickable: false, content: scene))
            if isMain, settings.lockScreenControls {
                let size = LockScreenPlayer.size
                let frame = NSRect(x: screen.frame.minX + 36, y: screen.frame.minY + 34, width: size.width, height: size.height)
                panels.append(makePanel(frame, isClickable: true, content: LockScreenPlayer(settings: settings, music: music, stage: self)))
            }
        }
        let timer = Timer(timeInterval: 1 / Self.checksPerSecond, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForTouch() }
        }
        RunLoop.main.add(timer, forMode: .common)
        watcher = timer
    }

    private func hide() {
        watcher?.invalidate()
        watcher = nil
        activity.map(ProcessInfo.processInfo.endActivity)
        activity = nil
        for panel in panels {
            panel.orderOut(nil)
            panel.contentView = nil
        }
        panels = []
    }

    private func makePanel<Content: View>(_ frame: NSRect, isClickable: Bool, content: Content) -> LockScreenPanel {
        let panel = LockScreenPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = !isClickable
        panel.hidesOnDeactivate = false
        panel.canBecomeVisibleWithoutLogin = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: content)
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        LockScreenSpace.raise(panel)
        return panel
    }

    /// Asks macOS only how long ago a key was pressed, never which one.
    private func checkForTouch() {
        let now = CACurrentMediaTime()
        let sinceKey = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        let position = NSEvent.mouseLocation
        let moved = hypot(position.x - pointer.x, position.y - pointer.y) > 6
        pointer = position
        // The key or click that locked the Mac does not count.
        if now - shownAt > 1.2, moved || sinceKey < 1 / Self.checksPerSecond + 0.05 { lastTouch = now }
        let isAside = now - lastTouch < Self.stepAside
        if isAside != isSteppingAside { isSteppingAside = isAside }
    }
}

extension NSScreen {
    /// The camera housing at the top of the screen, or nil if there is none.
    var notchSize: CGSize? {
        guard safeAreaInsets.top > 0, let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea else { return nil }
        let width = frame.width - left.width - right.width
        return width > 20 ? CGSize(width: width, height: safeAreaInsets.top) : nil
    }
}
