import Foundation

/// Turns the music into light colors. It holds the safety limits, so nothing else may set lights during a party.
struct HueShow {
    struct Levels {
        var bass = 0.0
        var mids = 0.0
        var beat = 0.0
    }

    /// Photosensitivity guidance is at most three flashes a second. This stays well under it.
    static let shortestTimeBetweenPulses = 0.5
    /// A pulse adds at most this much, so lights swell and never go between dark and full.
    static let pulseDepth = 0.30
    static let redPulseDepth = 0.12

    private static let beatThreshold = 0.55
    private static let pulseRise = 0.09
    private static let pulseFade = 0.42
    private static let floor = 0.30
    /// How long a new song's colors take to arrive, so skipping quickly through songs cannot flash.
    private static let paletteFade = 1.2

    private var lastPulse = -10.0
    private var wasBeating = false
    private var swell = 0.0
    private var time = 0.0
    private var shownPalette: [HueColor] = []
    private var shownBrightness: Double?

    /// - Parameter positions: where each light is, from -1 (left) to 1 (right).
    /// - Returns: one color per light.
    mutating func colors(palette: [HueColor], positions: [Double], levels: Levels, isPlaying: Bool, pulses: Bool,
                         brightness: Double, elapsed: Double) -> [HueColor] {
        guard !palette.isEmpty else { return positions.map { _ in HueColor(red: 0, green: 0, blue: 0) } }
        time += elapsed
        let step = min(1, elapsed / Self.paletteFade)
        shownPalette = shownPalette.count == palette.count ? zip(shownPalette, palette).map { $0.mixed(with: $1, step) } : palette
        let wanted = brightness.clamped(to: 0...1), previous = shownBrightness ?? wanted
        let dimming = previous + (wanted - previous) * step
        shownBrightness = dimming
        // Slow enough that loudness alone can never look like a flash.
        let target = isPlaying ? (levels.bass * 0.6 + levels.mids * 0.4).clamped(to: 0...1) : 0
        swell += (target - swell) * min(1, elapsed / 0.6)

        let isBeating = levels.beat > Self.beatThreshold
        if isPlaying, pulses, isBeating, !wasBeating, time - lastPulse >= Self.shortestTimeBetweenPulses { lastPulse = time }
        wasBeating = isBeating
        let pulse = Self.pulseShape(time - lastPulse)

        return positions.map { position in
            let place = (position + 1) / 2 * Double(shownPalette.count - 1) + time * 0.06
            let color = Self.color(at: place, in: shownPalette)
            let depth = color.isStrongRed ? Self.redPulseDepth : Self.pulseDepth
            let level = Self.floor + (1 - Self.floor - Self.pulseDepth) * swell + depth * pulse
            return color.scaled(level * dimming)
        }
    }

    private static func pulseShape(_ age: Double) -> Double {
        if age < 0 { return 0 }
        return age < pulseRise ? age / pulseRise : exp(-(age - pulseRise) / pulseFade * 2.2)
    }

    /// Moves through the palette and back to its start without a jump.
    static func color(at place: Double, in palette: [HueColor]) -> HueColor {
        let wrapped = place.truncatingRemainder(dividingBy: Double(palette.count))
        let index = Int(wrapped)
        return palette[index % palette.count].mixed(with: palette[(index + 1) % palette.count], wrapped - Double(index))
    }
}
