import Testing
import Foundation
@testable import Tunn

@MainActor private func withStore(_ body: (UserDefaults) async throws -> Void) async throws {
    let name = "TunnTests." + UUID().uuidString
    let store = try #require(UserDefaults(suiteName: name))
    defer { store.removePersistentDomain(forName: name) }
    try await body(store)
}

@Test func versionsCompareByNumber() throws {
    let v = { (text: String) in try #require(AppVersion(text)) }
    #expect(try v("1.10.0") > v("1.9.9"))
    #expect(try v("v1.2") == v("1.2.0"))
    #expect(try !(v("1.2") < v("1.2.0")))
    #expect(try v("2") > v("1.99"))
    for bad in ["", "v", "1..2", "1.2-beta", "development build", "../../evil", "1.-2"] {
        #expect(AppVersion(bad) == nil, "\(bad)")
    }
}

@Test func gitHubAnswers() throws {
    #expect(try UpdateChecker.tag(from: Data(#"{"tag_name":"v1.2.0","name":"x"}"#.utf8), status: 200) == "v1.2.0")
    // GitHub says 404 until the first release is published.
    #expect(try UpdateChecker.tag(from: Data(), status: 404) == nil)
    #expect(throws: (any Error).self) { try UpdateChecker.tag(from: Data(), status: 403) }
    #expect(throws: (any Error).self) { try UpdateChecker.tag(from: Data("{}".utf8), status: 200) }
}

@Test @MainActor func updateIsAnnouncedUntilClosed() async throws {
    try await withStore { store in
        let first = UpdateChecker(current: "1.1.0", store: store) { "v1.2.0" }
        #expect(first.isDue && first.announced == nil)
        await first.check()
        #expect(first.announced == AppVersion("1.2.0"))
        #expect(!first.isDue)

        // Still there after a relaunch, without asking again.
        let second = UpdateChecker(current: "1.1.0", store: store) { throw URLError(.notConnectedToInternet) }
        #expect(second.announced == AppVersion("1.2.0"))
        second.dismiss()
        #expect(second.announced == nil && second.available != nil)
        #expect(UpdateChecker(current: "1.1.0", store: store) { nil }.announced == nil)

        // The next release is announced again, and nothing is once it is installed.
        let third = UpdateChecker(current: "1.1.0", store: store) { "v1.3.0" }
        await third.check()
        #expect(third.announced == AppVersion("1.3.0"))
        #expect(UpdateChecker(current: "1.3.0", store: store) { nil }.available == nil)
    }
}

@Test @MainActor func updateCheckHandlesNothingNewAndNoNetwork() async throws {
    try await withStore { store in
        let same = UpdateChecker(current: "1.1.0", store: store) { "v1.1.0" }
        await same.check()
        #expect(same.available == nil && same.status == .upToDate)
    }
    try await withStore { store in
        let offline = UpdateChecker(current: "1.1.0", store: store) { throw URLError(.notConnectedToInternet) }
        await offline.check()
        #expect(offline.status == .failed && offline.isDue)
    }
}

@Test @MainActor func updateCheckFollowsTheSetting() async throws {
    try await withStore { store in
        let calls = Calls()
        let settings = AppSettings(syncDefaults: store)
        #expect(settings.checksForUpdates)
        settings.checksForUpdates = false
        #expect(!AppSettings(syncDefaults: store).checksForUpdates)

        let updates = UpdateChecker(current: "1.1.0", store: store) { await calls.add(); return nil }
        updates.start(settings: settings)
        try await Task.sleep(for: .milliseconds(100))
        #expect(await calls.count == 0)

        settings.checksForUpdates = true
        for _ in 0..<100 where updates.status != .upToDate { try await Task.sleep(for: .milliseconds(20)) }
        #expect(await calls.count == 1)
        updates.stop()
    }
}

private actor Calls {
    private(set) var count = 0
    func add() { count += 1 }
}
