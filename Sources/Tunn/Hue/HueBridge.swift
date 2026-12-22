import CryptoKit
import Foundation

enum HueError: LocalizedError, Equatable {
    case unreachable, buttonNotPressed, changedIdentity, needsPairing, busy, noStream, unusable

    var errorDescription: String? {
        switch self {
        case .unreachable: return "The Hue bridge did not answer. Check that it is on and on the same network."
        case .buttonNotPressed: return "Press the round button on the bridge, then try again."
        case .changedIdentity: return "This bridge is not the one you paired with. If you replaced or reset it, forget it and pair again."
        case .needsPairing: return "The bridge no longer knows this app. Forget it and pair again."
        case .busy: return "The bridge is busy. Close other apps that control the same lights."
        case .noStream: return "The bridge did not accept the light show. Close other apps that use this entertainment area."
        case .unusable: return "The bridge sent an answer this app does not understand. Check for a Hue bridge update."
        }
    }
}

/// Everything needed to talk to a paired bridge again. Kept in the Keychain.
struct HueCredentials: Codable, Equatable {
    var host: String
    let key: String
    let clientKey: String
    /// SHA-256 of the bridge's certificate, seen when its button was pressed.
    let certificate: String
}

/// Lights that can follow the music together.
struct HueTarget: Identifiable, Equatable {
    struct Channel: Equatable {
        let id: UInt8
        /// -1 is left, 1 is right.
        let x: Double
    }

    let id: String
    let name: String
    /// Only entertainment areas have channels. Rooms and zones change color slowly instead.
    let channels: [Channel]
    let lights: [String]

    var isArea: Bool { !channels.isEmpty }
}

struct HueLightState: Equatable {
    let id: String
    let isOn: Bool
    let brightness: Double?
    let point: [Double]?
    let mirek: Int?
}

/// The bridge's local web service. Nothing here leaves the home network.
final class HueBridge: NSObject, URLSessionDelegate, @unchecked Sendable {
    let host: String
    private let key: String
    private let pinned: String?
    private let lock = NSLock()
    private var seen: String?
    private var session: URLSession!

    /// The bridge drops commands that arrive faster than about ten a second.
    static let commandGap: Duration = .milliseconds(110)
    private static let timeout = 5.0

    init(host: String, key: String = "", certificate: String? = nil, configuration: URLSessionConfiguration = .ephemeral) {
        self.host = host
        self.key = key
        pinned = certificate
        super.init()
        configuration.timeoutIntervalForRequest = Self.timeout
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    convenience init(_ credentials: HueCredentials, configuration: URLSessionConfiguration = .ephemeral) {
        self.init(host: credentials.host, key: credentials.key, certificate: credentials.certificate, configuration: configuration)
    }

    /// The session keeps its delegate alive until this is called.
    func close() { session.finishTasksAndInvalidate() }

    var seenCertificate: String? { lock.withLock { seen } }

    // MARK: - Trust

    /// Bridges use certificates that macOS does not know. The first one is accepted while the listener presses the bridge's
    /// button, and from then on only that exact certificate is.
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else { return (.cancelAuthenticationChallenge, nil) }
        let print = Self.fingerprint(SecCertificateCopyData(leaf) as Data)
        guard Self.accepts(print, pinned: pinned) else {
            lock.withLock { seen = print }
            return (.cancelAuthenticationChallenge, nil)
        }
        lock.withLock { seen = print }
        return (.useCredential, URLCredential(trust: trust))
    }

    /// The bridge answers over HTTPS only, so nobody can move the app to another server.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }

    static func fingerprint(_ certificate: Data) -> String {
        SHA256.hash(data: certificate).map { String(format: "%02x", $0) }.joined()
    }

    static func accepts(_ fingerprint: String, pinned: String?) -> Bool { pinned == nil || pinned == fingerprint }

    // MARK: - Pairing

    /// Works for about 30 seconds after the bridge's button is pressed.
    func pair() async throws -> (key: String, clientKey: String) {
        struct Reply: Decodable {
            struct Success: Decodable { let username: String; let clientkey: String? }
            struct Failure: Decodable { let type: Int }
            let success: Success?
            let error: Failure?
        }
        let (data, _) = try await send("POST", "/api", ["devicetype": "tunn#mac", "generateclientkey": true])
        guard let reply = try? JSONDecoder().decode([Reply].self, from: data).first else { throw HueError.unusable }
        if reply.error?.type == 101 { throw HueError.buttonNotPressed }
        guard let success = reply.success, let clientKey = success.clientkey else { throw HueError.unusable }
        return (success.username, clientKey)
    }

    // MARK: - Reading

    private struct List<Item: Decodable>: Decodable { let data: [Item] }
    private struct Link: Decodable { let rid: String }
    private struct Name: Decodable { let name: String }
    private struct Group: Decodable { let id: String; let metadata: Name; let children: [Link] }
    private struct Service: Decodable { let id: String; let owner: Link }
    private struct Area: Decodable {
        struct Channel: Decodable {
            struct Place: Decodable { let x: Double }
            struct Member: Decodable { let service: Link }
            let channel_id: UInt8
            let position: Place
            let members: [Member]?
        }
        let id: String
        let metadata: Name
        let channels: [Channel]
    }
    private struct Light: Decodable {
        struct On: Decodable { let on: Bool }
        struct Dimming: Decodable { let brightness: Double }
        struct Tint: Decodable { struct Point: Decodable { let x: Double; let y: Double }; let xy: Point }
        struct White: Decodable { let mirek: Int? }
        let id: String
        let owner: Link
        let on: On
        let dimming: Dimming?
        let color: Tint?
        let color_temperature: White?
    }

