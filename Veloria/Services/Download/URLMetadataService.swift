import Foundation
import AppKit

/// Fetched metadata from a URL via HTTP HEAD request.
struct URLMetadata: Sendable {
    let fileName: String
    let fileSize: Int64?
    let mimeType: String?
    let supportsResume: Bool
}

/// Fetches metadata about a download URL without downloading the file.
enum URLMetadataService {
    /// Extract file name from URL path, falling back to a default.
    static func extractFileName(from urlString: String) -> String {
        guard let url = URL(string: urlString),
              url.scheme != nil,
              url.host() != nil else {
            return "download"
        }
        let lastComponent = url.lastPathComponent
        if lastComponent.isEmpty || lastComponent == "/" {
            return "download"
        }
        return lastComponent.removingPercentEncoding ?? lastComponent
    }

    /// Validate whether a string is a plausible download URL.
    static func isValidURL(_ string: String) -> Bool {
        guard let url = URL(string: string),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https" || scheme == "ftp"),
              url.host() != nil else {
            return false
        }
        return true
    }

    /// Fetch metadata via HTTP HEAD request.
    static func fetchMetadata(from urlString: String) async -> URLMetadata? {
        guard let url = URL(string: urlString) else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 10

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...399).contains(http.statusCode) else {
                return nil
            }

            let contentLength = http.expectedContentLength
            let mimeType = http.mimeType
            let acceptRanges = http.value(forHTTPHeaderField: "Accept-Ranges")

            // Try Content-Disposition header for filename
            var fileName = extractFileName(from: urlString)
            if let disposition = http.value(forHTTPHeaderField: "Content-Disposition"),
               let extracted = parseContentDisposition(disposition) {
                fileName = extracted
            }

            return URLMetadata(
                fileName: fileName,
                fileSize: contentLength > 0 ? contentLength : nil,
                mimeType: mimeType,
                supportsResume: acceptRanges?.lowercased() == "bytes"
            )
        } catch {
            return nil
        }
    }

    /// Parse filename from Content-Disposition header.
    private static func parseContentDisposition(_ header: String) -> String? {
        // Match: filename*=UTF-8''encoded_name or filename="name" or filename=name
        if let range = header.range(of: #"filename\*=(?:UTF-8|utf-8)''(.+)"#, options: .regularExpression) {
            let encoded = String(header[range]).components(separatedBy: "''").last ?? ""
            return encoded.removingPercentEncoding ?? encoded
        }
        if let range = header.range(of: #"filename="([^"]+)""#, options: .regularExpression) {
            let match = String(header[range])
            return match.replacingOccurrences(of: "filename=\"", with: "")
                .replacingOccurrences(of: "\"", with: "")
        }
        if let range = header.range(of: #"filename=([^\s;]+)"#, options: .regularExpression) {
            let match = String(header[range])
            return match.replacingOccurrences(of: "filename=", with: "")
        }
        return nil
    }

    /// Read URL from system clipboard if it looks like a download link.
    @MainActor
    static func clipboardURL() -> String? {
        guard let string = NSPasteboard.general.string(forType: .string),
              isValidURL(string) else {
            return nil
        }
        return string
    }
}
