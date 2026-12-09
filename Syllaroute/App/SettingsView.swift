import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable var controller: DictationController
    @Bindable var permissions: PermissionsSetup
    @State private var page: SectionName = .workflows
    @State private var settingsVisible = true
    @State private var readiness = ModelReadiness()

    private var enabledSelections: Set<ModelReadiness.Selection> {
        Set(controller.settings.shortcuts.filter(\.enabled).flatMap(\.modelSelections))
    }
    @State private var editor: DictationShortcut?
    @State private var recoveryEditor: RecoveryTake?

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
                    case .plugins: PluginsSettingsView(controller: controller, readiness: readiness)
                    case .dictionary:
                        DictionarySettingsView(library: Binding(get: { controller.settings.dictionary }, set: { library in
                            controller.update { $0.dictionary = library }
                        }), lastResult: controller.lastResult, testResult: controller.testResult, testArmed: $controller.testArmed)
                    case .recovery: recovery
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sheet(item: $editor) { shortcut in
            WorkflowEditor(controller: controller, readiness: readiness, shortcut: shortcut)
        }
        .sheet(item: $recoveryEditor) { take in
            RecoveryEnginePicker(controller: controller, take: take)
        }
        .sheet(isPresented: $permissions.presented) {
            PermissionsSetupView(setup: permissions, busy: controller.busy)
        }
        .onChange(of: controller.settings.shortcuts) { _, _ in permissions.refresh() }
        .onChange(of: controller.settings.pasteLastKey) { _, _ in permissions.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            if (notification.object as? NSWindow)?.identifier?.rawValue == "Syllaroute.Settings" { settingsVisible = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
            if (notification.object as? NSWindow)?.identifier?.rawValue == "Syllaroute.Settings" { settingsVisible = true }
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
            Label("Syllaroute", systemImage: "waveform")
                .font(.title3.weight(.semibold)).padding(.horizontal, 10).padding(.bottom, 14)
            ForEach(SectionName.allCases) { section in
                Button {
                    page = section
                    if section != .dictionary { controller.testArmed = false }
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
            Button("Quit Syllaroute") { NSApp.terminate(nil) }.padding(.horizontal, 10)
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
                            Text("Primary: \(controller.choiceName(item.primary))")
                                .font(.caption).foregroundStyle(.secondary)
                            Text("\(item.languageLabel) · \(item.mode.label)")
                                .font(.caption).foregroundStyle(.secondary)
                            if let backup = item.backup {
                                Text("Backup: \(controller.choiceName(backup))").font(.caption).foregroundStyle(.secondary)
                            }
                            if item.enabled { WorkflowModelWarning(workflow: item, readiness: readiness) }
                            if let problem = controller.problems[item.id] {
                                Text(problem).font(.caption).foregroundStyle(.red)
                            }
                        }
                        Spacer()
                        Text(item.key?.label ?? "Not set").monospaced().foregroundStyle(.secondary)
                        Button("Edit Workflow") { editor = item }.accessibilityLabel("Edit \(item.name)")
                            .accessibilityIdentifier("shortcut.edit.\(item.id.uuidString)")
                    }.padding(.vertical, 4)
                }
                Button("New Workflow", systemImage: "plus") { editor = DictationShortcut() }
            } header: { Text("Dictation workflows") } footer: {
                Text("A workflow sets the engine, language, and formatting for its shortcut. Press once to start, then again to stop, or choose Hold to Talk.")
            }
            Section("Current dictation") {
                if let notice = controller.notice, let engine = notice.engine, notice.phase != .message {
                    LabeledContent(notice.label, value: engine)
                } else { Text("Idle").foregroundStyle(.secondary) }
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
                Button("Review Permissions…", action: permissions.open)
                if let keyboard = controller.keyboardPermissionState, !keyboard.operational {
                    Text(keyboard.granted ? "The single-key listener needs a restart." : "Allow Input Monitoring to use your modifier-only shortcut.")
                        .font(.caption).foregroundStyle(.secondary)
                }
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
            if ready && !hasShortcutConflict(item.key, id: item.id, settings: controller.settings) {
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
            Section("Built-in") {
                ForEach(choices.filter { controller.engine(for: $0)?.isLocalModel == true }, id: \.self) { choice in
                    EngineModelRow(controller: controller, readiness: readiness, choice: choice, visible: settingsVisible)
                }
            }
            if readiness.legacyWhisperDownloadExists {
                Section("Legacy model storage") {
                    EngineModelRow(controller: controller, readiness: readiness, choice: .whisper, visible: settingsVisible)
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
                            Button("Retry") { controller.retry(take) }
                            Button("Use Offline…") { recoveryEditor = take }
                            Spacer()
                            Button("Discard", role: .destructive) { controller.discard(take) }
                        }.disabled(controller.busy)
                    }.padding(.vertical, 4)
                }
            } header: { Text("Recovery · \(controller.recovery.count) of \(RecoveryStore.capacity)") } footer: {
                Text("Failed audio stays on this Mac for up to 24 hours. Nothing is retried or pasted automatically from Recovery.")
            }
            if controller.lastResult != nil {
                Section("Last result") {
                    Text("Use Paste Last Dictation in the app you want, or copy explicitly.")
                    Button("Copy Last Dictation", action: controller.copyLast)
                }
            }
        }.formStyle(.grouped)
    }
}

