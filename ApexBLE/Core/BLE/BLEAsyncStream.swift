import Foundation

/// Multi-subscriber AsyncStream broadcaster safe for Swift 6 strict concurrency.
///
/// Unlike a single continuation property, `AsyncStreamHub` allows multiple consumers
/// (e.g. Live Telemetry Pipeline, Hex Stream Inspector, and Session Recorder)
/// to observe the same BLE event or packet stream simultaneously without overwriting each other.
public actor AsyncStreamHub<Element: Sendable> {
    private var continuations: [UUID: AsyncStream<Element>.Continuation] = [:]
    private let bufferingPolicy: AsyncStream<Element>.Continuation.BufferingPolicy

    public init(bufferingPolicy: AsyncStream<Element>.Continuation.BufferingPolicy = .bufferingNewest(512)) {
        self.bufferingPolicy = bufferingPolicy
    }

    /// Creates a new independent stream subscription that automatically unregisters on termination.
    public func subscribe() -> AsyncStream<Element> {
        let token = UUID()
        return AsyncStream(bufferingPolicy: bufferingPolicy) { continuation in
            continuations[token] = continuation
            continuation.onTermination = { [weak self] _ in
                Task {
                    await self?.remove(token: token)
                }
            }
        }
    }

    /// Broadcasts an element to all active subscribers.
    public func yield(_ element: Element) {
        for continuation in continuations.values {
            continuation.yield(element)
        }
    }

    /// Terminates all active subscriber streams.
    public func finishAll() {
        for continuation in continuations.values {
            continuation.finish()
        }
        continuations.removeAll()
    }

    public var subscriberCount: Int {
        continuations.count
    }

    private func remove(token: UUID) {
        continuations.removeValue(forKey: token)
    }
}
