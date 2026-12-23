import AppKit

/// Light around the edge of the screen that goes around the camera housing. Runs on the same host as the lyric scenes.
@MainActor
final class RimScene: LyricScene {
    let root = CALayer()
    func prepare(_ stage: SceneStage) {}
    func draw(_ moment: SceneMoment) {}
}
