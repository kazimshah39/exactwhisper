import Foundation

/// One preferred spelling and the phrases it replaces. Storage remains compatible with older settings.
struct DictionaryReplacement: Equatable, Identifiable, Sendable {
    let to: String
    var from: [String]
    var id: String { to }

    static func grouped(_ corrections: [DictionaryCorrection]) -> [Self] {
        var result: [Self] = []
        var indices: [String: Int] = [:]
        for correction in corrections {
            if let index = indices[correction.to] {
                result[index].from.append(correction.from)
            } else {
                indices[correction.to] = result.count
                result.append(.init(to: correction.to, from: [correction.from]))
            }
        }
        return result
    }
}
