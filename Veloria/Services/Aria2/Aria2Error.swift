import Foundation

/// Errors that can occur during aria2 operations.
enum Aria2Error: Error, LocalizedError, Sendable {
    case binaryNotFound
    case processStartFailed(String)
    case processNotRunning
    case rpcConnectionFailed(String)
    case rpcRequestFailed(code: Int, message: String)
    case invalidResponse(String)
    case encodingFailed
    case timeout

    var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            "aria2c binary not found in app bundle"
        case .processStartFailed(let reason):
            "Failed to start aria2: \(reason)"
        case .processNotRunning:
            "aria2 process is not running"
        case .rpcConnectionFailed(let reason):
            "RPC connection failed: \(reason)"
        case .rpcRequestFailed(let code, let message):
            "RPC error \(code): \(message)"
        case .invalidResponse(let detail):
            "Invalid RPC response: \(detail)"
        case .encodingFailed:
            "Failed to encode RPC request"
        case .timeout:
            "Request timed out"
        }
    }

    /// True when aria2 reports "GID xxx is not found" — safe to ignore on remove.
    var isGidNotFound: Bool {
        if case .rpcRequestFailed(_, let message) = self {
            return message.localizedCaseInsensitiveContains("not found")
        }
        return false
    }

    /// True when the error indicates a transport/connection-level failure.
    var isConnectionError: Bool {
        if case .rpcConnectionFailed = self { return true }
        return false
    }
}
