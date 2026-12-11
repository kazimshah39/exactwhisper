import Foundation
import LocalAuthentication
import Security

struct AppFiles {
    let root: URL

    static func live() -> Self {
        let id = Bundle.main.bundleIdentifier ?? "com.kazim.exactwhisper"
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Self(root: base.appendingPathComponent(id, isDirectory: true))
    }

    var settings: URL { root.appendingPathComponent("Settings.json") }
    var working: URL { root.appendingPathComponent("Working", isDirectory: true) }
    var recovery: URL { root.appendingPathComponent("Recovery", isDirectory: true) }

    func prepare() throws {
        for directory in [root, working, recovery] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
            if directory != root {
                var folder = directory
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try folder.setResourceValues(values)
            }
        }
    }

    func newRecording() -> URL { working.appendingPathComponent(UUID().uuidString + ".wav") }

    func clearPreviousWork() throws {
        for file in try FileManager.default.contentsOfDirectory(at: working, includingPropertiesForKeys: nil)
        where file.pathExtension == "wav" && UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil {
            try FileManager.default.removeItem(at: file)
        }
    }
}

enum JSONFiles {
    static func read<T: Decodable>(_ type: T.Type, from url: URL, maxBytes: Int = 4 * 1024 * 1024) throws -> T {
        let reader = try FileHandle(forReadingFrom: url)
        defer { try? reader.close() }
        let data = try reader.read(upToCount: maxBytes + 1) ?? Data()
        guard data.count <= maxBytes else { throw EngineError("The settings file is too large.") }
        return try JSONDecoder().decode(type, from: data)
    }

    static func write<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}

struct RecoveryTake: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let createdAt: Date
    let routeName: String
    let shortcut: DictationShortcut
}

struct RecoveryStore {
    static let diskLimit: Int64 = 512 * 1_048_576

    struct Item {
        let take: RecoveryTake
        let bytes: Int64
    }

    let folder: URL
    var byteLimit = Self.diskLimit

    func audio(for take: RecoveryTake) -> URL {
        directory(for: take.id).appendingPathComponent("Recording.wav")
    }

    func list(retention: RecoveryPreferences.Retention = .day, protecting active: UUID? = nil,
              now: Date = .now) throws -> [Item] {
        let fm = FileManager.default
        var items: [Item] = []
        for directory in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) {
            let name = directory.lastPathComponent
            let props = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard props.isDirectory == true, props.isSymbolicLink != true else { continue }
            if name.hasPrefix(".saving-"), UUID(uuidString: String(name.dropFirst(8))) != nil {
                try fm.removeItem(at: directory)
                continue
            }
            guard let id = UUID(uuidString: name), name == id.uuidString,
                  let take = try? JSONFiles.read(RecoveryTake.self, from: directory.appendingPathComponent("Take.json")),
                  id == take.id else { continue }
            if id != active, let expires = retention.expiration(of: take.createdAt), expires <= now {
                try fm.removeItem(at: directory)
            } else if let bytes = try Self.audioBytes(at: audio(for: take)) {
                items.append(Item(take: take, bytes: bytes))
            }
        }
        return items.sorted {
            $0.take.createdAt == $1.take.createdAt ? $0.take.id.uuidString > $1.take.id.uuidString :
                $0.take.createdAt > $1.take.createdAt
        }
    }

    func save(_ url: URL, shortcut: DictationShortcut, routeName: String,
              preferences: RecoveryPreferences = .init(), now: Date = .now) throws -> RecoveryTake {
        guard let bytes = try Self.audioBytes(at: url) else { throw EngineError("No recording was available to save.") }
        guard bytes <= byteLimit else { throw EngineError("This recording exceeds Recovery’s storage limit.") }
        var items = try list(retention: preferences.retention, now: now)
        var used = items.reduce(Int64(0)) { $0 + $1.bytes }
        var replacing: [Item] = []
        while items.count >= preferences.countLimit || used > byteLimit - bytes {
            guard preferences.whenFull == .replaceOldest, let oldest = items.popLast() else {
                let cause = used > byteLimit - bytes ? "Recovery’s storage limit was reached." : "Recovery is full."
                throw EngineError("\(cause) Discard an older recording to make space.")
            }
            replacing.append(oldest)
            used -= oldest.bytes
        }
        let take = RecoveryTake(id: UUID(), createdAt: now, routeName: routeName, shortcut: shortcut)
        let staging = folder.appendingPathComponent(".saving-\(take.id.uuidString)", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: staging) }
        try fm.copyItem(at: url, to: staging.appendingPathComponent("Recording.wav"))
        try JSONFiles.write(take, to: staging.appendingPathComponent("Take.json"))
        // Finish the new recording before replacing anything. If cleanup fails, undo the new take.
        try fm.moveItem(at: staging, to: directory(for: take.id))
        do {
            for item in replacing { try discard(item.take) }
        } catch {
            try discard(take)
            throw EngineError("Couldn’t replace older recordings. Check available storage and try again.")
        }
        return take
    }

    func discard(_ take: RecoveryTake) throws { try FileManager.default.removeItem(at: directory(for: take.id)) }

    private func directory(for id: UUID) -> URL { folder.appendingPathComponent(id.uuidString, isDirectory: true) }

    private static func audioBytes(at url: URL) throws -> Int64? {
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true, let size = values.fileSize, size > 0 else { return nil }
            return Int64(size)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }
}

struct Tokens: Sendable {
    let service: String

    func save(_ token: String) throws -> UUID {
        let id = UUID()
        guard store(Data(token.utf8), for: id) == errSecSuccess else {
            throw EngineError("The API key couldn’t be saved in Keychain.")
        }
        return id
    }

    func load(_ id: UUID?) throws -> String? {
        guard let id else { return nil }
        guard let data = data(for: id), let token = String(data: data, encoding: .utf8) else {
            throw EngineError("This connection’s API key is unavailable. In Plugins → Installed, edit the connection and enter the key again.")
        }
        return token
    }

    func copyIfAvailable(_ id: UUID, from previous: Self) -> Bool {
        if data(for: id, quiet: true) != nil { return true }
        guard let value = previous.data(for: id, quiet: true) else { return false }
        let status = store(value, for: id)
        return status == errSecSuccess || (status == errSecDuplicateItem && data(for: id, quiet: true) != nil)
    }

    private func store(_ value: Data, for id: UUID) -> OSStatus {
        var query = selector(id)
        query[kSecValueData] = value
        return SecItemAdd(query as CFDictionary, nil)
    }

    private func data(for id: UUID, quiet: Bool = false) -> Data? {
        var query = selector(id)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        if quiet {
            let authentication = LAContext()
            authentication.interactionNotAllowed = true
            query[kSecUseAuthenticationContext] = authentication
        }
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    func remove(_ id: UUID?) { if let id { SecItemDelete(selector(id) as CFDictionary) } }

    private func selector(_ id: UUID) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: id.uuidString]
    }
}
