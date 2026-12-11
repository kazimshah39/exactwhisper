import AVFoundation
import CryptoKit
import Darwin
import Foundation
import Synchronization

/// Optional local route. The only network operation is downloading the pinned model during setup.
enum WhisperSpeech {
    private static let installation: Installation = {
        let executable = URL(fileURLWithPath: "/opt/homebrew/opt/whisper.cpp/bin/whisper-cli")
        #if DEBUG
        if (Bundle.main.bundleIdentifier ?? "").hasSuffix(".qa"),
           let value = ProcessInfo.processInfo.environment["EXACTWHISPER_QA_MODEL_PORT"],
           let port = UInt16(value), port > 0 {
            return Installation(executable: executable, modelURL: liveModelURL.deletingLastPathComponent().appending(path: "qa-fixture.bin"),
                                artifact: .init(url: URL(string: "http://127.0.0.1:\(port)/model")!,
                                                size: 8_388_608,
                                                digest: "2daeb1f36095b44b318410b3f4e8b5d989dcc7bb023d1426c492dab0a3053e74"))
        }
        #endif
        return Installation(executable: executable, modelURL: liveModelURL)
    }()

    private static var liveModelURL: URL {
        let appID = Bundle.main.bundleIdentifier ?? "com.kazim.exactwhisper"
        return URL.applicationSupportDirectory.appending(path: appID, directoryHint: .isDirectory)
            .appending(path: "Models/Whisper/ggml-small.bin", directoryHint: .notDirectory)
    }

    static func status(_ request: EngineRequest) async -> ModelStatus { await installation.status(request) }
    static func prepare(_ request: EngineRequest, onStatus: ModelStatus.Update? = nil) async throws {
        try await installation.prepare(request, onStatus: onStatus)
    }
    static func transcribe(_ request: EngineRequest) async throws -> String { try await installation.transcribe(request) }

    static func hasDownload() async -> Bool { await installation.hasDownload() }
    static func removeDownload() async throws { try await installation.removeDownload() }

    struct Artifact: Sendable {
        let url: URL
        let size: Int
        let digest: String

        static let small = Self(
            url: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/80da2d8bfee42b0e836fc3a9890373e5defc00a6/ggml-small.bin")!,
            size: 487_601_967, digest: "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b")
    }

    private final class DownloadMeter: NSObject, URLSessionDownloadDelegate {
        private struct Sample {
            var received: Int64 = 0
            var last: ContinuousClock.Instant?
            var sampledAt: ContinuousClock.Instant?
            var sampledBytes: Int64 = 0
            var rate: Double?
        }

        private let total: Int64
        private let temporary: URL
        private let start = ContinuousClock.now
        private let sample = Mutex(Sample())
        private let continuation = Mutex<CheckedContinuation<URLResponse, any Error>?>(nil)
        private let fileError = Mutex<(any Error)?>(nil)

        init(total: Int64, temporary: URL) { self.total = total; self.temporary = temporary }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
            guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { return }
            do { try FileManager.default.moveItem(at: location, to: temporary) }
            catch { fileError.withLock { $0 = error } }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
            guard let waiter = continuation.withLock({ value in
                let waiter = value
                value = nil
                return waiter
            }) else { return }
            if let error = error ?? fileError.withLock({ $0 }) { waiter.resume(throwing: error) }
            else if let response = task.response { waiter.resume(returning: response) }
            else { waiter.resume(throwing: URLError(.badServerResponse)) }
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
            guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let now = ContinuousClock.now
            sample.withLock { value in
                let received = min(total, totalBytesWritten)
                guard received > value.received else { return }
                let elapsed = seconds((value.sampledAt ?? start).duration(to: now))
                if elapsed >= 0.25 {
                    let rate = Double(received - value.sampledBytes) / elapsed
                    value.rate = value.rate.map { 0.75 * $0 + 0.25 * rate } ?? rate
                    value.sampledAt = now
                    value.sampledBytes = received
                }
                value.received = received
                value.last = now
            }
        }

        func snapshot() -> ModelTransfer {
            let now = ContinuousClock.now
            return sample.withLock { value in
                let estimate: Int?
                if let last = value.last, let rate = value.rate, rate > 0,
                   now - start >= .seconds(2), now - last < .seconds(3), value.received < total {
                    let time = (Double(total - value.received) / rate).rounded(.up)
                    estimate = time.isFinite && time <= 86_400 ? Int(time) : nil
                } else { estimate = nil }
                return .init(received: value.received, total: total, secondsLeft: estimate)
            }
        }

