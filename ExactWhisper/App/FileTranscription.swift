import Observation
import Foundation

/// Lives with the Settings window, not with the sidebar page or a dictation session.
@MainActor @Observable
final class FileTranscription {
    enum Phase: String {
        case opening = "Opening file…"
        case preparing = "Preparing audio…"
        case transcribing = "Transcribing…"
        case cancelling = "Cancelling…"
    }

    var engine: ModelChoice = .apple
    var language: String?
    private(set) var input: FileSpeechInput?
    private(set) var phase: Phase?
    private(set) var transcript: String?
    private(set) var transcriptEngine: String?
    var message: PageFeedback?
    @ObservationIgnored private var task: Task<Void, Never>?

    func open(_ url: URL) {
        guard task == nil else { return }
        message = nil
        phase = .opening
        task = Task {
            defer { finish() }
            do {
                let source = try await FileSpeechInput.open(url)
                try Task.checkCancellation()
                input = source
                transcript = nil
                transcriptEngine = nil
            } catch {
                if !Task.isCancelled { message = .error(error.localizedDescription) }
            }
        }
    }

    func start(controller: DictationController, approval: RemotePermission?) {
        guard task == nil, let input else { return }
        let choice = engine
        let language = language
        let name = controller.choiceName(choice)
        message = nil
        phase = .preparing
        task = Task {
            defer { finish() }
            do {
                let text = try await controller.transcribeFile(input, using: choice, language: language, approval: approval) {
                    phase = .transcribing
                }
                try Task.checkCancellation()
                transcript = text.isEmpty ? nil : text
                transcriptEngine = text.isEmpty ? nil : name
                message = text.isEmpty ? .info("No speech was found in this file.") : .success("Transcription complete.")
            } catch {
                message = Task.isCancelled ? .info("Transcription cancelled.") : .error(error.localizedDescription)
            }
        }
    }

    func clearTranscript() {
        guard task == nil, transcript != nil else { return }
        transcript = nil
        transcriptEngine = nil
        message = .success("Transcript cleared.")
    }

    func cancel() {
        guard let task else { return }
        phase = .cancelling
        task.cancel()
    }

    func waitForFinish() async { await task?.value }

    private func finish() {
        task = nil
        phase = nil
    }
}
