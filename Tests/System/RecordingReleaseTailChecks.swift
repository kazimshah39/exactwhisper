import Foundation

// No audio device, permissions, or real recording needed.
@main @MainActor
struct RecordingReleaseTailChecks {
    static func main() async throws {
        var quiet = RecordingReleaseTail()
        precondition(!quiet.isFinished(at: .zero, averagePower: -70))
        precondition(!quiet.isFinished(at: .milliseconds(149), averagePower: -70))
        precondition(quiet.isFinished(at: .milliseconds(150), averagePower: -70))

        var speech = RecordingReleaseTail()
        precondition(!speech.isFinished(at: .zero, averagePower: -24))
        precondition(!speech.isFinished(at: .milliseconds(349), averagePower: -24))
        precondition(speech.isFinished(at: .milliseconds(350), averagePower: -24))

        var resumed = RecordingReleaseTail()
        precondition(!resumed.isFinished(at: .zero, averagePower: -70))
        precondition(!resumed.isFinished(at: .milliseconds(100), averagePower: -24))
        precondition(!resumed.isFinished(at: .milliseconds(125), averagePower: -70))
        precondition(!resumed.isFinished(at: .milliseconds(274), averagePower: -70))
        precondition(resumed.isFinished(at: .milliseconds(275), averagePower: -70))

        try await RecordingReleaseTail.capture(recorded: .milliseconds(299)) {
            preconditionFailure("Short recordings must not get a tail")
        }
        let cancelled = Task {
            try await RecordingReleaseTail.capture(recorded: .seconds(1)) {
                withUnsafeCurrentTask { $0?.cancel() }
                return -20
            }
        }
        do {
            try await cancelled.value
            preconditionFailure("A cancelled tail must not finish as a successful recording")
        } catch is CancellationError {}
        print("Recording release-tail checks passed: quiet, ongoing speech, resumed speech, short capture, and cancellation.")
    }
}
