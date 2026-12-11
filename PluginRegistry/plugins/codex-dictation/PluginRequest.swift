import Foundation

enum PluginRequest {
    private struct Input: Decodable {
        let version: Int
        let audioPath: String
        let model: String
        let language: String?
        let settings: [String: String]
    }

    private struct Output: Encodable {
        let version = 1
        var text: String? = nil
        var error: String? = nil
    }

    static func run(transcribe: @Sendable (Data, CodexSignIn, String?) async throws -> String) async {
        let output: Output
        do {
            let input = try readRequest()
            guard input.settings.keys.allSatisfy({ $0 == CodexSignIn.folderKey }) else {
                throw CodexDictation.Failure.invalid_configuration
            }
            let credentials = try CodexSignIn.read(folder: input.settings[CodexSignIn.folderKey])
            let audio = try CodexDictation.audio(at: input.audioPath)
            output = Output(text: try await transcribe(audio, credentials, input.language))
        } catch CodexSignIn.Failure.invalidFolder {
            output = Output(error: CodexDictation.Failure.invalid_configuration.rawValue)
        } catch CodexSignIn.Failure.notFound {
            output = Output(error: CodexDictation.Failure.sign_in_required.rawValue)
        } catch let error as CodexDictation.Failure {
            output = Output(error: error.rawValue)
        } catch {
            // Errors from the OS and service may contain headers, file paths, or response bodies.
            output = Output(error: CodexDictation.Failure.service_failed.rawValue)
        }
        guard var wire = try? JSONEncoder().encode(output), wire.count < SpeechRouteSupport.maxResponseBytes else { return }
        wire.append(10)
        try? FileHandle.standardOutput.write(contentsOf: wire)
    }

    private static func readRequest() throws -> Input {
        let limit = 8_192
        let handle = FileHandle.standardInput
        var wire = Data()
        while wire.count <= limit, let chunk = try handle.read(upToCount: limit + 1 - wire.count), !chunk.isEmpty {
            wire.append(chunk)
        }
        guard wire.count <= limit, wire.last == 10, !wire.dropLast().contains(10),
              let request = try? JSONDecoder().decode(Input.self, from: wire.dropLast()),
              request.version == 1, request.model == CodexDictation.model,
              request.audioPath.hasPrefix("/"), !request.audioPath.utf8.contains(0) else {
            throw CodexDictation.Failure.invalid_request
        }
        return request
    }
}
