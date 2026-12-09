import SwiftUI

struct OfficialModelSetup: View {
    let controller: DictationController
    let connection: EngineConnection
    let readiness: ModelReadiness
    @State private var removal = false

    var body: some View {
        if let model = connection.officialPlugin?.model {
            let selection = ModelReadiness.Selection(choice: .init(connectionID: connection.id, model: model), language: nil)
            let status = readiness.status(selection)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    ModelStatusLabel(status: status)
                    Spacer()
                    ModelDownloadAction(controller: controller, readiness: readiness, selection: selection)
                    if let action = readiness.removalTitle(selection) {
                        Button(action, role: .destructive) { removal = true }
                            .disabled(controller.busy || controller.changingModelStorage)
                            .accessibilityIdentifier("officialModel.remove.\(model)")
                    }
                }
                ModelTransferDetails(status: status)
                Text("The model downloads separately. Dictation stays on this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .task(id: selection) { await readiness.watch([selection], controller: controller) }
            .sheet(isPresented: $removal) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Remove model download?").font(.title2.weight(.semibold))
                    Text("This frees model storage without uninstalling \(connection.name). Workflows keep their model choice and need a new download to use it.")
                    HStack {
                        Spacer()
                        Button("Cancel", role: .cancel) { removal = false }.keyboardShortcut(.cancelAction)
                        Button("Remove Download", role: .destructive) {
                            removal = false
                            Task {
                                do { try await readiness.remove(selection, controller: controller) }
                                catch { controller.settingsMessage = error.localizedDescription }
                            }
                        }.accessibilityIdentifier("officialModel.confirmRemove")
                    }
                }.padding(24).frame(width: 440)
            }
        }
    }
}

struct OfficialConnectionsView: View {
    let controller: DictationController
    let plugin: EngineConnection
    @State private var sheet: Sheet?

    private enum Sheet: Identifiable {
        case edit(EngineConnection?)
        case move(EngineConnection)
        case remove(EngineConnection)
        var id: String {
            switch self {
            case .edit(let connection): "edit-\(connection?.id.uuidString ?? "new")"
            case .move(let connection): "move-\(connection.id)"
            case .remove(let connection): "remove-\(connection.id)"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Connections").font(.headline)
            if controller.connectorProfiles.isEmpty {
                Text("Add a server that supports OpenAI-compatible audio transcription.").foregroundStyle(.secondary)
            }
            ForEach(controller.connectorProfiles) { profile in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(profile.name).fontWeight(.medium)
                        Text(profile.destination ?? "No destination").textSelection(.enabled)
                        Text(profile.models.joined(separator: ", "))
                    }.font(.callout)
                    Spacer()
                    Button("Edit…") { sheet = .edit(profile) }.accessibilityLabel("Edit \(profile.name)")
                        .accessibilityIdentifier("connector.edit.\(profile.id)")
                    Button("Remove…", role: .destructive) { sheet = .remove(profile) }
                        .accessibilityLabel("Remove \(profile.name)")
                }
            }
            ForEach(controller.settings.connections.filter { $0.kind == .api }) { legacy in
                HStack {
                    Text("Move \(legacy.name) from Custom Connections")
                    Spacer()
                    Button("Move…") { sheet = .move(legacy) }.accessibilityLabel("Move \(legacy.name)")
                        .accessibilityIdentifier("connector.move.\(legacy.id)")
                }
            }
            Button("Add Connection…", systemImage: "plus") { sheet = .edit(nil) }
                .accessibilityIdentifier("connector.add")
        }
        .sheet(item: $sheet) { action in
            switch action {
            case .edit(let profile): ConnectorEditor(controller: controller, profile: profile)
            case .move(let legacy):
                confirmation(title: "Move \(legacy.name)?", message: "Use OpenAI Compatible for this connection. The address, model, saved key, workflows and audio approvals stay the same.",
                             action: "Move Connection") {
                    do { try controller.moveToCompatible(legacy) }
                    catch { controller.settingsMessage = error.localizedDescription }
                }
            case .remove(let profile):
                confirmation(title: "Remove \(profile.name)?", message: "This removes the connection and its API key. Workflows keep their choices but can’t use this connection.",
                             action: "Remove Connection", destructive: true) {
                    controller.removeConnection(profile)
                }
            }
        }
    }

    private func confirmation(title: String, message: String, action: String, destructive: Bool = false,
                              perform: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.weight(.semibold))
            Text(message)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { sheet = nil }.keyboardShortcut(.cancelAction)
                Button(action, role: destructive ? .destructive : nil) { sheet = nil; perform() }
                    .disabled(controller.busy)
            }
        }.padding(24).frame(width: 440)
    }
}

private struct ConnectorEditor: View {
    @Environment(\.dismiss) private var dismiss
    let controller: DictationController
    let profile: EngineConnection?
    @State private var name: String
    @State private var endpoint: String
    @State private var models: String
    @State private var key = ""
    @State private var clearKey = false
    @State private var confirmingModelRemoval = false
    @State private var message: String?

    init(controller: DictationController, profile: EngineConnection?) {
        self.controller = controller
        self.profile = profile
        _name = State(initialValue: profile?.name ?? "")
        _endpoint = State(initialValue: profile?.endpoint ?? "")
        _models = State(initialValue: profile?.models.joined(separator: "\n") ?? "")
    }

    private var modelIDs: [String] {
        models.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private var removesUsedModel: Bool {
        guard let id = profile?.id else { return false }
        return controller.settings.shortcuts.contains { workflow in
            [workflow.primary, workflow.backup].compactMap { $0 }.contains { $0.connectionID == id && !modelIDs.contains($0.model) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(profile == nil ? "Add OpenAI Compatible Connection" : "Edit OpenAI Compatible Connection")
                .font(.title2.weight(.semibold))
            Form {
                TextField("Name", text: $name).accessibilityIdentifier("connector.name")
                TextField("Transcription URL", text: $endpoint, prompt: Text("https://server.example/v1/audio/transcriptions"))
                    .accessibilityIdentifier("connector.endpoint")
                TextField("Model IDs, one per line", text: $models, axis: .vertical).lineLimit(3...6)
                    .accessibilityIdentifier("connector.models")
                SecureField("API key (optional)", text: $key).disabled(clearKey).accessibilityIdentifier("connector.key")
                if profile?.tokenReference != nil { Toggle("Remove saved API key", isOn: $clearKey) }
            }
            Text("Add speech model IDs as your server lists them. A saved key stays in Keychain and won’t be reused at a different address.")
                .foregroundStyle(.secondary).font(.callout)
            if let message { Text(message).foregroundStyle(.red) }
            if confirmingModelRemoval {
                Label("Some workflows use a model you’re removing. Their choices won’t change, but that model won’t be available.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(confirmingModelRemoval ? "Save and Remove Models" : "Save Connection") {
                    if removesUsedModel && !confirmingModelRemoval { confirmingModelRemoval = true; return }
                    do {
                        try controller.saveConnector(id: profile?.id, name: name, endpoint: endpoint, models: modelIDs,
                                                     key: key, clearKey: clearKey)
                        dismiss()
                    } catch { message = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(controller.busy).accessibilityIdentifier("connector.save")
            }
        }.padding(24).frame(width: 535)
            .onChange(of: models) { _, _ in confirmingModelRemoval = false }
    }
}
