import Foundation

enum DictionaryError: LocalizedError, Equatable {
    case wrongFormat, unsupportedVersion(Int), tooLarge, libraryTooLarge, tooManyEntries, tooManyPacks, emptyPack
    case invalidField(String), unchangedCorrection, duplicate(String, String), missingCorrection, reservedPackID

    var errorDescription: String? {
        switch self {
        case .wrongFormat: "Choose a valid Syllaroute dictionary or term pack JSON file."
        case .unsupportedVersion(let version): "Syllaroute doesn’t support dictionary file version \(version)."
        case .tooLarge: "The dictionary file is too large (limit: 2 MiB)."
        case .libraryTooLarge: "Your dictionary library is full. Remove a pack or some entries and try again."
        case .tooManyEntries: "A dictionary or pack can contain up to \(DictionaryValidation.maximumEntries) entries."
        case .tooManyPacks: "You can keep up to \(DictionaryValidation.maximumPacks) term packs."
        case .emptyPack: "A term pack must contain at least one word or correction."
        case .reservedPackID: "This pack uses an ID reserved for a built-in pack and can’t be imported."
        case .invalidField(let name): "\(name) must contain text and be at most \(DictionaryValidation.maximumFieldBytes) UTF-8 bytes."
        case .unchangedCorrection: "Enter different text in Before and After."
        case .duplicate(let kind, let entry): "There is already a \(kind) “\(entry.prefix(80))”."
        case .missingCorrection: "This correction has changed or was removed. Reopen it to try again."
        }
    }
}

enum DictionaryValidation {
    static let maximumEntries = 2_000
    static let maximumPacks = 32
    static let maximumFieldBytes = 256

    static func field(_ input: String, name: String) throws -> String {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= maximumFieldBytes,
              !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control && !CharacterSet.whitespacesAndNewlines.contains($0) }) else {
            throw DictionaryError.invalidField(name)
        }
        return text
    }

    static func correction(_ input: DictionaryCorrection) throws -> DictionaryCorrection {
        let from = try field(input.from, name: "Before")
        let to = try field(input.to, name: "After")
        // Case-only and spacing-only spelling fixes are useful, even though the trigger key folds them.
        guard from != to else { throw DictionaryError.unchangedCorrection }
        return .init(from: from, to: to)
    }

    static func entries(words: [String], corrections: [DictionaryCorrection]) throws -> ([String], [DictionaryCorrection]) {
        guard words.count + corrections.count <= maximumEntries else { throw DictionaryError.tooManyEntries }
        var wordsSeen = Set<DictionaryPhrase>()
        var triggersSeen = Set<DictionaryPhrase>()
        let words = try words.map { input in
            let word = try field(input, name: "Word")
            guard wordsSeen.insert(DictionaryPhrase(word)).inserted else { throw DictionaryError.duplicate("word", word) }
            return word
        }
        let corrections = try corrections.map { input in
            let correction = try correction(input)
            guard triggersSeen.insert(DictionaryPhrase(correction.from)).inserted else {
                throw DictionaryError.duplicate("correction for", correction.from)
            }
            return correction
        }
        return (words, corrections)
    }
}

/// Transfer files contain an explicit Syllaroute kind and schema version. They never include
/// shortcut choices, pack activation, audio, or transcripts.
enum DictionaryDocument: Equatable, Identifiable, Sendable {
    struct Personal: Equatable, Sendable {
        let words: [String]
        let corrections: [DictionaryCorrection]
    }

    struct Pack: Equatable, Sendable {
        let id: UUID
        let name: String
        let words: [String]
        let corrections: [DictionaryCorrection]

        func validatedPack() throws -> DictionaryTermPack {
            guard !DictionaryLibrary.isBuiltInPack(id) else { throw DictionaryError.reservedPackID }
            let name = try DictionaryValidation.field(name, name: "Pack name")
            let (words, corrections) = try DictionaryValidation.entries(words: words, corrections: corrections)
            guard !words.isEmpty || !corrections.isEmpty else { throw DictionaryError.emptyPack }
            return .init(id: id, name: name, words: words, corrections: corrections, enabled: false)
        }
    }

    case personal(Personal)
    case pack(Pack)

    static let maximumBytes = 2 * 1_048_576

    var id: String {
        switch self {
        case .personal: "personal"
        case .pack(let value): value.id.uuidString
        }
    }

    var words: [String] {
        switch self {
        case .personal(let value): value.words
        case .pack(let value): value.words
        }
    }

    var corrections: [DictionaryCorrection] {
        switch self {
        case .personal(let value): value.corrections
        case .pack(let value): value.corrections
        }
    }

    private enum Kind: String, Codable {
        case personal = "syllaroute.dictionary"
        case pack = "syllaroute.term-pack"
    }

    private struct Header: Decodable { let kind: Kind; let version: Int }

    private struct File: Codable {
        let kind: Kind
        let version: Int
        let id: UUID?
        let name: String?
        let words: [String]
        let corrections: [DictionaryCorrection]
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= maximumBytes else { throw DictionaryError.tooLarge }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else { throw DictionaryError.wrongFormat }
        guard header.version == 1 else { throw DictionaryError.unsupportedVersion(header.version) }
        guard let file = try? decoder.decode(File.self, from: data) else { throw DictionaryError.wrongFormat }
        switch header.kind {
        case .personal:
            guard file.id == nil, file.name == nil else { throw DictionaryError.wrongFormat }
            let (words, corrections) = try DictionaryValidation.entries(words: file.words, corrections: file.corrections)
            return .personal(.init(words: words, corrections: corrections))
        case .pack:
            guard let id = file.id, let name = file.name else { throw DictionaryError.wrongFormat }
            let pack = try Pack(id: id, name: name, words: file.words, corrections: file.corrections).validatedPack()
            return .pack(.init(id: pack.id, name: pack.name, words: pack.words, corrections: pack.corrections))
        }
    }

    static func read(from url: URL) throws -> Self {
        guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw DictionaryError.wrongFormat
        }
        let reader = try FileHandle(forReadingFrom: url)
        defer { try? reader.close() }
        return try decode(reader.read(upToCount: maximumBytes + 1) ?? Data())
    }

    func encoded() throws -> Data {
        let file: File
        switch self {
        case .personal(let value):
            let (words, corrections) = try DictionaryValidation.entries(words: value.words, corrections: value.corrections)
            file = .init(kind: .personal, version: 1, id: nil, name: nil, words: words, corrections: corrections)
        case .pack(let value):
            let pack = try value.validatedPack()
            file = .init(kind: .pack, version: 1, id: pack.id, name: pack.name, words: pack.words, corrections: pack.corrections)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(file) + Data([0x0A])
        guard data.count <= Self.maximumBytes else { throw DictionaryError.tooLarge }
        return data
    }

    func write(to url: URL) throws { try encoded().write(to: url, options: .atomic) }
}
