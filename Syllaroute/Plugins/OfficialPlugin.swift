import Foundation

/// Reserved identities in the signed host. A display name or a manual manifest never grants privileges.
enum OfficialPlugin: String, CaseIterable, Sendable {
    case parakeet = "aa5b5f2d-069d-4517-b4e9-51379af85bf7"
    case cohere = "61d6bab4-98bc-406a-b0fe-698df6d58419"
    case compatible = "156b8506-fd90-481b-ad38-49d1eb6b2890"

    static let allLocalModelIDs = Set(Self.allCases.compactMap(\.model))
    var isLocal: Bool { self != .compatible }

    var model: String? {
        switch self {
        case .parakeet: "parakeet-tdt-0.6b-v3"
        case .cohere: "cohere-transcribe-2-nano-q8_0"
        case .compatible: nil
        }
    }

    func supports(language: String?) -> Bool {
        guard isLocal else { return true }
        guard let language else { return true }
        let code = language.prefix { $0 != "-" }.lowercased()
        switch self {
        case .parakeet:
            return ["bg", "hr", "cs", "da", "nl", "en", "et", "fi", "fr", "de", "el", "hu", "it", "lv", "lt", "mt", "pl", "pt", "ro", "sk", "sl", "es", "sv", "ru", "uk"].contains(code)
        case .cohere:
            return ["en", "fr", "de", "it", "es", "pt", "el", "nl", "pl", "zh", "ja", "ko", "vi", "ar"].contains(code)
        case .compatible: return true
        }
    }
}
