import AVFoundation
import Foundation

/// The capture and recovery paths pass a completed, local PCM WAV.
enum SpeechInput {
    static func openWAV(_ url: URL) throws -> AVAudioFile {
        let invalid = EngineError("Couldn’t open the WAV recording.")
        guard url.isFileURL, url.pathExtension.lowercased() == "wav" else { throw invalid }
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else { throw invalid }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            guard let header = try handle.read(upToCount: 12), header.count == 12,
                  header.prefix(4).elementsEqual("RIFF".utf8),
                  header.suffix(4).elementsEqual("WAVE".utf8) else { throw invalid }
            let audio = try AVAudioFile(forReading: url)
            guard audio.fileFormat.formatDescription.audioStreamBasicDescription?.mFormatID == kAudioFormatLinearPCM
            else { throw invalid }
            return audio
        } catch {
            throw invalid
        }
    }

    /// Some recognizers emit text for digital silence. Treat only exact zero PCM as silent;
    /// don't apply an amplitude gate that can swallow quiet speech or change a recording.
    static func hasNonzeroAudio(_ audio: AVAudioFile) throws -> Bool {
        guard audio.length > 0 else { return false }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 4096),
              let channels = buffer.floatChannelData else {
            throw EngineError("Couldn’t read the WAV samples.")
        }
        defer { audio.framePosition = 0 }
        do {
            repeat {
                try Task.checkCancellation()
                try audio.read(into: buffer)
                guard buffer.frameLength > 0 else { return false }
                for channel in 0..<Int(buffer.format.channelCount) {
                    let samples = UnsafeBufferPointer(start: channels[channel], count: Int(buffer.frameLength))
                    if samples.contains(where: { $0 != 0 }) { return true }
                }
            } while audio.framePosition < audio.length
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw EngineError("Couldn’t read the WAV samples.")
        }
        return false
    }

    /// Nil and `auto` are handed to the backend; Apple uses System, Whisper detects one language.
    static func languageTag(_ value: String?) throws -> String? {
        guard let value, !value.isEmpty, value.lowercased() != "auto" else { return nil }
        let tag = value.replacingOccurrences(of: "_", with: "-")
        let parts = tag.utf8.split(separator: 45, omittingEmptySubsequences: false)
        func isLetter(_ byte: UInt8) -> Bool { (65...90).contains(byte) || (97...122).contains(byte) }
        guard tag.utf8.count <= 64, let base = parts.first, (2...8).contains(base.count),
              base.allSatisfy(isLetter), parts.dropFirst().allSatisfy({ part in
                  (1...8).contains(part.count) && part.allSatisfy { isLetter($0) || (48...57).contains($0) }
              }) else { throw EngineError("Choose a valid speech language or Automatic / System.") }
        return tag
    }
}
