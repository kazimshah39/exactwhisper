import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable var controller: DictationController
    @Bindable var permissions: PermissionsSetup
    @State private var page: SectionName = .workflows
    @State private var settingsVisible = true
    @State private var readiness = ModelReadiness()
    @State private var pluginStore = PluginStoreState()

    private var enabledSelections: Set<ModelReadiness.Selection> {
        Set(controller.settings.shortcuts.filter(\.enabled).flatMap(\.modelSelections))
    }
    @State private var editor: DictationShortcut?
    @State private var recoveryEditor: RecoverySelection?
    @State private var appleLanguage: String? = "en-US"

    private struct RecoverySelection: Identifiable {
        let take: RecoveryTake
        let choice: ModelChoice
        var id: UUID { take.id }
    }

    private enum SectionName: String, CaseIterable, Identifiable {
        case general = "General", workflows = "Workflows", engines = "Engines", plugins = "Plugins", dictionary = "Dictionary", recovery = "Recovery"
        var id: Self { self }
        var icon: String {
            switch self {
            case .general: "gearshape"
            case .workflows: "point.3.connected.trianglepath.dotted"
            case .engines: "waveform"
            case .plugins: "puzzlepiece.extension"
            case .dictionary: "text.book.closed"
            case .recovery: "arrow.counterclockwise.circle"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                if let message = controller.settingsMessage {
                    HStack {
                        Label(message, systemImage: "info.circle").foregroundStyle(.secondary)
                        Spacer()
                        Button("Dismiss") { controller.settingsMessage = nil }.controlSize(.small)
                    }.padding(12)
                    Divider()
                }
                Group {
                    switch page {
                    case .general: general
                    case .workflows: workflows
                    case .engines: engines
                    case .plugins: PluginsSettingsView(controller: controller, readiness: readiness, store: pluginStore)
                    case .dictionary:
                        DictionarySettingsView(library: Binding(get: { controller.settings.dictionary }, set: { library in
                            controller.update { $0.dictionary = library }
                        }))
                    case .recovery: recovery
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sheet(item: $editor) { shortcut in
            WorkflowEditor(controller: controller, readiness: readiness, pluginStore: pluginStore, shortcut: shortcut)
        }
        .sheet(item: $recoveryEditor) { selection in
            RecoveryEnginePicker(controller: controller, take: selection.take, choice: selection.choice)
        }
        .sheet(isPresented: $permissions.presented) {
            PermissionsSetupView(setup: permissions, busy: controller.busy)
        }
        .onChange(of: controller.settings.shortcuts) { _, _ in permissions.refresh() }
        .onChange(of: controller.settings.pasteLastKey) { _, _ in permissions.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            if (notification.object as? NSWindow)?.identifier?.rawValue == "ExactWhisper.Settings" { settingsVisible = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
            if (notification.object as? NSWindow)?.identifier?.rawValue == "ExactWhisper.Settings" { settingsVisible = true }
        }
        .task(id: settingsVisible && page == .workflows ? enabledSelections : []) {
            guard settingsVisible && page == .workflows else { return }
            if settingsVisible && (page == .engines || page == .workflows) {
                await readiness.watch(enabledSelections, controller: controller)
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Image("EWaveMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 15, height: 15)
                    .accessibilityHidden(true)
                Text("ExactWhisper")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                    .accessibilityAddTraits(.isHeader)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.bottom, 14)
            ForEach(SectionName.allCases) { section in
                Button {
                    page = section
                    if section == .recovery { controller.refreshRecovery() }
                } label: {
                    HStack {
                        Label(section.rawValue, systemImage: section.icon)
                        Spacer()
                        if section == .recovery, !controller.recovery.isEmpty {
                            Text(controller.recovery.count, format: .number).monospacedDigit()
                        }
                    }.padding(.horizontal, 10).padding(.vertical, 8).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.rawValue)
                .accessibilityIdentifier("settings.section.\(section.rawValue.lowercased())")
                .background(page == section ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 7))
                .accessibilityAddTraits(page == section ? .isSelected : [])
            }
            Spacer()
            Button("Quit ExactWhisper") { NSApp.terminate(nil) }.padding(.horizontal, 10)
        }.padding(12).frame(width: 168).background(.bar)
    }

    private var workflows: some View {
        Form {
            Section {
                ForEach(controller.settings.shortcuts) { item in
                    HStack {
                        Toggle(item.name, isOn: Binding(get: { item.enabled }, set: { active in
                            if active { enable(item) }
                            else { setEnabled(false, id: item.id) }
                        })).toggleStyle(.switch).labelsHidden().accessibilityLabel(item.name)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name).fontWeight(.medium)
                            Text(controller.choiceName(item.primary))
                                .font(.caption).foregroundStyle(.secondary)
                            if item.enabled && controller.needsUploadApproval(item) {
                                Label("Finish setup to use this shortcut", systemImage: "exclamationmark.circle")
                                    .font(.caption).foregroundStyle(.secondary)
                            } else if item.enabled {
                                WorkflowModelWarning(workflow: item, readiness: readiness)
                            }
                            if let problem = controller.problems[item.id] {
                                Text(problem).font(.caption).foregroundStyle(.red)
                            }
                        }
                        Spacer()
                        Text(item.key?.label ?? "No shortcut").monospaced().foregroundStyle(.secondary)
                        Button(controller.needsUploadApproval(item) ? "Finish Setup…" : "Edit…") { editor = item }
                            .accessibilityLabel("Edit \(item.name)")
                            .accessibilityIdentifier("shortcut.edit.\(item.id.uuidString)")
                    }.padding(.vertical, 4)
                }
                Button("New Workflow", systemImage: "plus") { editor = DictationShortcut() }
            } header: { Text("Dictation shortcuts") }
            if let notice = controller.notice, let engine = notice.engine, notice.phase != .message {
                Section("Current dictation") { LabeledContent(notice.label, value: engine) }
            }
        }.formStyle(.grouped)
    }

    private var general: some View {
        Form {
            Section("Dictation controls") {
                Toggle("Escape cancels dictation", isOn: Binding(get: { controller.settings.escapeCancelsDictation ?? true }, set: { active in
                    controller.update { $0.escapeCancelsDictation = active }
                })).accessibilityIdentifier("general.escapeCancelsDictation")
            }
            Section("Paste Last Dictation") {
                LabeledContent("Shortcut") {
                    ShortcutRecorder(key: Binding(get: { controller.settings.pasteLastKey }, set: { value in
                        controller.update { $0.pasteLastKey = value }
                    }), controller: controller)
                }
                if let problem = controller.problems[DictationController.pasteKeyID] { Text(problem).foregroundStyle(.red) }
                Text("Pastes your most recent result at the current cursor without recording again.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Copy Last Dictation", action: controller.copyLast).disabled(controller.lastResult == nil)
            }
            Section("Permissions") {
                Button(permissions.reviewTitle, action: permissions.open)
                    .accessibilityIdentifier("general.permissions")
            }
        }.formStyle(.grouped)
    }

    private func setEnabled(_ enabled: Bool, id: UUID) {
        controller.update { state in
            guard let index = state.shortcuts.firstIndex(where: { $0.id == id }) else { return }
            state.shortcuts[index].enabled = enabled
        }
    }

    private func enable(_ item: DictationShortcut) {
        Task {
            let ready = await readiness.verifyForEnablement(.init(choice: item.primary, language: item.language), controller: controller)
            guard controller.settings.shortcuts.contains(item), editor == nil else { return }
            if ready && !controller.needsUploadApproval(item) &&
                !hasShortcutConflict(item.key, id: item.id, settings: controller.settings) {
                setEnabled(true, id: item.id)
            }
            else {
                var draft = item
                draft.enabled = true
                editor = draft
            }
        }
    }

    private var engines: some View {
        Form {
            let choices = controller.choices()
            Section("Apple Speech") {
                LanguagePicker(language: $appleLanguage).accessibilityIdentifier("engines.language.apple")
                ForEach(choices.filter { $0.connectionID == EngineConnection.apple.id }, id: \.self) { choice in
                    EngineModelRow(controller: controller, readiness: readiness, choice: choice, visible: settingsVisible, language: appleLanguage)
                }
            }
            if readiness.legacyWhisperDownloadExists {
                Section("Legacy model storage") {
                    EngineModelRow(controller: controller, readiness: readiness, choice: .whisper, visible: settingsVisible, language: nil)
                }
            }
            let added = choices.filter { controller.engine(for: $0)?.isLocalModel == false }
            if !added.isEmpty {
                Section("Added engines") {
                    ForEach(added, id: \.self) { choice in
                        if let connection = controller.engine(for: choice) {
                            AddedEngineRow(choice: choice, connection: connection, controller: controller, readiness: readiness)
                        }
                    }
                }
            }
        }.formStyle(.grouped)
            .task(id: settingsVisible) { if settingsVisible { await readiness.watchStorage() } }
    }

    private var recovery: some View {
        Form {
            Section {
                if controller.recovery.isEmpty {
                    Text("No failed recordings.").foregroundStyle(.secondary)
                }
                ForEach(controller.recovery) { take in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(controller.engine(for: take.shortcut.primary)?.label(take.shortcut.primary.model) ?? take.routeName)
                            .fontWeight(.medium)
                        HStack {
                            Text(take.createdAt.formatted(date: .abbreviated, time: .shortened))
                            Text("Expires \(take.expiresAt.formatted(date: .abbreviated, time: .shortened))")
                        }.font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button("Retry") {
                                if controller.canRetryOriginal(take) { controller.retry(take) }
                                else {
                                    let original = take.shortcut.primary
                                    recoveryEditor = .init(take: take, choice: controller.engine(for: original) == nil ? .apple : original)
                                }
                            }.accessibilityIdentifier("recovery.retry.\(take.id.uuidString)")
                            Button("Choose Engine…") { recoveryEditor = .init(take: take, choice: .apple) }
                            Spacer()
                            Button("Discard", role: .destructive) { controller.discard(take) }
                        }.disabled(controller.busy)
                    }.padding(.vertical, 4)
                }
            } header: { Text("Saved recordings") } footer: {
                if !controller.recovery.isEmpty {
                    Text("Saved recordings stay on this Mac for up to 24 hours. Retrying does not paste the result.")
                }
            }
            if controller.lastResult != nil {
                Section("Last result") { Button("Copy Last Dictation", action: controller.copyLast) }
            }
        }.formStyle(.grouped)
    }
}

