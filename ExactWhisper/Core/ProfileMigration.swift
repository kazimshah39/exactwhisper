import Darwin
import Foundation

/// Copies an existing profile into a new identity without modifying the original.
/// The staging directory is on the same volume; the final rename cannot replace an existing profile.
enum ProfileMigration {
    struct Result: Equatable {
        let unavailableKeys: Set<UUID>
    }

    static func copy(from source: AppFiles, to destination: AppFiles, now: Date = Date(),
                     canReadSource: () -> Bool = { true },
                     copyKey: (UUID) -> Bool) throws -> Result? {
        guard try item(at: destination.root) == nil,
              try item(at: source.root) == .directory else { return nil }
        guard canReadSource() else {
            throw EngineError("Close the previous app before opening ExactWhisper to bring over your settings.")
        }
        let fm = FileManager.default
        let parent = destination.root.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = AppFiles(root: parent.appending(path: ".profile-transfer-\(UUID())", directoryHint: .isDirectory))
        defer { try? fm.removeItem(at: staging.root) }
        try staging.prepare()

        let oldPlugins = ManagedPluginFiles(root: source.root)
        let stagedPlugins = ManagedPluginFiles(root: staging.root)
        let installedPlugins = ManagedPluginFiles(root: destination.root)
        var unavailableKeys = Set<UUID>()
        var recoveryRetention: RecoveryPreferences.Retention = .day
        if let kind = try item(at: source.settings) {
            guard kind == .file else { throw EngineError("The previous settings file is not a regular file.") }
            var settings = try JSONFiles.read(AppSettings.self, from: source.settings)
            for index in settings.connections.indices {
                var connection = settings.connections[index]
                if connection.catalogVersion != nil, connection.catalogSHA256 != nil,
                   let manifest = connection.manifest, manifest.executable == oldPlugins.executable(for: connection.id).path {
                    let old = oldPlugins.executable(for: connection.id)
                    let staged = stagedPlugins.executable(for: connection.id)
                    // Only copy files under the actual managed root, never through symlinks.
                    if old.resolvingSymlinksInPath().path == source.root.resolvingSymlinksInPath().path +
                        "/Plugins/Catalog/\(connection.id.uuidString.lowercased())/plugin", try item(at: old) == .file {
                        try fm.createDirectory(at: staged.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try fm.copyItem(at: old, to: staged)
                    }
                    connection.manifest = manifest.relocatingExecutable(to: installedPlugins.executable(for: connection.id))
                    settings.connections[index] = connection
                }
            }
            recoveryRetention = settings.recoveryPreferences?.retention ?? .day
            try JSONFiles.write(settings, to: staging.settings)
            let keys = Set(settings.connections.compactMap(\.tokenReference))
            unavailableKeys = Set(keys.filter { !copyKey($0) })
        }
        let models = source.root.appending(path: "Models", directoryHint: .isDirectory)
        let stagedModels = staging.root.appending(path: "Models", directoryHint: .isDirectory)
        try copyModelTree(from: models, to: stagedModels)
        try relocateOlderPluginModels(in: stagedModels)
        try copyRecovery(from: source, to: staging, retention: recoveryRetention, now: now)

        // Commit only the complete staged profile. `moveItem` can replace a newly created
        // directory on some filesystems; use the explicit exclusive rename on macOS.
        if renamex_np(staging.root.path, destination.root.path, UInt32(RENAME_EXCL)) != 0 {
            let code = errno
            if code == EEXIST { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        return Result(unavailableKeys: unavailableKeys)
    }

    private enum Item { case directory, file, other }

    private static func item(at url: URL) throws -> Item? {
        var info = stat()
        if lstat(url.path, &info) != 0 {
            let code = errno
            if code == ENOENT { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        switch info.st_mode & S_IFMT {
        case S_IFDIR: return .directory
        case S_IFREG: return .file
        default: return .other
        }
    }

    private static func copyModelTree(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        switch try item(at: source) {
        case .directory:
            try fm.createDirectory(at: destination, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            for path in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
            where !path.lastPathComponent.hasPrefix(".") {
                try copyModelTree(from: path, to: destination.appending(path: path.lastPathComponent))
            }
        case .file:
            try fm.copyItem(at: source, to: destination)
        case .other, nil:
            break
        }
    }

    // Previously, one model lived directly inside each official plugin's UUID folder.
    // Move only those known layouts in the staged copy. The model store still verifies the files.
    private static func relocateOlderPluginModels(in models: URL) throws {
        let fm = FileManager.default
        for model in [OfficialLocalModel.parakeetV3, .cohereNano] {
            let plugin = models.appending(path: "Plugins/\(model.plugin.rawValue)", directoryHint: .isDirectory)
            let target = plugin.appending(path: model.rawValue, directoryHint: .isDirectory)
            let marker = model == .parakeetV3 ? "Encoder.mlmodelc" : model.entry
            guard try item(at: plugin) == .directory, try item(at: plugin.appending(path: marker)) != nil,
                  try item(at: target) == nil else { continue }
            let modelFolders = Set(model.plugin.modelIDs.map(\.rawValue))
            let files = try fm.contentsOfDirectory(at: plugin, includingPropertiesForKeys: nil)
                .filter { !modelFolders.contains($0.lastPathComponent) }
            try fm.createDirectory(at: target, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            for file in files {
                try fm.moveItem(at: file, to: target.appending(path: file.lastPathComponent))
            }
        }
    }

    private static func copyRecovery(from source: AppFiles, to staging: AppFiles,
                                     retention: RecoveryPreferences.Retention, now: Date) throws {
        guard try item(at: source.recovery) == .directory else { return }
        let fm = FileManager.default
        for directory in try fm.contentsOfDirectory(at: source.recovery, includingPropertiesForKeys: nil) {
            let name = directory.lastPathComponent
            guard let id = UUID(uuidString: name), name == id.uuidString, try item(at: directory) == .directory else { continue }
            let metadata = directory.appending(path: "Take.json")
            let audio = directory.appending(path: "Recording.wav")
            guard try item(at: metadata) == .file, try item(at: audio) == .file,
                  let take = try? JSONFiles.read(RecoveryTake.self, from: metadata), take.id == id,
                  retention.expiration(of: take.createdAt).map({ $0 > now }) ?? true else { continue }
            let target = staging.recovery.appending(path: name, directoryHint: .isDirectory)
            try fm.createDirectory(at: target, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try JSONFiles.write(take, to: target.appending(path: metadata.lastPathComponent))
            try fm.copyItem(at: audio, to: target.appending(path: audio.lastPathComponent))
        }
    }
}
