import AVFoundation
import Darwin
import FluidAudio
import Foundation

@main
struct ParakeetPlugin {
    private static let model = "parakeet-tdt-0.6b-v3"
    private static let modelSampleRate = 16_000
    private static let supportedLanguages: Set<String> = [
        "bg", "cs", "da", "de", "el", "en", "es", "et", "fi", "fr", "hr", "hu", "it",
        "lt", "lv", "mt", "nl", "pl", "pt", "ro", "ru", "sk", "sl", "sv", "uk",
    ]

    private struct Request: Decodable {
        let version: Int
        let audioPath: String
        let model: String
        let language: String?
        let settings: [String: String]
    }

    private enum Failure: String, Error {
        case invalidRequest = "invalid_request"
        case unsupportedLanguage = "unsupported_language"
        case invalidWAV = "invalid_wav"
        case modelUnavailable = "model_unavailable"
        case transcriptionFailed = "transcription_failed"
    }

    private struct Reply: Encodable {
        let version = 1
        let text: String?
        let error: String?
    }

    static func main() async {
        // FluidAudio logs must not enter the wire response or record the transcript.
        AppLogger.mirrorsToConsole = false
        AppLogger.minimumLevel = .fault
        let reply: Reply
        do {
            reply = Reply(text: try await transcribe(readRequest()), error: nil)
        } catch {
            reply = Reply(text: nil, error: (error as? Failure ?? .transcriptionFailed).rawValue)
        }
        let fallback = Data(#"{"version":1,"error":"transcription_failed"}"#.utf8)
        var encoded = (try? JSONEncoder().encode(reply)) ?? fallback
        if encoded.count >= 1_000_000 { encoded = fallback }
        encoded.append(10)
        do {
            try FileHandle.standardOutput.write(contentsOf: encoded)
        } catch {
            exit(EXIT_FAILURE)
        }
    }

    private static func readRequest() throws -> Request {
        let maxBytes = 8_192
        var input = Data()
        // The host closes stdin after the final LF. Do not read unbounded input or accept a second request.
        while input.count <= maxBytes,
              let chunk = try FileHandle.standardInput.read(upToCount: maxBytes + 1 - input.count),
              !chunk.isEmpty {
            input.append(chunk)
        }
        guard input.count <= maxBytes, input.last == 10, !input.dropLast().contains(10),
              String(data: input, encoding: .utf8) != nil,
              let request = try? JSONDecoder().decode(Request.self, from: input),
              request.version == 1, request.model == model else { throw Failure.invalidRequest }
        return request
    }

    private static func transcribe(_ request: Request) async throws -> String {
        let language = try languageHint(request.language)
        guard let modelPath = request.settings["modelPath"], modelPath.utf8.count <= 512,
              isAbsolutePath(modelPath) else { throw Failure.modelUnavailable }
        let directory = URL(fileURLWithPath: modelPath, isDirectory: true)
        guard (try? directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
            throw Failure.modelUnavailable
        }

        let wav = try checkedWAV(for: request.audioPath)
        var samples: [Float]
        do {
            // Read and resample in memory. FluidAudio's URL transcription can create a disk-backed audio copy.
            samples = try AudioConverter().resampleAudioFile(wav)
            guard samples.allSatisfy(\.isFinite) else { throw Failure.invalidWAV }
        } catch {
            throw Failure.invalidWAV
        }
        guard samples.contains(where: { $0 != 0 }) else { return "" }
        let minimum = ASRConstants.minimumRequiredSamples(forSampleRate: modelSampleRate)
        if samples.count < minimum {
            samples.append(contentsOf: repeatElement(0, count: minimum - samples.count))
        }

        let models: AsrModels
        do {
            // Unlike `load(from:)`, `loadLocal(from:)` never tries to download a missing component.
            models = try AsrModels.loadLocal(from: directory, version: .v3, encoderPrecision: .int8)
        } catch {
            throw Failure.modelUnavailable
        }
        let asr = AsrManager(config: .default, models: models)
        var state = TdtDecoderState.make(decoderLayers: await asr.decoderLayerCount)
        return try await asr.transcribe(samples, decoderState: &state, language: language).text
    }

    private static func languageHint(_ tag: String?) throws -> Language? {
        guard let tag, tag.lowercased() != "auto" else { return nil }
        let base = tag.lowercased().split(separator: "-", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        guard supportedLanguages.contains(base), let hint = Language(rawValue: base) else {
            throw Failure.unsupportedLanguage
        }
        return hint
    }

    private static func isAbsolutePath(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }

    private static func checkedWAV(for path: String) throws -> URL {
        guard isAbsolutePath(path) else { throw Failure.invalidWAV }
        let url = URL(fileURLWithPath: path, isDirectory: false)
        guard url.pathExtension.lowercased() == "wav" else { throw Failure.invalidWAV }

        let maxWAVBytes: Int64 = 24_000_000
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw Failure.invalidWAV }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              (44...maxWAVBytes).contains(info.st_size),
              let header = try? handle.read(upToCount: 12), header.count == 12,
              header.prefix(4).elementsEqual("RIFF".utf8), header.suffix(4).elementsEqual("WAVE".utf8),
              let audio = try? AVAudioFile(forReading: url),
              let format = audio.fileFormat.formatDescription.audioStreamBasicDescription,
              format.mFormatID == kAudioFormatLinearPCM, format.mBytesPerFrame > 0,
              (8_000...192_000).contains(format.mSampleRate),
              audio.length <= info.st_size / Int64(format.mBytesPerFrame),
              // Keep resampled audio within the host's maximum 16 kHz mono 16-bit take duration.
              Double(audio.length) * Double(modelSampleRate) <= Double(maxWAVBytes / 2) * format.mSampleRate
        else { throw Failure.invalidWAV }
        return url
    }
}
