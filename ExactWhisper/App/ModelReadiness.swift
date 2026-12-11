import SwiftUI

/// Share model work across Settings views. Plugin files serve all languages;
/// Apple Speech downloads are tracked by model and resolved locale.
@MainActor @Observable
final class ModelReadiness {
    struct Selection: Hashable, Identifiable {
        let choice: ModelChoice
        let language: String?

        var checksLanguage = true

        var id: Self { self }
        var isApple: Bool { choice.connectionID == EngineConnection.apple.id }
        var isPluginModel: Bool { OfficialLocalModel(rawValue: choice.model) != nil }
    }

    private struct Operation {
        var status: ModelStatus
        let owner: Selection
        let id: UUID
        var task: Task<Void, Never>?
        var cancelling = false
    }

    private var statuses: [Selection: ModelStatus] = [:]
    @ObservationIgnored private var checks: [Selection: UUID] = [:]
    private var operations: [Selection: Operation] = [:]
    @ObservationIgnored private var failures: [Selection: ModelStatus] = [:]
    private(set) var reservedAppleLanguages: Set<String> = []
    private var removing: Removal?

    private enum Removal {
        case plugin(ModelChoice)
        case appleLanguage
    }
    @ObservationIgnored private var storageRevision = 0

    private func asset(_ selection: Selection) -> Selection {
        if selection.isPluginModel { return .init(choice: selection.choice, language: nil) }
        if selection.isApple, let language = statuses[selection]?.language {
            return .init(choice: selection.choice, language: language)
        }
        return selection
    }

    private func operation(_ selection: Selection) -> Operation? { operations[asset(selection)] }

    func status(_ selection: Selection) -> ModelStatus {
        let cached = statuses[selection] ?? .checking
        guard let operation = operation(selection) else { return cached }
        let language = cached.language ?? selection.language ?? "Automatic"
        if operation.cancelling { return .cancelling(language: language) }
        return operation.status.forLanguage(operation.owner == selection ? (operation.status.language ?? language) : language)
    }

