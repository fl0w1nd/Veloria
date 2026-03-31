import Testing
@testable import Veloria

@Suite("BitfieldParser Tests")
struct BitfieldParserTests {

    @Test("Empty string returns empty array")
    func emptyInput() {
        let result = BitfieldParser.parse("")
        #expect(result.isEmpty)
    }

    @Test("All-zero nibble returns all false")
    func allZero() {
        // "00" = 8 bits, all zero
        let result = BitfieldParser.parse("00")
        #expect(result.count == 8)
        #expect(result.allSatisfy { !$0 })
    }

    @Test("All-F nibble returns all true")
    func allF() {
        // "ff" = 8 bits, all set
        let result = BitfieldParser.parse("ff")
        #expect(result.count == 8)
        #expect(result.allSatisfy { $0 })
    }

    @Test("Mixed nibble f0 parses correctly")
    func mixedF0() {
        // "f0" = 1111 0000
        let result = BitfieldParser.parse("f0")
        #expect(result == [true, true, true, true, false, false, false, false])
    }

    @Test("Uppercase hex recognized")
    func uppercaseHex() {
        let result = BitfieldParser.parse("AF")
        // A = 1010, F = 1111
        #expect(result == [true, false, true, false, true, true, true, true])
    }

    @Test("Total pieces trims padding bits")
    func trimPadding() {
        // "f0" = 8 bits, but totalPieces=5 → only first 5
        let result = BitfieldParser.parse("f0", totalPieces: 5)
        #expect(result.count == 5)
        #expect(result == [true, true, true, true, false])
    }

    @Test("Completed count calculation")
    func completedCount() {
        // "f0" = 4 set bits out of 8
        let count = BitfieldParser.completedCount("f0")
        #expect(count == 4)
    }

    @Test("Completed count with total pieces")
    func completedCountWithTotal() {
        // "f0" trimmed to 6 pieces → 4 completed out of 6
        let count = BitfieldParser.completedCount("f0", totalPieces: 6)
        #expect(count == 4)
    }

    @Test("Progress ratio calculation")
    func progressRatio() {
        // "f0" = 4/8 = 0.5
        let p = BitfieldParser.progress("f0", totalPieces: 8)
        #expect(p == 0.5)
    }

    @Test("Progress with zero total pieces returns zero")
    func progressZeroTotal() {
        let p = BitfieldParser.progress("ff", totalPieces: 0)
        #expect(p == 0)
    }

    @Test("Invalid hex characters are skipped")
    func invalidHex() {
        // "xg" has no valid hex chars
        let result = BitfieldParser.parse("xg")
        #expect(result.isEmpty)
    }

    @Test("Odd length hex string")
    func oddLength() {
        // "f" = 1111 → 4 bits
        let result = BitfieldParser.parse("f")
        #expect(result.count == 4)
        #expect(result.allSatisfy { $0 })
    }

    @Test("Long bitfield parses correctly")
    func longBitfield() {
        // 64 hex chars = 256 bits
        let hex = String(repeating: "f", count: 64)
        let result = BitfieldParser.parse(hex)
        #expect(result.count == 256)
        #expect(result.allSatisfy { $0 })
    }
}