        func download(_ url: URL, language: String, onStatus: ModelStatus.Update?) async throws -> URLResponse {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForResource = 900
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            // Structured lifetime: the reporter stops before verification is published, even on error.
            async let _: Void = report(language: language, onStatus: onStatus)
            let handle = Mutex<URLSessionDownloadTask?>(nil)
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { waiter in
                    continuation.withLock { $0 = waiter }
                    let task = session.downloadTask(with: url)
                    handle.withLock { $0 = task }
                    if Task.isCancelled { task.cancel() }
                    else { task.resume() }
                }
            } onCancel: {
                let task = handle.withLock { $0 }
                task?.cancel()
            }
        }

        private func report(language: String, onStatus: ModelStatus.Update?) async {
            guard let onStatus else { return }
            var last = snapshot()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                let current = snapshot()
                if current != last {
                    await onStatus(.transferring(language: language, transfer: current))
                    last = current
                }
            }
        }

        private func seconds(_ duration: Duration) -> Double {
            let parts = duration.components
            return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
        }
    }

    actor Installation {
        private static let missingTool = EngineError("Install the local Whisper tool first: brew install whisper.cpp")
        private let executable: URL
        private let modelURL: URL
        private let artifact: Artifact
        private var downloading = false
        private var readers = 0
        private var verified: ModelStamp?

        init(executable: URL, modelURL: URL, artifact: Artifact = .small) {
            self.executable = executable
            self.modelURL = modelURL
            self.artifact = artifact
        }

        func hasDownload() -> Bool { FileManager.default.fileExists(atPath: modelURL.path) }

        func removeDownload() throws {
            guard !downloading, readers == 0 else { throw EngineError("Wait for Whisper to finish before removing its download.") }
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
                if downloading { return .downloading(language: resolved) }
                if let stamp = modelStamp, try verify(modelURL, stamp: stamp) { return .readyOffline(language: resolved) }
                try Task.checkCancellation()
                if FileManager.default.fileExists(atPath: modelURL.path) {
                    return .downloadFailed(language: resolved, reason: "The saved Whisper Small model failed its integrity check.")
                }
                return .downloadRequired(language: resolved, sizeInBytes: Int64(artifact.size))
            } catch is CancellationError {
                return .unknown
            } catch {
                return .unavailable(language: language, reason: error.localizedDescription)
            }
        }

        /// Downloads the model, not the recording. A verified installed model is left alone.
        func prepare(_ request: EngineRequest, onStatus: ModelStatus.Update? = nil) async throws {
            try Task.checkCancellation()
            let language = try language(for: request)
            try requireExecutable()
            guard !downloading else { throw EngineError("Whisper Small is already downloading.") }
            if let stamp = modelStamp, try verify(modelURL, stamp: stamp) { return }
            downloading = true
            defer { downloading = false }
            let temporary = URL.temporaryDirectory.appending(path: "ExactWhisperModel-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: temporary) }
            let meter = DownloadMeter(total: Int64(artifact.size), temporary: temporary)
            await onStatus?(.transferring(language: language, transfer: meter.snapshot()))
            try Task.checkCancellation()

            do {
                let response = try await meter.download(artifact.url, language: language, onStatus: onStatus)
                try Task.checkCancellation()
                await onStatus?(.verifying(language: language))
                #if DEBUG
                // Give the isolated native fixture time to observe the verification state.
                if artifact.url.host == "127.0.0.1" { try await Task.sleep(for: .milliseconds(850)) }
                #endif
                try Task.checkCancellation()
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      try hasExpectedDigest(temporary) else {
                    throw EngineError("The Whisper model download failed its integrity check. Try again.")
                }
                try Task.checkCancellation()
                try install(temporary)
                verified = modelStamp
                await onStatus?(.readyOffline(language: language))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                let failure = error as? EngineError ?? EngineError("Couldn’t download or save Whisper Small. Check your connection and available storage, then try again.")
                await onStatus?(.downloadFailed(language: language, reason: failure.message))
                throw failure
            }
        }

        func transcribe(_ request: EngineRequest) async throws -> String {
            try Task.checkCancellation()
            let language = try language(for: request)
            let audio = try SpeechInput.openWAV(request.audioURL)
            guard try SpeechInput.hasNonzeroAudio(audio) else { return "" }
            try requireExecutable()
            guard let stamp = modelStamp, try verify(modelURL, stamp: stamp) else {
                throw EngineError("Download or repair Whisper Small before transcribing.")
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
                  attrs[.size] as? Int == artifact.size,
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
            guard try file.resourceValues(forKeys: [.fileSizeKey]).fileSize == artifact.size else { return false }
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            var digest = SHA256()
            while let bytes = try handle.read(upToCount: 1_048_576), !bytes.isEmpty {
                try Task.checkCancellation()
                digest.update(data: bytes)
            }
            return digest.finalize().map { String(format: "%02x", $0) }.joined() == artifact.digest
        }

        private func install(_ source: URL) throws {
            let dir = modelURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            let staged = dir.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: staged) }
            try FileManager.default.moveItem(at: source, to: staged)
            try Task.checkCancellation()
            guard rename(staged.path, modelURL.path) == 0 else {
                throw EngineError("Couldn’t save Whisper Small. Check available storage, then try again.")
            }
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
