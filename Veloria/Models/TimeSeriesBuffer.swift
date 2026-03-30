import Foundation

/// Fixed-capacity ring buffer for storing time-series samples (e.g. speed over time).
/// At 500ms poll intervals, capacity of 240 covers ~120 seconds of history.
struct TimeSeriesBuffer: Sendable {
    struct Sample: Sendable {
        let timestamp: Date
        let value: Double
    }

    private var storage: [Sample?]
    private var writeIndex = 0
    private var count = 0
    private let capacity: Int

    /// The most recent sample, or nil if empty.
    var latest: Sample? {
        guard count > 0 else { return nil }
        let idx = (writeIndex - 1 + capacity) % capacity
        return storage[idx]
    }

    /// All samples in chronological order.
    var points: [Sample] {
        guard count > 0 else { return [] }
        var result = [Sample]()
        result.reserveCapacity(count)
        let start = (writeIndex - count + capacity) % capacity
        for i in 0..<count {
            let idx = (start + i) % capacity
            if let sample = storage[idx] {
                result.append(sample)
            }
        }
        return result
    }

    init(capacity: Int) {
        precondition(capacity > 0)
        self.capacity = capacity
        self.storage = Array(repeating: nil, count: capacity)
    }

    /// Append a new sample, overwriting the oldest if at capacity.
    mutating func append(_ value: Double, at time: Date) {
        storage[writeIndex] = Sample(timestamp: time, value: value)
        writeIndex = (writeIndex + 1) % capacity
        count = min(count + 1, capacity)
    }

    /// Remove all samples.
    mutating func reset() {
        storage = Array(repeating: nil, count: capacity)
        writeIndex = 0
        count = 0
    }
}
