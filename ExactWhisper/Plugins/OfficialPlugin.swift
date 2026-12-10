import Foundation

/// Reserved identities in the signed host. A display name or a manual manifest never grants privileges.
enum OfficialPlugin: String, CaseIterable, Sendable {
    case parakeet = "aa5b5f2d-069d-4517-b4e9-51379af85bf7"
    case cohere = "61d6bab4-98bc-406a-b0fe-698df6d58419"
    case compatible = "156b8506-fd90-481b-ad38-49d1eb6b2890"

    var displayName: String {
        switch self {
        case .cohere: "Cohere Transcribe (Local)"
        case .parakeet: "Parakeet"
        case .compatible: "OpenAI Compatible"
        }
    }

    var isLocal: Bool { self != .compatible }

    var modelIDs: [OfficialLocalModel] {
        switch self {
        case .parakeet: [.parakeetV3]
        case .cohere: [.cohereNano, .cohereFull]
        case .compatible: []
        }
    }

    func localModel(_ id: String) -> OfficialLocalModel? {
        modelIDs.first { $0.rawValue == id }
    }
}

/// The signed host decides which assets a particular official executable can use.
enum OfficialLocalModel: String, CaseIterable, Sendable {
    case parakeetV3 = "parakeet-tdt-0.6b-v3"
    case cohereNano = "cohere-transcribe-2-nano-q8_0"
    case cohereFull = "cohere-transcribe-2-q5_k"

    var plugin: OfficialPlugin {
        switch self {
        case .parakeetV3: .parakeet
        case .cohereNano, .cohereFull: .cohere
        }
    }

    var displayName: String {
        switch self {
        case .parakeetV3: "TDT v3"
        case .cohereNano: "Transcribe 2 Nano"
        case .cohereFull: "Transcribe 2"
        }
    }

    var assetResource: String {
        switch self {
        case .parakeetV3: "model-files"
        case .cohereNano: "cohere-model-files"
        case .cohereFull: "cohere-transcribe-2-model-files"
        }
    }

    var entry: String { self == .parakeetV3 ? "." : "\(rawValue).gguf" }

    var languageCodes: [String] {
        switch self {
        case .parakeetV3:
            ["bg", "hr", "cs", "da", "nl", "en", "et", "fi", "fr", "de", "el", "hu", "it", "lv", "lt", "mt", "pl", "pt", "ro", "sk", "sl", "es", "sv", "ru", "uk"]
        case .cohereNano, .cohereFull:
            ["en", "fr", "de", "it", "es", "pt", "el", "nl", "pl", "zh", "ja", "ko", "vi", "ar"]
        }
    }

    func supports(language: String?) -> Bool {
        guard let language else { return true }
        return languageCodes.contains(language.prefix { $0 != "-" }.lowercased())
    }
}
