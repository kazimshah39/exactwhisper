import Foundation

@main
struct DictionaryChecks {
    static func main() throws {
        try formatAndApproval()
        try singlePassAndComparison()
        try packOwnershipAndConflicts()
        try builtInPacks()
        try boundedSpellingHints()
        try transfer()
        try librarySizeLimit()
        print("Dictionary checks passed: corrections, pack subsets and conflicts, built-in pack defaults and persistence, bounded hints, JSON round trips, and size limits.")
    }

    private static func formatAndApproval() throws {
        var library = DictionaryLibrary()
        try library.addWord("ModelOpt")
        let heard = "  model opt   , yes!  "
        let before = library
        let draft = DictionaryCorrection(from: "model opt", to: "ModelOpt")
        let pending = try DictionaryValidation.correction(draft)
        check(library == before, "Validating a review must not save a correction")
        check(library.apply(to: heard, format: .raw, useDictionary: true) == heard, "Word hints do not replace text")
        check(library.apply(to: heard, format: .clean, useDictionary: false) == "model opt, yes!", "Clean is independent")
        try library.saveCorrection(from: pending.from, to: pending.to)
        check(library.apply(to: heard, format: .raw, useDictionary: false) == heard, "Raw must preserve all original spacing")
        check(library.apply(to: heard, format: .raw, useDictionary: true) == "  ModelOpt   , yes!  ", "Raw with corrections only")
        check(library.apply(to: heard, format: .clean, useDictionary: true) == "ModelOpt, yes!", "Correct then clean")
        let approved = library
        expectError(.unchangedCorrection) { try library.saveCorrection(from: "same", to: "same") }
        expectError(.duplicate("correction for", "MODEL  opt")) { try library.saveCorrection(from: "MODEL  opt", to: "wrong") }
        check(library == approved, "Invalid changes do not alter the library")
        try library.saveCorrection(from: pending.from, to: "ModelOpt Pro", editing: pending)
        expectError(.missingCorrection) { try library.saveCorrection(from: "other", to: "Different", editing: pending) }
        check(library.spellingHints(useDictionary: true) == ["ModelOpt"], "No correction trigger or test transcript in hints")
        check(library.spellingHints(useDictionary: false).isEmpty, "Disabling dictionary also disables hints")
        check(library.apply(to: "  Bonjour  !\n\nSalut . ", language: "fr-CA", format: .clean, useDictionary: false) == "Bonjour !\n\nSalut.", "French punctuation spacing and paragraphs")
        check(library.apply(to: "Il coûte 1\u{202F}234 €", language: "fr", format: .clean, useDictionary: false) == "Il coûte 1\u{202F}234 €", "Keep grouped numbers")
        let a = DictionaryTestResult(route: "Fixture", raw: heard, corrected: "ModelOpt, yes!")
        let b = DictionaryTestResult(route: a.route, raw: a.raw, corrected: a.corrected)
        check(a.id != b.id, "Repeated identical completed tests are separate attempts")
    }

    private static func singlePassAndComparison() throws {
        var library = DictionaryLibrary()
        for pair in [("model", "engine"), ("model opt", "API"), ("API", "Service"), ("Service", "API"),
                     ("cafe\u{301}", "Bistro"), ("C++", "$1"), ("ışık", "Işık"), ("two words", "phrase")] {
            try library.saveCorrection(from: pair.0, to: pair.1)
        }
        let text = "model OPT, model; API Service modeler MODEL_OPT. CAFÉ / cafe. C++ and c--. ışık. two\t words / two\nwords"
        check(library.apply(to: text, format: .raw, useDictionary: true) ==
              "API, engine; Service API modeler MODEL_OPT. Bistro / cafe. $1 and c--. Işık. phrase / two\nwords",
              "Original-only, longest literal whole phrases; preserve unrelated casing and accented distinctions")
        try library.saveCorrection(from: "I", to: "upper")
        let turkish = library.apply(to: "I i İ ı", language: "tr-TR", format: .raw, useDictionary: true)
        check(turkish == library.apply(to: "I i İ ı", language: "en-US", format: .raw, useDictionary: true),
              "Changing the shortcut locale cannot change trigger identity or conflict detection")
    }

