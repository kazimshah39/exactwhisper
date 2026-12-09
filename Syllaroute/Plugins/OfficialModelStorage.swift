import CryptoKit
import Darwin
import Foundation
import os

/// Bundled definitions describe data files only. Nothing from the feed can cause a second
/// executable, a runtime library or an archive to be downloaded or extracted.
actor OfficialModelStorage {
    struct Asset: Decodable, Sendable {
        let path: String
        let url: URL
        let bytes: Int64
        let sha256: String
    }

    struct Definition: Sendable {
        let entry: String
        let assets: [Asset]
        var bytes: Int64 { assets.reduce(0) { $0 + $1.bytes } }

        func validate() throws {
            func validPath(_ path: String) -> Bool {
                !path.isEmpty && path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { part in
                    !part.isEmpty && part != "." && part != ".." && part.utf8.allSatisfy {
                        (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45, 46, 95].contains($0)
                    }
                }
            }
            guard entry == "." || validPath(entry), (1...128).contains(assets.count),
                  Set(assets.map(\.path)).count == assets.count,
                  assets.allSatisfy({ file in
                      validPath(file.path) && (1...4_000_000_000).contains(file.bytes) &&
                      file.sha256.utf8.count == 64 && file.sha256.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } &&
                      ModelAssetTransfer.permits(file.url, hosts: ["huggingface.co"]) && file.url.query == nil
                  }), bytes <= 4_000_000_000,
                  entry == "." || assets.contains(where: { $0.path == entry }) else {
                throw EngineError("The built-in model download definition is invalid.")
            }
        }
    }

    private struct Stamp: Equatable {
        let device: UInt64
        let inode: UInt64
        let size: Int64
        let modified: Date
    }

    private let root: URL
    private let definitions: [String: Definition]
    private var verified: [OfficialPlugin: [Stamp]] = [:]
    private var downloading: OfficialPlugin?

    init(root: URL) {
        self.root = root
        self.definitions = Dictionary(uniqueKeysWithValues: [(.parakeet, "model-files", "."),
            (.cohere, "cohere-model-files", "cohere-transcribe-2-nano-q8_0.gguf")].compactMap {
                (plugin: OfficialPlugin, resource: String, entry: String) -> (String, Definition)? in
                guard let id = plugin.model, let url = Bundle.main.url(forResource: resource, withExtension: "json"),
                      let data = try? Data(contentsOf: url), let assets = try? JSONDecoder().decode([Asset].self, from: data) else { return nil }
                return (id, Definition(entry: entry, assets: assets))
            })
    }

    private func definition(_ plugin: OfficialPlugin) throws -> Definition {
        guard let model = plugin.model, let definition = definitions[model] else {
            throw EngineError("Model downloads are not available in this build.")
        }
        try definition.validate()
        return definition
    }

    private var store: URL { root.appending(path: "Models/Plugins", directoryHint: .isDirectory) }
    private func folder(_ plugin: OfficialPlugin) -> URL { store.appending(path: plugin.rawValue, directoryHint: .isDirectory) }

    private func owns(_ path: URL) -> Bool {
        let base = root.standardizedFileURL.path
        let candidate = path.standardizedFileURL.path
        guard candidate.hasPrefix(base + "/Models/Plugins/") || candidate == base + "/Models/Plugins" else { return false }
        return path.resolvingSymlinksInPath().standardizedFileURL.path == root.resolvingSymlinksInPath().standardizedFileURL.path + candidate.dropFirst(base.count)
    }

    private func stamp(_ path: URL, expected: Int64) -> Stamp? {
        guard owns(path), let values = try? FileManager.default.attributesOfItem(atPath: path.path),
              values[.type] as? FileAttributeType == .typeRegular,
              let links = values[.referenceCount] as? Int, links == 1,
              let device = values[.systemNumber] as? UInt64, let inode = values[.systemFileNumber] as? UInt64,
              let bytes = values[.size] as? Int64, bytes == expected,
              let date = values[.modificationDate] as? Date else { return nil }
        return .init(device: device, inode: inode, size: bytes, modified: date)
    }

    private func matches(_ definition: Definition, folder: URL) throws -> [Stamp]? {
        var stamps: [Stamp] = []
        for asset in definition.assets {
            try Task.checkCancellation()
            guard let value = stamp(folder.appending(path: asset.path), expected: asset.bytes) else { return nil }
            stamps.append(value)
        }
        return stamps
    }

    private func isVerified(_ plugin: OfficialPlugin, definition: Definition) throws -> Bool {
        let directory = folder(plugin)
        guard let stamps = try matches(definition, folder: directory) else { verified[plugin] = nil; return false }
        if verified[plugin] == stamps { return true }
        for asset in definition.assets {
            guard try Self.hasDigest(directory.appending(path: asset.path), asset: asset) else {
                verified[plugin] = nil
                return false
            }
        }
        guard try matches(definition, folder: directory) == stamps else { return false }
        verified[plugin] = stamps
        return true
    }

    func status(_ plugin: OfficialPlugin) -> ModelStatus {
        do {
            let definition = try definition(plugin)
            if downloading == plugin { return .downloading(language: "Automatic") }
            if try isVerified(plugin, definition: definition) { return .readyOffline(language: "Automatic") }
            return .downloadRequired(language: "Automatic", sizeInBytes: definition.bytes)
        } catch is CancellationError { return .unknown }
        catch { return .unavailable(language: nil, reason: error.localizedDescription) }
    }

    func pathForTake(_ plugin: OfficialPlugin) throws -> URL {
        let definition = try definition(plugin)
        guard downloading != plugin, try isVerified(plugin, definition: definition) else {
            throw EngineError("Download or repair the plugin’s model in Plugins → Installed before dictating.")
        }
        let directory = folder(plugin)
        return definition.entry == "." ? directory : directory.appending(path: definition.entry)
    }

    func prepare(_ plugin: OfficialPlugin, onStatus: ModelStatus.Update?) async throws {
        try Task.checkCancellation()
        let definition = try definition(plugin)
        guard downloading == nil else { throw EngineError("Wait for the current plugin model download.") }
        if try isVerified(plugin, definition: definition) { return }
        let fm = FileManager.default
        guard owns(store), owns(folder(plugin)) else { throw EngineError("The model folder is outside Syllaroute’s storage.") }
        try fm.createDirectory(at: store, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let capacity = try? store.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        if let capacity, capacity < definition.bytes { throw EngineError("There isn’t enough free space for this model.") }
        downloading = plugin
        let staging = store.appending(path: ".staging-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { downloading = nil; try? fm.removeItem(at: staging) }
        try fm.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var received: Int64 = 0
        for asset in definition.assets {
            try Task.checkCancellation()
            let target = staging.appending(path: asset.path)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let source = Self.source(for: asset, plugin: plugin)
            let transfer = ModelAssetTransfer(asset: asset, output: target, received: received, total: definition.bytes, onStatus: onStatus)
            try await transfer.download(from: source)
            await onStatus?(.verifying(language: "Automatic"))
            guard try Self.hasDigest(target, asset: asset) else { throw EngineError("The model download failed its integrity check.") }
            received += asset.bytes
        }
        try Task.checkCancellation()
        guard let stamps = try matches(definition, folder: staging) else { throw EngineError("A verified model file is missing.") }
        let final = folder(plugin)
        guard owns(final) else { throw EngineError("The model folder changed during download.") }
        if fm.fileExists(atPath: final.path) {
            // Swap on the same volume. Even a quit during replacement cannot leave a partial model.
            guard renameatx_np(AT_FDCWD, staging.path, AT_FDCWD, final.path, UInt32(RENAME_SWAP)) == 0 else {
                throw EngineError("The existing model could not be replaced safely.")
            }
        } else {
            try fm.moveItem(at: staging, to: final)
        }
        verified[plugin] = stamps
    }

    private static func source(for asset: Asset, plugin: OfficialPlugin) -> URL {
        #if DEBUG
        if (Bundle.main.bundleIdentifier ?? "").hasSuffix(".qa"),
           let value = ProcessInfo.processInfo.environment["SYLLAROUTE_QA_MODEL_ASSET_PORT"],
           let port = UInt16(value), port > 0, let base = URL(string: "http://127.0.0.1:\(port)/models") {
            return base.appending(path: "\(plugin.rawValue)/\(asset.path)")
        }
        #endif
        return asset.url
    }

    func remove(_ plugin: OfficialPlugin) throws {
        let path = folder(plugin)
        guard downloading == nil, owns(path) else { throw EngineError("The model folder could not be safely removed.") }
        if FileManager.default.fileExists(atPath: path.path) { try FileManager.default.removeItem(at: path) }
        verified[plugin] = nil
    }

    private static func hasDigest(_ url: URL, asset: Asset) throws -> Bool {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        var count: Int64 = 0
        while let data = try file.read(upToCount: 1_048_576), !data.isEmpty {
            try Task.checkCancellation()
            count += Int64(data.count)
            guard count <= asset.bytes else { return false }
            hash.update(data: data)
        }
        return count == asset.bytes && hash.finalize().map { String(format: "%02x", $0) }.joined() == asset.sha256
    }
}

private final class ModelAssetTransfer: NSObject, URLSessionDownloadDelegate {
    let asset: OfficialModelStorage.Asset
    let output: URL
    let received: Int64
    let total: Int64
    let onStatus: ModelStatus.Update?
    private let state = OSAllocatedUnfairLock(initialState: State())

    private struct State {
        var task: URLSessionDownloadTask?
        var completion: CheckedContinuation<Void, Error>?
        var cancelled = false
        var result: Result<Void, Error>?
        var lastUpdate = Date.distantPast
    }

    init(asset: OfficialModelStorage.Asset, output: URL, received: Int64, total: Int64, onStatus: ModelStatus.Update?) {
        self.asset = asset; self.output = output; self.received = received; self.total = total; self.onStatus = onStatus
    }

    static func permits(_ url: URL, hosts: Set<String>) -> Bool {
        url.scheme == "https" && url.host.map(hosts.contains) == true && url.user == nil && url.password == nil &&
            url.fragment == nil && (url.port == nil || url.port == 443)
    }

    func download(from url: URL) async throws {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 1800
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let task = session.downloadTask(with: url)
                let start = state.withLock { info in
                    guard !info.cancelled else { return false }
                    info.task = task; info.completion = continuation
                    return true
                }
                if start { task.resume() } else { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let task = state.withLock { info in info.cancelled = true; return info.task }
            task?.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        let allowed: Set<String> = ["huggingface.co", "cdn-lfs.huggingface.co", "cdn-lfs-us-1.huggingface.co",
                                    "cdn-lfs.hf.co", "cdn-lfs-us-1.hf.co", "cas-bridge.xethub.hf.co", "us.aws.cdn.hf.co"]
        let fromTrustedHost = response.url.map { Self.permits($0, hosts: allowed) } == true
        completionHandler(fromTrustedHost && request.url.map { Self.permits($0, hosts: allowed) } == true ? request : nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
                          ? .performDefaultHandling : .rejectProtectionSpace, nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesWritten <= asset.bytes, totalBytesExpectedToWrite <= asset.bytes else {
            state.withLock { $0.result = .failure(EngineError("The model download exceeded its published size.")) }
            downloadTask.cancel()
            return
        }
        let now = Date.now
        let update = state.withLock { info in
            guard now.timeIntervalSince(info.lastUpdate) >= 0.2 else { return false }
            info.lastUpdate = now
            return true
        }
        if update, let onStatus {
            let transfer = ModelTransfer(received: received + totalBytesWritten, total: total, secondsLeft: nil)
            Task { await onStatus(.transferring(language: "Automatic", transfer: transfer)) }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let result = Result {
            guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200,
                  try location.resourceValues(forKeys: [.fileSizeKey]).fileSize == Int(asset.bytes) else {
                throw EngineError("The model source returned an incomplete or unexpected file.")
            }
            try FileManager.default.moveItem(at: location, to: output)
        }
        state.withLock { if $0.result == nil { $0.result = result } }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (completion, result) = state.withLock { info in
            let completion = info.completion
            info.completion = nil
            info.task = nil
            if info.cancelled { return (completion, Result<Void, Error>.failure(CancellationError())) }
            return (completion, info.result ?? .failure(EngineError("The model could not be downloaded. Check your connection and try again.")))
        }
        completion?.resume(with: result)
    }
}
