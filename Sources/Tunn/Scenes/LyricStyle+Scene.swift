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

    static let scenes: [LyricStyle] = [.depth, .drift, .constellation, .wheel, .wall, .orbit, .flight, .gravity, .rain]
    static let columns: [LyricStyle] = allCases.filter { !scenes.contains($0) }
}
