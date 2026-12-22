import Combine
import Foundation

/// A release number such as 1.2.0. Anything that is not only numbers and dots is refused.
struct AppVersion: Comparable, Codable, CustomStringConvertible {
    let parts: [Int]

    init?(_ text: String) {
        let digits = text.hasPrefix("v") ? text.dropFirst() : Substring(text)
        let pieces = digits.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = pieces.compactMap { piece in
            piece.allSatisfy { $0.isASCII && $0.isNumber } ? Int(piece) : nil
        }
        guard !numbers.isEmpty, numbers.count == pieces.count else { return nil }
        parts = numbers
    }

    var description: String { parts.map(String.init).joined(separator: ".") }

    private func part(_ index: Int) -> Int { index < parts.count ? parts[index] : 0 }

    private static func firstDifference(_ a: AppVersion, _ b: AppVersion) -> Int? {
        (0..<max(a.parts.count, b.parts.count)).first { a.part($0) != b.part($0) }
    }

    /// 1.2 and 1.2.0 are the same release.
    static func == (a: AppVersion, b: AppVersion) -> Bool { firstDifference(a, b) == nil }

    static func < (a: AppVersion, b: AppVersion) -> Bool {
        firstDifference(a, b).map { a.part($0) < b.part($0) } ?? false
    }
}

/// Asks GitHub once a day whether a newer Tunn has been released. It never downloads or installs anything.
@MainActor
final class UpdateChecker: ObservableObject {
    enum Status { case idle, checking, upToDate, failed }

    /// Returns the tag of the newest release, or nil if nothing has been released yet.
    typealias Fetch = @Sendable () async throws -> String?

    @Published private(set) var available: AppVersion?
    @Published private(set) var status: Status = .idle
    @Published private var dismissed: String?

    private let current: AppVersion?
    private let store: UserDefaults
    private let fetch: Fetch
    private var daily: Task<Void, Never>?
    private var preference: AnyCancellable?

    private static let day: TimeInterval = 24 * 60 * 60
    private static let retry: Duration = .seconds(60 * 60)
    private static let lastCheckKey = "Tunn.update.lastCheck"
    private static let latestKey = "Tunn.update.latest"
    private static let dismissedKey = "Tunn.update.dismissed"

    static let releasesPage = URL(string: "https://github.com/prabhmeharbedi/tunn/releases/latest")!

    init(current: String = AppInfo.version, store: UserDefaults = .standard, fetch: @escaping Fetch = UpdateChecker.latestTag) {
        self.current = AppVersion(current)
        self.store = store
        self.fetch = fetch
        dismissed = store.string(forKey: Self.dismissedKey)
        // Found yesterday, still not installed: keep saying so without asking GitHub again.
        available = store.string(forKey: Self.latestKey).flatMap(newer)
    }

    /// False for a development build, which has no release number to compare.
    var canCheck: Bool { current != nil }

    /// The version to announce on the stage. Closing the notice hides it until the next release.
    var announced: AppVersion? { available?.description == dismissed ? nil : available }

    func start(settings: AppSettings) {
        preference = settings.$checksForUpdates.removeDuplicates().sink { [weak self] isOn in
            if isOn { self?.checkDaily() } else { self?.daily?.cancel() }
        }
    }

    func stop() {
        preference = nil
        daily?.cancel()
    }

    func dismiss() {
        dismissed = available?.description
        store.set(dismissed, forKey: Self.dismissedKey)
    }

    func check() async {
        guard canCheck, status != .checking else { return }
        status = .checking
        do {
            let tag = try await fetch()
            available = tag.flatMap(newer)
            store.set(available?.description, forKey: Self.latestKey)
            store.set(Date(), forKey: Self.lastCheckKey)
            status = .upToDate
        } catch {
            status = .failed
        }
    }

    var isDue: Bool {
        guard let last = store.object(forKey: Self.lastCheckKey) as? Date else { return true }
        // A date in the future means the clock was changed, so do not wait for it.
        return abs(Date().timeIntervalSince(last)) >= Self.day
    }

    private func newer(_ tag: String) -> AppVersion? {
        guard let current, let found = AppVersion(tag), found > current else { return nil }
        return found
    }

    private func checkDaily() {
        daily?.cancel()
        daily = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.isDue { await self.check() }
                try? await Task.sleep(for: Self.retry)
            }
        }
    }

    private struct Release: Decodable { let tag_name: String }

    nonisolated static func latestTag() async throws -> String? {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/prabhmeharbedi/tunn/releases/latest")!)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Tunn", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        return try tag(from: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    nonisolated static func tag(from data: Data, status: Int) throws -> String? {
        if status == 404 { return nil }
        guard status == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Release.self, from: data).tag_name
    }
}
