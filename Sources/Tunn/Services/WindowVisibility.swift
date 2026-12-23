import AppKit
import SwiftUI

/// Whether anyone can see Tunn. Nothing should be drawn for a window that is covered, closed or on another desktop.
@MainActor
enum WindowVisibility {
    static func isVisible(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        // macOS says that windows over the lock screen are covered.
        if window is LockScreenPanel { return window.isVisible }
        return window.isVisible && window.occlusionState.contains(.visible)
    }

    /// The menu bar icon has a window of its own, which is nearly always visible.
    static var isAnyWindowVisible: Bool {
        NSApplication.shared.windows.contains { isVisible($0) && !$0.className.contains("StatusBar") }
    }
}

/// Redraws its content while a song plays, and stops as soon as its window cannot be seen.
struct LiveTimeline<Content: View>: View {
    let fps: Double
    let isPlaying: Bool
    @ViewBuilder let content: (Date) -> Content

    /// True until the window says otherwise, so the first picture is never missing.
    @State private var isSeen = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / fps, paused: !isPlaying || !isSeen)) { timeline in
            content(timeline.date)
        }
        .background(WindowSightReader(isSeen: $isSeen))
    }
}

private struct WindowSightReader: NSViewRepresentable {
    @Binding var isSeen: Bool

    func makeNSView(context: Context) -> SightView { SightView() }

    func updateNSView(_ view: SightView, context: Context) {
        view.onChange = { seen in if isSeen != seen { isSeen = seen } }
    }

    final class SightView: NSView {
        private static let settleTime = Duration.seconds(1)

        var onChange: ((Bool) -> Void)?
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObserving()
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.report() }
            }
            // A window that opens out of sight, on another desktop for example, never sends a change.
            Task { [weak self] in
                try? await Task.sleep(for: Self.settleTime)
                guard let self, self.window?.isVisible == true else { return }
                self.report()
            }
        }

        private func report() { onChange?(WindowVisibility.isVisible(window)) }

        private func stopObserving() {
            observer.map(NotificationCenter.default.removeObserver)
            observer = nil
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        deinit { observer.map(NotificationCenter.default.removeObserver) }
    }
}
