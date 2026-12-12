import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DictionarySettingsView: View {
    @Binding var library: DictionaryLibrary
    @State private var search = ""
    @State private var editor: ReplacementDraft?
    @State private var preview: DictionaryDocument?
    @State private var deleting: DictionaryCorrection?
    @State private var feedback: PageFeedback?

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = query.isEmpty ? library.corrections : library.corrections.filter {
            $0.from.localizedCaseInsensitiveContains(query) || $0.to.localizedCaseInsensitiveContains(query)
        }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SettingsHeading(title: "Dictionary", notice: feedback.map { message in
                    PageNotice(feedback: message) { feedback = nil }
                }, identifier: "dictionary.message")
                Button("Add Word", systemImage: "plus") { editor = .init() }.buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("dictionary.add")
                Menu {
                    Button("Import…", action: openFile)
                    Button("Export…", action: export)
                } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Dictionary actions")
            }
            if library.corrections.isEmpty {
                Text("Add a wrong word and what it should be replaced with.").foregroundStyle(.secondary)
                Spacer()
            } else {
                TextField("Search dictionary", text: $search).accessibilityIdentifier("dictionary.search")
                if matches.isEmpty {
                    Text("No matches").foregroundStyle(.secondary)
                    Spacer()
                } else {
                    List(matches, id: \.from) { entry in
                        HStack {
                            Button { editor = .init(from: entry.from, to: entry.to, previous: entry) } label: {
                                HStack {
                                    Text(verbatim: entry.from).foregroundStyle(.secondary)
                                    Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
                                    Text(verbatim: entry.to).fontWeight(.medium)
                                    Spacer()
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel("Edit replacement: \(entry.from) to \(entry.to)")
                            Button { deleting = entry } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless).accessibilityLabel("Delete replacement for \(entry.from)")
                        }.padding(.vertical, 3)
                    }.listStyle(.plain)
                }
            }
        }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .sheet(item: $editor) { draft in
                ReplacementEditor(draft: draft) { from, to in
                    try update { _ = try $0.saveCorrection(from: from, to: to, editing: draft.previous) }
                    feedback = .success("Replacement saved.")
                }
            }
            .sheet(item: $preview) { document in
                ImportPreview(document: document, changed: library.changedExistingVariants(document)) { replacing in
                    try update { try $0.importDocument(document, replacing: replacing) }
                    feedback = .success("Dictionary imported.")
                }
            }
            .confirmationDialog("Delete this replacement?", isPresented: Binding(get: { deleting != nil },
                set: { if !$0 { deleting = nil } }), presenting: deleting) { entry in
                Button("Delete Replacement", role: .destructive) {
                    do {
                        try update { $0.removeCorrection(entry) }
                        feedback = .success("Replacement deleted.")
                    } catch { feedback = .error(error.localizedDescription) }
                }
            }
    }

    private func update(_ change: (inout DictionaryLibrary) throws -> Void) throws {
        var copy = library
        try change(&copy)
        library = copy
        guard library == copy else { throw CocoaError(.fileWriteUnknown) }
    }

    private func openFile() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        showPanel(panel) { preview = try DictionaryDocument.read(from: $0) }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "ExactWhisper Dictionary.json"
        showPanel(panel) {
            try library.exportDocument.write(to: $0)
            feedback = .success("Dictionary exported.")
        }
    }

    private func showPanel(_ panel: NSSavePanel, select: @escaping (URL) throws -> Void) {
        feedback = nil
        panel.allowedContentTypes = [.json]
        let complete: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do { try select(url) }
            catch { feedback = .error(error.localizedDescription) }
        }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: complete) }
        else { panel.begin(completionHandler: complete) }
    }
}

private struct ReplacementDraft: Identifiable {
    let id = UUID()
    var from = ""
    var to = ""
    var previous: DictionaryCorrection?
}

private struct ReplacementEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: ReplacementDraft
    let save: (String, String) throws -> Void
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(draft.previous == nil ? "Add Word" : "Edit Word").font(.title2.weight(.semibold))
            Grid(alignment: .leading, verticalSpacing: 10) {
                GridRow {
                    Text("Wrong word")
                    TextField("What the engine heard", text: $draft.from).focused($focused)
                        .accessibilityLabel("Wrong word").accessibilityIdentifier("dictionary.from")
                }
                GridRow {
                    Text("Correct word")
                    TextField("What it should write", text: $draft.to)
                        .accessibilityLabel("Correct word").accessibilityIdentifier("dictionary.to")
                }
            }
            if let error { Text(verbatim: error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save Word") {
                    do { try save(draft.from, draft.to); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
                    .disabled([draft.from, draft.to].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            }
        }.padding(20).frame(width: 435).task { focused = true }
    }
}

private struct ImportPreview: View {
    @Environment(\.dismiss) private var dismiss
    let document: DictionaryDocument
    let changed: Int
    let approve: (Bool) throws -> Void
    @State private var replace = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import Dictionary").font(.title2.weight(.semibold))
            Text("\(document.corrections.count.formatted()) replacements")
            if document.reassignedVariants > 0 {
                Text("\(document.reassignedVariants) wrong words had more than one correction. The last entry in the file wins.")
            }
            if document.ignoredWords > 0 {
                Text("\(document.ignoredWords) standalone words were skipped because they have no replacement.")
            }
            if changed > 0, !replace { Text("\(changed) existing replacements will be updated.") }
            Toggle("Replace my existing dictionary", isOn: $replace)
            if let error { Text(verbatim: error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(replace ? "Replace Dictionary" : "Import", role: replace ? .destructive : nil) {
                    do { try approve(replace); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.disabled(document.corrections.isEmpty)
            }
        }.padding(20).frame(width: 440)
    }
}
