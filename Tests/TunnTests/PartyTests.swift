import Foundation
import Testing
@testable import Tunn

// MARK: - Which screen

private let laptop = PartyScreen(id: 1, name: "Built-in Display", isBuiltIn: true, isPrimary: false)
private let monitor = PartyScreen(id: 2, name: "Desk Monitor", isBuiltIn: false, isPrimary: true)
private let tv = PartyScreen(id: 3, name: "Living Room TV", isBuiltIn: false, isPrimary: false)

@Test func partyFindsTheTV() {
    #expect(PartyScreen.pick(named: "", from: [monitor, laptop, tv], current: 2) == tv)
    // Without a TV it stays on the screen in use, and never jumps to the closed-off laptop display.
    #expect(PartyScreen.pick(named: "", from: [monitor, laptop], current: 2) == monitor)
    #expect(PartyScreen.pick(named: "", from: [monitor, laptop], current: 1) == laptop)
    #expect(PartyScreen.pick(named: "Built-in Display", from: [monitor, laptop, tv], current: 2) == laptop)
    // A chosen TV that is off is waited for.
    #expect(PartyScreen.pick(named: "Living Room TV", from: [monitor, laptop], current: 2) == nil)
    #expect(PartyScreen.pick(named: "", from: [], current: nil) == nil)
}

// MARK: - Light safety

private let palette = [HueColor(red: 0.2, green: 0.5, blue: 1), HueColor(red: 1, green: 0.3, blue: 0.8), HueColor(red: 1, green: 0.6, blue: 0.1)]

private func luminance(_ color: HueColor) -> Double { max(color.red, color.green, color.blue) }

/// Plays a minute of the worst possible input and returns the brightness of each frame.
private func brightnessTrace(palette: [HueColor], beatsPerSecond: Double) -> [Double] {
    var show = HueShow()
    return (0..<3000).map { frame in
        let time = Double(frame) / 50
        let isOn = Int(time * beatsPerSecond * 2) % 2 == 0
        let colors = show.colors(palette: palette, positions: [0], levels: .init(bass: isOn ? 1 : 0, mids: isOn ? 1 : 0, beat: isOn ? 1 : 0),
                                 isPlaying: true, pulses: true, brightness: 1, elapsed: 1.0 / 50)
        return luminance(colors[0])
    }
}

/// Counts swings of more than a tenth of full brightness, up and back down, the way flashes are counted for television.
private func flashes(in trace: [Double]) -> Int {
    var count = 0, low = trace[0], high = trace[0], rising = true
    for value in trace {
        if rising {
            high = max(high, value)
            if high - value > 0.1 { count += 1; rising = false; low = value }
        } else {
            low = min(low, value)
            if value - low > 0.1 { rising = true; high = value }
        }
    }
    return count
}

@Test(arguments: [1.0, 2, 3, 4.5, 7, 12, 20])
func lightsNeverFlashFast(beatsPerSecond: Double) {
    let trace = brightnessTrace(palette: palette, beatsPerSecond: beatsPerSecond)
    #expect(flashes(in: trace) <= 60 * 2 + 1)
    #expect(trace.min() ?? 0 > 0.2, "lights must not go dark between beats")
    #expect((trace.max() ?? 0) <= 1)
}

@Test func strongRedBarelyPulses() {
    let red = brightnessTrace(palette: [HueColor(red: 1, green: 0, blue: 0)], beatsPerSecond: 2).dropFirst(500)
    let blue = brightnessTrace(palette: [HueColor(red: 0, green: 0.2, blue: 1)], beatsPerSecond: 2).dropFirst(500)
    #expect((red.max() ?? 1) - (red.min() ?? 0) < (blue.max() ?? 0) - (blue.min() ?? 0))
}

@Test func lightsCanBeCalm() {
    var show = HueShow()
    let still = (0..<200).map { _ in
        luminance(show.colors(palette: [palette[0]], positions: [0], levels: .init(bass: 0, mids: 0, beat: 1), isPlaying: true, pulses: false,
                              brightness: 0.5, elapsed: 0.02)[0])
    }
    #expect((still.max() ?? 1) - (still.min() ?? 0) < 0.001 && (still.max() ?? 1) <= 0.5)
}