struct LanguagePicker: View {
    @Binding var language: String?
    var body: some View {
        Picker("Language", selection: $language) {
            Text("Automatic / System").tag(String?.none)
            Text("English").tag(String?.some("en-US"))
            Text("French").tag(String?.some("fr-FR"))
            Text("Turkish").tag(String?.some("tr-TR"))
        }
    }
}

private struct WorkflowEditor: View {
    @Environment(\.dismiss) private var dismiss
    let controller: DictationController
    let readiness: ModelReadiness
    @State var shortcut: DictationShortcut
    @State private var message: String?
    @State private var confirmingRemoval = false
    @State private var verifying = false

    private var primarySelection: ModelReadiness.Selection { .init(choice: shortcut.primary, language: shortcut.language) }
    private var canEnable: Bool { readiness.status(primarySelection).allowsWorkflowEnablement }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Workflow") {
                    TextField("Name", text: $shortcut.name)
                    LabeledContent("Shortcut") { ShortcutRecorder(key: $shortcut.key, controller: controller) }
                    Picker("Recording mode", selection: Binding(get: { shortcut.mode }, set: { shortcut.recordingMode = $0 })) {
                        ForEach(RecordingMode.allCases) { mode in Text(mode.label).tag(mode) }
                    }
                    Picker("Engine and model", selection: $shortcut.primary) {
                        if controller.engine(for: shortcut.primary) == nil { Text("Unavailable").tag(shortcut.primary) }
                        ForEach(controller.choices(retaining: shortcut.primary), id: \.self) { choice in Text(controller.choiceName(choice)).tag(choice) }
                    }.accessibilityIdentifier("workflow.primary").onChange(of: shortcut.primary) { _, current in
                        shortcut.primaryPermission = nil
                        if shortcut.backup == current { shortcut.backup = nil; shortcut.backupPermission = nil }
                    }
                    LanguagePicker(language: $shortcut.language).accessibilityIdentifier("workflow.language")
                    ModelSetupStatus(controller: controller, readiness: readiness, selection: primarySelection)
                    destinationApproval(for: shortcut.primary, permission: $shortcut.primaryPermission, backup: false)
                    Picker("If this engine fails", selection: $shortcut.backup) {
                        Text("Save to Recovery").tag(ModelChoice?.none)
                        if let backup = shortcut.backup, controller.engine(for: backup) == nil { Text("Unavailable").tag(Optional(backup)) }
                        ForEach(controller.choices(excluding: shortcut.primary, retaining: shortcut.backup), id: \.self) { choice in
                            Text(controller.choiceName(choice)).tag(Optional(choice))
                        }
                    }.accessibilityIdentifier("workflow.backup").onChange(of: shortcut.backup) { _, _ in shortcut.backupPermission = nil }
                    if let alternate = shortcut.backup {
                        LabeledContent("Backup setup") {
                            ModelSetupStatus(controller: controller, readiness: readiness,
                                             selection: .init(choice: alternate, language: shortcut.language))
                        }
                        destinationApproval(for: alternate, permission: $shortcut.backupPermission, backup: true)
                    }
                    if !shortcut.enabled || controller.settings.shortcuts.contains(where: { $0.id == shortcut.id && !$0.enabled }) {
                        Toggle("Enable workflow", isOn: $shortcut.enabled)
                            .accessibilityIdentifier("workflow.enable").disabled(!canEnable && !shortcut.enabled)
                    }
                }
                Section("Text") {
                    Picker("Formatting", selection: $shortcut.format) {
                        ForEach(DictationFormat.allCases) { format in Text(format.label).tag(format) }
                    }.pickerStyle(.segmented)
                    Toggle("Auto-paste", isOn: $shortcut.autoPaste)
                    Toggle("Use Dictionary", isOn: $shortcut.useDictionary)
                    if shortcut.useDictionary { packSelection }
                }
            }.formStyle(.grouped).disabled(verifying)
            if let message { Text(message).foregroundStyle(.red).padding(.horizontal).padding(.bottom, 4) }
            if !canEnable && shortcut.enabled {
                Text("Finish setting up the primary engine, choose another one, or save this workflow disabled.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal).padding(.bottom, 6)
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
                if canEnable || !shortcut.enabled {
                    Button(verifying ? "Checking…" : "Save Workflow", action: saveWorkflow).keyboardShortcut(.defaultAction)
                } else {
                    Button("Save Disabled") { save(enabled: false) }
                }
            }.padding(14).disabled(verifying)
        }.frame(width: 555, height: 550).interactiveDismissDisabled(verifying)
            .task(id: shortcut.modelSelections) { await readiness.watch(shortcut.modelSelections, controller: controller) }
    }

    private var packSelection: some View {
        Group {
            Toggle("Use all enabled Term Packs", isOn: Binding(get: { shortcut.packIDs == nil }, set: { value in
                shortcut.packIDs = value ? nil : Set(controller.settings.dictionary.activePacks.map(\.id))
            }))
            .accessibilityIdentifier("shortcut.useAllPacks")
            if shortcut.packIDs != nil {
                ForEach(controller.settings.dictionary.activePacks) { pack in
                    Toggle(pack.name, isOn: Binding(get: { shortcut.packIDs?.contains(pack.id) == true }, set: { enabled in
                        if enabled { shortcut.packIDs?.insert(pack.id) } else { shortcut.packIDs?.remove(pack.id) }
                    }))
                    .accessibilityIdentifier("shortcut.pack.\(pack.id.uuidString)")
                }
            }
        }
    }

    @ViewBuilder private func destinationApproval(for choice: ModelChoice, permission: Binding<RemotePermission?>, backup: Bool) -> some View {
        if let destination = controller.engine(for: choice)?.destination {
            let approval = RemotePermission(route: choice, destination: destination)
            VStack(alignment: .leading, spacing: 4) {
                Text(destination).font(.caption).textSelection(.enabled)
                Toggle(backup ? "Send audio here automatically if the primary engine fails" : "Send my recordings to this destination",
                    isOn: Binding(get: { permission.wrappedValue == approval }, set: { permission.wrappedValue = $0 ? approval : nil }))
                    .accessibilityIdentifier(backup ? "workflow.approveBackup" : "workflow.approvePrimary")
            }
        }
    }

    private func saveWorkflow() {
        guard shortcut.enabled else { save(enabled: false); return }
        let selected = primarySelection
        verifying = true
        Task {
            let ready = await readiness.verifyForEnablement(selected, controller: controller)
            verifying = false
            if ready, selected == primarySelection { save(enabled: true) }
        }
    }

    private func save(enabled: Bool) {
        guard !enabled || canEnable else { return }
        var saved = shortcut
        saved.enabled = enabled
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
    @State private var choice = ModelChoice.apple
    @State private var approved = false
    @State private var status: ModelStatus = .checking

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Retry With Another Engine").font(.title2.weight(.semibold))
            Picker("Engine and model", selection: $choice) {
                ForEach(controller.choices(), id: \.self) { item in Text(controller.choiceName(item)).tag(item) }
            }.onChange(of: choice) { _, _ in approved = false }
            let connection = controller.engine(for: choice)
            let localModel = connection?.isLocalModel == true || connection?.officialPlugin?.isLocal == true
            let destination = controller.engine(for: choice)?.destination
            if localModel { ModelStatusLabel(status: status) }
            if let destination {
                Text(destination).font(.caption).textSelection(.enabled)
                Toggle("Send this recording to the destination above", isOn: $approved)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Transcribe") {
                    let permission = approved ? destination.map { RemotePermission(route: choice, destination: $0) } : nil
                    controller.retry(take, using: choice, permission: permission)
                    dismiss()
                }.disabled((destination != nil && !approved) || (localModel && !status.isReadyOffline))
                    .keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 470)
        .task(id: choice) {
            status = .checking
            let current = choice
            let checked = await controller.modelStatus(current, language: take.shortcut.language)
            if !Task.isCancelled && choice == current { status = checked }
        }
    }
}