    private func list<Item: Decodable>(_ kind: String, as type: Item.Type) async throws -> [Item] {
        let (data, _) = try await send("GET", "/clip/v2/resource/\(kind)")
        guard let reply = try? JSONDecoder().decode(List<Item>.self, from: data) else { throw HueError.unusable }
        return reply.data
    }

    /// Entertainment areas first, then rooms and zones that have color lights.
    func targets() async throws -> [HueTarget] {
        let lights = try await list("light", as: Light.self).filter { $0.color != nil }
        let services = try await list("entertainment", as: Service.self)
        let owners = Dictionary(services.map { ($0.id, $0.owner.rid) }, uniquingKeysWith: { first, _ in first })
        let areas = try await list("entertainment_configuration", as: Area.self).map { area -> HueTarget in
            let devices = Set(area.channels.flatMap { $0.members ?? [] }.compactMap { owners[$0.service.rid] })
            return HueTarget(id: area.id, name: area.metadata.name, channels: area.channels.map { .init(id: $0.channel_id, x: $0.position.x) },
                             lights: lights.filter { devices.contains($0.owner.rid) }.map(\.id))
        }
        let groups = try await list("room", as: Group.self) + list("zone", as: Group.self)
        let rooms = groups.map { group -> HueTarget in
            let children = Set(group.children.map(\.rid))
            return HueTarget(id: group.id, name: group.metadata.name, channels: [],
                             lights: lights.filter { children.contains($0.id) || children.contains($0.owner.rid) }.map(\.id))
        }
        return areas.filter(\.isArea) + rooms.filter { !$0.lights.isEmpty }
    }

    func states(of ids: [String]) async throws -> [HueLightState] {
        try await list("light", as: Light.self).filter { ids.contains($0.id) }.map {
            HueLightState(id: $0.id, isOn: $0.on.on, brightness: $0.dimming?.brightness,
                          point: $0.color.map { [$0.xy.x, $0.xy.y] }, mirek: $0.color_temperature?.mirek)
        }
    }

    /// The name this app uses for the encrypted light stream.
    func applicationID() async throws -> String {
        let (_, response) = try await send("GET", "/auth/v1")
        guard let id = response.value(forHTTPHeaderField: "hue-application-id") else { throw HueError.unusable }
        return id
    }

    // MARK: - Changing lights

    func setStreaming(_ isOn: Bool, area: String) async throws {
        _ = try await send("PUT", "/clip/v2/resource/entertainment_configuration/\(area)", ["action": isOn ? "start" : "stop"])
    }

    /// False when the bridge restarted or another app took the area over. The encrypted stream itself does not tell.
    func isStreaming(area: String) async throws -> Bool {
        struct Status: Decodable { let status: String }
        return try await list("entertainment_configuration/\(area)", as: Status.self).first?.status == "active"
    }

    func set(_ light: String, color: HueColor, brightness: Double, over seconds: Double) async throws {
        let point = color.point
        _ = try await send("PUT", "/clip/v2/resource/light/\(light)", [
            "on": ["on": true], "dimming": ["brightness": (brightness * 100).clamped(to: 1...100)],
            "color": ["xy": ["x": point.x, "y": point.y]], "dynamics": ["duration": Int(seconds * 1000)]
        ])
    }

    func restore(_ state: HueLightState) async throws {
        for (index, body) in Self.restoreBodies(state).enumerated() {
            if index > 0 { try await Task.sleep(for: Self.commandGap) }
            _ = try await send("PUT", "/clip/v2/resource/light/\(state.id)", body)
        }
    }

    /// A lamp that was off gets its old color back first and is then turned off, so it does not start in party colors next time.
    static func restoreBodies(_ state: HueLightState) -> [[String: Any]] {
        var body: [String: Any] = ["dynamics": ["duration": state.isOn ? 800 : 0]]
        if state.isOn { body["on"] = ["on": true] }
        if let brightness = state.brightness { body["dimming"] = ["brightness": brightness] }
        // A lamp showing white reports both, and only the white value brings the same white back.
        if let mirek = state.mirek { body["color_temperature"] = ["mirek": mirek] }
        else if let point = state.point { body["color"] = ["xy": ["x": point[0], "y": point[1]]] }
        return state.isOn ? [body] : [body, ["on": ["on": false]]]
    }

    private func send(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: "https://\(host)\(path)") else { throw HueError.unreachable }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if !key.isEmpty { request.setValue(key, forHTTPHeaderField: "hue-application-key") }
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            try Task.checkCancellation()
            if let pinned, let seen = seenCertificate, seen != pinned { throw HueError.changedIdentity }
            NSLog("Tunn: the Hue bridge did not answer: \(error)")
            throw HueError.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw HueError.unusable }
        switch http.statusCode {
        case 200..<300: return (data, http)
        case 401, 403: throw HueError.needsPairing
        case 429, 500..<600: throw HueError.busy
        default: throw HueError.unusable
        }
    }
}
