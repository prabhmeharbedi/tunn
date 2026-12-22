import Foundation

/// Resumes a continuation at most once. Network callbacks can report a result and a timeout.
final class Once<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?

    init(_ continuation: CheckedContinuation<Value, Error>) { self.continuation = continuation }

    /// Returns false if there already was a result.
    @discardableResult
    func finish(_ result: Result<Value, Error>) -> Bool {
        let waiting = lock.withLock { () -> CheckedContinuation<Value, Error>? in
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(with: result)
        return waiting != nil
    }
}

extension Task where Success == Void, Failure == Never {
    /// Returns when the task is done or the time is up. The task itself keeps running.
    func wait(atMost limit: Duration) async {
        try? await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            let once = Once(done)
            Task<Void, Never> { await value; once.finish(.success(())) }
            Task<Void, Never> { try? await Task<Never, Never>.sleep(for: limit); once.finish(.success(())) }
        }
    }
}
