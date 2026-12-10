import AVFoundation
import Foundation

/// Records one private working WAV at a time. Permission prompts are separate from recording.
@MainActor
final class Microphone {
    static var authorized: Bool { AVAudioApplication.shared.recordPermission == .granted }
    static var denied: Bool { AVAudioApplication.shared.recordPermission == .denied }

    static func requestAccess() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: true
        case .denied: false
        case .undetermined: await AVAudioApplication.requestRecordPermission()
        @unknown default: false
        }
    }

    private var recorder: AVAudioRecorder?

    isolated deinit { cancel() }

    func start(to url: URL) throws {
        guard Self.authorized else { throw RecordingError.permission }
        guard recorder == nil else { throw RecordingError.busy }
        guard url.isFileURL, url.pathExtension.lowercased() == "wav",
              !FileManager.default.fileExists(atPath: url.path) else { throw RecordingError.destination }

        do {
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ])
            recorder.isMeteringEnabled = true
            guard recorder.record() else { throw RecordingError.start }
            self.recorder = recorder
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    /// Read the existing recorder's average level without retaining any audio samples.
    func level() -> Double {
        guard let recorder, recorder.isRecording else { return 0 }
        recorder.updateMeters()
        let decibels = Double(recorder.averagePower(forChannel: 0))
        return min(1, max(0, (decibels + 48) / 36))
    }

    /// Give speech already underway at key release time to reach the recorder.
    /// Cancellation is handled by the controller, which discards the working WAV.
    func captureReleaseTail() async throws {
        guard let recorder else { throw RecordingError.notRecording }
        try await RecordingReleaseTail.capture(recorded: .seconds(recorder.currentTime)) {
            guard recorder.isRecording else { throw RecordingError.interrupted }
            recorder.updateMeters()
            return recorder.averagePower(forChannel: 0)
        }
    }

    func stop() throws {
        guard let recorder else { throw RecordingError.notRecording }
        self.recorder = nil
        let wasRecording = recorder.isRecording
        recorder.stop() // Closes the WAV and writes the final header.
        do {
            guard wasRecording else { throw RecordingError.interrupted }
            let audio = try AVAudioFile(forReading: recorder.url)
            guard audio.length > 0 else { throw RecordingError.empty }
        } catch {
            try? FileManager.default.removeItem(at: recorder.url)
            throw error
        }
    }

    func cancel() {
        guard let recorder else { return }
        self.recorder = nil
        recorder.stop()
        try? FileManager.default.removeItem(at: recorder.url)
    }

    private enum RecordingError: LocalizedError {
        case permission, busy, destination, start, notRecording, interrupted, empty

        var errorDescription: String? {
            switch self {
            case .permission: "Allow microphone access in Settings first."
            case .busy: "A recording is already in progress."
            case .destination: "Couldn’t reserve a new WAV file."
            case .start: "The microphone couldn’t start recording."
            case .notRecording: "No microphone recording is active."
            case .interrupted: "The microphone stopped before the recording finished."
            case .empty: "The shortcut was released before the microphone captured audio."
            }
        }
    }
}

/// End a shortcut-triggered recording after a brief quiet stretch, or at the time limit.
/// Poll the active recorder only during the tail. No pre-roll or idle microphone use.
struct RecordingReleaseTail {
    static let minimumRecording: Duration = .milliseconds(300)
    static let quietDuration: Duration = .milliseconds(150)
    static let maximumDuration: Duration = .milliseconds(350)
    private var quietSince: Duration?

    init() {}

    mutating func isFinished(at elapsed: Duration, averagePower: Float) -> Bool {
        if elapsed >= Self.maximumDuration { return true }
        // About 0.004 RMS. If speech returns, start measuring quiet again.
        if averagePower >= -48 || !averagePower.isFinite {
            quietSince = nil
            return false
        }
        if quietSince == nil { quietSince = elapsed }
        return elapsed - (quietSince ?? elapsed) >= Self.quietDuration
    }

    @MainActor
    static func capture(recorded: Duration, averagePower: () throws -> Float) async throws {
        try Task.checkCancellation()
        guard recorded >= minimumRecording else { return }
        let start = ContinuousClock.now
        var tail = Self()
        while true {
            try Task.checkCancellation()
            let elapsed = start.duration(to: .now)
            if elapsed >= maximumDuration { return }
            if tail.isFinished(at: elapsed, averagePower: try averagePower()) { return }
            try await Task.sleep(until: start + min(elapsed + .milliseconds(25), maximumDuration), clock: .continuous)
        }
    }
}
