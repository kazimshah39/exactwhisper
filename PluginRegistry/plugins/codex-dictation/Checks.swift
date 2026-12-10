import Foundation

// Intercepts the fixed production URL in-process. No DNS or provider calls.
final class Fixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard request.url == CodexDictation.endpoint, request.httpMethod == "POST",
              request.value(forHTTPHeaderField: "Authorization") == "Bearer fictional-qa-token",
              request.value(forHTTPHeaderField: "ChatGPT-Account-Id") == "fictional-qa-account",
              request.value(forHTTPHeaderField: "Cookie") == nil else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let body = Data(#"{"text":"Codex fixture heard this."}"#.utf8)
        let response = HTTPURLResponse(url: CodexDictation.endpoint, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Length": String(body.count)])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@main
struct Checks {
    static func main() async throws {
        if CommandLine.arguments.dropFirst() == ["--verify"] {
            try verify()
            print("Credential parsing, statuses, response bounds, and multipart language hints passed.")
            return
        }
        let args = Array(CommandLine.arguments.dropFirst())
        await PluginRequest.run { audio, credentials, language in
            if args.count == 2, args[0] == "--expect-workflow-language" {
                precondition(language == (args[1] == "automatic" ? nil : args[1]))
            }
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [Fixture.self]
            let session = CodexDictation.makeSession(configuration: config)
            defer { session.invalidateAndCancel() }
            return try await CodexDictation.transcribe(audio: audio, credentials: credentials, language: language, session: session)
        }
    }

    private static func verify() throws {
        let valid = #"{"auth_mode":"chatgpt","tokens":{"access_token":"fictional-qa-token","account_id":"fictional-qa-account","refresh_token":"unused"}}"#
        let credentials = try CodexDictation.Credentials.parse(Data(valid.utf8))
        for invalid in [valid.replacingOccurrences(of: "chatgpt", with: "apikey"),
                        valid.replacingOccurrences(of: "fictional-qa-token", with: "escape\\r\\nheader"),
                        valid.replacingOccurrences(of: "fictional-qa-account", with: "escape\\r\\nheader"),
                        #"{"tokens":{"access_token":"fictional-qa-token"}}"#, "{}"] {
            precondition((try? CodexDictation.Credentials.parse(Data(invalid.utf8))) == nil)
        }
        let wav = Data([82, 73, 70, 70, 0, 255, 10])
        let languages: [(String?, String?)] = [(nil, nil), ("auto", nil), ("en-US", "en"), ("fr-FR", "fr"), ("TR_tr", "tr")]
        for (language, hint) in languages {
            let request = try CodexDictation.request(audio: wav, credentials: credentials, language: language)
            let boundary = request.value(forHTTPHeaderField: "Content-Type")!.components(separatedBy: "boundary=")[1]
            let prefix = "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n"
            var expected = Data(prefix.utf8) + wav
            if let hint {
                expected += Data("\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"language\"\r\n\r\n\(hint)".utf8)
            }
            expected += Data("\r\n--\(boundary)--\r\n".utf8)
            precondition(request.url == CodexDictation.endpoint && request.httpBody == expected)
        }
        for invalid in ["eng", "en-", "en\r\ninvalid"] {
            do { _ = try CodexDictation.request(audio: wav, credentials: credentials, language: invalid); preconditionFailure() }
            catch CodexDictation.Failure.invalid_request {}
        }
        try CodexDictation.check(status: 200)
        for (status, expected): (Int, CodexDictation.Failure) in [(301, .service_failed), (401, .sign_in_rejected), (403, .access_denied), (429, .rate_limited)] {
            do { try CodexDictation.check(status: status); preconditionFailure() }
            catch let error as CodexDictation.Failure { precondition(error == expected) }
        }
        let empty = try CodexDictation.transcript(Data(#"{"text":""}"#.utf8), credentials: credentials)
        precondition(empty.isEmpty)
        for invalid in [#"{"text":"fictional-qa-token"}"#, #"{"text":"fictional-qa-account"}"#, "{}",
                        String(repeating: " ", count: CodexDictation.responseLimit) + #"{"text":"hi"}"#] {
            precondition((try? CodexDictation.transcript(Data(invalid.utf8), credentials: credentials)) == nil)
        }
    }
}
