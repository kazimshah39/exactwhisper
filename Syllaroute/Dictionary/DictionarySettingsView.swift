import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DictionarySettingsView: View {
    @Binding var library: DictionaryLibrary
    let lastResult: String?
    let testResult: DictionaryTestResult?
    @Binding var testArmed: Bool

    @State private var word = ""
    @State private var editor: CorrectionDraft?
    @State private var preview: DictionaryDocument?
    @State private var packPreview: DictionaryTermPack?
    @State private var packError: String?
    @State private var fileError: String?
    @State private var wordError: String?
    @State private var previousTestID: UUID?

    var body: some View {
        Form {
            wordsSection
            correctionsSection
            testSection
            builtInPacksSection
            importedPacksSection
            transferSection
        }
        .formStyle(.grouped)
        .sheet(item: $editor) { draft in
            CorrectionEditor(draft: draft) { from, to in
                try update { try $0.saveCorrection(from: from, to: to, editing: draft.previous) }
            }
        }
        .sheet(item: $preview) { document in
            ImportPreview(document: document, replacesPack: library.packs.contains { $0.id.uuidString == document.id }) {
                try update { try $0.importDocument(document) }
            }
        }
        .sheet(item: $packPreview) { PackPreview(pack: $0) }
        .onDisappear { testArmed = false }
    }

    private var wordsSection: some View {
        Section("My Words") {
            Text("Apple Speech Extended Languages can use these spellings as hints on this Mac. To replace text after dictation, add a correction below.")
                .foregroundStyle(.secondary)
            HStack {
                TextField("Desired spelling", text: $word).onSubmit(addWord)
                    .accessibilityIdentifier("dictionary.word")
                Button("Add Word", action: addWord)
                    .disabled(word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let wordError { Text(verbatim: wordError).foregroundStyle(.red) }
            ForEach(library.words, id: \.self) { entry in
                HStack {
                    Text(verbatim: entry)
                    Spacer()
                    removeButton("Remove word \(entry)") { try? update { $0.removeWord(entry) } }
                }
            }
        }
    }

    private var correctionsSection: some View {
        Section("Personal Corrections") {
            Text("Approved corrections run on this Mac when the workflow’s dictionary is on.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Add Correction") { edit() }
                Button("Correct Last Dictation") {
                    guard let lastResult else { return }
                    edit(from: lastResult, to: lastResult)
                }
                .disabled(lastResult?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            }
            ForEach(library.corrections, id: \.from) { correction in
                HStack {
                    correctionLabel(correction)
                    Spacer()
                    Button("Edit") { edit(from: correction.from, to: correction.to, previous: correction) }
                        .accessibilityLabel("Edit correction for \(correction.from)")
                    removeButton("Remove correction for \(correction.from)") { try? update { $0.removeCorrection(correction) } }
                }
            }
        }
    }

    private var testSection: some View {
        Section("Say & Test") {
            Text(testArmed
                 ? "Ready. Start and stop with the shortcut you want to test."
                 : "Try your next dictation here with any configured shortcut, without pasting it.")
                .foregroundStyle(.secondary)
            Button(testArmed ? "Cancel Test" : "Arm Next Dictation Test") {
                if testArmed {
                    previousTestID = nil
                    testArmed = false
                } else {
                    previousTestID = testResult?.id
                    testArmed = true
                }
            }
            if let result = testResult, !testArmed, result.id != previousTestID {
                LabeledContent("Route") { Text(verbatim: result.route).textSelection(.enabled) }
                transcriptRow("Recognized", text: result.raw)
                transcriptRow("After Workflow Settings", text: result.corrected)
                Button("Draft Correction from Test") { edit(from: result.raw, to: result.corrected) }
                    .disabled(result.raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var builtInPacksSection: some View {
        Section("Built-in Packs") {
            Text("Optional starter vocabulary for Apple Speech Extended Languages. Enable a pack here, then choose which enabled packs each workflow uses.")
                .foregroundStyle(.secondary)
            ForEach(library.builtInPacks) { pack in packRow(pack, builtIn: true) }
            if let packError { Text(verbatim: packError).foregroundStyle(.red) }
        }
    }

    private var importedPacksSection: some View {
        Section("Imported Packs") {
            if library.packs.isEmpty {
                Text("No imported packs. Import a Syllaroute JSON pack to add one.").foregroundStyle(.secondary)
            }
            ForEach(library.packs) { pack in packRow(pack, builtIn: false) }
            let conflicts = library.conflictingTriggers()
            if !conflicts.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Conflicting pack corrections", systemImage: "exclamationmark.triangle")
                    Text("If a workflow uses packs that disagree about a phrase below, it leaves that phrase unchanged. Turn off one pack, choose a subset for the workflow, or add a personal correction.")
                        .foregroundStyle(.secondary)
                    Text(verbatim: conflicts.joined(separator: ", ")).textSelection(.enabled)
                }
            }
        }
    }

    private func packRow(_ pack: DictionaryTermPack, builtIn: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle(isOn: Binding(get: { pack.enabled }, set: { enabled in
                    do {
                        try update { $0.setPackEnabled(pack.id, enabled: enabled) }
                        packError = nil
                    } catch { packError = error.localizedDescription }
                })) { Text(verbatim: pack.name) }
                .accessibilityLabel("Enable pack \(pack.name)")
                .accessibilityIdentifier("dictionary.pack.\(pack.id.uuidString).enable")
                Spacer()
                Button("Preview") { packPreview = pack }
                    .accessibilityLabel("Preview pack \(pack.name)")
                    .accessibilityIdentifier("dictionary.pack.\(pack.id.uuidString).preview")
                if !builtIn {
                    Button("Export JSON…") {
                        if let document = library.packDocument(pack.id) { export(document, filename: pack.name) }
                    }.accessibilityLabel("Export pack \(pack.name) as JSON")
                    removeButton("Remove pack \(pack.name)") { try? update { $0.removePack(pack.id) } }
                }
            }
            PackEntryCount(words: pack.words.count, corrections: pack.corrections.count)
                .foregroundStyle(.secondary)
        }
    }

    private var transferSection: some View {
        Section("Dictionary Files") {
            HStack {
                Button("Import Syllaroute JSON…", action: openFile)
                Button("Export Personal Dictionary…") { export(library.personalDocument, filename: "Syllaroute Dictionary") }
            }
            Text("Backups include only approved words and corrections, not dictation or test results.")
                .foregroundStyle(.secondary)
            if let fileError { Text(verbatim: fileError).foregroundStyle(.red) }
        }
    }

    private func transcriptRow(_ label: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline.weight(.semibold))
            Text(verbatim: text.isEmpty ? "No text" : text).textSelection(.enabled)
        }
    }

    private func removeButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(role: .destructive, action: action) { Image(systemName: "trash") }
            .accessibilityLabel(label)
            .help(label)
    }

    private func update(_ change: (inout DictionaryLibrary) throws -> Void) throws {
        var candidate = library
        try change(&candidate)
        library = candidate
        // The host can reject a failed disk write; don't dismiss a review as though it succeeded.
        guard library == candidate else { throw CocoaError(.fileWriteUnknown) }
    }

    private func addWord() {
        do {
            try update { try $0.addWord(word) }
            word = ""
            wordError = nil
        } catch { wordError = error.localizedDescription }
    }

    private func edit(from: String = "", to: String = "", previous: DictionaryCorrection? = nil) {
        testArmed = false
        editor = .init(from: from, to: to, previous: previous)
    }

    private func openFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        showPanel(panel) { preview = try DictionaryDocument.read(from: $0) }
    }

    private func export(_ document: DictionaryDocument, filename: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = filename.replacingOccurrences(of: "/", with: "-") + ".json"
        showPanel(panel) { try document.write(to: $0) }
    }

    private func showPanel(_ panel: NSSavePanel, select: @escaping (URL) throws -> Void) {
        testArmed = false
        fileError = nil
        panel.allowedContentTypes = [.json]
        let complete: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do { try select(url) }
            catch { fileError = error.localizedDescription }
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: complete)
        } else {
            panel.begin(completionHandler: complete)
        }
    }
}

