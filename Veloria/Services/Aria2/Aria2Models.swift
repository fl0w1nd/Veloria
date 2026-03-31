import Foundation

// MARK: - JSON-RPC Request/Response

/// Generic JSON-RPC 2.0 request.
struct Aria2RPCRequest: Encodable, Sendable {
    let jsonrpc = "2.0"
    let id: String
    let method: String
    let params: [Aria2Param]

    init(method: String, params: [Aria2Param] = [], id: String? = nil) {
        self.id = id ?? UUID().uuidString
        self.method = method
        self.params = params
    }
}

/// Type-erased parameter for RPC calls.
enum Aria2Param: Encodable, Sendable {
    case string(String)
    case stringArray([String])
    case dictionary([String: String])
    case int(Int)

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let v): try container.encode(v)
        case .stringArray(let v): try container.encode(v)
        case .dictionary(let v): try container.encode(v)
        case .int(let v): try container.encode(v)
        }
    }
}

/// Generic JSON-RPC 2.0 response.
struct Aria2RPCResponse<T: Decodable & Sendable>: Decodable, Sendable {
    let id: String?
    let result: T?
    let error: Aria2RPCErrorDetail?
}

/// RPC error detail embedded in response.
struct Aria2RPCErrorDetail: Decodable, Sendable {
    let code: Int
    let message: String
}

// MARK: - aria2 Domain Models

/// Status of a single download as returned by aria2.
struct Aria2TaskStatus: Decodable, Sendable {
    let gid: String
    let status: String
    let totalLength: String?
    let completedLength: String?
    let downloadSpeed: String?
    let uploadSpeed: String?
    let uploadLength: String?
    let connections: String?
    let numPieces: String?
    let pieceLength: String?
    let bitfield: String?
    let dir: String?
    let files: [Aria2File]?
    let errorCode: String?
    let errorMessage: String?
    let bittorrent: Aria2BittorrentInfo?

    // BT-specific fields
    let infoHash: String?
    let numSeeders: String?
    let seeder: String?
    let verifiedLength: String?

    // Task relationship fields
    let followedBy: [String]?
    let following: String?
    let belongsTo: String?

    // MARK: - Convenience accessors

    var totalBytes: Int64 { Int64(totalLength ?? "0") ?? 0 }
    var completedBytes: Int64 { Int64(completedLength ?? "0") ?? 0 }
    var speed: Int64 { Int64(downloadSpeed ?? "0") ?? 0 }
    var uploadSpeedValue: Int64 { Int64(uploadSpeed ?? "0") ?? 0 }
    var uploadedBytes: Int64 { Int64(uploadLength ?? "0") ?? 0 }
    var connectionCount: Int { Int(connections ?? "0") ?? 0 }
    var pieceLengthValue: Int64 { Int64(pieceLength ?? "0") ?? 0 }
    var numPiecesValue: Int { Int(numPieces ?? "0") ?? 0 }
    var seedersCount: Int { Int(numSeeders ?? "0") ?? 0 }
    var isSeeder: Bool { seeder == "true" }

    var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(completedBytes) / Double(totalBytes)
    }

    /// Map aria2 status string to our DownloadStatus.
    var downloadStatus: DownloadStatus {
        switch status {
        case "active": .downloading
        case "waiting": .queued
        case "paused": .paused
        case "complete": .completed
        case "error": .failed
        case "removed": .failed
        default: .pending
        }
    }
}

/// File info within a download task.
struct Aria2File: Decodable, Sendable {
    let index: String
    let path: String
    let length: String
    let completedLength: String
    let selected: String?
    let uris: [Aria2URI]?
}

/// URI info for a file.
struct Aria2URI: Decodable, Sendable {
    let uri: String
    let status: String
}

/// BitTorrent-specific metadata.
struct Aria2BittorrentInfo: Decodable, Sendable {
    let info: Aria2BTName?
}

struct Aria2BTName: Decodable, Sendable {
    let name: String?
}

/// Per-file URI list returned by aria2.getUris.
struct Aria2FileURIs: Decodable, Sendable {
    let index: String
    let uris: [Aria2URI]
}

/// Per-file server list returned by aria2.getServers.
struct Aria2ServerList: Decodable, Sendable {
    let index: String
    let servers: [Aria2ServerInfo]
}

/// Individual server connection info within a download.
struct Aria2ServerInfo: Decodable, Sendable {
    let uri: String
    let currentUri: String
    let downloadSpeed: String

    var speed: Int64 { Int64(downloadSpeed) ?? 0 }
}

/// Global statistics from aria2.
struct Aria2GlobalStat: Decodable, Sendable {
    let downloadSpeed: String
    let uploadSpeed: String
    let numActive: String
    let numWaiting: String
    let numStopped: String
    let numStoppedTotal: String

    var activeCount: Int { Int(numActive) ?? 0 }
    var waitingCount: Int { Int(numWaiting) ?? 0 }
    var stoppedCount: Int { Int(numStopped) ?? 0 }
    var totalStoppedCount: Int { Int(numStoppedTotal) ?? 0 }
    var currentDownloadSpeed: Int64 { Int64(downloadSpeed) ?? 0 }
    var currentUploadSpeed: Int64 { Int64(uploadSpeed) ?? 0 }
}

/// Version info from aria2.
struct Aria2VersionInfo: Decodable, Sendable {
    let version: String
    let enabledFeatures: [String]
}