@Test func skippingSongsCannotFlash() {
    var show = HueShow()
    let blue = HueColor(red: 0, green: 0, blue: 1), red = HueColor(red: 1, green: 0, blue: 0)
    let trace = (0..<500).map { frame in
        // A new song, and the brightness slider pulled up and down, ten times a second.
        show.colors(palette: [frame / 5 % 2 == 0 ? blue : red], positions: [0], levels: .init(bass: 1, mids: 1, beat: 0), isPlaying: true, pulses: true,
                    brightness: frame / 5 % 2 == 0 ? 1 : 0.2, elapsed: 0.02)[0].red
    }.dropFirst(150)
    #expect((trace.max() ?? 1) - (trace.min() ?? 0) < 0.1)
}

@Test func quittingNeverWaitsForever() async {
    let clock = ContinuousClock()
    let stuck = Task<Void, Never> { await withCheckedContinuation { done in DispatchQueue.global().asyncAfter(deadline: .now() + 3) { done.resume() } } }
    #expect(await clock.measure { await stuck.wait(atMost: .milliseconds(200)) } < .seconds(1.5))
    let quick = Task<Void, Never> {}
    #expect(await clock.measure { await quick.wait(atMost: .seconds(30)) } < .seconds(5))
}

// MARK: - Talking to a bridge

@Test func streamPacketMatchesTheHueFormat() {
    let area = "1a8d99cc-967b-44f2-9202-43f976c0fa6b"
    let data = HueStream.packet(area: area, colors: [(0, HueColor(red: 1, green: 0, blue: 0.5)), (3, HueColor(red: 0, green: 1, blue: 0))])
    let bytes = [UInt8](data)
    #expect(bytes.count == 16 + 36 + 2 * 7)
    #expect(Array(bytes[0..<16]) == Array("HueStream".utf8) + [2, 0, 0, 0, 0, 0, 0])
    #expect(String(decoding: bytes[16..<52], as: UTF8.self) == area)
    #expect(Array(bytes[52..<59]) == [0, 0xFF, 0xFF, 0, 0, 0x80, 0x00])
    #expect(Array(bytes[59...]) == [3, 0, 0, 0xFF, 0xFF, 0, 0])
}

@Test func onlyHomeAddressesAreAccepted() {
    #expect(HueDiscovery.host(typed: " 192.168.1.20 ") == "192.168.1.20")
    #expect(HueDiscovery.host(typed: "10.0.0.2") != nil && HueDiscovery.host(typed: "172.20.1.1") != nil)
    for bad in ["", "example.com", "8.8.8.8", "192.168.1", "192.168.1.300", "192.168.1.2/x", "172.40.0.1", "192.168.1.2:80", "192.168..2"] {
        #expect(HueDiscovery.host(typed: bad) == nil, "\(bad)")
    }
}

@Test func onlyThePairedCertificateIsTrusted() {
    let first = HueBridge.fingerprint(Data("bridge".utf8)), other = HueBridge.fingerprint(Data("impostor".utf8))
    #expect(HueBridge.accepts(first, pinned: nil) && HueBridge.accepts(first, pinned: first))
    #expect(!HueBridge.accepts(other, pinned: first) && !HueBridge.accepts(first, pinned: ""))
}

@Test func colorsBecomePoints() {
    let red = HueColor(red: 1, green: 0, blue: 0).point, black = HueColor(red: 0, green: 0, blue: 0).point
    #expect(abs(red.x - 0.7006) < 0.001 && abs(red.y - 0.2993) < 0.001)
    #expect(black.x.isFinite && black.y.isFinite)
    #expect(Data(hex: "00ff10") == Data([0, 255, 16]) && Data(hex: "0") == nil && Data(hex: "zz") == nil)
}

