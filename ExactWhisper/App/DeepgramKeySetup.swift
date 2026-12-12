import SwiftUI

struct DeepgramKeySetup: View {
    let controller: DictationController
    let connection: EngineConnection
    let feedback: (PageFeedback) -> Void

    @State private var key = ""
    @State private var editing = false
    @State private var confirmingRemoval = false

    private var hasKey: Bool { connection.tokenReference != nil }
    private var canEdit: Bool { !controller.busy && !controller.transcribingFile && !controller.updatingCatalogPlugin }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Deepgram API key").font(.headline).accessibilityAddTraits(.isHeader)
            if !hasKey || editing {
                if !hasKey {
                    Text("Add a key before choosing Deepgram in a workflow. The key stays in your Mac’s Keychain.")
                        .font(.callout).foregroundStyle(.secondary)
                    Link("Get a Deepgram API Key", destination: URL(string: "https://console.deepgram.com/")!)
                }
                SecureField("API key", text: $key).textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("deepgram.key")
                HStack {
                    Button("Save API Key") { save(key) }.buttonStyle(.borderedProminent)
                        .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("deepgram.saveKey")
                    if editing { Button("Cancel") { clearInput() } }
                }
            } else {
                Label("API key saved on this Mac", systemImage: "key")
                    .accessibilityIdentifier("deepgram.keySaved")
                HStack {
                    Button("Replace API Key…") { editing = true }
                    Button("Remove API Key…", role: .destructive) { confirmingRemoval = true }
                        .confirmationDialog("Remove the Deepgram API key?", isPresented: $confirmingRemoval) {
                            Button("Remove API Key", role: .destructive) { save(nil) }
                        } message: {
                            Text("Your workflows keep their settings, but Deepgram won’t work until you add a key again.")
                        }
                }
            }
        }
        .disabled(!canEdit)
    }

    private func save(_ value: String?) {
        do {
            try controller.saveDeepgramKey(value, connection: connection)
            clearInput()
            feedback(value == nil ? .success("API key removed.") : .success("API key saved."))
        } catch {
            feedback(.error(error.localizedDescription))
        }
    }

    private func clearInput() {
        key = ""
        editing = false
    }
}
