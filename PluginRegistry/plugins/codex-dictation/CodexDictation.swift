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

    static func audio(at path: String) throws -> Data {
        let url = URL(filePath: path, directoryHint: .notDirectory)
        do {
            return try SpeechRouteSupport.withRegularFile(at: url, unreadable: .unreadableWAV) { file, size in
                guard size <= audioLimit else { throw Failure.audio_too_large }
                guard let audio = try file.read(upToCount: audioLimit + 1), audio.count == size,
                      audio.count >= 44, audio.prefix(4).elementsEqual("RIFF".utf8),
                      audio[8..<12].elementsEqual("WAVE".utf8) else { throw Failure.invalid_audio }
                return audio
            }
        } catch Failure.audio_too_large { throw Failure.audio_too_large }
        catch { throw Failure.invalid_audio }
    }

    static func request(audio: Data, credentials: CodexSignIn, language: String?) throws -> URLRequest {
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

    static func transcript(_ data: Data, credentials: CodexSignIn) throws -> String {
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

    static func transcribe(audio: Data, credentials: CodexSignIn, language: String?, session: URLSession) async throws -> String {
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
