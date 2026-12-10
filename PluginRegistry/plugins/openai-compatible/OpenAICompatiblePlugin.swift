import Foundation

// The shared adapter needs only this value from the app's larger Core/Contracts.swift.
struct EngineRequest: Sendable {
    let audioURL: URL
    let model: String
    let language: String?
}

@main
struct OpenAICompatiblePlugin {
    private struct Request: Decodable {
        struct Connection: Decodable {
            let endpoint: String
            let apiKey: String?
        }

        let version: Int
        let audioPath: String
        let model: String
        let language: String?
        let settings: [String: String] // No adapter options in v1.
        let connection: Connection  // This adapter can't run without a configured endpoint.
    }

    private struct Transcript: Encodable {
        let version = 1
        let text: String
    }

    static func main() async {
        let output = await response()
        try? FileHandle.standardOutput.write(contentsOf: output)
    }

    private static func response() async -> Data {
        guard let request = readRequest(), request.version == 1,
              request.audioPath.hasPrefix("/"), !request.audioPath.utf8.contains(0) else {
            return failure("invalid_request")
        }
        do {
            let audio = URL(filePath: request.audioPath, directoryHint: .notDirectory)
            let input = EngineRequest(audioURL: audio, model: request.model, language: request.language)
            let text = try await CompatibleAPI.transcribe(
                input, endpoint: request.connection.endpoint, apiKey: request.connection.apiKey
            )
            // Shared redaction already ran. Fail closed if its replacement itself contains the key.
            if let key = request.connection.apiKey, text.range(of: key, options: .literal) != nil {
                return failure("transcription_failed")
            }
            var line = try JSONEncoder().encode(Transcript(text: text))
            // The host's response limit includes the terminating newline, unlike the HTTP body limit.
            if line.count < SpeechRouteSupport.maxResponseBytes {
                line.append(10)
                return line
            }
        } catch {
            // Never print request data, provider errors, or errors thrown by Foundation.
        }
        return failure("transcription_failed")
    }

    private static func failure(_ code: String) -> Data {
        Data((#"{"version":1,"error":"\#(code)"}"# + "\n").utf8)
    }

    private static func readRequest() -> Request? {
        let limit = 16_384 // The host’s connector cap includes the final LF.
        let input = FileHandle.standardInput
        var wire = Data()
        do {
            while wire.count <= limit {
                guard let chunk = try input.read(upToCount: limit + 1 - wire.count), !chunk.isEmpty else { break }
                wire.append(chunk)
            }
        } catch {
            return nil
        }
        guard wire.count <= limit, wire.last == 10, !wire.dropLast().contains(10),
              let json = String(data: wire.dropLast(), encoding: .utf8) else { return nil }
        return try? JSONDecoder().decode(Request.self, from: Data(json.utf8))
    }
}
