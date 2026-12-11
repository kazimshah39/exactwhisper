import Foundation

@main
struct ProfileMigrationChecks {
    private static func checkRecovery(in root: URL, using sample: URL) throws {
        let fm = FileManager.default
        let folder = root.appending(path: "recovery-policy", directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let queue = RecoveryStore(folder: folder, byteLimit: 9)
        let now = Date(timeIntervalSinceReferenceDate: 20_000_000)
        let shortcut = DictationShortcut.initial
        var policy = RecoveryPreferences()
        precondition(policy.countLimit == 20 && policy.retention == .day && policy.whenFull == .keepExisting)
        precondition(policy.preferredEngine(original: shortcut.primary) == shortcut.primary)
        policy.retryEngine = .appleExtended
        precondition(policy.preferredEngine(original: shortcut.primary) == .appleExtended)
        policy.maximumRecordings = 200
        precondition(policy.countLimit == 100)
        policy.maximumRecordings = 2

        func save(_ offset: TimeInterval) throws -> RecoveryTake {
            try queue.save(sample, shortcut: shortcut, routeName: "Fixture", preferences: policy, now: now.addingTimeInterval(offset))
        }
        func expectRefusal(_ message: String) throws {
            do { _ = try save(20); fatalError("Expected Recovery to refuse this save") }
            catch let error as EngineError { precondition(error.message.contains(message), error.message) }
        }
        let first = try save(0)
        let second = try save(1)
        try expectRefusal("full")
        precondition(fm.fileExists(atPath: queue.audio(for: first).path))
        precondition(fm.fileExists(atPath: queue.audio(for: second).path))
        policy.whenFull = .replaceOldest
        let third = try save(2)
        let replaced = try queue.list(now: now.addingTimeInterval(2))
        precondition(replaced.map(\.take) == [third, second] && replaced.reduce(0) { $0 + $1.bytes } == 6)
        precondition(!fm.fileExists(atPath: queue.audio(for: first).path))

        policy.maximumRecordings = 10
        _ = try save(3)
        policy.whenFull = .keepExisting
        try expectRefusal("storage limit")
        policy.whenFull = .replaceOldest
        let newest = try save(4)
        precondition(!fm.fileExists(atPath: queue.audio(for: second).path))
        let future = now.addingTimeInterval(30 * 86_400)
        let indefinite = try queue.list(retention: .untilDiscarded, now: future)
        precondition(indefinite.count == 3)
        let protective = try queue.list(retention: .hour, protecting: newest.id, now: future)
        precondition(protective.map(\.take) == [newest])
        let expired = try queue.list(retention: .hour, now: future)
        precondition(expired.isEmpty && !fm.fileExists(atPath: queue.audio(for: newest).path))

        policy.retention = .month
        let settings = AppSettings(recoveryPreferences: policy)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        precondition(decoded.recoveryPreferences == policy)
        print("Recovery checks passed: defaults, saved preferences, capacity, disk cap, opt-in replacement, and expiry.")
    }

    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "profile-check-\(UUID())", directoryHint: .isDirectory)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let source = AppFiles(root: root.appending(path: "original"))
        let target = AppFiles(root: root.appending(path: "destination"))
        let empty = try ProfileMigration.copy(from: source, to: target) { _ in fatalError("No keys expected") }
        precondition(empty == nil && !fm.fileExists(atPath: target.root.path))

        try source.prepare()
        let id = UUID()
        let keys = [UUID(), UUID()]
        let oldPath = ManagedPluginFiles(root: source.root).executable(for: id)
        let newPath = ManagedPluginFiles(root: target.root).executable(for: id)
        let pluginBytes = Data([1, 2, 3])
        try fm.createDirectory(at: oldPath.deletingLastPathComponent(), withIntermediateDirectories: true)
        try pluginBytes.write(to: oldPath)
        let endpoint = "https://example.org/speech"
        let model = ModelChoice(connectionID: id, model: "sample")
        let approved = RemotePermission(route: model, destination: endpoint)
        let manifest = try JSONDecoder().decode(PluginManifest.self, from: JSONSerialization.data(withJSONObject: [
            "id": id.uuidString, "version": 1, "name": "Fixture", "executable": oldPath.path,
            "destination": endpoint, "models": ["sample"]
        ]))
        var settings = AppSettings()
        settings.connections = [EngineConnection(id: id, name: "Fixture", kind: .plugin, manifest: manifest,
            tokenReference: keys[0], catalogVersion: "1.0.0", catalogSHA256: "digest"),
            EngineConnection(id: UUID(), name: "Remote", kind: .api, tokenReference: keys[1])]
        settings.shortcuts = [.init(primary: model, primaryPermission: approved)]
        try JSONFiles.write(settings, to: source.settings)
        let settingsBytes = try Data(contentsOf: source.settings)

