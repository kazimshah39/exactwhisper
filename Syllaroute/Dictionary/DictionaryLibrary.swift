import Foundation

struct DictionaryCorrection: Codable, Equatable, Sendable {
    let from: String
    let to: String
}

struct DictionaryTermPack: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let words: [String]
    let corrections: [DictionaryCorrection]
    fileprivate(set) var enabled: Bool
}

/// The controller keeps normal and test output in memory, separate from this library.
struct DictionaryTestResult: Equatable, Identifiable, Sendable {
    let id = UUID()
    let route: String
    let raw: String
    let corrected: String
}

struct DictionaryLibrary: Codable, Equatable, Sendable {
    private(set) var words: [String] = []
    private(set) var corrections: [DictionaryCorrection] = []
    private(set) var packs: [DictionaryTermPack] = []

    private var enabledBuiltInPackIDs: Set<UUID>? = nil

    var builtInPacks: [DictionaryTermPack] {
        Self.starterPacks.map { pack in
            var pack = pack
            pack.enabled = enabledBuiltInPackIDs?.contains(pack.id) ?? false
            return pack
        }
    }

    var activePacks: [DictionaryTermPack] { packs.filter(\.enabled) + builtInPacks.filter(\.enabled) }

    private static let starterPacks: [DictionaryTermPack] = [
        starter("C8157C17-4075-4539-9157-6CAA4C1F4C44", "Web Development", [
            "SvelteKit", "TanStack Query", "CSS Grid", "Vite", "WebAssembly", "WebAuthn",
            "Hono", "Zod", "pnpm", "IndexedDB", "Playwright", "Vitest", "Storybook",
            "Biome", "Bun", "HTMX", "Service Worker", "Eleventy"
        ]),
        starter("7BD1EA18-E225-4987-884C-CA877B5E50A1", "iOS / macOS", [
            "AppKit", "SwiftUI", "SwiftData", "Core Audio", "AVFoundation", "Core ML",
            "XcodeGen", "Swift Package Manager", "NSPanel", "MainActor", "App Intents",
            "WidgetKit", "StoreKit", "Swift Testing", "XCUITest", "TestFlight", "Instruments", "Swift Concurrency"
        ]),
        starter("3F90A2C9-085A-43A8-9E5E-C752AB8F9D77", "DevOps & Cloud", [
            "OpenTelemetry", "OpenTofu", "Argo CD", "Kustomize", "Prometheus", "Grafana",
            "Podman", "BuildKit", "Caddy", "Traefik", "Envoy", "Cloudflare Workers",
            "GitHub Actions", "Pulumi", "MinIO", "SOPS", "NixOS", "Tailscale"
        ]),
        starter("F3454CA0-F64A-425C-87AA-E9C7F68228F8", "Data & AI", [
            "DuckDB", "Polars", "Apache Arrow", "Parquet", "dbt Core", "pgvector",
            "LanceDB", "Hugging Face", "safetensors", "sentence embeddings", "gradient descent",
            "model distillation", "vector index", "few-shot prompting", "quantization", "tokenizer", "PyTorch", "ONNX"
        ]),
        starter("C31D1753-7CDE-4F11-8858-2A7F20370959", "Design", [
            "Figma", "Penpot", "Rive", "Lottie", "design tokens", "Auto Layout",
            "variable font", "optical sizing", "baseline grid", "cap height", "kerning",
            "component variant", "color contrast", "container query", "focus ring", "motion curve",
            "responsive typography", "SF Symbols"
        ])
    ]

    private static func starter(_ id: String, _ name: String, _ words: [String]) -> DictionaryTermPack {
        .init(id: UUID(uuidString: id)!, name: name, words: words, corrections: [], enabled: false)
    }

    private static let builtInPackIDs = Set(starterPacks.map(\.id))
    static func isBuiltInPack(_ id: UUID) -> Bool { builtInPackIDs.contains(id) }

    init() {}

