import AppKit
import QuartzCore

/// Pairs with a bridge and runs the lights during Party Mode.
@MainActor
final class HueController: ObservableObject {
    enum Phase: Equatable {
        case unpaired, searching, waitingForButton, ready, starting, running
    }

    @Published private(set) var phase: Phase
    @Published private(set) var problem: String?
    @Published private(set) var found: [HueBridgeFound] = []
    @Published private(set) var targets: [HueTarget] = []

    private let store: SecretStore
    private let makeConfiguration: () -> URLSessionConfiguration
    private let search: () async -> [HueBridgeFound]
    private var credentials: HueCredentials?
    private var pairing: Task<Void, Never>?
    private var show: Task<Void, Never>?
    private var unfinishedShows = 0
    private weak var settings: AppSettings?
    private weak var music: MusicMonitor?
    private weak var audio: AudioSyncEngine?

    private static let pairingTime = 45
    private static let framesPerSecond = 50
    private static let reconnectAttempts = 3
    private static let slowChange = 3.0
    /// A connection that lasted this many seconds was a good one, so earlier failures no longer count.
    private static let steadyTime = 60.0
    private static let checkGap: Duration = .seconds(5)
    private static let missedChecks = 2
    private static let restoreAttempts = 3

    init(store: SecretStore = SecretStore(service: "com.tunn.app.hue"),
         configuration: @escaping () -> URLSessionConfiguration = { .ephemeral },
         search: @escaping () async -> [HueBridgeFound] = HueDiscovery.search) {
        self.store = store
        makeConfiguration = configuration
        self.search = search
        phase = store.hasSecret ? .ready : .unpaired
    }

    /// True until the lights are back to how they were.
    var isShowUnfinished: Bool { unfinishedShows > 0 }
    var isPaired: Bool { ![.unpaired, .searching, .waitingForButton].contains(phase) }
    var target: HueTarget? { targets.first { $0.id == settings?.hueTarget } ?? targets.first }

    func setup(settings: AppSettings, music: MusicMonitor, audio: AudioSyncEngine) {
        self.settings = settings
        self.music = music
        self.audio = audio
    }

    // MARK: - Pairing

    func findBridges() {
        guard phase == .unpaired else { return }
        phase = .searching
        problem = nil
        pairing = Task {
            found = await search()
            guard phase == .searching else { return }
            phase = .unpaired
            if found.isEmpty {
                problem = "No bridge was found. Allow Local Network access for Tunn in System Settings → Privacy & Security, or type the bridge's address. The Hue app shows it under Settings → My Hue System."
            } else if found.count == 1 {
                pair(with: found[0].host)
            }
        }
    }

    func pair(typed text: String) {
        guard let host = HueDiscovery.host(typed: text) else {
            problem = "Type an address on your home network, like 192.168.1.20."
            return
        }
        pair(with: host)
    }

    /// Asks the bridge every second until its button is pressed.
    func pair(with host: String) {
        guard phase == .unpaired else { return }
        phase = .waitingForButton
        problem = nil
        pairing = Task {
            let bridge = HueBridge(host: host, configuration: makeConfiguration())
            defer { bridge.close() }
            do {
                for attempt in 1... {
                    do {
                        let keys = try await bridge.pair()
                        try save(HueCredentials(host: host, key: keys.key, clientKey: keys.clientKey, certificate: bridge.seenCertificate ?? ""))
                        break
                    } catch HueError.buttonNotPressed where attempt < Self.pairingTime {
                        try await Task.sleep(for: .seconds(1))
                    }
                }
                phase = .ready
                await loadTargets()
            } catch {
                // Cancelling already reset the phase, and a new attempt may have started since.
                guard !Task.isCancelled else { return }
                phase = .unpaired
                problem = error.localizedDescription
            }
        }
    }

    func cancelPairing() {
        pairing?.cancel()
        phase = .unpaired
        problem = nil
    }

