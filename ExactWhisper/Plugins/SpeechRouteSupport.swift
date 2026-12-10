import Darwin
import Foundation

/// Messages never include request data, local paths, credentials, or provider output.
enum SpeechRouteError: LocalizedError, Equatable, Sendable {
    case unreadableManifest, invalidManifest, unsupportedProtocol, invalidExecutable
    case invalidModel, invalidLanguage, invalidPluginSettings, unreadableWAV, audioTooLarge
    case pluginLaunch, pluginCommunication, pluginFailed, invalidPluginResponse
    case outputTooLarge, timedOut
    case invalidEndpoint, invalidAPIKey, connectionFailed, redirect, httpStatus(Int), invalidAPIResponse

    var errorDescription: String? {
        switch self {
        case .unreadableManifest: "Choose a readable plugin manifest no larger than 32 KiB."
        case .invalidManifest: "The plugin manifest needs a UUID, name, executable, destination declaration, and model list."
        case .unsupportedProtocol: "This plugin protocol version is not supported."
        case .invalidExecutable: "Choose an installed executable file with an absolute path."
        case .invalidModel: "Choose a model that this speech route supports."
        case .invalidLanguage: "Choose a valid language or automatic detection."
        case .invalidPluginSettings: "The plugin settings are invalid or too large."
        case .unreadableWAV: "The speech route could not open a valid WAV recording."
        case .audioTooLarge: "The recording is too large for this speech route."
        case .pluginLaunch: "The speech plugin could not start."
        case .pluginCommunication: "The speech plugin could not complete its exchange with ExactWhisper."
        case .pluginFailed: "The speech plugin reported a failure."
        case .invalidPluginResponse: "The speech plugin did not return one valid response."
        case .outputTooLarge: "The speech route returned too much data."
        case .timedOut: "The speech route took too long to respond."
        case .invalidEndpoint: "Enter the full HTTPS endpoint, or an HTTP loopback endpoint, without credentials, a query, or a fragment."
        case .invalidAPIKey: "The API key is not valid for an Authorization header."
        case .connectionFailed: "Could not connect to the transcription service."
        case .redirect: "The transcription service requested a redirect. Check the configured endpoint."
        case let .httpStatus(status): "The transcription service returned HTTP \(status)."
        case .invalidAPIResponse: "The transcription service did not return a valid transcript."
        }
    }
}

enum SpeechRouteSupport {
    static let maxWAVBytes = 24_000_000
    static let maxResponseBytes = 1_000_000

    static func valid(_ value: String, maxBytes: Int) -> Bool {
        !value.isEmpty && value.utf8.count <= maxBytes
            && value == value.trimmingCharacters(in: .whitespacesAndNewlines)
            && !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }

    /// Accept the host's locale identifier or a language tag. A compatible API takes only the base code.
    static func languageTag(_ value: String?) throws -> String? {
        guard let value, !value.isEmpty, value.lowercased() != "auto" else { return nil }
        let tag = value.replacingOccurrences(of: "_", with: "-")
        let parts = tag.split(separator: "-", omittingEmptySubsequences: false)
        guard tag.utf8.count <= 64, let base = parts.first, (2...8).contains(base.utf8.count),
              base.utf8.allSatisfy(isASCIILetter),
              parts.dropFirst().allSatisfy({
                  (1...8).contains($0.utf8.count) && $0.utf8.allSatisfy { isASCIILetter($0) || (48...57).contains($0) }
              }) else { throw SpeechRouteError.invalidLanguage }
        return tag
    }

    private static func isASCIILetter(_ byte: UInt8) -> Bool {
        (65...90).contains(byte) || (97...122).contains(byte)
    }

    /// Nonblocking open rejects pipes/devices after fstat; the last path component cannot be a symlink.
    static func withRegularFile<T>(
        at url: URL, unreadable: SpeechRouteError, _ body: (FileHandle, Int) throws -> T
    ) throws -> T {
        let path = url.path
        guard url.isFileURL, path.hasPrefix("/"), !path.utf8.contains(0) else { throw unreadable }
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw unreadable }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              let size = Int(exactly: info.st_size), size >= 0 else { throw unreadable }
        return try body(file, size)
    }

    /// The host owns WAV creation, PCM format and cleanup. Verify the container signature and size here.
    static func withWAV<T>(at url: URL, _ body: (FileHandle, Int, Data) throws -> T) throws -> T {
        do {
            return try withRegularFile(at: url, unreadable: .unreadableWAV) { file, size in
                guard size <= maxWAVBytes else { throw SpeechRouteError.audioTooLarge }
                guard size >= 44, let header = try file.read(upToCount: 12), header.count == 12,
                      header.prefix(4).elementsEqual("RIFF".utf8), header.suffix(4).elementsEqual("WAVE".utf8) else {
                    throw SpeechRouteError.unreadableWAV
                }
                return try body(file, size, header)
            }
        } catch let error as SpeechRouteError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw SpeechRouteError.unreadableWAV
        }
    }
}

/// Allows checking for fields outside the versioned JSON schema.
struct SpeechJSONKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}
