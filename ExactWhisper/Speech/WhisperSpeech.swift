import CryptoKit
import Darwin
import Foundation

/// Runs existing workflows with a verified cached model. No model downloads.
enum WhisperSpeech {
    private static let installation = Installation(
        executable: URL(fileURLWithPath: "/opt/homebrew/opt/whisper.cpp/bin/whisper-cli"), modelURL: liveModelURL)

    private static var liveModelURL: URL {
        let appID = Bundle.main.bundleIdentifier ?? "com.kazim.exactwhisper"
        return URL.applicationSupportDirectory.appending(path: appID, directoryHint: .isDirectory)
            .appending(path: "Models/Whisper/ggml-small.bin", directoryHint: .notDirectory)
    }

    static func status(_ request: EngineRequest) async -> ModelStatus { await installation.status(request) }
    static func transcribe(_ request: EngineRequest) async throws -> String { try await installation.transcribe(request) }

    static func hasDownload() async -> Bool { await installation.hasDownload() }
    static func removeDownload() async throws { try await installation.removeDownload() }

    actor Installation {
        private static let missingTool = EngineError("Install the local Whisper tool first: brew install whisper.cpp")
        private static let modelBytes = 487_601_967
        private static let modelDigest = "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b"
        private let executable: URL
        private let modelURL: URL
        private var readers = 0
        private var verified: ModelStamp?

        init(executable: URL, modelURL: URL) {
            self.executable = executable
            self.modelURL = modelURL
        }

        func hasDownload() -> Bool { FileManager.default.fileExists(atPath: modelURL.path) }

        func removeDownload() throws {
            guard readers == 0 else { throw EngineError("Wait for Whisper to finish before removing its download.") }
            do { try FileManager.default.removeItem(at: modelURL) }
            catch let error as CocoaError where error.code == .fileNoSuchFile { }
            verified = nil
        }

        func status(_ request: EngineRequest) -> ModelStatus {
            var language = request.language
            do {
                try Task.checkCancellation()
                let resolved = try self.language(for: request)
                language = resolved
                try requireExecutable()
                if let stamp = modelStamp, try verify(modelURL, stamp: stamp) { return .readyOffline(language: resolved) }
                try Task.checkCancellation()
                if FileManager.default.fileExists(atPath: modelURL.path) {
                    return .unavailable(language: resolved, reason: "The saved Whisper Small model failed its integrity check.")
                }
                return .unavailable(language: resolved, reason: "No cached Whisper Small model was found.")
            } catch is CancellationError {
                return .unknown
            } catch {
                return .unavailable(language: language, reason: error.localizedDescription)
            }
        }

        func transcribe(_ request: EngineRequest) async throws -> String {
            try Task.checkCancellation()
            let language = try language(for: request)
            let audio = try SpeechInput.openWAV(request.audioURL)
            guard try SpeechInput.hasNonzeroAudio(audio) else { return "" }
            try requireExecutable()
            guard let stamp = modelStamp, try verify(modelURL, stamp: stamp) else {
                throw EngineError("A valid cached Whisper Small model is required.")
            }
            try Task.checkCancellation()
            readers += 1
            defer { readers -= 1 }
            return try await Self.run(executable: executable, model: modelURL, audio: request.audioURL, language: language)
        }

        private func language(for request: EngineRequest) throws -> String {
            guard request.model == "small" else { throw EngineError("This Whisper model isn’t supported.") }
            guard let tag = try SpeechInput.languageTag(request.language) else { return "auto" }
            return String(tag.prefix { $0 != "-" }).lowercased()
        }

        private func requireExecutable() throws {
            guard FileManager.default.isExecutableFile(atPath: executable.path) else { throw Self.missingTool }
        }

        private struct ModelStamp: Equatable {
            let inode: UInt64
            let modification: Date
        }

        private var modelStamp: ModelStamp? {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: modelURL.path),
                  attrs[.type] as? FileAttributeType == .typeRegular,
                  attrs[.size] as? Int == Self.modelBytes,
                  let inode = attrs[.systemFileNumber] as? UInt64,
                  let modification = attrs[.modificationDate] as? Date else { return nil }
            return .init(inode: inode, modification: modification)
        }

        private func verify(_ url: URL, stamp: ModelStamp) throws -> Bool {
            if verified == stamp { return true }
            do {
                guard try hasExpectedDigest(url), modelStamp == stamp else { return false }
                verified = stamp
                return true
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                return false
            }
        }

        private func hasExpectedDigest(_ file: URL) throws -> Bool {
            guard try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == Self.modelBytes else { return false }
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            var digest = SHA256()
            while let bytes = try handle.read(upToCount: 1_048_576), !bytes.isEmpty {
                try Task.checkCancellation()
                digest.update(data: bytes)
            }
            return digest.finalize().map { String(format: "%02x", $0) }.joined() == Self.modelDigest
        }

        private struct Output: Decodable {
            struct Segment: Decodable { let text: String }
            let transcription: [Segment]
        }

        private static func run(executable: URL, model: URL, audio: URL, language: String) async throws -> String {
            let process = Process()
            let scratch = URL.temporaryDirectory.appending(path: "ExactWhisperWhisper-\(UUID().uuidString)", directoryHint: .isDirectory)
            let result = scratch.appending(path: "transcript")
            do {
                try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false,
                    attributes: [.posixPermissions: 0o700])
            } catch {
                throw EngineError("Couldn’t create temporary storage for Whisper.")
            }
            defer { try? FileManager.default.removeItem(at: scratch) }
            process.executableURL = executable
            process.currentDirectoryURL = scratch
            process.arguments = ["--model", model.path, "--file", audio.path, "--language", language,
                "--output-json", "--output-file", result.path, "--no-prints"]
            process.environment = ["PATH": "/usr/bin:/bin", "TMPDIR": scratch.path, "LANG": "en_US.UTF-8"]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try Task.checkCancellation()
            do { try process.run() }
            catch { throw EngineError("Couldn’t start the local Whisper tool. Reinstall whisper.cpp and try again.") }

            let deadline = ContinuousClock.now + .seconds(180)
            do {
                while process.isRunning {
                    try Task.checkCancellation()
                    guard ContinuousClock.now < deadline else { throw EngineError("Local Whisper took too long to transcribe.") }
                    try await Task.sleep(for: .milliseconds(15))
                }
            } catch {
                if process.isRunning {
                    process.terminate()
                    // Wait off the caller's executor; a cancelled caller still has to reap the process.
                    await Task.detached {
                        let stopBy = ContinuousClock.now + .milliseconds(300)
                        while process.isRunning && ContinuousClock.now < stopBy {
                            try? await Task.sleep(for: .milliseconds(20))
                        }
                        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                        process.waitUntilExit()
                    }.value
                }
                throw error
            }
            try Task.checkCancellation()
            guard process.terminationReason == .exit, process.terminationStatus == 0 else {
                throw EngineError("Local Whisper couldn’t transcribe this recording. Check the language and try again.")
            }
            do {
                let handle = try FileHandle(forReadingFrom: result.appendingPathExtension("json"))
                defer { try? handle.close() }
                let limit = 1_000_000
                guard let data = try handle.read(upToCount: limit + 1), data.count <= limit else {
                    throw EngineError("Local Whisper returned too much data.")
                }
                return try JSONDecoder().decode(Output.self, from: data).transcription.map(\.text).joined()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } catch let error as EngineError {
                throw error
            } catch {
                throw EngineError("Local Whisper didn’t return a valid transcript. Update whisper.cpp and try again.")
            }
        }
    }
}
