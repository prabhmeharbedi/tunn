extension LyricStyle {
    /// The full-picture animation, for the styles that have one.
    @MainActor var scene: LyricScene.Type? {
        switch self {
        case .depth: return DepthScene.self
        case .drift: return DriftScene.self
        case .constellation: return ConstellationScene.self
        case .wheel: return WheelScene.self
        case .wall: return WallScene.self
        case .orbit: return OrbitScene.self
        case .flight: return FlightScene.self
        case .gravity: return GravityScene.self
        case .rain: return RainScene.self
        default: return nil
        }
    }

    /// These draw their own background, so they cannot float over other windows.
    var hidesWhatIsBehind: Bool { self == .depth || self == .rain }
    /// The closest style for lyrics that float over the desktop.
    var floating: LyricStyle { hidesWhatIsBehind ? .drift : self }

    static let scenes: [LyricStyle] = [.depth, .drift, .constellation, .wheel, .wall, .orbit, .flight, .gravity, .rain]
    static let columns: [LyricStyle] = allCases.filter { !scenes.contains($0) }
}
