import Foundation
import Network

struct HueBridgeFound: Identifiable, Equatable {
    let id: String
    let host: String
}

/// Looks for bridges on the home network. macOS asks for permission the first time.
enum HueDiscovery {
    private static let searchTime: Duration = .seconds(4)
    private static let resolveTime = 3.0

    static func search() async -> [HueBridgeFound] {
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_hue._tcp", domain: nil), using: .tcp)
        browser.start(queue: .global(qos: .userInitiated))
        try? await Task.sleep(for: searchTime)
        let results = browser.browseResults
        browser.cancel()
        return await withTaskGroup(of: HueBridgeFound?.self) { group in
            for result in results {
                group.addTask {
                    guard case .bonjour(let record) = result.metadata, let id = record["bridgeid"]?.lowercased(),
                          let host = await address(of: result.endpoint) else { return nil }
                    return HueBridgeFound(id: id, host: host)
                }
            }
            return await group.reduce(into: []) { found, bridge in
                if let bridge, !found.contains(where: { $0.id == bridge.id }) { found.append(bridge) }
            }
        }
    }

    /// A service only tells its name. Connecting to it reveals the address.
    private static func address(of endpoint: NWEndpoint) async -> String? {
        let parameters = NWParameters.tcp
        (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        let connection = NWConnection(to: endpoint, using: parameters)
        let queue = DispatchQueue(label: "com.tunn.hue.discovery")
        defer { connection.cancel() }
        return try? await withCheckedThrowingContinuation { (done: CheckedContinuation<String, Error>) in
            let once = Once(done)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    guard case .hostPort(.ipv4(let address), _)? = connection.currentPath?.remoteEndpoint,
                          let host = "\(address)".components(separatedBy: "%").first else { once.finish(.failure(HueError.unreachable)); return }
                    once.finish(.success(host))
                case .failed(let error): once.finish(.failure(error))
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + resolveTime) { once.finish(.failure(HueError.unreachable)) }
        }
    }

    /// Accepts an address like 192.168.1.20 and nothing else, so a typing mistake never contacts a website.
    static func host(typed text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        guard parts.count == 4, let a = parts[0], let b = parts[1], parts[2] != nil, parts[3] != nil else { return nil }
        let isHomeNetwork = a == 10 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168) || (a == 169 && b == 254)
        return isHomeNetwork ? trimmed : nil
    }
}
