import Foundation
import Testing
@testable import ApexBLECore

@Suite("CircularBuffer Lock-Synchronized Ring Buffer")
struct CircularBufferTests {
    @Test("Preserves chronological order through wraparound overwrites")
    func wraparoundOrder() {
        let ring = CircularBuffer<Int>(capacity: 4)
        for i in 1...6 {
            ring.append(i)
        }

        #expect(ring.snapshot() == [3, 4, 5, 6])
        #expect(ring.latest(2) == [5, 6])
        let metrics = ring.metrics
        #expect(metrics.count == 4)
        #expect(metrics.totalWritten == 6)
        #expect(metrics.overwrittenCount == 2)

        let drained = ring.drain()
        #expect(drained == [3, 4, 5, 6])
        #expect(ring.currentCount == 0)
    }

    @Test("Handles concurrent writers and readers safely under Swift 6 TaskGroup")
    func concurrentStressTest() async {
        let ring = CircularBuffer<Int>(capacity: 64)

        await withTaskGroup(of: Void.self) { group in
            for worker in 0..<8 {
                group.addTask {
                    for item in 0..<250 {
                        ring.append(worker * 1000 + item)
                        if item % 25 == 0 {
                            _ = ring.latest(16)
                        }
                    }
                }
            }
        }

        let metrics = ring.metrics
        #expect(metrics.totalWritten == 2000)
        #expect(metrics.count == 64)
        #expect(metrics.overwrittenCount == 2000 - 64)
        #expect(ring.snapshot().count == 64)
    }
}
