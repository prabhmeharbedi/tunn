import AppKit
import SwiftUI

/// Runs a scene in time with the screen while a song plays, and does nothing when it cannot be seen.
@MainActor
class SceneHostView: NSView {
    private static let framesPerSecond: Float = 60

    /// Where the song is now, and what it sounds like.
    var moment: () -> SceneMoment = { SceneMoment(time: 0) }
    var isPlaying = false { didSet { if isPlaying != oldValue { update() } } }
    private(set) var scene: LyricScene?
    private var stage: SceneStage?
    private var stageAfterResize: SceneStage?
    private var link: CADisplayLink?
    private var sight: NSObjectProtocol?
    /// Keeps the picture moving where the display link stands still, which can happen over the lock screen.
    private var standIn: Timer?
    private var lastTick = 0.0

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
        // Laying a scene out again for every step of a resize would stutter.
        if !isNew, inLiveResize {
            stageAfterResize = stage
            return
        }
        stageAfterResize = nil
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

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        guard let next = stageAfterResize, let scene else { return }
        show(Swift.type(of: scene), on: next)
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
        standIn?.invalidate()
        standIn = nil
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
        // The window may be put on screen only after this, and one over the lock screen never says so.
        DispatchQueue.main.async { [weak self] in self?.update() }
    }

    @objc private func tick() {
        lastTick = CACurrentMediaTime()
        drawNow()
    }

    private func watchLink() {
        standIn?.invalidate()
        standIn = nil
        guard window is LockScreenPanel, link?.isPaused == false else { return }
        let timer = Timer(timeInterval: 1 / Double(Self.framesPerSecond), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, CACurrentMediaTime() - self.lastTick > 0.1 else { return }
                self.drawNow()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        standIn = timer
    }

    private func update() {
        let runs = isPlaying && scene != nil && WindowVisibility.isVisible(window)
        guard link?.isPaused == runs else { return }
        link?.isPaused = !runs
        watchLink()
        // Shows the right words after a pause or a seek while nothing was moving.
        if !runs { drawNow() }
    }

    deinit { sight.map(NotificationCenter.default.removeObserver) }
}
