import AVFoundation
import Foundation

// Opt-in hardware check: compile with ExactWhisper/System/Microphone.swift, then run with --record.
@main
@MainActor
struct MicrophoneChecks {
    static func main() async throws {
        guard ProcessInfo.processInfo.environment["EXACTWHISPER_DESKTOP_QA"] == "1" else {
            print("Desktop QA is off. See docs/macos-testing.md.")
            exit(2)
        }
        guard CommandLine.arguments.contains("--record"), Microphone.authorized else {
            print("Skipped: this check requires --record and existing microphone access.")
            return
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }

        let mic = Microphone()
        let completed = directory.appendingPathComponent("completed.wav")
        let cancelled = directory.appendingPathComponent("cancelled.wav")
        try mic.start(to: completed)
        do {
            try mic.start(to: cancelled)
            preconditionFailure("Started a second recording")
        } catch { }
        try await Task.sleep(for: .milliseconds(500))
        try mic.stop()

        let file = try AVAudioFile(forReading: completed)
        let description = file.fileFormat.streamDescription.pointee
        precondition(file.length > 0 && description.mFormatID == kAudioFormatLinearPCM &&
            description.mSampleRate == 16_000 && description.mBitsPerChannel == 16 && description.mChannelsPerFrame == 1)
        let header = try FileHandle(forReadingFrom: completed)
        defer { try? header.close() }
        let prefix = try header.read(upToCount: 12) ?? Data()
        precondition(prefix.prefix(4) == Data("RIFF".utf8) && prefix.suffix(4) == Data("WAVE".utf8))
        try mic.start(to: cancelled)
        try await Task.sleep(for: .milliseconds(150))
        mic.cancel()
        precondition(!FileManager.default.fileExists(atPath: cancelled.path))
        print("Microphone PCM WAV and cancel checks passed.")
    }
}
