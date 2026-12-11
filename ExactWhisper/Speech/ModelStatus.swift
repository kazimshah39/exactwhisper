import Foundation

/// Model readiness is independent of recording permissions, workflow assignment, and engine use.
enum ModelStatus: Equatable, Sendable {
    typealias Update = @Sendable (ModelStatus) async -> Void

    case unknown
    case checking
    case configured
    case readyOffline(language: String)
    case downloadRequired(language: String, sizeInBytes: Int64? = nil)
    case downloading(language: String, progress: Double? = nil)
    case transferring(language: String, transfer: ModelTransfer)
    case retrying(language: String, transfer: ModelTransfer)
    case verifying(language: String)
    case cancelling(language: String)
    case downloadFailed(language: String, reason: String)
    case unavailable(language: String?, reason: String)

    var isReadyOffline: Bool {
        if case .readyOffline = self { return true }
        return false
    }

    var canDownload: Bool {
        switch self {
        case .downloadRequired, .downloadFailed: true
        default: false
        }
    }

    var showsDownloadActivity: Bool {
        switch self {
        case .downloading, .transferring, .retrying, .verifying, .cancelling: true
        default: false
        }
    }

    func forLanguage(_ language: String) -> Self {
        switch self {
        case let .downloading(_, progress): .downloading(language: language, progress: progress)
        case let .transferring(_, transfer): .transferring(language: language, transfer: transfer)
        case let .retrying(_, transfer): .retrying(language: language, transfer: transfer)
        case .verifying: .verifying(language: language)
        case .cancelling: .cancelling(language: language)
        default: self
        }
    }

    var language: String? {
        switch self {
        case let .readyOffline(language), let .downloadRequired(language, _),
             let .downloading(language, _), let .transferring(language, _), let .retrying(language, _),
             let .verifying(language), let .cancelling(language), let .downloadFailed(language, _): language
        case let .unavailable(language, _): language
        case .unknown, .checking, .configured: nil
        }
    }
}

struct ModelTransfer: Equatable, Sendable {
    let received: Int64
    let total: Int64
    let secondsLeft: Int?

    var remaining: Int64 { max(0, total - received) }
    var fraction: Double { total > 0 ? min(1, Double(received) / Double(total)) : 0 }
}
