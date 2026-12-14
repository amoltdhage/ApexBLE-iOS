import Foundation
import os

/// High-frequency, thread-safe circular ring buffer backed by `OSAllocatedUnfairLock`.
///
/// Designed for 50Hz–200Hz BLE packet ingestion where writers never block readers
/// across actor hops and older frames are deterministically overwritten upon capacity saturation.
public final class CircularBuffer<Element: Sendable>: Sendable {
    private struct Storage: Sendable {
        var slots: [Element?]
        var writeIndex: Int = 0
        var count: Int = 0
        var totalWritten: UInt64 = 0
        var overwrittenCount: UInt64 = 0
        let capacity: Int

        init(capacity: Int) {
            self.capacity = capacity
            self.slots = Array(repeating: nil, count: capacity)
        }
    }

    private let storage: OSAllocatedUnfairLock<Storage>
    public let capacity: Int

    public init(capacity: Int) {
        precondition(capacity > 0, "CircularBuffer capacity must be greater than zero.")
        self.capacity = capacity
        self.storage = OSAllocatedUnfairLock(initialState: Storage(capacity: capacity))
    }

    /// Appends a single element in O(1) time, overwriting the oldest element when full.
    public func append(_ element: Element) {
        storage.withLock { state in
            if state.count == state.capacity {
                state.overwrittenCount += 1
            } else {
                state.count += 1
            }
            state.slots[state.writeIndex] = element
            state.writeIndex = (state.writeIndex + 1) % state.capacity
            state.totalWritten += 1
        }
    }

    /// Appends a batch of elements under a single lock acquisition.
    public func append<S: Sequence>(contentsOf sequence: S) where S.Element == Element {
        let items = Array(sequence)
        guard !items.isEmpty else { return }
        storage.withLock { state in
            for element in items {
                if state.count == state.capacity {
                    state.overwrittenCount += 1
                } else {
                    state.count += 1
                }
                state.slots[state.writeIndex] = element
                state.writeIndex = (state.writeIndex + 1) % state.capacity
                state.totalWritten += 1
            }
        }
    }

    /// Returns all currently buffered elements in chronological order without removing them.
    public func snapshot() -> [Element] {
        storage.withLock { state in
            readOrdered(from: state, limit: state.count)
        }
    }

    /// Alias matching telemetry flush semantics, returning all buffered elements chronologically.
    public func flush() -> [Element] {
        snapshot()
    }

    /// Returns up to the most recent `maxCount` elements in chronological order.
    public func latest(_ maxCount: Int) -> [Element] {
        guard maxCount > 0 else { return [] }
        return storage.withLock { state in
            readOrdered(from: state, limit: min(maxCount, state.count))
        }
    }

    /// Atomically returns and clears all currently buffered elements.
    public func drain() -> [Element] {
        storage.withLock { state in
            let items = readOrdered(from: state, limit: state.count)
            state.slots = Array(repeating: nil, count: state.capacity)
            state.writeIndex = 0
            state.count = 0
            return items
        }
    }

    /// Clears all buffered elements while preserving cumulative write counters.
    public func reset() {
        storage.withLock { state in
            state.slots = Array(repeating: nil, count: state.capacity)
            state.writeIndex = 0
            state.count = 0
        }
    }

    public var currentCount: Int {
        storage.withLock { $0.count }
    }

    public var metrics: (count: Int, capacity: Int, totalWritten: UInt64, overwrittenCount: UInt64) {
        storage.withLock { ($0.count, $0.capacity, $0.totalWritten, $0.overwrittenCount) }
    }

    private func readOrdered(from state: Storage, limit: Int) -> [Element] {
        guard state.count > 0, limit > 0 else { return [] }
        var result: [Element] = []
        result.reserveCapacity(limit)
        let startOffset = state.count - limit
        let oldestIndex = (state.writeIndex - state.count + state.capacity) % state.capacity
        for i in startOffset..<state.count {
            let idx = (oldestIndex + i) % state.capacity
            if let item = state.slots[idx] {
                result.append(item)
            }
        }
        return result
    }
}
