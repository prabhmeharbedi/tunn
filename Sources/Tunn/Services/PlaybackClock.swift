import Foundation

/// All timestamps are monotonic seconds. Filter normal jitter, snap to discontinuities.
struct PlaybackClock {
    private var anchor = 0.0
    private var timestamp = 0.0
    private var playing = false

    func position(at now: Double, duration: Double) -> Double {
        let estimate = anchor + (playing ? max(0, now - timestamp) : 0)
        return max(0, duration > 0 ? min(estimate, duration) : estimate)
    }

    mutating func sample(position: Double, at time: Double, playing: Bool, discontinuity: Bool) {
        let predicted = self.position(at: time, duration: 0)
        let error = position - predicted
        if discontinuity || !playing || !self.playing || abs(error) >= 0.20 {
            anchor = position
        } else {
            anchor = predicted + error * 0.25
        }
        timestamp = time
        self.playing = playing
    }
}

extension TrackInfo {
    var syncKey: String { "\(id)|\(Int(duration.rounded()))" }
}
