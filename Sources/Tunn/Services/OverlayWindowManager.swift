import AppKit
import SwiftUI
import Combine

final class ClickThroughPanel: NSPanel {
    override var canBecomeKey: Bool { !ignoresMouseEvents }
    override var canBecomeMain: Bool { false }
}

final class DraggableHostingView<Content: View>: NSHostingView<Content> {
    var allowWindowDrag: Bool = true
    override var mouseDownCanMoveWindow: Bool { allowWindowDrag }
}

/// Transparent NSView that initiates a native WindowServer drag on mouseDown.
/// Placed behind SwiftUI buttons/sliders so interactive controls still work normally.
struct WindowDragArea: NSViewRepresentable {
    var isEnabled: Bool = true

    func makeNSView(context: Context) -> WindowDragNSView {
        let view = WindowDragNSView()
        view.isDragEnabled = isEnabled
        return view
    }

    func updateNSView(_ nsView: WindowDragNSView, context: Context) {
        nsView.isDragEnabled = isEnabled
    }

    final class WindowDragNSView: NSView {
        var isDragEnabled: Bool = true
        override var mouseDownCanMoveWindow: Bool { isDragEnabled }

        override func mouseDown(with event: NSEvent) {
            if isDragEnabled, let window = self.window {
                window.performDrag(with: event)
            } else {
                super.mouseDown(with: event)
            }
        }
    }
}

final class FullSceneWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    var onEscape: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onEscape?()
        } else {
            super.keyDown(with: event)
        }
    }
}

@MainActor
final class OverlayWindowManager: ObservableObject {
    @Published var isFullScreenOpen: Bool = false
    @Published var isStandbyOpen: Bool = false

    let party = PartyMode()
    let lockScreen = LockScreenStage()

    private var edgeWindows: [UInt32: ClickThroughPanel] = [:]
    private var wallpaperWindows: [UInt32: NSWindow] = [:]
    private var desktopCloakWindows: [UInt32: NSWindow] = [:]
    private var lyricsPanel: ClickThroughPanel?
    private var miniPlayerPanel: ClickThroughPanel?
    private var fullScreenWindow: FullSceneWindow?
    private var standbyWindow: FullSceneWindow?

    private var settings: AppSettings?
    private var music: MusicMonitor?
    private var lyrics: LyricsService?
    private var audio: AudioSyncEngine?
    private var openStudioAction: (() -> Void)?
    private var cancellables = Set<AnyCancellable>()
    private var appliedPlacement: LyricPlacement?