    private static func packOwnershipAndConflicts() throws {
        var library = DictionaryLibrary()
        try library.addWord("Shared Word")
        try library.saveCorrection(from: "my term", to: "Personal")
        let a = UUID()
        let b = UUID()
        let shared = DictionaryCorrection(from: "match", to: "Shared")
        let first = DictionaryDocument.pack(.init(id: a, name: "First", words: ["shared word", "Only A"], corrections: [
            .init(from: "PACK term", to: "A"), .init(from: "my term", to: "A2"),
            .init(from: "prefix my term", to: "Override attempt"), shared
        ]))
        let second = DictionaryDocument.pack(.init(id: b, name: "Second", words: ["Only B"], corrections: [
            .init(from: "pack   TERM", to: "B"), shared
        ]))
        try library.importDocument(first)
        try library.importDocument(second)
        check(library.activePacks.isEmpty, "Imports must stay inactive")
        library.setPackEnabled(a, enabled: true)
        library.setPackEnabled(b, enabled: true)
        check(library.activePacks.map(\.id) == [a, b] && library.activePacks.map(\.name) == ["First", "Second"], "Stable shortcut-picker identity")
        check(library.conflictingTriggers() == ["PACK term"], "Disagreeing normalized pack triggers are visible")
        let heard = "prefix my term; pack term; match"
        check(library.apply(to: heard, format: .raw, useDictionary: true) == "prefix Personal; pack term; Shared", "Personal wins any pack overlap; conflicting triggers skipped")
        check(library.apply(to: heard, format: .raw, useDictionary: true, packIDs: [b]) == "prefix Personal; B; Shared", "A subset can avoid pack conflict")
        check(library.apply(to: heard, format: .raw, useDictionary: true, packIDs: []) == "prefix Personal; pack term; match", "Explicit empty subset preserves personal rules only")
        check(library.spellingHints(useDictionary: true) == ["Shared Word", "Only A", "Only B"], "Personal spelling deduplicates pack hints")
        try library.saveCorrection(from: "pack term", to: "Mine")
        check(library.conflictingTriggers().isEmpty, "Personal correction resolves exact trigger conflict")
        library.setPackEnabled(a, enabled: false)
        check(library.activePacks.map(\.id) == [b], "Turning off a pack is nondestructive")
        check(library.apply(to: heard, format: .raw, useDictionary: true) == "prefix Personal; Mine; Shared", "Other pack contributions and personal corrections survive")
        check(library.apply(to: heard, format: .raw, useDictionary: true, packIDs: [a, UUID()]) == "prefix Personal; Mine; match", "Disabled and unknown pack IDs are ignored")
        try library.importDocument(second)
        check(library.activePacks.isEmpty && library.packs.count == 2, "Replacement of a pack with the same ID stays off")
        let restored = try JSONDecoder().decode(DictionaryLibrary.self, from: JSONEncoder().encode(library))
        check(restored == library, "Local settings Codable round trip")
    }

