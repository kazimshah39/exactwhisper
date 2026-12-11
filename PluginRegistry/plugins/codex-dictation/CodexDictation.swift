import Foundation

// Independent implementation of the request shape in OpenAI Codex's backend-client.
// This is a private, experimental endpoint, not the public OpenAI Audio API.
enum CodexDictation {
    static let endpoint = URL(string: "https://chatgpt.com/backend-api/transcribe")!
    static let model = "codex-dictation"
    static let audioLimit = 20_000_000
    static let responseLimit = 64 * 1024

    enum Failure: String, Error {
        case invalid_request, invalid_configuration, sign_in_required, invalid_audio, audio_too_large
        case sign_in_rejected, access_denied, rate_limited, service_failed, invalid_response
    }

    struct Credentials {
        let accessToken: String
        let accountID: String?

        static func read(directory: String? = nil) throws -> Self {
            let home = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex", directoryHint: .isDirectory)
            guard directory.map({ $0.hasPrefix("/") && !$0.utf8.contains(0) }) ?? true else {
                throw Failure.invalid_configuration
            }
            let folder = directory.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? home
            let auth = folder.appending(path: "auth.json", directoryHint: .notDirectory)
            do {
                return try readFile(auth, limit: 512 * 1024) { try parse($0) }
            } catch {
                throw Failure.sign_in_required
            }
        }

        static func parse(_ data: Data) throws -> Self {
            // Require the explicit file-backed mode. Never decode refresh tokens or API keys.
            struct Store: Decodable {
                struct Tokens: Decodable {
                    let access_token: String
                    let account_id: String?
                }
                let auth_mode: String
                let tokens: Tokens
            }
            guard let file = try? JSONDecoder().decode(Store.self, from: data), file.auth_mode == "chatgpt",
                  isHeaderValue(file.tokens.access_token, limit: 16_384),
                  file.tokens.account_id.map({ isHeaderValue($0, limit: 256) }) ?? true else {
                throw Failure.sign_in_required
            }
            return Self(accessToken: file.tokens.access_token, accountID: file.tokens.account_id)
        }

        private static func isHeaderValue(_ value: String, limit: Int) -> Bool {
            (1...limit).contains(value.utf8.count) && value.utf8.allSatisfy { (33...126).contains($0) }
        }
    }

    static func audio(at path: String) throws -> Data {
        let url = URL(filePath: path, directoryHint: .notDirectory)
        do {
            return try readFile(url, limit: audioLimit) { audio in
                guard audio.count >= 44, audio.prefix(4).elementsEqual("RIFF".utf8),
                      audio[8..<12].elementsEqual("WAVE".utf8) else { throw Failure.invalid_audio }
                return audio
            }
        } catch SpeechRouteError.audioTooLarge { throw Failure.audio_too_large }
        catch { throw Failure.invalid_audio }
    }

    private static func readFile<T>(_ url: URL, limit: Int, decode: (Data) throws -> T) throws -> T {
        try SpeechRouteSupport.withRegularFile(at: url, unreadable: .unreadableWAV) { file, size in
            guard size <= limit else { throw SpeechRouteError.audioTooLarge }
            guard let data = try file.read(upToCount: limit + 1), data.count == size else {
                throw SpeechRouteError.unreadableWAV
            }
            return try decode(data)
        }
    }

    static func request(audio: Data, credentials: Credentials, language: String?) throws -> URLRequest {
        let hint: String?
        do { hint = try SpeechRouteSupport.languageTag(language)?.split(separator: "-").first?.lowercased() }
        catch { throw Failure.invalid_request }
        if let hint, hint.utf8.count != 2 { throw Failure.invalid_request }

        let boundary = UUID().uuidString
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8)
        body.append(audio)
        if let hint {
            body.append(contentsOf: "\r\n--\(boundary)\r\nContent-Disposition: form-data; name=\"language\"\r\n\r\n\(hint)".utf8)
        }
        body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(credentials.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(credentials.accountID, forHTTPHeaderField: "ChatGPT-Account-Id")
        request.setValue("ExactWhisperCodexDictation/0.1.0", forHTTPHeaderField: "User-Agent")
        request.httpBody = body
        return request
    }

    static func check(status: Int) throws {
        switch status {
        case 200..<300: return
        case 401: throw Failure.sign_in_rejected
        case 403: throw Failure.access_denied
        case 429: throw Failure.rate_limited
        default: throw Failure.service_failed
        }
    }

    static func transcript(_ data: Data, credentials: Credentials) throws -> String {
        struct Result: Decodable { let text: String }
        guard data.count <= responseLimit, let result = try? JSONDecoder().decode(Result.self, from: data),
              !result.text.contains(credentials.accessToken),
              credentials.accountID.map({ !result.text.contains($0) }) ?? true else { throw Failure.invalid_response }
        return result.text
    }

    static func makeSession(configuration: URLSessionConfiguration = .ephemeral) -> URLSession {
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 45
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    static func transcribe(audio: Data, credentials: Credentials, language: String?, session: URLSession) async throws -> String {
        let request = try request(audio: audio, credentials: credentials, language: language)
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == endpoint else { throw Failure.invalid_response }
        try check(status: http.statusCode)
        var data = Data()
        for try await byte in bytes {
            guard data.count < responseLimit else { throw Failure.invalid_response }
            data.append(byte)
        }
        return try transcript(data, credentials: credentials)
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
