import Foundation
@testable import Veloria

/// Mock HTTP transport that returns pre-configured JSON responses.
final class MockAria2RPCTransport: Aria2RPCTransportProtocol, @unchecked Sendable {
    private(set) var lastRequestBody: Data?
    private(set) var callCount = 0
    var responseData: Data = Data()
    var shouldThrow: Error?

    func send(_ requestData: Data, to url: URL) async throws -> Data {
        callCount += 1
        lastRequestBody = requestData
        if let error = shouldThrow {
            throw error
        }
        return responseData
    }

    func setResponse(_ json: String) {
        responseData = Data(json.utf8)
    }

    /// Decode the last request to inspect method and params.
    func lastRequestJSON() -> [String: Any]? {
        guard let data = lastRequestBody else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}
