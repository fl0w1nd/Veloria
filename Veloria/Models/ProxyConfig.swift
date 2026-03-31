import Foundation
import SwiftData

/// Represents a user-defined proxy configuration.
struct ProxyConfig: Codable, Hashable, Identifiable, Sendable {
    /// Unique identifier for this proxy configuration.
    var id: UUID

    /// User-defined display name (alias) for this proxy.
    var alias: String

    /// The actual proxy URI (e.g. "http://user:password@127.0.0.1:7890").
    var url: String

    init(id: UUID = UUID(), alias: String, url: String) {
        self.id = id
        self.alias = alias
        self.url = url
    }
}
