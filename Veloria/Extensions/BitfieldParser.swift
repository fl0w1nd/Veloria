import Foundation

/// Parses aria2's hex-encoded bitfield string into a per-piece completion array.
///
/// Each hex character encodes 4 bits (4 pieces). A set bit means the piece
/// is downloaded; an unset bit means it is still needed.
///
/// Example: `"f0"` → `[true, true, true, true, false, false, false, false]`
enum BitfieldParser {

    /// Parse a hex bitfield into a boolean array of per-piece completions.
    /// - Parameters:
    ///   - hex: Hex-encoded bitfield from aria2 (case-insensitive).
    ///   - totalPieces: Optional total piece count to trim trailing padding bits.
    /// - Returns: Array of booleans where `true` = piece downloaded.
    static func parse(_ hex: String, totalPieces: Int? = nil) -> [Bool] {
        guard !hex.isEmpty else { return [] }

        var bits: [Bool] = []
        bits.reserveCapacity(hex.count * 4)

        for char in hex {
            guard let nibble = UInt8(String(char), radix: 16) else { continue }
            bits.append(nibble & 0b1000 != 0)
            bits.append(nibble & 0b0100 != 0)
            bits.append(nibble & 0b0010 != 0)
            bits.append(nibble & 0b0001 != 0)
        }

        if let total = totalPieces, total > 0, total < bits.count {
            bits = Array(bits.prefix(total))
        }

        return bits
    }

    /// Count completed pieces from a bitfield.
    static func completedCount(_ hex: String, totalPieces: Int? = nil) -> Int {
        parse(hex, totalPieces: totalPieces).filter(\.self).count
    }

    /// Progress ratio from bitfield.
    static func progress(_ hex: String, totalPieces: Int) -> Double {
        guard totalPieces > 0 else { return 0 }
        let completed = completedCount(hex, totalPieces: totalPieces)
        return Double(completed) / Double(totalPieces)
    }
}
