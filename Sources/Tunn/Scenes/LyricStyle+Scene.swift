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
        case .concert: return ConcertScene.self
        case .sunset: return SunsetScene.self
        case .window: return WindowScene.self
        case .mosaic: return MosaicScene.self
        case .echo: return EchoScene.self
        default: return nil
        }
    }

    /// These draw their own background, so they cannot float over other windows.
    var hidesWhatIsBehind: Bool { [.depth, .rain, .concert, .sunset, .mosaic].contains(self) }
    /// The closest style for lyrics that float over the desktop.
    var floating: LyricStyle { hidesWhatIsBehind ? .drift : self }

    static let scenes: [LyricStyle] = [.depth, .constellation, .concert, .window, .sunset, .mosaic, .echo, .orbit, .rain, .wall, .drift, .wheel, .flight, .gravity]
    static let columns: [LyricStyle] = allCases.filter { !scenes.contains($0) }
}
