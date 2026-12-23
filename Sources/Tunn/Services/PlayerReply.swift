import Foundation

/// Reads the text Tunn's AppleScripts return. Numbers use a decimal comma on some Macs.
enum PlayerReply {
    private static let separator = "|||"

    /// "playing|||id|||12,5". Nil when the player is stopped or said something else.
    static func state(_ reply: String) -> (isPlaying: Bool, id: String, position: Double)? {
        let parts = reply.components(separatedBy: separator)
        guard parts.count == 3 else { return nil }
        return (parts[0].lowercased() == "playing", parts[1], number(parts[2]))
    }

    /// "id|||duration|||artwork|||title|||artist|||album". Nil until the player knows the title.
    static func track(_ reply: String, idPrefix: String, source: MusicSource) -> TrackInfo? {
        let parts = reply.components(separatedBy: separator)
        guard parts.count >= 6, !parts[3].trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let duration = number(parts[1])
        return TrackInfo(
            id: idPrefix + parts[0],
            title: parts[3],
            artist: parts[4],
            album: parts[5],
            // Spotify counts in milliseconds, Apple Music in seconds.
            duration: source == .spotify && duration > 1000 ? duration / 1000 : duration,
            artworkURL: parts[2].isEmpty || parts[2] == "missing value" ? nil : parts[2],
            source: source
        )
    }

    private static func number(_ text: String) -> Double {
        Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
    }
}
