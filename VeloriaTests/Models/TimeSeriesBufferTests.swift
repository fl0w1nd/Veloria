import Foundation
import Testing
@testable import Veloria

@Suite("TimeSeriesBuffer")
struct TimeSeriesBufferTests {
    @Test("Append and retrieve in order")
    func appendAndRetrieve() {
        var buffer = TimeSeriesBuffer(capacity: 5)
        let base = Date()
        for i in 0..<3 {
            buffer.append(Double(i * 10), at: base.addingTimeInterval(Double(i)))
        }

        let points = buffer.points
        #expect(points.count == 3)
        #expect(points[0].value == 0)
        #expect(points[1].value == 10)
        #expect(points[2].value == 20)
    }

    @Test("Wraps around when exceeding capacity")
    func ringBufferWrap() {
        var buffer = TimeSeriesBuffer(capacity: 3)
        let base = Date()
        for i in 0..<5 {
            buffer.append(Double(i), at: base.addingTimeInterval(Double(i)))
        }

        let points = buffer.points
        #expect(points.count == 3)
        #expect(points[0].value == 2)
        #expect(points[1].value == 3)
        #expect(points[2].value == 4)
    }

    @Test("Points are chronologically ordered after wrap")
    func chronologicalOrder() {
        var buffer = TimeSeriesBuffer(capacity: 4)
        let base = Date()
        for i in 0..<7 {
            buffer.append(Double(i), at: base.addingTimeInterval(Double(i)))
        }

        let points = buffer.points
        #expect(points.count == 4)
        for i in 1..<points.count {
            #expect(points[i].timestamp > points[i - 1].timestamp)
        }
    }

    @Test("Empty buffer returns no points")
    func emptyBuffer() {
        let buffer = TimeSeriesBuffer(capacity: 10)
        #expect(buffer.points.isEmpty)
        #expect(buffer.latest == nil)
    }

    @Test("Latest returns most recent value")
    func latestValue() {
        var buffer = TimeSeriesBuffer(capacity: 5)
        let base = Date()
        buffer.append(42, at: base)
        buffer.append(99, at: base.addingTimeInterval(1))
        #expect(buffer.latest?.value == 99)
    }

    @Test("Reset clears all data")
    func resetBuffer() {
        var buffer = TimeSeriesBuffer(capacity: 5)
        buffer.append(1, at: Date())
        buffer.append(2, at: Date())
        buffer.reset()
        #expect(buffer.points.isEmpty)
        #expect(buffer.latest == nil)
    }

    @Test("Capacity of 1 keeps only latest")
    func singleCapacity() {
        var buffer = TimeSeriesBuffer(capacity: 1)
        buffer.append(10, at: Date())
        buffer.append(20, at: Date().addingTimeInterval(1))
        #expect(buffer.points.count == 1)
        #expect(buffer.points[0].value == 20)
    }
}
