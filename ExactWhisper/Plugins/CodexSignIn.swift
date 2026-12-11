import Foundation

/// Shared by Settings and the adapter so the local check uses the same rules as dictation.
struct CodexSignIn: Sendable {
    static let folderKey = "codexHome"
    static var defaultFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex", directoryHint: .isDirectory)
    }

    enum Failure: Error { case invalidFolder, notFound }

    let accessToken: String
    let accountID: String?

    static func read(folder: String? = nil) throws -> Self {
        guard folder.map({ $0.hasPrefix("/") && !$0.utf8.contains(0) }) ?? true else {
            throw Failure.invalidFolder
        }
        let directory = folder.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? defaultFolder
        let file = directory.appending(path: "auth.json", directoryHint: .notDirectory)
        let limit = 512 * 1024
        do {
            return try SpeechRouteSupport.withRegularFile(at: file, unreadable: .unreadableWAV) { handle, size in
                guard size <= limit, let data = try handle.read(upToCount: limit + 1), data.count == size else {
                    throw Failure.notFound
                }
                return try parse(data)
            }
        } catch {
            throw Failure.notFound
        }
    }

    static func isAvailable(folder: String?) -> Bool {
        (try? read(folder: folder)) != nil
    }

    static func parse(_ data: Data) throws -> Self {
        // Require the explicit file-backed mode. Never decode refresh tokens or API keys.
        struct Store: Decodable {
            struct Tokens: Decodable {
                let access_token: String
                let account_id: String?
            }
            let auth_mode: String
            let tokens: Tokens
        }
        guard let file = try? JSONDecoder().decode(Store.self, from: data), file.auth_mode == "chatgpt",
              isHeaderValue(file.tokens.access_token, limit: 16_384),
              file.tokens.account_id.map({ isHeaderValue($0, limit: 256) }) ?? true else {
            throw Failure.notFound
        }
        return Self(accessToken: file.tokens.access_token, accountID: file.tokens.account_id)
    }

    private static func isHeaderValue(_ value: String, limit: Int) -> Bool {
        (1...limit).contains(value.utf8.count) && value.utf8.allSatisfy { (33...126).contains($0) }
    }
}