    func setup(
        settings: AppSettings,
        music: MusicMonitor,
        lyrics: LyricsService,
        audio: AudioSyncEngine,
        onOpenStudio: @escaping () -> Void
    ) {
        self.settings = settings
        self.music = music
        self.lyrics = lyrics
        self.audio = audio
        self.openStudioAction = onOpenStudio

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.syncAllOverlays()
            }
        }

        settings.objectWillChange
            .debounce(for: .milliseconds(40), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncAllOverlays()
            }
            .store(in: &cancellables)

        party.setup(settings: settings, music: music, lyrics: lyrics, audio: audio)
        lockScreen.setup(settings: settings, music: music, lyrics: lyrics, audio: audio)
        syncAllOverlays()
    }

    func toggleParty() {
        closeFullScreen()
        closeStandby()
        party.toggle()
    }

    func syncAllOverlays() {
        syncEdgeWindows()
        syncLyricsPanel()
        syncMiniPlayerPanel()
        syncWallpaperWindows()
        syncDesktopCloakWindows()
    }

    // MARK: - 1. Multi-Monitor Edge Light Panels

    private func syncEdgeWindows() {
        guard let settings = settings, let music = music, let audio = audio else { return }

        guard settings.edgeLightEnabled && settings.wholeScreenEdgeLight else {
            for win in edgeWindows.values { win.orderOut(nil) }
            return
        }

        let currentScreens = NSScreen.screens
        edgeWindows = Self.connected(edgeWindows)

        for screen in currentScreens {
            let id = Self.displayID(for: screen)
            if !settings.isDisplayEnabled(id) {
                edgeWindows[id]?.orderOut(nil)
                continue
            }

            if let existing = edgeWindows[id] {
                existing.setFrame(screen.frame, display: true)
                existing.orderFrontRegardless()
            } else {
                let panel = ClickThroughPanel(
                    contentRect: screen.frame,
                    styleMask: [.borderless, .nonactivatingPanel],
                    backing: .buffered,
                    defer: false
                )
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.hasShadow = false
                panel.ignoresMouseEvents = true
                panel.level = .statusBar
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
                panel.contentView = NSHostingView(rootView: EdgeLightView(settings: settings, music: music, audio: audio, notch: screen.notchSize))
                panel.setFrame(screen.frame, display: true)
                panel.orderFrontRegardless()
                edgeWindows[id] = panel
            }
        }
    }

    // MARK: - 2. Floating / Draggable Kinetic Lyrics Panel

    private func syncLyricsPanel() {
        guard let settings = settings, let music = music, let lyrics = lyrics, let audio = audio else { return }

        guard settings.lyricsEnabled else {
            lyricsPanel?.orderOut(nil)
            return
        }

        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // A scene uses the whole screen, so it is never in the way of clicks.
        let isScene = settings.lyricStyle.scene != nil
        let isCompactPill = (settings.lyricStyle == .glassPill)
        let panelW: CGFloat = isScene ? screenFrame.width : isCompactPill ? min(540, screenFrame.width * 0.45) : min(780, screenFrame.width * 0.65)
        let panelH: CGFloat = isScene ? screenFrame.height : isCompactPill ? 120 : 260

        let targetOrigin: NSPoint = {
            if isScene { return screenFrame.origin }
            switch settings.lyricPlacement {
            case .center:
                return NSPoint(x: screenFrame.midX - panelW / 2, y: screenFrame.midY - panelH / 2)
            case .top:
                return NSPoint(x: screenFrame.midX - panelW / 2, y: screenFrame.maxY - panelH - 18)
            case .bottom:
                return NSPoint(x: screenFrame.midX - panelW / 2, y: screenFrame.minY + 32)
            case .left:
                return NSPoint(x: screenFrame.minX + 32, y: screenFrame.midY - panelH / 2)
            case .right:
                return NSPoint(x: screenFrame.maxX - panelW - 32, y: screenFrame.midY - panelH / 2)
            }
        }()

        let isDesktopOnly = (settings.lyricLayerMode == .desktop)
        let targetLevel: NSWindow.Level = isDesktopOnly
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
            : .floating
        let targetBehavior: NSWindow.CollectionBehavior = isDesktopOnly
            ? [.canJoinAllSpaces, .stationary, .ignoresCycle]
            : [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let effectiveClickThrough = isDesktopOnly || isScene ? true : settings.lyricsClickThrough

        if let panel = lyricsPanel {
            panel.level = targetLevel
            panel.collectionBehavior = targetBehavior
            panel.ignoresMouseEvents = effectiveClickThrough
            panel.isMovable = !effectiveClickThrough
            panel.isMovableByWindowBackground = !effectiveClickThrough
            if let hosting = panel.contentView as? DraggableHostingView<KineticLyricsView> {
                hosting.allowWindowDrag = !effectiveClickThrough
            }
            // Move for a new placement or size only, so a position the user dragged to is kept.
            if appliedPlacement != settings.lyricPlacement
                || abs(panel.frame.width - panelW) > 4 || abs(panel.frame.height - panelH) > 4 {
                panel.setFrame(NSRect(origin: targetOrigin, size: NSSize(width: panelW, height: panelH)), display: true)
            }
            if isDesktopOnly {
                panel.orderBack(nil)
            } else {
                panel.orderFrontRegardless()
            }
        } else {
            let panel = ClickThroughPanel(
                contentRect: NSRect(origin: targetOrigin, size: NSSize(width: panelW, height: panelH)),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = effectiveClickThrough
            panel.isMovable = !effectiveClickThrough
            panel.isMovableByWindowBackground = !effectiveClickThrough
            panel.level = targetLevel
            panel.collectionBehavior = targetBehavior
            let hosting = DraggableHostingView(
                rootView: KineticLyricsView(settings: settings, music: music, lyrics: lyrics, audio: audio)
            )
            hosting.allowWindowDrag = !effectiveClickThrough
            panel.contentView = hosting
            if isDesktopOnly {
                panel.orderBack(nil)
            } else {
                panel.orderFrontRegardless()
            }
            lyricsPanel = panel
        }
        appliedPlacement = settings.lyricPlacement
    }

    /// Closes windows that belonged to a monitor that is no longer connected.
    private static func connected<W: NSWindow>(_ windows: [UInt32: W]) -> [UInt32: W] {
        let active = Set(NSScreen.screens.map { displayID(for: $0) })
        windows.filter { !active.contains($0.key) }.values.forEach { $0.orderOut(nil) }
        return windows.filter { active.contains($0.key) }
    }

    // MARK: - 3. Floating Desktop Mini-Player

    private func syncMiniPlayerPanel() {
        guard let settings = settings, let music = music, let audio = audio else { return }

        guard settings.miniPlayerEnabled else {
            miniPlayerPanel?.orderOut(nil)
            return
        }

        if let panel = miniPlayerPanel {
            panel.isMovable = true
            panel.isMovableByWindowBackground = true
            panel.orderFrontRegardless()
        } else {
            let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let rect = NSRect(x: screenFrame.maxX - 350, y: screenFrame.minY + 48, width: 324, height: 164)
            let panel = ClickThroughPanel(
                contentRect: rect,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = false
            panel.isMovable = true
            panel.isMovableByWindowBackground = true
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            let hosting = DraggableHostingView(
                rootView: DesktopPlayerView(
                    settings: settings,
                    music: music,
                    audio: audio,
                    onOpenFullScreen: { [weak self] in self?.toggleFullScreen() },
                    onOpenStudio: { [weak self] in self?.openStudioAction?() }
                )
            )
            hosting.allowWindowDrag = true
            panel.contentView = hosting
            panel.setFrameAutosaveName("TunnMiniPlayer")
            panel.orderFrontRegardless()
            miniPlayerPanel = panel
        }
    }

    // MARK: - 4. Live Song Wallpaper (Desktop Level — Below Icons)

    private func syncWallpaperWindows() {
        guard let settings = settings, let music = music, let audio = audio else { return }

        guard settings.wallpaperEnabled else {
            for win in wallpaperWindows.values { win.orderOut(nil) }
            return
        }

        wallpaperWindows = Self.connected(wallpaperWindows)
        let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        for screen in NSScreen.screens {
            let id = Self.displayID(for: screen)
            if let existing = wallpaperWindows[id] {
                existing.setFrame(screen.frame, display: true)
                existing.orderBack(nil)
            } else {
                let win = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                win.isOpaque = true
                win.backgroundColor = .black
                win.ignoresMouseEvents = true
                win.level = desktopLevel
                win.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
                win.contentView = NSHostingView(rootView: LiveWallpaperView(settings: settings, music: music, audio: audio))
                win.setFrame(screen.frame, display: true)
                win.orderBack(nil)
                wallpaperWindows[id] = win
            }
        }
    }

    // MARK: - 5. Clean Desktop Sparkle (Hides Desktop Icons Without Restarting Finder!)

    private func syncDesktopCloakWindows() {
        guard let settings = settings, let music = music, let audio = audio else { return }

        guard settings.hideDesktopIcons else {
            for win in desktopCloakWindows.values { win.orderOut(nil) }
            return
        }

        desktopCloakWindows = Self.connected(desktopCloakWindows)
        // Sits right above desktop icons, strictly below every normal application window
        let cloakLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        for screen in NSScreen.screens {
            let id = Self.displayID(for: screen)
            if let existing = desktopCloakWindows[id] {
                existing.setFrame(screen.frame, display: true)
                existing.orderFront(nil)
            } else {
                let win = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                win.isOpaque = true
                win.backgroundColor = .black
                win.ignoresMouseEvents = true
                win.level = cloakLevel
                win.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
                win.contentView = NSHostingView(rootView: LiveWallpaperView(settings: settings, music: music, audio: audio))
                win.setFrame(screen.frame, display: true)
                win.orderFront(nil)
                desktopCloakWindows[id] = win
            }
        }
    }

    // MARK: - 6. Full-Screen Album Takeover (⌃⌥Space)

    func toggleFullScreen() {
        if isFullScreenOpen {
            closeFullScreen()
        } else {
            openFullScreen()
        }
    }

    func openFullScreen() {
        guard let settings = settings, let music = music, let lyrics = lyrics, let audio = audio else { return }
        closeStandby()

        let screen = NSScreen.main ?? NSScreen.screens.first
        let frame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let win = FullSceneWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.level = .screenSaver
        win.backgroundColor = .black
        win.isOpaque = true
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.onEscape = { [weak self] in self?.closeFullScreen() }
        win.contentView = NSHostingView(
            rootView: FullScreenSceneView(settings: settings, music: music, lyrics: lyrics, audio: audio) { [weak self] in
                self?.closeFullScreen()
            }
        )
        win.setFrame(frame, display: true)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        fullScreenWindow = win
        isFullScreenOpen = true
    }

    func closeFullScreen() {
        fullScreenWindow?.orderOut(nil)
        fullScreenWindow = nil
        isFullScreenOpen = false
    }

    // MARK: - 7. Ambient Standby / Lock Screen Scene (⌃⌥L)

    /// With the lock screen turned on this locks the Mac. Otherwise it opens a scene that looks like one.
    func toggleStandby() {
        if !isStandbyOpen, settings?.lockScreenEnabled == true, LockScreenStage.isSupported, lockScreen.lockMac() { return }
        if isStandbyOpen {
            closeStandby()
        } else {
            openStandby()
        }
    }

    func openStandby() {
        guard let settings = settings, let music = music, let lyrics = lyrics, let audio = audio else { return }
        closeFullScreen()

        let screen = NSScreen.main ?? NSScreen.screens.first
        let frame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let win = FullSceneWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.level = .screenSaver
        win.backgroundColor = .black
        win.isOpaque = true
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.onEscape = { [weak self] in self?.closeStandby() }
        win.contentView = NSHostingView(
            rootView: StandbyLockSceneView(settings: settings, music: music, lyrics: lyrics, audio: audio) { [weak self] in
                self?.closeStandby()
            }
        )
        win.setFrame(frame, display: true)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        standbyWindow = win
        isStandbyOpen = true
    }

    func closeStandby() {
        standbyWindow?.orderOut(nil)
        standbyWindow = nil
        isStandbyOpen = false
    }

    static func displayID(for screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
