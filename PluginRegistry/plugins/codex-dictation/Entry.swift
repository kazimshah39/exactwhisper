import Foundation

@main
struct Entry {
    static func main() async {
        if CommandLine.arguments.dropFirst() == ["--check-sign-in"] {
            do {
                _ = try CodexDictation.Credentials.read(directory: ProcessInfo.processInfo.environment["CODEX_HOME"])
                print("Found a file-backed Codex sign-in. No server request made.")
            } catch {
                print("No usable file-backed ChatGPT sign-in. Run codex login with file-backed storage.")
                exit(1)
            }
            return
        }
        await PluginRequest.run { audio, credentials, language in
            let session = CodexDictation.makeSession()
            defer { session.invalidateAndCancel() }
            return try await CodexDictation.transcribe(audio: audio, credentials: credentials, language: language, session: session)
        }
    }
}