    private enum CodingKeys: String, CodingKey { case words, corrections, packs, enabledBuiltInPackIDs }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        words = try values.decode([String].self, forKey: .words)
        corrections = try values.decode([DictionaryCorrection].self, forKey: .corrections)
        packs = try values.decode([DictionaryTermPack].self, forKey: .packs).filter { !Self.isBuiltInPack($0.id) }
        let enabled = try values.decodeIfPresent(Set<UUID>.self, forKey: .enabledBuiltInPackIDs)?
            .intersection(Self.builtInPackIDs) ?? []
        enabledBuiltInPackIDs = enabled.isEmpty ? nil : enabled
    }

    // Leave room below the host's Settings.json read limit for shortcuts and connections.
    private static let maximumStorageBytes = 2 * 1_048_576

    private func fitsInSettings() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        guard try encoder.encode(self).count <= Self.maximumStorageBytes else { throw DictionaryError.libraryTooLarge }
    }

    /// Only explicit word entries are hints, never text from a recording or correction triggers.
    /// Freeze this list with the shortcut and use it only for on-device Apple speech.
    func spellingHints(useDictionary: Bool, packIDs: Set<UUID>? = nil) -> [String] {
        guard useDictionary else { return [] }
        return Self.boundedSpellingHints(([words] + selectedPacks(packIDs).map(\.words)).joined())
    }

    /// Apple allows at most 100 short phrases. Skip unsuitable entries rather than clipping spellings.
    static func boundedSpellingHints(_ candidates: some Sequence<String>) -> [String] {
        var seen = Set<DictionaryPhrase>()
        var hints: [String] = []
        for candidate in candidates {
            guard candidate.utf8.count <= 64, !candidate.contains(where: \.isNewline),
                  candidate.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            let words = candidate.split(whereSeparator: \.isWhitespace)
            guard words.count <= 4 else { continue }
            let phrase = words.joined(separator: " ")
            guard seen.insert(DictionaryPhrase(phrase)).inserted else { continue }
            hints.append(phrase)
            if hints.count == 100 { break }
        }
        return hints
    }

    /// A nil subset uses all active packs; an empty subset uses only personal entries.
    func apply(to text: String, language: String? = nil, format: DictationFormat,
               useDictionary: Bool, packIDs: Set<UUID>? = nil) -> String {
        let corrected: String
        if useDictionary {
            let rules = resolvedRules(packIDs: packIDs).rules
            corrected = DictionaryPhrase.replace(in: text, rules: rules)
        } else {
            corrected = text
        }
        return format == .raw ? corrected : cleanDictationSpacing(corrected, language: language)
    }

    /// Triggers on which selected packs disagree, unless an exact personal trigger overrides them.
    func conflictingTriggers(packIDs: Set<UUID>? = nil) -> [String] {
        resolvedRules(packIDs: packIDs).conflicts
    }

    mutating func addWord(_ input: String) throws {
        let word = try DictionaryValidation.field(input, name: "Word")
        let phrase = DictionaryPhrase(word)
        guard !words.contains(where: { DictionaryPhrase($0) == phrase }) else {
            throw DictionaryError.duplicate("word", word)
        }
        guard words.count + corrections.count < DictionaryValidation.maximumEntries else { throw DictionaryError.tooManyEntries }
        var candidate = self
        candidate.words.append(word)
        try candidate.fitsInSettings()
        self = candidate
    }

    mutating func removeWord(_ word: String) { words.removeAll { $0 == word } }

    func personalCorrection(for trigger: String) -> DictionaryCorrection? {
        let key = DictionaryPhrase(trigger.trimmingCharacters(in: .whitespacesAndNewlines))
        return corrections.first { DictionaryPhrase($0.from) == key }
    }

    /// Call only when the user approves the exact before/after pair shown in Settings.
    @discardableResult
    mutating func saveCorrection(from: String, to: String, editing previous: DictionaryCorrection? = nil) throws -> DictionaryCorrection {
        let correction = try DictionaryValidation.correction(.init(from: from, to: to))
        let match = personalCorrection(for: correction.from)
        guard match == nil || match == previous else { throw DictionaryError.duplicate("correction for", correction.from) }
        var candidate = self
        if let previous {
            guard let index = corrections.firstIndex(of: previous) else { throw DictionaryError.missingCorrection }
            candidate.corrections[index] = correction
        } else {
            guard words.count + corrections.count < DictionaryValidation.maximumEntries else { throw DictionaryError.tooManyEntries }
            candidate.corrections.append(correction)
        }
        try candidate.fitsInSettings()
        self = candidate
        return correction
    }

    mutating func removeCorrection(_ correction: DictionaryCorrection) { corrections.removeAll { $0 == correction } }

    mutating func setPackEnabled(_ id: UUID, enabled: Bool) {
        if Self.isBuiltInPack(id) {
            var ids = enabledBuiltInPackIDs ?? []
            if enabled { ids.insert(id) } else { ids.remove(id) }
            enabledBuiltInPackIDs = ids.isEmpty ? nil : ids
        } else if let index = packs.firstIndex(where: { $0.id == id }) {
            packs[index].enabled = enabled
        }
    }

    mutating func removePack(_ id: UUID) { packs.removeAll { $0.id == id } }

    /// Call only after preview approval; restoring personal entries never changes packs.
    mutating func importDocument(_ document: DictionaryDocument) throws {
        var candidate = self
        switch document {
        case .personal(let payload):
            let entries = try DictionaryValidation.entries(words: payload.words, corrections: payload.corrections)
            (candidate.words, candidate.corrections) = entries
        case .pack(let payload):
            let pack = try payload.validatedPack()
            if let index = packs.firstIndex(where: { $0.id == pack.id }) {
                candidate.packs[index] = pack
            } else {
                guard packs.count < DictionaryValidation.maximumPacks else { throw DictionaryError.tooManyPacks }
                candidate.packs.append(pack)
            }
        }
        try candidate.fitsInSettings()
        self = candidate
    }

    var personalDocument: DictionaryDocument { .personal(.init(words: words, corrections: corrections)) }

    func packDocument(_ id: UUID) -> DictionaryDocument? {
        packs.first(where: { $0.id == id }).map {
            .pack(.init(id: $0.id, name: $0.name, words: $0.words, corrections: $0.corrections))
        }
    }

    private func selectedPacks(_ ids: Set<UUID>?) -> [DictionaryTermPack] {
        activePacks.filter { ids?.contains($0.id) ?? true }
    }

    private func resolvedRules(packIDs: Set<UUID>?) -> (rules: [DictionaryPhrase.Rule], conflicts: [String]) {
        var personalKeys = Set<DictionaryPhrase>()
        let personal = corrections.compactMap { correction -> DictionaryPhrase.Rule? in
            let key = DictionaryPhrase(correction.from)
            guard !key.tokens.isEmpty, personalKeys.insert(key).inserted else { return nil }
            return .init(phrase: key, replacement: correction.to, personal: true)
        }
        var shared: [DictionaryPhrase: DictionaryCorrection] = [:]
        var conflicts: [DictionaryPhrase: String] = [:]
        for pack in selectedPacks(packIDs) {
            for correction in pack.corrections {
                let key = DictionaryPhrase(correction.from)
                guard !key.tokens.isEmpty, !personalKeys.contains(key) else { continue }
                if let existing = shared[key] {
                    if existing.to != correction.to { conflicts[key] = existing.from }
                } else {
                    shared[key] = correction
                }
            }
        }
        let packRules = shared.compactMap { key, correction -> DictionaryPhrase.Rule? in
            guard conflicts[key] == nil else { return nil }
            return .init(phrase: key, replacement: correction.to, personal: false)
        }
        return (personal + packRules, conflicts.values.sorted())
    }
}