    private static func builtInPacks() throws {
        let importedID = UUID()
        let legacy = Data("""
        {
          "words": ["PersonalTerm"], "corrections": [{"from":"my term","to":"PersonalTerm"}],
          "packs": [{"id":"\(importedID)","name":"Existing Import","words":["ImportedTerm"],"corrections":[],"enabled":true}]
        }
        """.utf8)
        var library = try JSONDecoder().decode(DictionaryLibrary.self, from: legacy)
        let catalog = library.builtInPacks
        check(catalog.map(\.name) == ["Web Development", "iOS / macOS", "DevOps & Cloud", "Data & AI", "Design"],
              "Five separate built-in categories are available even in older settings")
        check(Set(catalog.map(\.id)).count == 5 && catalog.allSatisfy { !$0.enabled && !$0.words.isEmpty },
              "Built-ins have unique IDs, previewable content and default to off")
        check(library.packs.map(\.id) == [importedID] && library.activePacks.map(\.id) == [importedID],
              "Legacy imports and their activation remain intact")
        let web = catalog[0]
        let apple = catalog[1]
        let uniqueBuiltInHints = Set(web.words)
        library.setPackEnabled(web.id, enabled: true)
        check(library.activePacks.map(\.id) == [importedID, web.id], "Enabled built-ins are available in shortcut selections")
        check(library.spellingHints(useDictionary: true, packIDs: [web.id, apple.id]) == ["PersonalTerm"] + web.words,
              "Explicit selection excludes unselected imports and disabled built-ins")
        check(library.spellingHints(useDictionary: true, packIDs: [importedID]) == ["PersonalTerm", "ImportedTerm"],
              "An enabled built-in can be excluded by a shortcut")
        check(library.spellingHints(useDictionary: true, packIDs: []) == ["PersonalTerm"], "An empty selection only uses My Words")
        check(library.spellingHints(useDictionary: false).isEmpty, "Dictionary off disables both personal and pack hints")
        let all = library.spellingHints(useDictionary: true)
        check(Set(all).isSuperset(of: uniqueBuiltInHints) && all.contains("ImportedTerm"), "All-enabled uses both kinds of packs")
        check(library.apply(to: "my term", format: .raw, useDictionary: true) == "PersonalTerm", "Personal corrections survive migration")

        let enabled = library
        let forged = DictionaryDocument.pack(.init(id: web.id, name: "Forged", words: ["Forged term"], corrections: []))
        expectError(.reservedPackID) { try library.importDocument(forged) }
        expectError(.reservedPackID) {
            try DictionaryDocument.decode(Data("""
            {"kind":"syllaroute.term-pack","version":1,"id":"\(web.id)","name":"Forged","words":["Forged term"],"corrections":[]}
            """.utf8))
        }
        expectError(.reservedPackID) { try forged.encoded() }
        library.removePack(web.id)
        check(library == enabled && library.packDocument(web.id) == nil, "Built-in content cannot be replaced, removed or exported")

        let saved = try JSONEncoder().encode(library)
        let stored = try JSONSerialization.jsonObject(with: saved) as? [String: Any]
        check(stored?["enabledBuiltInPackIDs"] as? [String] == [web.id.uuidString] &&
              (stored?["packs"] as? [[String: Any]])?.count == 1 && !String(decoding: saved, as: UTF8.self).contains(web.words[0]),
              "Settings save only built-in enable state, not built-in content")
        let restored = try JSONDecoder().decode(DictionaryLibrary.self, from: saved)
        check(restored == enabled && restored.builtInPacks.first?.enabled == true, "Built-in enable state and IDs survive reload")
        library.setPackEnabled(web.id, enabled: false)
        check(library.builtInPacks == catalog && library.activePacks.map(\.id) == [importedID], "Disabling preserves content and imports")
    }

    private static func boundedSpellingHints() throws {
        var library = DictionaryLibrary()
        let web = library.builtInPacks[0]
        library.setPackEnabled(web.id, enabled: true)
        let personal = ["CSS\tGrid", "C++", " café "] + (0..<96).map { "PersonalTerm\($0)" }
        try library.importDocument(.personal(.init(words: personal + [
            "one two three four five", "two\nlines", String(repeating: "é", count: 33), "..."
        ], corrections: [.init(from: "correction source", to: "correction result")])))
        let hints = library.spellingHints(useDictionary: true)
        check(hints.count == 100 && hints.last == web.words[0], "Cap at 100 usable entries, choosing personal terms first")
        check(Array(hints.prefix(3)) == ["CSS Grid", "C++", "café"], "Preserve vocabulary spelling and normalize horizontal whitespace")
        library.removeWord("PersonalTerm95")
        library.removeWord("PersonalTerm94")
        library.removeWord("PersonalTerm93")
        let deduplicated = library.spellingHints(useDictionary: true)
        check(Array(deduplicated.suffix(4)) == ["SvelteKit", "TanStack Query", "Vite", "WebAssembly"],
              "A duplicate with different whitespace does not consume the pack’s unused slot")
        check(DictionaryLibrary.boundedSpellingHints(["WebAuthn", "webauthn", "cafe\u{301}", "CAFÉ"]) == ["WebAuthn", "café"],
              "Deduplicate case and equivalent Unicode without removing accents")
        check(hints == personal.enumerated().map { index, word in
            index == 0 ? "CSS Grid" : word.trimmingCharacters(in: .whitespacesAndNewlines)
        } + [web.words[0]], "A previously captured hints array does not change with the library")
    }