@Test func lightsReturnToHowTheyWere() {
    let off = HueBridge.restoreBodies(.init(id: "a", isOn: false, brightness: 40, point: [0.3, 0.3], mirek: nil))
    #expect(off.count == 2 && off[0]["color"] != nil && off[0]["on"] == nil, "a lamp that was off must not be turned on")
    #expect((off[1]["on"] as? [String: Bool]) == ["on": false])
    let all = HueBridge.restoreBodies(.init(id: "a", isOn: true, brightness: 40, point: [0.3, 0.3], mirek: 366))
    let white = all[0]
    #expect(all.count == 1 && (white["on"] as? [String: Bool]) == ["on": true])
    #expect((white["color_temperature"] as? [String: Int]) == ["mirek": 366] && white["color"] == nil)
}

/// Answers like a bridge with one entertainment area and one room.
final class FakeBridge: URLProtocol {
    nonisolated(unsafe) static var pressesLeft = 2
    nonisolated(unsafe) static var changes: [(path: String, body: [String: Any])] = []
    nonisolated(unsafe) private static var silent: Set<String> = []
    private static let lock = NSLock()

    static func silence(_ host: String) { _ = lock.withLock { silent.insert(host) } }
    static func recorded() -> [(path: String, body: [String: Any])] { lock.withLock { changes } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let path = request.url?.path ?? ""
        if Self.lock.withLock({ Self.silent.contains(request.url?.host ?? "") }) {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let (status, body) = Self.lock.withLock { reply(path) }
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["hue-application-id": "app"]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private func reply(_ path: String) -> (Int, String) {
        if path == "/api" {
            Self.pressesLeft -= 1
            return (200, Self.pressesLeft > 0 ? #"[{"error":{"type":101,"address":"","description":"link button not pressed"}}]"#
                    : #"[{"success":{"username":"app-key","clientkey":"00112233445566778899AABBCCDDEEFF"}}]"#)
        }
        guard request.value(forHTTPHeaderField: "hue-application-key") == "app-key" else { return (403, "{}") }
        if request.httpMethod == "PUT" {
            let body = request.httpBodyStream.map(Self.read).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            Self.changes.append((path, body))
            return (200, #"{"errors":[],"data":[]}"#)
        }
        let items: [String: String] = [
            "light": #"{"id":"L1","owner":{"rid":"D1"},"on":{"on":true},"dimming":{"brightness":41.5},"color":{"xy":{"x":0.4,"y":0.35}},"color_temperature":{"mirek":null}},{"id":"L2","owner":{"rid":"D2"},"on":{"on":false}}"#,
            "entertainment": #"{"id":"E1","owner":{"rid":"D1"}}"#,
            "entertainment_configuration": #"{"id":"A1","metadata":{"name":"TV"},"channels":[{"channel_id":0,"position":{"x":-0.5,"y":0,"z":0},"members":[{"service":{"rid":"E1"},"index":0}]}]}"#,
            "room": #"{"id":"R1","metadata":{"name":"Living Room"},"children":[{"rid":"D1"},{"rid":"D2"}]},{"id":"R2","metadata":{"name":"Hall"},"children":[{"rid":"D2"}]}"#,
            "A1": #"{"id":"A1","status":"active"}"#,
            "A2": #"{"id":"A2","status":"inactive"}"#,
            "zone": ""
        ]
        return (200, #"{"errors":[],"data":["# + (items[(path as NSString).lastPathComponent] ?? "") + "]}")
    }

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[0..<count]) }
        return data
    }
}

/// Uses its own Keychain entry and never contacts a real bridge.
@Test @MainActor func pairsThenLightsARoomAndPutsItBack() async throws {
    let id = "TunnTests." + UUID().uuidString
    let store = SecretStore(service: id)
    let defaults = try #require(UserDefaults(suiteName: id))
    defer {
        try? store.remove()
        defaults.removePersistentDomain(forName: id)
    }
    func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeBridge.self]
        return config
    }
    func wait(_ what: String, until done: () -> Bool) async throws {
        for _ in 0..<250 where !done() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(done(), "\(what)")
    }
    let settings = AppSettings(syncDefaults: defaults)
    let music = MusicMonitor()
    let hue = HueController(store: store, configuration: configuration, search: { [] })
    hue.setup(settings: settings, music: music, audio: AudioSyncEngine())
    #expect(hue.phase == .unpaired)

