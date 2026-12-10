import Foundation

/// FluidVoice's portable replacement shape, not a settings or pronunciation-model backup.
enum FluidDictionary {
    private struct Wire: Codable {
        struct Replacement: Codable {
            let from: [String]
            let to: String

            init(from: [String], to: String) { self.from = from; self.to = to }

            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                if let list = try? values.decode([String].self, forKey: .from) { from = list }
                else { from = [try values.decode(String.self, forKey: .from)] }
                to = try values.decode(String.self, forKey: .to)
            }
        }

        let replacements: [Replacement]?
    }

    static func decode(_ data: Data) throws -> DictionaryDocument {
        struct WordCount: Decodable {
            let count: Int
            private enum Key: String, CodingKey { case customWords }

            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: Key.self)
                count = (try? values.nestedUnkeyedContainer(forKey: .customWords).count) ?? 0
            }
        }
        let decoder = JSONDecoder()
        guard let file = try? decoder.decode(Wire.self, from: data), let replacements = file.replacements else {
            throw DictionaryError.wrongFormat
        }
        let ignoredWords = (try? decoder.decode(WordCount.self, from: data).count) ?? 0
        let limit = DictionaryValidation.maximumPersonalEntries
        guard replacements.count <= limit else { throw DictionaryError.tooManyEntries }
        var count = 0
        var indexed: [DictionaryPhrase: Int] = [:]
        var rules: [DictionaryCorrection] = []
        var reassigned = Set<DictionaryPhrase>()
        for entry in replacements {
            count += entry.from.count
            guard count <= limit else { throw DictionaryError.tooManyEntries }
            let to = try DictionaryValidation.field(entry.to, name: "Correct word")
            for raw in entry.from {
                let from = try DictionaryValidation.field(raw, name: "Wrong word")
                let key = DictionaryPhrase(from)
                let correction = DictionaryCorrection(from: from, to: to)
                if let index = indexed[key] {
                    if rules[index].to != to { reassigned.insert(key); rules[index] = correction }
                } else {
                    indexed[key] = rules.count
                    rules.append(correction)
                }
            }
        }
        return .init(corrections: rules, reassignedVariants: reassigned.count, ignoredWords: ignoredWords)
    }

    static func encode(_ corrections: [DictionaryCorrection]) throws -> Data {
        let file = Wire(replacements: DictionaryReplacement.grouped(corrections).map { .init(from: $0.from, to: $0.to) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(file) + Data([10])
        guard data.count <= DictionaryDocument.maximumBytes else { throw DictionaryError.tooLarge }
        return data
    }
}