    func watch(_ selections: Set<Selection>, controller: DictationController) async {
        while !Task.isCancelled && !selections.isEmpty {
            await withTaskGroup(of: Void.self) { group in
                for selection in selections {
                    group.addTask { await self.refresh(selection, controller: controller) }
                }
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    func watchAppleLanguages() async {
        while !Task.isCancelled {
            let revision = storageRevision
            let reservations = await LocalSpeech.reservedLanguageTags()
            guard !Task.isCancelled else { return }
            if revision == storageRevision, removing == nil {
                reservedAppleLanguages = reservations
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    func verifyForEnablement(_ selection: Selection, controller: DictationController) async -> Bool {
        guard !isChanging(selection) else { return false }
        let revision = storageRevision
        let value = await controller.modelStatus(selection.choice, language: selection.language, checksLanguage: selection.checksLanguage)
        guard !Task.isCancelled, revision == storageRevision, !isChanging(selection), value != .unknown else { return false }
        checks[selection] = nil
        store(value, selection: selection)
        return value.allowsWorkflowEnablement
    }

    private func refresh(_ selection: Selection, controller: DictationController) async {
        guard !isChanging(selection), checks[selection] == nil else { return }
        let check = UUID()
        checks[selection] = check
        defer { if checks[selection] == check { checks[selection] = nil } }
        let value = await controller.modelStatus(selection.choice, language: selection.language, checksLanguage: selection.checksLanguage)
        guard !Task.isCancelled, checks[selection] == check, !isChanging(selection), value != .unknown else { return }
        store(value, selection: selection)
    }

    private func store(_ value: ModelStatus, selection: Selection) {
        let key = asset(selection)
        if case .downloadRequired = value { statuses[selection] = failures[key] ?? value }
        else {
            statuses[selection] = value
            if value.isReadyOffline { failures[key] = nil }
        }
    }

    private func isChanging(_ selection: Selection) -> Bool {
        if operation(selection) != nil { return true }
        return switch removing {
        case .plugin(let choice): selection.choice == choice
        case .appleLanguage: selection.isApple
        case nil: false
        }
    }

    func canStartDownload(_ selection: Selection) -> Bool {
        status(selection).canDownload && !isChanging(selection) &&
            (!selection.isPluginModel || (removing == nil && !operations.keys.contains(where: \.isPluginModel))) &&
            (!selection.isApple || (removing == nil && !operations.keys.contains(where: \.isApple)))
    }

    func canCancel(_ selection: Selection) -> Bool {
        guard let download = operation(selection) else { return false }
        return !download.cancelling && download.task != nil
    }

    func cancel(_ selection: Selection) {
        let key = asset(selection)
        guard canCancel(selection) else { return }
        operations[key]?.cancelling = true
        operations[key]?.task?.cancel()
    }

    func download(_ selection: Selection, controller: DictationController) {
        guard canStartDownload(selection) else { return }
        let key = asset(selection)
        let previous = status(selection)
        let language = previous.language ?? selection.language ?? "Automatic"
        let id = UUID()
        let pending = ModelStatus.downloading(language: language)
        checks[selection] = nil
        failures[key] = nil
        operations[key] = .init(status: pending, owner: selection, id: id)
        operations[key]?.task = Task { [weak self] in
            var problem: String?
            do {
                try await controller.prepare(selection.choice, language: selection.language, checksLanguage: selection.checksLanguage) { [weak self] update in
                    await self?.receive(update, key: key, id: id)
                }
            } catch {
                if !Task.isCancelled && !(error is CancellationError) { problem = error.localizedDescription }
            }
            // Recheck outside the cancelled task. Do not display a failure for Cancel,
            // and let macOS report if its shared Apple transfer is still active.
            let state = await Task.detached {
                await controller.modelStatus(selection.choice, language: selection.language, checksLanguage: selection.checksLanguage)
            }.value
            guard let self, operations[key]?.id == id else { return }
            operations[key] = nil
            invalidateStatuses(for: selection, language: language)
            if let problem, case .downloadRequired = state {
                failures[key] = .downloadFailed(language: state.language ?? language, reason: problem)
            }
            store(state == .unknown ? previous : state, selection: selection)
        }
    }

    private func receive(_ update: ModelStatus, key: Selection, id: UUID) {
        guard let current = operations[key], current.id == id, !current.cancelling, update.showsDownloadActivity else { return }
        operations[key]?.status = update
    }

    func removalTitle(_ selection: Selection) -> String? {
        guard selection.isPluginModel, status(selection).isReadyOffline, canChangeStorage else { return nil }
        return "Remove Download…"
    }

    private var canChangeStorage: Bool { operations.isEmpty && removing == nil }

    func canReleaseAppleLanguage(_ language: String) -> Bool {
        canChangeStorage && reservedAppleLanguages.contains(language)
    }

    func remove(_ selection: Selection, controller: DictationController) async throws {
        guard removalTitle(selection) != nil else {
            throw EngineError("Wait for model work to finish and try again.")
        }
        removing = .plugin(selection.choice)
        storageRevision &+= 1
        defer { removing = nil; storageRevision &+= 1 }
        try await controller.removePluginModel(selection.choice)
        invalidateStatuses(for: selection, language: nil)
        let state = await controller.modelStatus(selection.choice, language: selection.language, checksLanguage: selection.checksLanguage)
        store(state, selection: selection)
    }

    func releaseAppleLanguage(_ language: String, controller: DictationController) async throws {
        guard canReleaseAppleLanguage(language) else {
            throw EngineError("Wait for model work to finish, or check whether this language is still reserved.")
        }
        removing = .appleLanguage
        storageRevision &+= 1
        defer { removing = nil; storageRevision &+= 1 }
        try await controller.releaseAppleLanguage(language)
        // Reservations are shared by both Apple models. Refresh any cached Apple status.
        for key in Set(statuses.keys).union(checks.keys).union(failures.keys) where key.isApple {
            statuses[key] = nil; checks[key] = nil; failures[key] = nil
        }
        reservedAppleLanguages = await LocalSpeech.reservedLanguageTags()
    }

    private func invalidateStatuses(for selection: Selection, language: String?) {
        for key in Set(statuses.keys).union(checks.keys).union(failures.keys) {
            let matches = !selection.isApple ? key.choice == selection.choice :
                key.isApple && (key == selection || (statuses[key]?.language ?? key.language) == language)
            if matches { statuses[key] = nil; checks[key] = nil; failures[key] = nil }
        }
    }
}

struct ModelSetupStatus: View {
    let controller: DictationController
    let readiness: ModelReadiness
    let selection: ModelReadiness.Selection

    var body: some View {
        let status = readiness.status(selection)
        HStack(alignment: .top, spacing: 10) {
            ModelStatusLabel(status: status)
            Spacer(minLength: 6)
            ModelDownloadAction(controller: controller, readiness: readiness, selection: selection)
        }
        if case .unavailable = status, selection.isApple {
            Text("Choose a different model or language.").font(.caption).foregroundStyle(.secondary)
        }
        if selection.isApple, case .cancelling = status {
            Text("macOS may continue a shared download.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ModelDownloadAction: View {
    let controller: DictationController
    let readiness: ModelReadiness
    let selection: ModelReadiness.Selection
    var prominent = false
    var setupLabel: String?

    var body: some View {
        let status = readiness.status(selection)
        let name = controller.choiceName(selection.choice)
        if readiness.canCancel(selection) {
            Button("Cancel Download") { readiness.cancel(selection) }
                .accessibilityLabel("Cancel Download for \(name)")
                .accessibilityIdentifier("model.cancel.\(selection.choice.model)")
        } else if status.canDownload {
            if let setupLabel {
                downloadButton(setupLabel, name: name).buttonStyle(.borderedProminent)
            } else if prominent {
                let title = switch status {
                case .downloadFailed: "Retry Download"
                default: "Download Model"
                }
                downloadButton(title, name: name).buttonStyle(.borderedProminent)
            } else {
                downloadButton(status.downloadAction, name: name)
            }
        }
    }

    private func downloadButton(_ title: String, name: String) -> some View {
        Button(title) { readiness.download(selection, controller: controller) }
            .disabled(!readiness.canStartDownload(selection))
            .accessibilityLabel("\(title) for \(name)")
            .accessibilityIdentifier("model.download.\(selection.choice.model)")
    }
}
