import SwiftUI

extension View {
    /// Presents a custom-drawn scrubber to VoiceOver as one adjustable control.
    func playbackPositionAccessibility(
        position: Double, duration: Double, onSeek: @escaping (Double) -> Void
    ) -> some View {
        let step = 10.0
        return accessibilityElement()
            .accessibilityLabel("Playback position")
            .accessibilityValue("\(PlaybackTime.label(position)) of \(PlaybackTime.label(duration))")
            .accessibilityAdjustableAction { direction in
                guard duration > 0 else { return }
                switch direction {
                case .increment: onSeek(min(duration, position + step))
                case .decrement: onSeek(max(0, position - step))
                @unknown default: break
                }
            }
    }
}

enum PlaybackTime {
    static func label(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
