import Foundation

// The standalone test target mirrors Syllaroute/Core/Contracts.swift without bringing in the app or its settings.
struct EngineRequest: Sendable {
    let audioURL: URL
    let model: String
    let language: String?
}
