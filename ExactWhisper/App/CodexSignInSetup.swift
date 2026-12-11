import AppKit
import SwiftUI

struct CodexSignInSetup: View {
    let controller: DictationController
    let connection: EngineConnection

    @State private var found: Bool?
    @State private var checkID = 0
    @State private var folderError: String?

    private var customFolder: String? { connection.pluginSettings?[CodexSignIn.folderKey] }
    private var check: Check { Check(folder: customFolder, id: checkID) }
    private struct Check: Equatable {
        let folder: String?
        let id: Int
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Codex sign-in").font(.headline).accessibilityAddTraits(.isHeader)
            switch found {
            case true?:
                Label {
                    Text("Codex sign-in found")
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                .accessibilityIdentifier("codex.signIn.found")
            case false?:
                Text("No compatible Codex sign-in found on this Mac")
                    .accessibilityIdentifier("codex.signIn.missing")
                Text("Sign in to Codex with ChatGPT using file storage. Keychain-only sign-ins won’t work.")
                    .font(.callout).foregroundStyle(.secondary)
                Link("View Sign-In Steps", destination: URL(string: "https://developers.openai.com/codex/auth")!)
            case nil:
                Text("Checking for a Codex sign-in…").foregroundStyle(.secondary)
            }
            if let customFolder {
                Text(customFolder)
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("codex.signIn.folder")
            }
            HStack {
                Button("Change Sign-In Folder…", action: chooseFolder)
                    .accessibilityIdentifier("codex.signIn.chooseFolder")
                if customFolder != nil {
                    Button("Use Default Folder") { saveFolder(nil) }
                        .accessibilityIdentifier("codex.signIn.useDefault")
                }
            }
            .controlSize(.small)
            if let folderError { Text(folderError).font(.callout).foregroundStyle(.red) }
        }
        .task(id: check) { [check] in
            let folder = check.folder
            let result = await Task.detached(priority: .utility) { CodexSignIn.isAvailable(folder: folder) }.value
            guard !Task.isCancelled else { return }
            found = result
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            checkID += 1
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose Codex Sign-In Folder"
        panel.prompt = "Choose"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = customFolder.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? CodexSignIn.defaultFolder
        let complete: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let folder = panel.url else { return }
            self.saveFolder(folder.path)
        }
        guard let window = NSApp.keyWindow else { return }
        panel.beginSheetModal(for: window, completionHandler: complete)
    }

    private func saveFolder(_ folder: String?) {
        do {
            try controller.savePluginSettings(folder.map { [CodexSignIn.folderKey: $0] } ?? [:], connection: connection)
            folderError = nil
            found = nil
            checkID += 1
        } catch {
            folderError = "Couldn’t use this folder. Choose another folder or use the default."
        }
    }
}
