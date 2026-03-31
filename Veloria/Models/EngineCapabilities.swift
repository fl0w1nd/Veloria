import Foundation

/// Describes what operations are available for a given engine backend.
///
/// Embedded and local backends have full capability; remote backends
/// cannot manage the process or access local files. UI components
/// use this to degrade gracefully (e.g. hide "Reveal in Finder" for
/// remote tasks).
struct EngineCapabilities: Sendable {
    /// Whether the app can start/stop the aria2 process.
    var canManageProcess: Bool

    /// Whether the app can reveal downloaded files in Finder.
    var canRevealFile: Bool

    /// Whether the app can open downloaded files directly.
    var canOpenFile: Bool

    /// Whether file paths refer to the local filesystem.
    var usesLocalPaths: Bool

    /// Whether the default save directory from AppSettings applies.
    var usesLocalDefaultDirectory: Bool

    /// Whether the app can clean up .aria2 control files.
    var canCleanControlFiles: Bool
}

// MARK: - Factory

extension EngineCapabilities {
    /// Full capabilities for the embedded/local aria2 backend.
    static let local = EngineCapabilities(
        canManageProcess: true,
        canRevealFile: true,
        canOpenFile: true,
        usesLocalPaths: true,
        usesLocalDefaultDirectory: true,
        canCleanControlFiles: true
    )

    /// Reduced capabilities for a remote aria2 backend.
    static let remote = EngineCapabilities(
        canManageProcess: false,
        canRevealFile: false,
        canOpenFile: false,
        usesLocalPaths: false,
        usesLocalDefaultDirectory: false,
        canCleanControlFiles: false
    )

    /// Resolve capabilities from an engine kind.
    static func capabilities(for kind: EngineKind) -> EngineCapabilities {
        switch kind {
        case .embedded, .local: .local
        case .remote: .remote
        }
    }
}
