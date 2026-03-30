import Foundation

/// Abstracts the HTTP transport layer for testability.
protocol Aria2RPCTransportProtocol: Sendable {
    func send(_ requestData: Data, to url: URL) async throws -> Data
}

/// Production transport using URLSession.
struct URLSessionTransport: Aria2RPCTransportProtocol {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func send(_ requestData: Data, to url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = requestData
        request.timeoutInterval = 10

        let (data, response) = try await session.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw Aria2Error.rpcConnectionFailed("non-HTTP response")
        }

        // aria2 returns HTTP 400 for RPC errors (e.g. bad token) but
        // the body is still valid JSON-RPC — let the caller parse it.
        guard (200...499).contains(http.statusCode) else {
            throw Aria2Error.rpcConnectionFailed("HTTP \(http.statusCode)")
        }

        return data
    }
}
