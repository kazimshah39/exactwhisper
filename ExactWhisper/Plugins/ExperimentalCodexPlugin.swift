/// Presentation metadata for the experimental v1 adapter.
/// Its declared destination still goes through the ordinary per-workflow approval path.
enum ExperimentalCodexPlugin {
    static let id = "9244db49-9758-46b6-a952-c46d0fb30b7c"
    static let destination = "https://chatgpt.com/backend-api/transcribe"

    static func matches(_ manifest: PluginManifest?) -> Bool {
        matches(id: manifest?.id, destination: manifest?.destination)
    }

    static func matches(id: String?, destination: String?) -> Bool {
        id == Self.id && destination == Self.destination
    }

    // Never surface arbitrary plugin output. Match only known, non-secret codes.
    static func message(for error: String) -> String? {
        switch error {
        case "sign_in_required": "Sign in to Codex with ChatGPT using file-backed storage, then retry."
        case "sign_in_rejected": "ChatGPT rejected the Codex sign-in. Sign in again with Codex, then retry."
        case "access_denied": "ChatGPT did not allow dictation for this account."
        case "rate_limited": "ChatGPT is limiting dictation requests. Try again later."
        case "audio_too_large": "This recording is too large for Codex Dictation. Try a shorter one."
        case "invalid_configuration": "Check the sign-in folder in Plugins → Installed → Codex Dictation."
        default: nil
        }
    }
}
