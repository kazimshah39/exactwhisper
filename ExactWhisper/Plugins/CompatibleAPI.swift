import Darwin
import Foundation

/// One opted-in speech destination. The host owns approval and resolves only this connection's key.
enum CompatibleAPI {
    static func validate(endpoint: String) throws -> URL {
        guard SpeechRouteSupport.valid(endpoint, maxBytes: 2_048), !endpoint.contains("\\"),
              let url = URL(string: endpoint, encodingInvalidCharacters: false),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              parts.percentEncodedUser == nil, parts.percentEncodedPassword == nil,
              parts.percentEncodedQuery == nil, parts.percentEncodedFragment == nil,
              let host = parts.percentEncodedHost?.lowercased(), !host.isEmpty,
              parts.port.map({ (1...65_535).contains($0) }) ?? (parts.rangeOfPort == nil),
              validHost(host) else { throw SpeechRouteError.invalidEndpoint }
        if scheme == "http" {
            // Never resolve a cleartext hostname via DNS. Treat localhost as IPv4 loopback explicitly.
            guard host == "localhost" || isLoopbackAddress(host) else { throw SpeechRouteError.invalidEndpoint }
            if host == "localhost" { parts.host = "127.0.0.1" }
        }
        guard let validated = parts.url else { throw SpeechRouteError.invalidEndpoint }
        return validated
    }

    static func transcribe(_ request: EngineRequest, endpoint: String, apiKey: String?) async throws -> String {
        try await transcribe(request, endpoint: endpoint, apiKey: apiKey, timeout: 60)
    }

    static func transcribe(_ request: EngineRequest, endpoint: String, apiKey: String?, timeout: TimeInterval) async throws -> String {
        try Task.checkCancellation()
        let url = try validate(endpoint: endpoint)
        guard SpeechRouteSupport.valid(request.model, maxBytes: 200) else { throw SpeechRouteError.invalidModel }
        let language = try SpeechRouteSupport.languageTag(request.language)?.split(separator: "-").first?.lowercased()
        if let language, language.utf8.count != 2 { throw SpeechRouteError.invalidLanguage }
        if let apiKey, !(1...4_096).contains(apiKey.utf8.count) || !apiKey.utf8.allSatisfy({ (33...126).contains($0) }) {
            throw SpeechRouteError.invalidAPIKey
        }

        let boundary = "exactwhisper-" + UUID().uuidString
        var requestURL = URLRequest(url: url)
        requestURL.httpMethod = "POST"
        requestURL.httpShouldHandleCookies = false
        requestURL.setValue("application/json", forHTTPHeaderField: "Accept")
        requestURL.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if let apiKey { requestURL.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        requestURL.httpBody = try multipart(audioURL: request.audioURL, model: request.model, language: language, boundary: boundary)
        try Task.checkCancellation()

        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.connectionProxyDictionary = [
            "HTTPEnable": 0, "HTTPSEnable": 0, "SOCKSEnable": 0,
            "ProxyAutoConfigEnable": 0, "ProxyAutoDiscoveryEnable": 0
        ]
        configuration.timeoutIntervalForResource = timeout
        configuration.timeoutIntervalForRequest = min(timeout, 15)
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        do {
            let (stream, metadata) = try await session.bytes(for: requestURL)
            guard let response = metadata as? HTTPURLResponse else { throw SpeechRouteError.invalidAPIResponse }
            if (300..<400).contains(response.statusCode) { throw SpeechRouteError.redirect }
            guard (200..<300).contains(response.statusCode) else { throw SpeechRouteError.httpStatus(response.statusCode) }
            let limit = SpeechRouteSupport.maxResponseBytes
            guard response.expectedContentLength <= Int64(limit) else { throw SpeechRouteError.outputTooLarge }
            var data = Data(capacity: min(limit, max(0, Int(response.expectedContentLength))))
            for try await byte in stream {
                guard data.count < limit else { throw SpeechRouteError.outputTooLarge }
                data.append(byte)
            }
            try Task.checkCancellation()
            guard let transcript = try? JSONDecoder().decode(Transcript.self, from: data) else {
                throw SpeechRouteError.invalidAPIResponse
            }
            // A compatible service can echo the request. Never paste the connection key into another app.
            if let apiKey {
                return transcript.text.replacingOccurrences(of: apiKey, with: "[redacted]", options: .literal)
            }
            return transcript.text
        } catch {
            try Task.checkCancellation()
            if let routeError = error as? SpeechRouteError { throw routeError }
            if let urlError = error as? URLError, urlError.code == .timedOut { throw SpeechRouteError.timedOut }
            // Don't forward URLSession errors with potentially private request metadata.
            throw SpeechRouteError.connectionFailed
        }
    }

    private struct Transcript: Decodable { let text: String }

    private static func multipart(audioURL: URL, model: String, language: String?, boundary: String) throws -> Data {
        try SpeechRouteSupport.withWAV(at: audioURL) { file, size, riffHeader in
            var body = Data(capacity: size + 1_024)
            var fields = [("model", model), ("response_format", "json")]
            if let language { fields.append(("language", language)) }
            for (name, value) in fields {
                body.append(contentsOf: "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8)
            }
            body.append(contentsOf: "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"dictation.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8)
            body.append(riffHeader)
            var total = riffHeader.count
            while let chunk = try file.read(upToCount: 65_536), !chunk.isEmpty {
                try Task.checkCancellation()
                total += chunk.count
                guard total <= SpeechRouteSupport.maxWAVBytes else { throw SpeechRouteError.audioTooLarge }
                guard total <= size else { throw SpeechRouteError.unreadableWAV }
                body.append(chunk)
            }
            guard total == size else { throw SpeechRouteError.unreadableWAV }
            body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)
            return body
        }
    }

    private static func validHost(_ host: String) -> Bool {
        if host.hasPrefix("["), host.hasSuffix("]") {
            var address = in6_addr()
            return inet_pton(AF_INET6, String(host.dropFirst().dropLast()), &address) == 1
        }
        return host.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 }
            && !host.hasPrefix(".") && !host.contains("..")
    }

    private static func isLoopbackAddress(_ host: String) -> Bool {
        if host.hasPrefix("["), host.hasSuffix("]") {
            var address = in6_addr()
            guard inet_pton(AF_INET6, String(host.dropFirst().dropLast()), &address) == 1 else { return false }
            return withUnsafeBytes(of: address) { $0.dropLast().allSatisfy { $0 == 0 } && $0.last == 1 }
        }
        var address = in_addr()
        guard inet_pton(AF_INET, host, &address) == 1 else { return false }
        return UInt32(bigEndian: address.s_addr) >> 24 == 127
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        // Retain the platform's TLS trust checks, but never look up challenge-response credentials.
        let disposition: URLSession.AuthChallengeDisposition = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
            ? .performDefaultHandling : .rejectProtectionSpace
        completionHandler(disposition, nil)
    }
}
