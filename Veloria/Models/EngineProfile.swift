import Foundation
import SwiftData

/// Describes how to reach an aria2 backend instance.
///
/// Supports embedded (bundled binary), local (user-installed),
/// and remote (network-accessible) aria2 backends. This is the
/// foundation for multi-instance and remote-aria2 support.
@Model
final class EngineProfile {
    @Attribute(.unique)
    var id: UUID

    /// Human-readable name for this backend.
    var name: String

    /// Kind of backend (embedded, local, remote).
    var kindRawValue: String

    /// JSON-RPC endpoint URL (e.g. "http://localhost:6800/jsonrpc").
    var rpcURL: String

    /// RPC secret token (nil for no auth).
    var secret: String?

    /// Whether to use TLS for the RPC connection.
    var useTLS: Bool

    /// Whether this is the default profile used on launch.
    var isDefault: Bool

    /// Creation timestamp for sorting.
    var createdAt: Date

    var kind: EngineKind {
        get { EngineKind(rawValue: kindRawValue) ?? .embedded }
        set { kindRawValue = newValue.rawValue }
    }

    init(
        name: String,
        kind: EngineKind,
        rpcURL: String,
        secret: String? = nil,
        useTLS: Bool = false,
        isDefault: Bool = false
    ) {
        self.id = UUID()
        self.name = name
        self.kindRawValue = kind.rawValue
        self.rpcURL = rpcURL
        self.secret = secret
        self.useTLS = useTLS
        self.isDefault = isDefault
        self.createdAt = Date()
    }
}

// MARK: - EngineKind

/// The type of aria2 backend being connected to.
enum EngineKind: String, Codable, CaseIterable, Sendable {
    /// Bundled aria2c binary managed by the app.
    case embedded

    /// Locally installed aria2c (e.g. via Homebrew) managed by the user.
    case local

    /// Remote aria2 instance accessed over the network.
    case remote

    var displayName: String {
        switch self {
        case .embedded: String(localized: "内置")
        case .local: String(localized: "本机")
        case .remote: String(localized: "远程")
        }
    }
}