struct LanguagePicker: View {
    @Binding var language: String?
    var model: OfficialLocalModel? = nil

    private static let standard = ["en": "en-US", "fr": "fr-FR", "tr": "tr-TR"]
    private var choices: [String] {
        (model?.languageCodes ?? ["en", "fr", "tr"]).map { Self.standard[$0] ?? $0 }
            .sorted { label($0).localizedStandardCompare(label($1)) == .orderedAscending }
    }

    private func label(_ value: String) -> String {
        let code = String(value.prefix { $0 != "-" && $0 != "_" })
        return Locale.current.localizedString(forLanguageCode: code) ?? value
    }

    var body: some View {
        let tags = choices
        Picker("Language", selection: $language) {
            if model?.requiresLanguage != true || language == nil {
                Text(model?.requiresLanguage == true ? "Choose a language" : "Automatic / System").tag(String?.none)
            }
            if let language, !tags.contains(language) {
                Text(model?.supports(language: language) == false ? "\(label(language)) (not supported)" : label(language))
                    .tag(Optional(language))
            }
            ForEach(tags, id: \.self) { tag in Text(label(tag)).tag(Optional(tag)) }
        }
    }
}

private struct WorkflowEditor: View {
    @Environment(\.dismiss) private var dismiss
    let controller: DictationController
    let readiness: ModelReadiness
    let pluginStore: PluginStoreState
    @State var shortcut: DictationShortcut
    @State private var showingPlugins = false
    @State private var message: String?
    @State private var confirmingRemoval = false
    @State private var verifying = false
    @State private var advanced = false

