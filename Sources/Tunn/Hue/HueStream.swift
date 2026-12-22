import Foundation
import Network

/// Sends colors to an entertainment area 50 times a second over an encrypted connection.
final class HueStream: @unchecked Sendable {
    private let connection: NWConnection
    private let area: String
    private let queue = DispatchQueue(label: "com.tunn.hue.stream")
    private static let port: NWEndpoint.Port = 2100
    private static let connectTimeout = 6.0

    init?(host: String, area: String, applicationID: String, clientKey: String, port: NWEndpoint.Port = HueStream.port) {
        guard let secret = Data(hex: clientKey), let suite = tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256)) else { return nil }
        self.area = area
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_add_pre_shared_key(options, secret.dispatchData, Data(applicationID.utf8).dispatchData)
        sec_protocol_options_append_tls_ciphersuite(options, suite)
        sec_protocol_options_set_min_tls_protocol_version(options, .DTLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .DTLSv12)
        connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: NWParameters(dtls: tls))
    }

    /// Returns once the bridge has accepted the connection. `onFailure` is called if it is lost later.
    func open(onFailure: @escaping @Sendable () -> Void) async throws {
        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                let once = Once(done)
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready: once.finish(.success(()))
                    case .failed(let error), .waiting(let error): if !once.finish(.failure(error)) { onFailure() }
                    case .cancelled: once.finish(.failure(CancellationError()))
                    default: break
                    }
                }
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + Self.connectTimeout) { once.finish(.failure(HueError.noStream)) }
            }
        } onCancel: {
            connection.cancel()
        }
    }

    func send(_ colors: [(channel: UInt8, color: HueColor)]) {
        connection.send(content: Self.packet(area: area, colors: colors), completion: .idempotent)
    }

    func close() { connection.cancel() }

    static func packet(area: String, colors: [(channel: UInt8, color: HueColor)]) -> Data {
        var data = Data("HueStream".utf8)
        // Version 2.0, a sequence number the bridge ignores, two reserved bytes, RGB colors, one reserved byte.
        data.append(contentsOf: [2, 0, 0, 0, 0, 0, 0])
        data.append(Data(area.utf8))
        for (channel, color) in colors {
            data.append(channel)
            for value in [color.red, color.green, color.blue] {
                let level = UInt16((value * 65535).rounded())
                data.append(contentsOf: [UInt8(level >> 8), UInt8(level & 0xFF)])
            }
        }
        return data
    }
}

extension Data {
    init?(hex: String) {
        let digits = Array(hex)
        guard !digits.isEmpty, digits.count % 2 == 0 else { return nil }
        let bytes = stride(from: 0, to: digits.count, by: 2).compactMap { UInt8(String(digits[$0...($0 + 1)]), radix: 16) }
        guard bytes.count == digits.count / 2 else { return nil }
        self.init(bytes)
    }

    fileprivate var dispatchData: __DispatchData { withUnsafeBytes { DispatchData(bytes: $0) } as __DispatchData }
}