        let sample = source.newRecording()
        try Data([4, 5, 6]).write(to: sample)
        try checkRecovery(in: root, using: sample)
        let originalRecovery = RecoveryStore(folder: source.recovery)
        let now = Date(timeIntervalSinceReferenceDate: 20_000_000)
        let retained = try originalRecovery.save(sample, shortcut: settings.shortcuts[0], routeName: "Fixture",
            now: now.addingTimeInterval(-5))
        let expired = try originalRecovery.save(sample, shortcut: settings.shortcuts[0], routeName: "Fixture",
            now: now.addingTimeInterval(-86_410))
        let models = source.root.appending(path: "Models/Plugins/fixture")
        try fm.createDirectory(at: models, withIntermediateDirectories: true)
        try Data([7]).write(to: models.appending(path: "model.bin"))
        try Data([8]).write(to: models.appending(path: ".unfinished"))
        try fm.createSymbolicLink(at: models.appending(path: "link"), withDestinationURL: sample)
        let nano = OfficialLocalModel.cohereNano
        let full = OfficialLocalModel.cohereFull
        let pluginCache = "Models/Plugins/\(nano.plugin.rawValue)"
        let legacyNano = source.root.appending(path: "\(pluginCache)/\(nano.entry)")
        let fullCache = "\(pluginCache)/\(full.rawValue)/\(full.entry)"
        try fm.createDirectory(at: source.root.appending(path: fullCache).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([9]).write(to: legacyNano)
        try Data([10]).write(to: source.root.appending(path: fullCache))

        do {
            _ = try ProfileMigration.copy(from: source, to: target, now: now, canReadSource: { false }) { _ in false }
            fatalError("Expected running-source check to fail")
        } catch is EngineError { precondition(!fm.fileExists(atPath: target.root.path)) }

        let blocked = AppFiles(root: root.appending(path: "blocked"))
        try fm.createDirectory(at: blocked.settings, withIntermediateDirectories: true)
        do {
            _ = try ProfileMigration.copy(from: blocked, to: target, now: now) { _ in false }
            fatalError("Expected bad-source check to fail")
        } catch is EngineError { precondition(!fm.fileExists(atPath: target.root.path)) }
        let remnants = try fm.contentsOfDirectory(atPath: root.path)
        precondition(!remnants.contains(where: { $0.hasPrefix(".profile-transfer-") }))

        var called = Set<UUID>()
        let result = try ProfileMigration.copy(from: source, to: target, now: now) { key in
            called.insert(key)
            return key == keys[0]
        }
        precondition(called == Set(keys) && result?.unavailableKeys == [keys[1]])
        let migrated = try JSONFiles.read(AppSettings.self, from: target.settings)
        settings.connections[0].manifest = manifest.relocatingExecutable(to: newPath)
        precondition(migrated == settings && migrated.shortcuts[0].primaryPermission == approved)
        let copiedPlugin = try Data(contentsOf: newPath)
        precondition(copiedPlugin == pluginBytes)
        let sourceSettings = try Data(contentsOf: source.settings)
        precondition(sourceSettings == settingsBytes)
        let newRecovery = RecoveryStore(folder: target.recovery)
        let retainedTakes = try newRecovery.list(now: now).map(\.take)
        precondition(retainedTakes == [retained] && fm.fileExists(atPath: originalRecovery.audio(for: expired).path))
        let remainingWork = try fm.contentsOfDirectory(atPath: target.working.path)
        precondition(remainingWork.isEmpty)
        let copiedModels = try fm.contentsOfDirectory(atPath: target.root.appending(path: "Models/Plugins/fixture").path)
        precondition(copiedModels == ["model.bin"])
        let nanoBytes = try Data(contentsOf: target.root.appending(path: "\(pluginCache)/\(nano.rawValue)/\(nano.entry)"))
        let fullBytes = try Data(contentsOf: target.root.appending(path: fullCache))
        precondition(nanoBytes == Data([9]) && fullBytes == Data([10]) && fm.fileExists(atPath: legacyNano.path))
        let repeated = try ProfileMigration.copy(from: source, to: target, now: now) { _ in fatalError("No re-copy") }
        precondition(repeated == nil)

        let winner = AppFiles(root: root.appending(path: "winner"))
        let existingSettings = AppSettings()
        let lostRace = try ProfileMigration.copy(from: source, to: winner, now: now) { _ in
            try! winner.prepare() // Simulates a concurrently created profile.
            try! JSONFiles.write(existingSettings, to: winner.settings)
            return false
        }
        let winnerSettings = try JSONFiles.read(AppSettings.self, from: winner.settings)
        precondition(lostRace == nil && winnerSettings == existingSettings)
        print("Profile migration checks passed")
    }
}
