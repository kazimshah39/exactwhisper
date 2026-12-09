import SwiftUI

extension DictationShortcut {
    var languageLabel: String {
        language.map { Locale.current.localizedString(forIdentifier: $0) ?? $0 } ?? "Automatic / System"
    }

    var modelSelections: Set<ModelReadiness.Selection> {
        Set([primary, backup].compactMap { $0 }.map { .init(choice: $0, language: language) })
    }
}

struct WorkflowModelWarning: View {
    let workflow: DictationShortcut
    let readiness: ModelReadiness

    var body: some View {
        warning("Primary", choice: workflow.primary)
        if let backup = workflow.backup { warning("Backup", choice: backup) }
    }

    @ViewBuilder private func warning(_ role: String, choice: ModelChoice) -> some View {
        if let message = readiness.status(.init(choice: choice, language: workflow.language)).setupWarning {
            Label("\(role): \(message) · \(workflow.languageLabel)", systemImage: "exclamationmark.circle")
                .font(.caption).foregroundStyle(.orange)
        }
    }
}

struct EngineModelRow: View {
    let controller: DictationController
    let readiness: ModelReadiness
    let choice: ModelChoice
    let visible: Bool
    @State private var language: String? = "en-US"
    @State private var showDetails = false
    @State private var removal: ModelReadiness.Selection?

    private var selection: ModelReadiness.Selection { .init(choice: choice, language: language) }
    private var status: ModelStatus { readiness.status(selection) }
    private var name: String { controller.choiceName(choice) }
    private var isApple: Bool { choice.connectionID == EngineConnection.apple.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    Text(name)
                    Spacer(minLength: 4)
                    controls
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(name)
                    controls
                }
            }
            if status.showsDownloadActivity {
                VStack(alignment: .leading, spacing: 4) {
                    ModelTransferDetails(status: status)
                    if isApple, case .cancelling = status {
                        Text("macOS may continue a shared download.").foregroundStyle(.secondary)
                    }
                }.font(.caption)
            }
        }
        .sheet(item: $removal) { selected in
            removalReview(selected)
        }
        .task(id: visible ? selection : nil) {
            if visible { await readiness.watch([selection], controller: controller) }
        }
    }

    private func removalReview(_ selected: ModelReadiness.Selection) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isApple ? "Release Apple Speech language?" : "Remove Whisper Small download?")
                .font(.title2.weight(.semibold))
            if isApple {
                let locale = readiness.status(selected).language.map { Locale.current.localizedString(forIdentifier: $0) ?? $0 } ?? "this language"
                Text("This releases Syllaroute’s reservation for \(locale). Both Apple Speech modes can use this language. macOS decides whether and when to reclaim its storage.")
            } else {
                Text("This removes the local model file. Workflows keep their model choice, but Whisper won’t be available. Syllaroute no longer offers Whisper downloads.")
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { removal = nil }.keyboardShortcut(.cancelAction)
                Button(isApple ? "Release Language" : "Remove Download", role: .destructive) {
                    removal = nil
                    Task {
                        do { try await readiness.remove(selected, controller: controller) }
                        catch { controller.settingsMessage = error.localizedDescription }
                    }
                }
                .accessibilityIdentifier("model.confirmRemove")
                .disabled(controller.busy || controller.changingModelStorage)
            }
        }.padding(22).frame(width: 460)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            if isApple {
                LanguagePicker(language: $language).labelsHidden()
                    .accessibilityLabel("Language for \(name)")
                    .accessibilityIdentifier("engines.language.\(choice.model)")
            }
            ModelStatusLabel(status: status).summary
            ModelDownloadAction(controller: controller, readiness: readiness, selection: selection)
            Button("Details") { showDetails.toggle() }
                .accessibilityLabel("Details for \(name)")
                .popover(isPresented: $showDetails) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(name).font(.headline)
                        if choice == .apple {
                            Text("Start here for English or French.")
                        } else if choice == .appleExtended {
                            Text("Use for more languages, including Turkish, or to use local term hints.")
                        }
                        ModelStatusLabel(status: status)
                        if case .unavailable = status, isApple {
                            Text("Choose a different model or language.").foregroundStyle(.secondary)
                        }
                        if let action = readiness.removalTitle(selection) {
                            Button(action, role: .destructive) {
                                showDetails = false
                                removal = selection
                            }.disabled(controller.busy || controller.changingModelStorage)
                                .accessibilityIdentifier("model.remove.\(choice.model)")
                        }
                    }
                    .padding(14).frame(width: 280, alignment: .leading)
                }
        }.controlSize(.small)
    }
}

struct AddedEngineRow: View {
    let choice: ModelChoice
    let connection: EngineConnection
    let controller: DictationController
    let readiness: ModelReadiness
    private var selection: ModelReadiness.Selection { .init(choice: choice, language: nil) }

    var body: some View {
        LabeledContent {
            if connection.officialPlugin?.isLocal == true {
                ModelStatusLabel(status: readiness.status(selection)).summary
            } else {
                Text(connection.destination == nil && connection.kind == .plugin ? "Local (declared)" : "Network")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } label: {
            Text(connection.label(choice.model)).fixedSize(horizontal: false, vertical: true)
        }.task {
            if connection.officialPlugin?.isLocal == true { await readiness.watch([selection], controller: controller) }
        }
    }
}

extension ModelStatus {
    var setupWarning: String? {
        switch self {
        case .downloadRequired: "Download required"
        case .downloading, .transferring: "Download in progress"
        case .verifying: "Verifying model…"
        case .cancelling: "Cancelling download…"
        case let .downloadFailed(_, reason): "Download failed. \(reason)"
        case let .unavailable(_, reason): reason
        default: nil
        }
    }

    var allowsWorkflowEnablement: Bool {
        isReadyOffline || self == .configured
    }
}