    func forget() {
        stopShow()
        do { try store.remove() } catch { problem = error.localizedDescription; return }
        credentials = nil
        targets = []
        found = []
        problem = nil
        phase = .unpaired
    }

    private func save(_ new: HueCredentials) throws {
        try store.save(String(decoding: JSONEncoder().encode(new), as: UTF8.self))
        credentials = new
    }

    /// Read when it is first needed, because macOS can show a Keychain prompt.
    private func loadCredentials() async throws -> HueCredentials {
        if let credentials { return credentials }
        let store = store
        guard let text = try await Task.detached(operation: { try store.read() }).value,
              let saved = try? JSONDecoder().decode(HueCredentials.self, from: Data(text.utf8)) else { throw HueError.needsPairing }
        credentials = saved
        return saved
    }

    func loadTargets() async {
        guard isPaired else { return }
        do {
            targets = try await connected { try await $0.targets() }
            problem = targets.isEmpty ? "This bridge has no color lights." : nil
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Routers give bridges new addresses, so a bridge that does not answer is looked for once more.
    private func connected<T>(_ work: (HueBridge) async throws -> T) async throws -> T {
        let saved = try await loadCredentials()
        do {
            let bridge = HueBridge(saved, configuration: makeConfiguration())
            defer { bridge.close() }
            return try await work(bridge)
        } catch let error as HueError where [.unreachable, .changedIdentity].contains(error) {
            for candidate in await search() where candidate.host != saved.host {
                var moved = saved
                moved.host = candidate.host
                let bridge = HueBridge(moved, configuration: makeConfiguration())
                defer { bridge.close() }
                // Another bridge fails here, because its certificate is a different one.
                guard let result = try? await work(bridge) else { continue }
                try save(moved)
                return result
            }
            throw error
        }
    }

    // MARK: - The show

    func startShow() {
        guard isPaired, settings?.hueEnabled == true else { return }
        let previous = show
        unfinishedShows += 1
        show = Task {
            defer { unfinishedShows -= 1 }
            await previous?.value
            guard !Task.isCancelled else { return }
            await run()
        }
    }

    func stopShow() { show?.cancel() }

    /// For quitting: returns when the lights are back to how they were.
    func stopShowAndWait() async {
        show?.cancel()
        await show?.value
    }

    private func run() async {
        phase = .starting
        problem = nil
        do {
            if targets.isEmpty { targets = try await connected { try await $0.targets() } }
            guard let target else { throw HueError.unusable }
            let before = try await connected { try await $0.states(of: target.lights) }
            let bridge = HueBridge(try await loadCredentials(), configuration: makeConfiguration())
            defer { bridge.close() }
            do {
                if target.isArea { try await stream(to: target, through: bridge) } else { try await drift(target, through: bridge) }
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
            if await !restore(before, target: target, through: bridge), problem == nil {
                problem = "Some lights could not be put back to how they were. Set them in the Hue app."
            }
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
        if isPaired { phase = .ready }
    }

    /// Runs outside the cancelled show, or its requests would be cancelled too. Returns false if a light was left changed.
    private func restore(_ states: [HueLightState], target: HueTarget, through bridge: HueBridge) async -> Bool {
        await Task {
            do {
                if target.isArea { try await Self.retrying { try await bridge.setStreaming(false, area: target.id) } }
            } catch HueError.unreachable {
                return false
            } catch {
                NSLog("Tunn: the light show did not stop cleanly: \(error)")
            }
            var isComplete = true
            for state in states {
                do {
                    try await Self.retrying { try await bridge.restore(state) }
                } catch {
                    NSLog("Tunn: a light was not put back: \(error)")
                    // Every other light would wait for the same silent bridge.
                    if error as? HueError == .unreachable { return false }
                    isComplete = false
                }
                try? await Task.sleep(for: HueBridge.commandGap)
            }
            return isComplete
        }.value
    }

    private static func retrying(_ work: () async throws -> Void) async throws {
        for _ in 1..<restoreAttempts {
            do { return try await work() } catch let error as HueError where error == .busy || error == .unreachable {
                try await Task.sleep(for: .milliseconds(400))
            }
        }
        try await work()
    }

    private func stream(to target: HueTarget, through bridge: HueBridge) async throws {
        let saved = try await loadCredentials()
        let id = try await bridge.applicationID()
        var lighting = HueShow()
        var failures = 0
        while true {
            guard let stream = HueStream(host: saved.host, area: target.id, applicationID: id, clientKey: saved.clientKey) else { throw HueError.needsPairing }
            defer { stream.close() }
            let lost = Flag()
            do {
                try await bridge.setStreaming(true, area: target.id)
                try await stream.open { lost.raise() }
            } catch {
                try Task.checkCancellation()
                failures += 1
                guard failures < Self.reconnectAttempts else { throw error as? HueError ?? .noStream }
                try await Task.sleep(for: .seconds(2))
                continue
            }
            phase = .running
            let watcher = watch(target, through: bridge, lost: lost)
            defer { watcher.cancel() }
            let opened = CACurrentMediaTime()
            var last = opened
            while !lost.isRaised {
                try await Task.sleep(for: .milliseconds(1000 / Self.framesPerSecond))
                let now = CACurrentMediaTime()
                let colors = nextColors(&lighting, positions: target.channels.map(\.x), elapsed: min(0.2, now - last))
                last = now
                stream.send(zip(target.channels, colors).map { ($0.id, $1) })
            }
            phase = .starting
            failures = last - opened > Self.steadyTime ? 0 : failures + 1
            guard failures < Self.reconnectAttempts else { throw HueError.noStream }
        }
    }

    /// Nothing comes back over the stream, so the bridge is asked now and then whether it is still listening.
    private func watch(_ target: HueTarget, through bridge: HueBridge, lost: Flag) -> Task<Void, Never> {
        Task {
            var missed = 0
            while !lost.isRaised {
                do {
                    try await Task.sleep(for: Self.checkGap)
                    guard try await bridge.isStreaming(area: target.id) else { return lost.raise() }
                    missed = 0
                } catch is CancellationError {
                    return
                } catch {
                    missed += 1
                    if missed >= Self.missedChecks { return lost.raise() }
                }
            }
        }
    }

    /// For rooms without an entertainment area. Signify does not allow fast changes this way, so colors only drift.
    private func drift(_ target: HueTarget, through bridge: HueBridge) async throws {
        phase = .running
        var step = 0.0
        while true {
            guard let settings, let music else { return }
            let palette = Self.palette(settings.effectivePalette(from: music.palette))
            for (index, light) in target.lights.enumerated() {
                let color = HueShow.color(at: step + Double(index) * 0.7, in: palette)
                try await bridge.set(light, color: color, brightness: settings.hueBrightness * (music.isPlaying ? 0.8 : 0.4), over: Self.slowChange)
                try await Task.sleep(for: HueBridge.commandGap)
            }
            step += 0.5
            try await Task.sleep(for: .seconds(Self.slowChange))
        }
    }

    private func nextColors(_ lighting: inout HueShow, positions: [Double], elapsed: Double) -> [HueColor] {
        guard let settings, let music, let audio else { return [] }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        return lighting.colors(palette: Self.palette(settings.effectivePalette(from: music.palette)), positions: positions,
                               levels: .init(bass: audio.bass, mids: audio.mids, beat: audio.beatPulse), isPlaying: music.isPlaying,
                               pulses: settings.huePulses && !calm, brightness: settings.hueBrightness, elapsed: elapsed)
    }

    private static func palette(_ album: AlbumPalette) -> [HueColor] { [album.primary, album.secondary, album.accent].map(HueColor.init) }
}

/// Set from the network queue and read on the main thread.
private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var raised = false
    var isRaised: Bool { lock.withLock { raised } }
    func raise() { lock.withLock { raised = true } }
}