private struct CorrectionDraft: Identifiable {
    let id = UUID()
    var from: String
    var to: String
    let previous: DictionaryCorrection?
}

private struct CorrectionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: CorrectionDraft
    let approve: (String, String) throws -> Void
    @State private var error: String?
    @FocusState private var focusedField: Field?

    private enum Field: Hashable { case before, after }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(draft.previous == nil ? "Review Correction" : "Edit Correction").font(.headline)
            Text("Keep only the phrase you want replaced. Neither field is saved until you approve it.")
                .foregroundStyle(.secondary)
            phraseEditor("Before", text: $draft.from, field: .before)
            phraseEditor("After", text: $draft.to, field: .after)
            if let error { Text(verbatim: error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save Correction") {
                    do { try approve(draft.from, draft.to); dismiss() }
                    catch { self.error = error.localizedDescription }
                }
                .disabled((try? DictionaryValidation.correction(.init(from: draft.from, to: draft.to))) == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .task { focusedField = draft.from.isEmpty ? .before : .after }
    }

    private func phraseEditor(_ label: String, text: Binding<String>, field: Field) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
            TextEditor(text: text)
                .focused($focusedField, equals: field)
                .font(.body)
                .accessibilityLabel(label)
                .accessibilityIdentifier("correction.\(label.lowercased())")
                .frame(height: 65)
                .border(Color.secondary.opacity(0.3))
        }
    }
}