    private var primarySelection: ModelReadiness.Selection { .init(choice: shortcut.primary, language: shortcut.language) }
    private var primaryStatus: ModelStatus { readiness.status(primarySelection) }
    private var canEnable: Bool { primaryStatus.allowsWorkflowEnablement }
    private var pendingApproval: RemotePermission? {
        guard shortcut.enabled, controller.needsUploadApproval(shortcut) else { return nil }
        return controller.remoteApproval(for: shortcut.primary)
    }

    var body: some View {
        let approval = pendingApproval
        let choices = controller.choices()
        let downloads = Set(choices.compactMap(downloadSelection))
        let available = choices.filter { choice in
            guard let selection = downloadSelection(choice) else { return true }
            return readiness.status(selection).isReadyOffline
        }
        VStack(spacing: 0) {
            Form {
                Section("Workflow") {
                    TextField("Name", text: $shortcut.name)
                    LabeledContent("Shortcut") { ShortcutRecorder(key: $shortcut.key, controller: controller) }
                    Picker("Engine", selection: $shortcut.primary) {
                        if !available.contains(shortcut.primary) {
                            Text(retainedChoiceName(shortcut.primary)).tag(shortcut.primary)
                        }
                        ForEach(available, id: \.self) { choice in Text(controller.choiceName(choice)).tag(choice) }
                    }.accessibilityIdentifier("workflow.primary").onChange(of: shortcut.primary) { _, current in
                        shortcut.primaryPermission = nil
                        if shortcut.backup == current { shortcut.backup = nil; shortcut.backupPermission = nil }
                    }
                    Button("Get More Models…") { showPlugins(hasLocalPlugins: !downloads.isEmpty) }
                        .buttonStyle(.link).accessibilityIdentifier("workflow.moreModels")
                    LanguagePicker(language: $shortcut.language,
                                   model: controller.engine(for: shortcut.primary)?.officialPlugin?.localModel(shortcut.primary.model))
                        .accessibilityIdentifier("workflow.language")
                    if !canEnable && primaryStatus != .checking {
                        ModelSetupStatus(controller: controller, readiness: readiness, selection: primarySelection)
                    }
                    if !shortcut.enabled || controller.settings.shortcuts.contains(where: { $0.id == shortcut.id && !$0.enabled }) {
                        Toggle("Enable workflow", isOn: $shortcut.enabled)
                            .accessibilityIdentifier("workflow.enable").disabled(!canEnable && !shortcut.enabled)
                    }
                }
                Section {
                    DisclosureGroup("More Options", isExpanded: $advanced) { advancedOptions(available) }
                        .accessibilityIdentifier("workflow.advanced")
                }
            }.formStyle(.grouped).disabled(verifying)
            if let message { Text(message).foregroundStyle(.red).padding(.horizontal).padding(.bottom, 4) }
            if let approval {
                AudioDestinationNote(destination: approval.destination, scope: "Saving allows this shortcut to send recordings to:")
                    .accessibilityIdentifier("workflow.uploadNotice")
                    .padding(.horizontal, 16).padding(.bottom, 10)
            }
            Divider()
            HStack {
                if controller.settings.shortcuts.contains(where: { $0.id == shortcut.id }) {
                    Button("Remove Workflow", role: .destructive) { confirmingRemoval = true }
                        .confirmationDialog("Remove this workflow?", isPresented: $confirmingRemoval) {
                            Button("Remove", role: .destructive) {
                                controller.update { $0.shortcuts.removeAll { $0.id == shortcut.id } }
                                dismiss()
                            }
                        }
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                if canEnable || !shortcut.enabled || primaryStatus == .checking || verifying {
                    Button("Save Workflow") { saveWorkflow(approval: approval) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(approval == nil ? .defaultAction : nil)
                        .disabled(shortcut.enabled && primaryStatus == .checking)
                        .accessibilityIdentifier("workflow.save")
                } else {
                    Button("Save Disabled") { save(enabled: false) }
                }
            }.padding(14).disabled(verifying)
        }.frame(width: 555, height: advanced ? 550 : 375).interactiveDismissDisabled(verifying)
            .task(id: shortcut.modelSelections) { await readiness.watch(shortcut.modelSelections, controller: controller) }
            .task(id: downloads) { await readiness.watch(downloads, controller: controller) }
            .sheet(isPresented: $showingPlugins) {
                VStack(spacing: 0) {
                    PluginsSettingsView(controller: controller, readiness: readiness, store: pluginStore)
                    Divider()
                    HStack {
                        Spacer()
                        Button("Back to Workflow") { showingPlugins = false }.keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier("workflow.backFromModels")
                    }.padding(14)
                }.frame(width: 750, height: 550)
            }
    }

    private func showPlugins(hasLocalPlugins: Bool) {
        pluginStore.detail = nil
        pluginStore.tab = hasLocalPlugins ? .installed : .discover
        if !hasLocalPlugins {
            pluginStore.query = ""
            pluginStore.location = .onDevice
        }
        showingPlugins = true
    }

    /// Downloads are shared across languages. Language readiness is checked separately after selection.
    private func downloadSelection(_ choice: ModelChoice) -> ModelReadiness.Selection? {
        guard controller.engine(for: choice)?.officialPlugin?.isLocal == true else { return nil }
        return .init(choice: choice, language: nil, checksLanguage: false)
    }

    private func retainedChoiceName(_ choice: ModelChoice) -> String {
        let name = controller.choiceName(choice)
        guard let selection = downloadSelection(choice) else { return name }
        let status = readiness.status(selection)
        if status.canDownload { return "\(name) (Download needed)" }
        if case .unavailable = status { return "\(name) (Unavailable)" }
        return name
    }

    private func advancedOptions(_ available: [ModelChoice]) -> some View {
        Group {
            Picker("Recording mode", selection: Binding(get: { shortcut.mode }, set: { shortcut.recordingMode = $0 })) {
                ForEach(RecordingMode.allCases) { mode in Text(mode.label).tag(mode) }
            }
            Picker("Formatting", selection: $shortcut.format) {
                ForEach(DictationFormat.allCases) { format in Text(format.label).tag(format) }
            }.pickerStyle(.segmented)
            Toggle("Paste automatically", isOn: $shortcut.autoPaste)
            Toggle("Use Dictionary", isOn: $shortcut.useDictionary)
            Picker("If transcription fails", selection: $shortcut.backup) {
                Text("Save to Recovery").tag(ModelChoice?.none)
                if let backup = shortcut.backup, !available.contains(backup) || backup == shortcut.primary {
                    Text(retainedChoiceName(backup)).tag(Optional(backup))
                }
                ForEach(available.filter { $0 != shortcut.primary }, id: \.self) { choice in
                    Text(controller.choiceName(choice)).tag(Optional(choice))
                }
            }.accessibilityIdentifier("workflow.backup").onChange(of: shortcut.backup) { _, _ in shortcut.backupPermission = nil }
            if let backup = shortcut.backup {
                let selection = ModelReadiness.Selection(choice: backup, language: shortcut.language)
                if !readiness.status(selection).allowsWorkflowEnablement {
                    ModelSetupStatus(controller: controller, readiness: readiness, selection: selection)
                }
                if let approval = controller.remoteApproval(for: backup) {
                    AudioDestinationNote(destination: approval.destination, scope: "Backup audio destination:")
                    Toggle("Allow automatic upload if the first engine fails", isOn: Binding(
                        get: { shortcut.backupPermission == approval },
                        set: { shortcut.backupPermission = $0 ? approval : nil }
                    )).accessibilityIdentifier("workflow.approveBackup")
                }
            }
            if pendingApproval != nil, canEnable {
                Button("Save Without Enabling") { save(enabled: false) }
            } else if let approval = controller.remoteApproval(for: shortcut.primary), shortcut.primaryPermission == approval {
                AudioDestinationNote(destination: approval.destination, scope: "Approved audio destination:")
                Button("Turn Off Uploads for This Shortcut") {
                    shortcut.primaryPermission = nil
                    shortcut.enabled = false
                }
            }
        }
    }

    private func saveWorkflow(approval: RemotePermission? = nil) {
        guard shortcut.enabled else { save(enabled: false); return }
        let selected = primarySelection
        verifying = true
        Task {
            let ready = await readiness.verifyForEnablement(selected, controller: controller)
            verifying = false
            if ready, selected == primarySelection { save(enabled: true, approval: approval) }
        }
    }

    private func save(enabled: Bool, approval: RemotePermission? = nil) {
        guard !enabled || canEnable else { return }
        var saved = shortcut
        saved.enabled = enabled
        if enabled, controller.needsUploadApproval(saved) {
            guard let approval, approval == controller.remoteApproval(for: saved.primary) else {
                message = "The audio destination changed. Review it before saving."
                return
            }
            saved.primaryPermission = approval
        }
        saved.name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !saved.name.isEmpty, saved.name.count <= 80 else { message = "Enter a name of up to 80 characters."; return }
        if enabled && hasShortcutConflict(saved.key, id: saved.id, settings: controller.settings) {
            message = "This key combination is already in use."; return
        }
        controller.update {
            if let i = $0.shortcuts.firstIndex(where: { $0.id == saved.id }) { $0.shortcuts[i] = saved }
            else { $0.shortcuts.append(saved) }
        }
        if controller.settings.shortcuts.contains(saved) { dismiss() }
        else { message = controller.settingsMessage }
    }
}

private func hasShortcutConflict(_ key: ShortcutKey?, id: UUID, settings: AppSettings) -> Bool {
    guard let key else { return false }
    func matches(_ other: ShortcutKey?) -> Bool {
        other?.keyCode == key.keyCode && other?.modifiers == key.modifiers
    }
    return matches(settings.pasteLastKey) || settings.shortcuts.contains { $0.id != id && $0.enabled && matches($0.key) }
}

private struct RecoveryEnginePicker: View {
    @Environment(\.dismiss) private var dismiss
    let controller: DictationController
    let take: RecoveryTake
    @State var choice: ModelChoice
    @State private var status: ModelStatus = .checking
    @State private var languageOverride: String?
    @State private var overridesLanguage = false

    private var model: OfficialLocalModel? { controller.engine(for: choice)?.officialPlugin?.localModel(choice.model) }
    private var language: String? { overridesLanguage ? languageOverride : take.shortcut.language }
    private var selection: ModelReadiness.Selection { .init(choice: choice, language: language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Retry Recording").font(.title2.weight(.semibold))
            Picker("Engine", selection: $choice) {
                ForEach(controller.choices(retaining: take.shortcut.primary), id: \.self) { item in
                    Text(controller.choiceName(item)).tag(item)
                }
            }.accessibilityIdentifier("recovery.engine").onChange(of: choice) { _, _ in overridesLanguage = false }
            if let model, model.languageProblem(take.shortcut.language) != nil {
                LanguagePicker(language: Binding(get: { language }, set: {
                    languageOverride = $0
                    overridesLanguage = true
                }), model: model)
                    .accessibilityIdentifier("recovery.language")
            }
            let connection = controller.engine(for: choice)
            let localModel = connection?.isLocalModel == true || connection?.officialPlugin?.isLocal == true
            let approval = controller.remoteApproval(for: choice)
            if localModel, !status.isReadyOffline { ModelStatusLabel(status: status) }
            if let approval {
                AudioDestinationNote(destination: approval.destination, scope: "Send only this recording to:")
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(approval == nil ? "Transcribe" : "Send & Retry") {
                    controller.retry(take, using: choice, permission: approval, language: language)
                    dismiss()
                }.buttonStyle(.borderedProminent)
                    .disabled(connection == nil || (localModel && !status.isReadyOffline))
                    .accessibilityIdentifier("recovery.transcribe")
            }
        }.padding(22).frame(width: 470)
        .task(id: selection) {
            status = .checking
            let current = selection
            let checked = await controller.modelStatus(current.choice, language: current.language)
            if !Task.isCancelled && selection == current { status = checked }
        }
    }
}

private struct AudioDestinationNote: View {
    let destination: String
    let scope: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(scope).fontWeight(.medium)
            Text(verbatim: destination).textSelection(.enabled).foregroundStyle(.secondary)
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
