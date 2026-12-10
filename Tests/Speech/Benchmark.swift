import Foundation
import Speech

@main enum Benchmark {
    static func main() async {
        do { try await run() }
        catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            Foundation.exit(EXIT_FAILURE)
        }
    }

    private static func run() async throws {
        let mode = CommandLine.arguments[1]
        let root = URL(fileURLWithPath: CommandLine.arguments[2])
        let builtTool = root.appending(path: "whisper-build/bin/whisper-cli")
        let tool = FileManager.default.isExecutableFile(atPath: builtTool.path) ? builtTool
            : URL(fileURLWithPath: "/opt/homebrew/opt/whisper.cpp/bin/whisper-cli")
        let modelFile = root.appending(path: "installed-ggml-small.bin")
        let whisper = WhisperSpeech.Installation(executable: tool, modelURL: modelFile)
        let cases: [(String, String?, [String])] = [
            ("en", "en-US", ["meeting", "tomorrow", "calendar"]),
            ("fr", "fr-FR", ["bonjour", "réunion", "calendrier"]),
            ("tr", "tr-TR", ["merhaba", "toplantıyı", "takvime"]),
            ("mixed", nil, ["meeting", "tomorrow", "toplantıyı", "takvime"]),
            ("mixed", "en-US", ["meeting", "tomorrow", "toplantıyı", "takvime"]),
            ("mixed", "tr-TR", ["meeting", "tomorrow", "toplantıyı", "takvime"]),
        ]
        func request(_ model: String, _ name: String, _ language: String?) -> EngineRequest {
            .init(audioURL: root.appending(path: name + ".wav"), model: model, language: language)
        }
        func elapsedMS(_ start: ContinuousClock.Instant) -> String {
            let parts = (ContinuousClock.now - start).components
            return String(format: "%.1f", Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15)
        }
        let reportDownload: ModelStatus.Update = { print(describe($0)) }
        if mode == "prepare-apple-one" {
            let model = CommandLine.arguments[3]
            let language = CommandLine.arguments[4]
            let req = request(model, "does-not-exist", language)
            let start = ContinuousClock.now
            print("\(model) \(language) before: \(describe(await LocalSpeech.status(req)))")
            do {
                try await LocalSpeech.prepare(req, onStatus: reportDownload)
                print("\(model) \(language) after: \(describe(await LocalSpeech.status(req))) setup=\(elapsedMS(start)) ms")
            }
            catch { print("\(model) \(language) setupError=\(error.localizedDescription) setup=\(elapsedMS(start)) ms") }
            return
        }
        if mode == "prepare-apple" || mode == "status" {
            for (name, language, _) in cases.prefix(3) {
                for model in ["speech", "dictation"] {
                    let req = request(model, "does-not-exist", language)
                    let before = await LocalSpeech.status(req)
                    print("\(model) \(name) before: \(describe(before))")
                    if mode == "prepare-apple", before.canDownload {
                        let start = ContinuousClock.now
                        do {
                            try await LocalSpeech.prepare(req, onStatus: reportDownload)
                            print("\(model) \(name) after: \(describe(await LocalSpeech.status(req))) setup=\(elapsedMS(start)) ms")
                        }
                        catch { print("\(model) \(name) setupError=\(error.localizedDescription) setup=\(elapsedMS(start)) ms") }
                    }
                }
            }
            print("Whisper: \(describe(await whisper.status(request("small", "does-not-exist", nil))))")
            return
        }
        if mode == "prepare-whisper" {
            let req = request("small", "does-not-exist", nil)
            let before = await whisper.status(req)
            let start = ContinuousClock.now
            print("small before: \(describe(before))")
            try await whisper.prepare(req, onStatus: reportDownload)
            print("small after: \(describe(await whisper.status(req))) setup=\(elapsedMS(start)) ms")
            return
        }
        if mode == "check-status" {
            try await checkStatus(root: root)
            return
        }
        if mode == "check" {
            let missing = WhisperSpeech.Installation(executable: root.appending(path: "missing-cli"), modelURL: root.appending(path: "missing-model"))
            let notPrepared = WhisperSpeech.Installation(executable: tool, modelURL: root.appending(path: "missing-model"))
            let req = request("small", "en", "en-US")
            let setup = await whisper.status(req)
            guard setup.isReadyOffline else {
                throw EngineError("Whisper QA setup incomplete: \(describe(setup)). Run `bash Tests/Speech/run.sh prepare-whisper` first.")
            }
            let noTool = await missing.status(req)
            try require(noTool == .unavailable(language: "en", reason: "Install the local Whisper tool first: brew install whisper.cpp"), "Whisper missing executable")
            try require(await notPrepared.status(req) == .downloadRequired(language: "en", sizeInBytes: 487_601_967), "Whisper missing model")
            let unsupportedApple = request("speech", "tr", "tr-TR")
            if case let .unavailable(_, reason) = await LocalSpeech.status(unsupportedApple) {
                do {
                    try await LocalSpeech.prepare(unsupportedApple)
                    throw NSError(domain: "Expected EngineError for unsupported Apple assets", code: 1)
                } catch let error as EngineError { try require(error.message == reason, "Apple unsupported assets are not downloaded") }
                try await require(LocalSpeech.transcribe(request("speech", "silence", "tr-TR")).isEmpty,
                    "Apple unsupported assets don’t turn silence into a fallback")
            }
            do {
                _ = try await notPrepared.transcribe(req)
                throw NSError(domain: "Expected EngineError", code: 1)
            } catch let error as EngineError { try require(error.message.hasPrefix("Download"), "Whisper doesn’t download from transcribe") }
            for model in ["speech", "dictation", "small"] {
                @Sendable func perform(_ req: EngineRequest) async throws -> String {
                    if model == "small" { return try await whisper.transcribe(req) }
                    return try await LocalSpeech.transcribe(req)
                }
                let english = try await perform(request(model, "en", "en-US"))
                try require(english.lowercased().contains("meeting"), "\(model) recognizes the English WAV")
                for name in ["empty", "silence"] {
                    try await require(perform(request(model, name, "en-US")).isEmpty, "\(model) \(name) is successful empty text")
                }
                for name in ["bad", "missing"] {
                    do {
                        _ = try await perform(request(model, name, "en-US"))
                        throw NSError(domain: "Expected EngineError", code: 1)
                    } catch let error as EngineError { try require(error.message.contains("WAV"), "\(model) invalid \(name) WAV") }
                }
                let valid = request(model, "en", "en-US")
                let task = Task { try await perform(valid) }
                task.cancel()
                do {
                    _ = try await task.value
                    throw NSError(domain: "Expected CancellationError", code: 1)
                } catch is CancellationError { print("PASS \(model) cancellation (before processing)") }
            }
            let running = Task { try await whisper.transcribe(request("small", "long", "en-US")) }
            try await Task.sleep(for: .milliseconds(190))
            running.cancel()
            do {
                _ = try await running.value
                throw NSError(domain: "Expected CancellationError", code: 1)
            } catch is CancellationError { print("PASS Whisper cancellation during processing") }
            let scratchFolders = try FileManager.default.contentsOfDirectory(atPath: URL.temporaryDirectory.path)
            try require(!scratchFolders.contains { $0.hasPrefix("ExactWhisperWhisper-") }, "Whisper temporary cleanup after cancellation")
            let appleRunning = Task { try await LocalSpeech.transcribe(request("speech", "long", "en-US")) }
            try await Task.sleep(for: .milliseconds(35))
            appleRunning.cancel()
            do {
                _ = try await appleRunning.value
                throw NSError(domain: "Expected CancellationError", code: 1)
            } catch is CancellationError { print("PASS Apple cancellation during processing") }
            for model in ["speech", "dictation", "small"] {
                let modelRequest = request(model, "en", "invalid language")
                let status = model == "small" ? await whisper.status(modelRequest) : await LocalSpeech.status(modelRequest)
                try require(status == .unavailable(language: "invalid language", reason: "Choose a valid speech language or Automatic / System."), "\(model) invalid language")
            }
            return
        }
        let model = CommandLine.arguments[3]
        let target = CommandLine.arguments[4]
        guard let (name, language, keys) = cases.first(where: { "\($0.0)/\($0.1 ?? "auto")" == target }) else { fatalError("Unknown case") }
        for i in 0..<4 {
            let req = request(model, name, language)
            let start = ContinuousClock.now
            do {
                let text = try await (model == "small" ? whisper.transcribe(req) : LocalSpeech.transcribe(req))
                let normalized = text.lowercased(with: Locale(identifier: name == "tr" ? "tr" : "en"))
                let hits = keys.filter { normalized.contains($0.lowercased()) }.count
                print("\(model) \(target) \(i == 0 ? "cold" : "warm\(i)") \(elapsedMS(start)) ms keys=\(hits)/\(keys.count) \(String(reflecting: text))")
            } catch {
                print("\(model) \(target) \(i == 0 ? "cold" : "warm\(i)") \(elapsedMS(start)) ms error=\(error.localizedDescription)")
                break
            }
        }
    }

    private static func describe(_ status: ModelStatus) -> String {
        switch status {
        case .unknown: "Unknown"
        case .checking: "Checking"
        case .configured: "Configured"
        case let .transferring(language, transfer): "Downloading (\(language)) \(transfer.received)/\(transfer.total) bytes"
        case .verifying: "Verifying model…"
        case .cancelling: "Cancelling…"
        case let .readyOffline(language): "Ready offline (\(language))"
        case let .downloadRequired(language, bytes): "Download required (\(language))" + (bytes.map { ", \($0) bytes" } ?? "")
        case let .downloading(language, progress): "Downloading (\(language))" + (progress.map { " \(Int($0 * 100))%" } ?? "…")
        case let .downloadFailed(language, reason): "Download failed (\(language)): \(reason)"
        case let .unavailable(language, reason): "Unavailable" + (language.map { " (\($0))" } ?? "") + ": \(reason)"
        }
    }

    private static func require(_ condition: Bool, _ label: String) throws {
        if !condition { throw EngineError("Check failed: " + label) }
        print("PASS \(label)")
    }

    /// No installed speech assets, audio fixtures, microphone permissions, or real downloads needed.
    private static func checkStatus(root: URL) async throws {
        let language = "fr-FR"
        try require(LocalSpeech.modelStatus(.supported, language: language) == .downloadRequired(language: language), "Apple supported assets can be downloaded")
        try require(LocalSpeech.modelStatus(.installed, language: language) == .readyOffline(language: language), "Apple installed assets are ready offline")
        try require(LocalSpeech.modelStatus(.downloading, language: language) == .downloading(language: language), "Apple inventory alone has no measured percentage")
        let unsupported = LocalSpeech.modelStatus(.unsupported, language: language)
        try require(unsupported == .unavailable(language: language, reason: "The Apple model for fr-FR isn’t available on this Mac.") && !unsupported.canDownload, "Apple unsupported assets have a locale-specific reason and no download action")
        try require(!ModelStatus.configured.isReadyOffline && !ModelStatus.configured.canDownload &&
                    !ModelStatus.unknown.canDownload && !ModelStatus.checking.canDownload, "Configured, unknown, and checking do not offer a download")

        let progress = Progress(totalUnitCount: -1)
        try require(LocalSpeech.measuredFraction(of: progress) == nil, "Indeterminate Apple progress has no percentage")
        progress.totalUnitCount = 20
        progress.completedUnitCount = 5
        try require(LocalSpeech.measuredFraction(of: progress) == 0.25, "Apple progress uses the reported fraction unchanged")

        let scratch = root.appending(path: "status-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let recording = scratch.appending(path: "no-recording.wav")
        let savedModel = scratch.appending(path: "wrong-size-model.bin")
        let executable = URL(fileURLWithPath: "/usr/bin/true") // Status checks existence; never run it.
        let req = EngineRequest(audioURL: recording, model: "small", language: "tr-TR")
        let missingTool = WhisperSpeech.Installation(executable: scratch.appending(path: "no-cli"), modelURL: savedModel)
        let whisper = WhisperSpeech.Installation(executable: executable, modelURL: savedModel)
        let unavailable = await missingTool.status(req)
        try require(unavailable == .unavailable(language: "tr", reason: "Install the local Whisper tool first: brew install whisper.cpp") && !unavailable.canDownload,
                    "Whisper requires its CLI before offering a model download")
        let needed = await whisper.status(req)
        try require(needed == .downloadRequired(language: "tr", sizeInBytes: 487_601_967) && needed.canDownload,
                    "Missing Whisper model shows the download size without needing a recording")
        let events = DownloadEvents()
        let cancelled = Task {
            try await whisper.prepare(req) { update in
                await events.append(update)
                await events.append(whisper.status(req))
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do {
            try await cancelled.value
            try require(false, "Whisper cancelled before transfer")
        } catch is CancellationError {
            let initial = ModelStatus.transferring(language: "tr", transfer: .init(received: 0, total: 487_601_967, secondsLeft: nil))
            try require(await events.values == [initial, .downloading(language: "tr")],
                        "Whisper exposes a pinned total at transfer start and does not report a fabricated time estimate")
            try require(await whisper.status(req) == needed, "Whisper cancellation clears download activity")
        }
        try Data([0]).write(to: savedModel)
        let corrupt = await whisper.status(req)
        try require(corrupt == .downloadFailed(language: "tr", reason: "The saved Whisper Small model failed its integrity check.") && corrupt.canDownload,
                    "A corrupt Whisper model offers retry, not readiness")
    }

    private actor DownloadEvents {
        private(set) var values: [ModelStatus] = []
        func append(_ status: ModelStatus) { values.append(status) }
    }
}
