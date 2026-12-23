import AppKit
import SwiftUI

/// Runs a scene in time with the screen while a song plays, and does nothing when it cannot be seen.
@MainActor
class SceneHostView: NSView {
    private static let framesPerSecond: Float = 60

    /// Where the song is now, and what it sounds like.
    var moment: () -> SceneMoment = { SceneMoment(time: 0) }
    var isPlaying = false { didSet { if isPlaying != oldValue { update() } } }
    /// Windows over the lock screen say that they cannot be seen, although they can.
    var isAlwaysSeen = false { didSet { update() } }

    private(set) var scene: LyricScene?
    private var stage: SceneStage?
    private var link: CADisplayLink?
    private var sight: NSObjectProtocol?

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
        layer?.masksToBounds = true
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used from a nib") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ type: LyricScene.Type, on stage: SceneStage) {
        let isNew = scene.map { Swift.type(of: $0) != type } ?? true
        guard isNew || stage != self.stage, stage.size.width > 1, stage.size.height > 1 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if isNew {
            scene?.root.removeFromSuperlayer()
            let next = type.init()
            next.root.isGeometryFlipped = true
            layer?.addSublayer(next.root)
            scene = next
        }
        self.stage = stage
        scene?.root.frame = CGRect(origin: .zero, size: stage.size)
        scene?.prepare(stage)
        CATransaction.commit()
        drawNow()
        update()
    }

    func drawNow() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scene?.draw(moment())
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        sight.map(NotificationCenter.default.removeObserver)
        sight = nil
        link?.invalidate()
        link = nil
        guard let window else { return }
        sight = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.update() } }
        let link = displayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: Self.framesPerSecond, preferred: Self.framesPerSecond)
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        self.link = link
        update()
    }

    @objc private func tick() { drawNow() }

    private func update() {
        let runs = isPlaying && scene != nil && (isAlwaysSeen || WindowVisibility.isVisible(window))
        guard link?.isPaused == runs else { return }
        link?.isPaused = !runs
        // Shows the right words after a pause or a seek while nothing was moving.
        if !runs { drawNow() }
    }

    deinit { sight.map(NotificationCenter.default.removeObserver) }
}