    private static func transfer() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: directory) }
        let url = directory.appendingPathComponent("share.json")
        var library = DictionaryLibrary()
        try library.addWord("Çağrı")
        try library.saveCorrection(from: "sample app", to: "SampleApp")
        let personal = library.personalDocument
        try personal.write(to: url)
        let preview = try DictionaryDocument.read(from: url)
        check(preview == personal, "Personal backup JSON must round trip")
        let originalBytes = try Data(contentsOf: url)
        let reencoded = try personal.encoded()
        check(originalBytes == reencoded, "JSON exports are stable")

        let id = UUID()
        let pack = DictionaryDocument.pack(.init(id: id, name: "QA Terms", words: ["term"], corrections: []))
        try pack.write(to: url)
        let packPreview = try DictionaryDocument.read(from: url)
        check(packPreview == pack && library.packs.isEmpty, "Preview alone must not activate or import a pack")
        try library.importDocument(packPreview)
        library.setPackEnabled(id, enabled: true)
        let exportedPack = try library.packDocument(id)?.encoded()
        check(exportedPack.flatMap { String(data: $0, encoding: .utf8) }?.contains("enabled") == false, "Never export pack activation or other settings")
        try library.addWord("Erase on restore")
        try library.importDocument(preview)
        check(library.words == ["Çağrı"] && library.activePacks.map(\.id) == [id], "Personal restore replaces only the personal dictionary")

        let before = library
        expectError(.wrongFormat) { try DictionaryDocument.decode(Data(#"{"customWords":["FluidVoice"]}"#.utf8)) }
        expectError(.wrongFormat) { try DictionaryDocument.decode(Data(#"{"id":"test","name":"SampleApp","terms":["Rust"]}"#.utf8)) }
        expectError(.unsupportedVersion(2)) { try DictionaryDocument.decode(Data(#"{"kind":"syllaroute.dictionary","version":2}"#.utf8)) }
        expectError(.tooLarge) { try DictionaryDocument.decode(Data(repeating: 0x20, count: DictionaryDocument.maximumBytes + 1)) }
        expectError(.wrongFormat) { try DictionaryDocument.read(from: directory) }
        expectError(.duplicate("word", "one")) {
            try library.importDocument(.personal(.init(words: ["One", "one"], corrections: [])))
        }
        expectError(.emptyPack) {
            try library.importDocument(.pack(.init(id: id, name: "Invalid replacement", words: [], corrections: [])))
        }
        check(library == before, "Invalid restores and replacement packs do not modify existing entries or state")
        let previousBytes = try Data(contentsOf: url)
        expectError(.emptyPack) { try DictionaryDocument.pack(.init(id: id, name: "Empty", words: [], corrections: [])).write(to: url) }
        let untouched = try Data(contentsOf: url)
        check(untouched == previousBytes, "Invalid export does not overwrite a previous file")
    }

    private static func librarySizeLimit() throws {
        var library = DictionaryLibrary()
        let suffix = String(repeating: "x", count: 240)
        let words = (0..<2_000).map { "\($0)\(suffix)" }
        for index in 1...4 {
            try library.importDocument(.pack(.init(id: UUID(), name: "Pack \(index)", words: words, corrections: [])))
        }
        let original = library
        expectError(.libraryTooLarge) {
            try library.importDocument(.pack(.init(id: UUID(), name: "Extra", words: words, corrections: [])))
        }
        check(library == original, "A library that would exceed the settings size limit must not be saved")
    }

    private static func expectError(_ expected: DictionaryError, _ attempt: () throws -> Any) {
        do { _ = try attempt(); preconditionFailure("Expected \(expected)") }
        catch { check(error as? DictionaryError == expected, "Expected \(expected), got \(error)") }
    }

    private static func check(_ pass: @autoclosure () -> Bool, _ message: String) {
        precondition(pass(), message)
    }
}