private struct ImportPreview: View {
    @Environment(\.dismiss) private var dismiss
    let document: DictionaryDocument
    let replacesPack: Bool
    let approve: () throws -> Void
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Text(explanation).foregroundStyle(.secondary)
            PackEntryCount(words: document.words.count, corrections: document.corrections.count)
            PackContents(words: document.words, corrections: document.corrections)
            if let error { Text(verbatim: error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(actionLabel) {
                    do { try approve(); dismiss() }
                    catch { self.error = error.localizedDescription }
                }
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private var title: String {
        switch document {
        case .personal: "Preview Personal Dictionary"
        case .pack(let pack): pack.name
        }
    }

    private var explanation: String {
        switch document {
        case .personal: "Restore replaces your personal words and corrections. Your term packs stay as they are."
        case .pack: replacesPack ? "This replaces the pack with the same ID and turns it off." : "This pack will be imported turned off. Enable it in Imported Packs when you’re ready."
        }
    }

    private var actionLabel: String {
        switch document {
        case .personal: "Restore Personal Dictionary"
        case .pack: replacesPack ? "Replace Pack (Off)" : "Import Pack (Off)"
        }
    }
}

private struct PackPreview: View {
    @Environment(\.dismiss) private var dismiss
    let pack: DictionaryTermPack

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: pack.name).font(.headline)
            PackEntryCount(words: pack.words.count, corrections: pack.corrections.count)
            PackContents(words: pack.words, corrections: pack.corrections)
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

private struct PackEntryCount: View {
    let words: Int
    let corrections: Int

    var body: some View {
        Text("\(words) words · \(corrections) corrections")
    }
}

private struct PackContents: View {
    let words: [String]
    let corrections: [DictionaryCorrection]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(words, id: \.self) { Text(verbatim: $0) }
                ForEach(corrections, id: \.from) { correctionLabel($0) }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 180)
    }
}

private func correctionLabel(_ correction: DictionaryCorrection) -> some View {
    LabeledContent {
        Text(verbatim: correction.to)
    } label: {
        Text(verbatim: correction.from)
    }
    .accessibilityLabel("Replace \(correction.from) with \(correction.to)")
}
