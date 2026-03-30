import Foundation

extension ByteCountFormatter {
    /// Format byte count for display (e.g. "1.2 GB").
    @MainActor
    static func formatted(_ bytes: Int64?) -> String {
        guard let bytes else { return "—" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    /// Format speed in bytes/sec (e.g. "12.3 MB/s").
    @MainActor
    static func formattedSpeed(_ bytesPerSecond: Int64) -> String {
        guard bytesPerSecond > 0 else { return "" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytesPerSecond) + "/s"
    }
}