    hue.pair(typed: "example.com")
    #expect(hue.phase == .unpaired && hue.problem != nil)
    hue.pair(typed: "192.168.1.20")
    #expect(hue.phase == .waitingForButton)
    try await wait("paired") { hue.targets.count == 2 }
    #expect(hue.phase == .ready && store.hasSecret && hue.problem == nil)
    #expect(hue.targets.map(\.name) == ["TV", "Living Room"])
    #expect(hue.targets[0].isArea && hue.targets[0].lights == ["L1"] && hue.targets[1].lights == ["L1"])

    settings.hueTarget = "R1"
    hue.startShow()
    try await wait("lights change") { !FakeBridge.recorded().isEmpty }
    #expect(hue.phase == .running)
    // Stopping returns at once. Quitting then still has to wait for the lights.
    hue.stopShow()
    #expect(hue.isShowUnfinished)
    await hue.stopShowAndWait()
    #expect(!hue.isShowUnfinished && hue.problem == nil)
    let changes = FakeBridge.recorded()
    #expect(changes.allSatisfy { $0.path.hasSuffix("/light/L1") })
    #expect((changes.first?.body["dynamics"] as? [String: Int]) == ["duration": 3000])
    #expect((changes.last?.body["dimming"] as? [String: Double]) == ["brightness": 41.5])
    #expect(hue.phase == .ready)

    // How a show notices that another app took its area.
    let bridge = HueBridge(host: "192.168.1.20", key: "app-key", configuration: configuration())
    #expect(try await bridge.isStreaming(area: "A1"))
    #expect(try await !bridge.isStreaming(area: "A2"))
    bridge.close()

    // The router gave the bridge a new address, and nothing answers at the old one.
    FakeBridge.silence("192.168.1.20")
    let moved = HueController(store: store, configuration: configuration, search: { [HueBridgeFound(id: "new", host: "192.168.1.77")] })
    moved.setup(settings: settings, music: music, audio: AudioSyncEngine())
    moved.startShow()
    try await wait("found at its new address") { moved.phase == .running }
    await moved.stopShowAndWait()
    #expect(moved.problem == nil)

    // A new launch remembers the bridge. Forgetting it removes the key.
    let next = HueController(store: store, configuration: configuration, search: { [] })
    #expect(next.phase == .ready)
    hue.forget()
    #expect(hue.phase == .unpaired && !store.hasSecret)
}

/// Checks the real encrypted connections against a stand-in bridge: scripts/fake-hue-bridge.sh starts one and runs this.
@Test(.enabled(if: ProcessInfo.processInfo.environment["TUNN_FAKE_HUE"] != nil))
func encryptedConnectionsWork() async throws {
    let web = "127.0.0.1:18443"
    let first = HueBridge(host: web)
    defer { first.close() }
    let keys = try await first.pair()
    let certificate = try #require(first.seenCertificate)
    let paired = HueBridge(host: web, key: keys.key, certificate: certificate)
    defer { paired.close() }
    #expect(try await paired.applicationID() == "app-id")
    let impostor = HueBridge(host: web, key: keys.key, certificate: String(repeating: "0", count: 64))
    defer { impostor.close() }
    await #expect(throws: HueError.changedIdentity) { try await impostor.applicationID() }

    let stream = try #require(HueStream(host: "127.0.0.1", area: "1a8d99cc-967b-44f2-9202-43f976c0fa6b", applicationID: "app-id",
                                        clientKey: keys.clientKey, port: 12100))
    try await stream.open {}
    for _ in 0..<20 {
        stream.send([(0, HueColor(red: 1, green: 0, blue: 0))])
        try await Task.sleep(for: .milliseconds(20))
    }
    stream.close()
}
