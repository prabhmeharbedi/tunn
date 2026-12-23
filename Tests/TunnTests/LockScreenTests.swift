import AppKit
import Testing
@testable import Tunn

@Suite @MainActor struct LockScreenTests {
    private func shows(enabled: Bool = true, locked: Bool = true, playing: Bool = true, saver: Bool = false, unseen: Bool = false, preview: Bool = false) -> Bool {
        LockScreenStage.shouldShow(isEnabled: enabled, isLocked: locked, isPlaying: playing, isScreenSaverOn: saver, isUnseen: unseen, isPreviewing: preview)
    }

    @Test func onlyShowsWhileLockedAndPlaying() {
        #expect(shows())
        #expect(!shows(enabled: false))
        #expect(!shows(locked: false))
        #expect(!shows(playing: false))
        #expect(!shows(saver: true))
        #expect(!shows(unseen: true))
        #expect(shows(enabled: false, locked: false, playing: false, preview: true))
    }

    /// Someone typing a password must never type into Tunn.
    @Test func neverTakesTheKeyboard() {
        let panel = LockScreenPanel(contentRect: .init(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        #expect(!panel.canBecomeKey && !panel.canBecomeMain)
    }

    @Test func isOffUntilAskedFor() throws {
        let name = "TunnTests." + UUID().uuidString
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        let settings = AppSettings(syncDefaults: store)
        #expect(!settings.lockScreenEnabled)
        settings.lockScreenEnabled = true
        settings.lockScreenBackdrop = .cover
        let again = AppSettings(syncDefaults: store)
        #expect(again.lockScreenEnabled && again.lockScreenBackdrop == .cover)
    }
}
