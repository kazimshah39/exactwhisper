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

struct AppleSpeechLanguageReservations: View {
    let controller: DictationController
    let readiness: ModelReadiness
    @State private var expanded = false
    @State private var release: Language?

    private struct Language: Identifiable {
        let id: String
        var name: String { Locale.current.localizedString(forIdentifier: id) ?? id }
    }

    var body: some View {
        DisclosureGroup("More Options", isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Apple Speech languages").fontWeight(.medium)
                Text("macOS decides when to reclaim storage after you release a language.")
                    .font(.caption).foregroundStyle(.secondary)
                if readiness.reservedAppleLanguages.isEmpty {
                    Text("No languages reserved.").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(languages) { language in
                    HStack {
                        Text(language.name)
                        Spacer()
                        Button("Release…") { release = language }
                            .accessibilityLabel("Release \(language.name)")
                            .accessibilityIdentifier("plugins.appleSpeech.release.\(language.id)")
                            .disabled(!canRelease(language))
                    }
                }
            }.padding(.vertical, 6)
        }
        .accessibilityIdentifier("plugins.appleSpeech.moreOptions")
        .task(id: expanded) {
            if expanded { await readiness.watchAppleLanguages() }
        }
        .sheet(item: $release) { language in
            VStack(alignment: .leading, spacing: 12) {
                Text("Release \(language.name)?").font(.title2.weight(.semibold))
                Text("This releases ExactWhisper’s reservation for this Apple Speech language. Workflows keep their settings, but may need to download the language again.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { release = nil }.keyboardShortcut(.cancelAction)
                    Button("Release Language", role: .destructive) {
                        release = nil
                        Task {
                            do { try await readiness.releaseAppleLanguage(language.id, controller: controller) }
                            catch { controller.settingsMessage = .error(error.localizedDescription) }
                        }
                    }
                    .disabled(!canRelease(language))
                    .accessibilityIdentifier("plugins.appleSpeech.confirmRelease")
                }
            }.padding(22).frame(width: 440)
        }
    }

    private var languages: [Language] {
        readiness.reservedAppleLanguages.map { Language(id: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func canRelease(_ language: Language) -> Bool {
        readiness.canReleaseAppleLanguage(language.id) && !controller.busy && !controller.changingModelStorage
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
