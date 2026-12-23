import AppKit
import SwiftUI
import Testing
@testable import Tunn

@MainActor private final class Counter { var frames = 0 }

/// What nobody can see costs nothing, and it comes back when the window does.
@Test @MainActor func animationStopsWhileHiddenAndComesBack() async throws {
    #expect(!WindowVisibility.isVisible(nil))
    let counter = Counter()
    let view = LiveTimeline(fps: 30, isPlaying: true) { date in
        let _ = { counter.frames += 1 }()
        Text("\(date.timeIntervalSinceReferenceDate)")
    }
    let window = NSWindow(contentRect: CGRect(x: 80, y: 80, width: 120, height: 60), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0.02
    window.ignoresMouseEvents = true
    window.contentView = NSHostingView(rootView: view)
    defer { window.contentView = nil; window.close() }
    #expect(!WindowVisibility.isVisible(window))
    // Longer than a new view waits before it looks, so a window shown late must still come alive.
    try await Task.sleep(for: .milliseconds(1200))

    func framesDuring(_ milliseconds: Int) async throws -> Int {
        let before = counter.frames
        try await Task.sleep(for: .milliseconds(milliseconds))
        return counter.frames - before
    }
    window.orderFrontRegardless()
    for _ in 0..<50 where !WindowVisibility.isVisible(window) { try await Task.sleep(for: .milliseconds(20)) }
    // A build machine may have no screen to show a window on.
    guard WindowVisibility.isVisible(window) else { return }
    #expect(try await framesDuring(600) > 5)

    window.orderOut(nil)
    try await Task.sleep(for: .milliseconds(300))
    #expect(try await framesDuring(600) <= 1)

    window.orderFrontRegardless()
    try await Task.sleep(for: .milliseconds(300))
    #expect(try await framesDuring(600) > 5)
}
