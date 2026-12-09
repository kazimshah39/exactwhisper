import Darwin
import Foundation

struct PluginManifest: Codable, Equatable, Sendable {
    let version: Int
    let id: String
    let name: String
    let executable: String
    let destination: String?
    let models: [String]

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case version, id, name, executable, destination, models
    }

    static func load(from url: URL) throws -> PluginManifest {
        let maxBytes = 32 * 1024
        let data: Data
        do {
            data = try SpeechRouteSupport.withRegularFile(at: url, unreadable: .unreadableManifest) { file, size in
                guard size <= maxBytes, let data = try file.read(upToCount: maxBytes + 1), data.count <= maxBytes else {
                    throw SpeechRouteError.unreadableManifest
                }
                return data
            }
        } catch {
            throw SpeechRouteError.unreadableManifest
        }
        guard String(data: data, encoding: .utf8) != nil else { throw SpeechRouteError.invalidManifest }
        let manifest: PluginManifest
        do {
            manifest = try JSONDecoder().decode(Self.self, from: data)
        } catch let error as SpeechRouteError {
            throw error
        } catch {
            throw SpeechRouteError.invalidManifest
        }
        try manifest.validateExecutable()
        return manifest
    }

    init(from decoder: Decoder) throws {
        let keys = try decoder.container(keyedBy: SpeechJSONKey.self).allKeys.map(\.stringValue)
        guard Set(keys) == Set(CodingKeys.allCases.map(\.rawValue)) else { throw SpeechRouteError.invalidManifest }
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        version = try fields.decode(Int.self, forKey: .version)
        guard version == 1 else { throw SpeechRouteError.unsupportedProtocol }
        let rawID = try fields.decode(String.self, forKey: .id)
        guard let uuid = UUID(uuidString: rawID), uuid.uuidString.caseInsensitiveCompare(rawID) == .orderedSame
        else { throw SpeechRouteError.invalidManifest }
        id = uuid.uuidString.lowercased()
        name = try fields.decode(String.self, forKey: .name)
        executable = try fields.decode(String.self, forKey: .executable)
        models = try fields.decode([String].self, forKey: .models)
        guard SpeechRouteSupport.valid(name, maxBytes: 200), (1...32).contains(models.count),
              models.allSatisfy({ SpeechRouteSupport.valid($0, maxBytes: 200) }), Set(models).count == models.count
        else { throw SpeechRouteError.invalidManifest }
        guard executable.hasPrefix("/"), SpeechRouteSupport.valid(executable, maxBytes: Int(PATH_MAX) - 1)
        else { throw SpeechRouteError.invalidExecutable }
        if let endpoint = try fields.decodeIfPresent(String.self, forKey: .destination) {
            // Keep exactly what is approved in Settings; the URL parser may encode unsafe input if allowed.
            _ = try CompatibleAPI.validate(endpoint: endpoint)
            destination = endpoint
        } else {
            destination = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(version, forKey: .version)
        try fields.encode(id, forKey: .id)
        try fields.encode(name, forKey: .name)
        try fields.encode(executable, forKey: .executable)
        try fields.encode(destination, forKey: .destination)
        try fields.encode(models, forKey: .models)
    }

    // Check on import and again before launch; plain Codable restores saved settings even if a plugin moved.
    func validateExecutable() throws {
        var info = stat()
        guard lstat(executable, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_mode & (S_ISUID | S_ISGID) == 0, access(executable, X_OK) == 0 else {
            throw SpeechRouteError.invalidExecutable
        }
    }
}
