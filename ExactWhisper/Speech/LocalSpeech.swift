import AVFoundation
import Foundation
import Speech

/// Apple SpeechAnalyzer, with one explicit module and one locale per recording.
enum LocalSpeech {
    static func status(_ request: EngineRequest) async -> ModelStatus {
        var language = request.language
        do {
            let requested = try locale(for: request)
            language = requested.identifier(.bcp47)
            let selected = try await selection(for: Model(request.model), locale: requested)
            let assetStatus = await AssetInventory.status(forModules: [selected.module])
            if Task.isCancelled { return .unknown }
            return modelStatus(assetStatus, language: selected.locale.identifier(.bcp47))
        } catch {
            return Task.isCancelled ? .unknown : .unavailable(language: language, reason: error.localizedDescription)
        }
    }

    static func supportedLanguageTags(model identifier: String) async -> [String] {
        let locales: [Locale]
        switch Model(rawValue: identifier) {
        case .speech where SpeechTranscriber.isAvailable: locales = await SpeechTranscriber.supportedLocales
        case .dictation: locales = await DictationTranscriber.supportedLocales
        default: return []
        }
        return Array(Set(locales.map { $0.identifier(.bcp47) })).sorted()
    }

    /// Used for a Recovery default, where there isn’t a recording language yet.
    static func anyReadyLanguageStatus(model identifier: String) async -> ModelStatus {
        let locales: [Locale]
        guard let model = Model(rawValue: identifier) else {
            return .unavailable(language: nil, reason: "This Apple Speech model isn’t available on this Mac.")
        }
        switch model {
        case .speech where SpeechTranscriber.isAvailable: locales = await SpeechTranscriber.installedLocales
        case .dictation: locales = await DictationTranscriber.installedLocales
        default: return .unavailable(language: nil, reason: "This Apple Speech model isn’t available on this Mac.")
        }
        // installedLocales is a candidate list, not a readiness guarantee for
        // the transcription preset. Check the same module that a retry will run.
        for locale in locales {
            if Task.isCancelled { return .unknown }
            guard let selected = try? await selection(for: model, locale: locale) else { continue }
            if await AssetInventory.status(forModules: [selected.module]) == .installed {
                return .readyOffline(language: selected.locale.identifier(.bcp47))
            }
        }
        return Task.isCancelled ? .unknown : .downloadRequired(language: "No ready languages")
    }

    static func reservedLanguageTags() async -> Set<String> {
        Set(await AssetInventory.reservedLocales.map { $0.identifier(.bcp47) })
    }

    static func releaseLanguage(_ language: String) async throws {
        guard let locale = await AssetInventory.reservedLocales.first(where: { $0.identifier(.bcp47) == language }) else { return }
        guard await AssetInventory.release(reservedLocale: locale) else {
            throw EngineError("Couldn’t release this Apple Speech language reservation. Check its status and try again.")
        }
    }

    static func modelStatus(_ state: AssetInventory.Status, language: String) -> ModelStatus {
        switch state {
        case .installed: .readyOffline(language: language)
        case .supported: .downloadRequired(language: language)
        case .downloading: .downloading(language: language)
        case .unsupported: .unavailable(language: language, reason: unavailable(language).message)
        @unknown default: .unavailable(language: language, reason: "The Apple model status for \(language) is unavailable.")
        }
    }

    /// Explicit download action. Neither this nor status uses the recording or checks recording permissions.
    static func prepare(_ request: EngineRequest, onStatus: ModelStatus.Update? = nil) async throws {
        try Task.checkCancellation()
        let selected = try await selection(for: Model(request.model), locale: locale(for: request))
        let language = selected.locale.identifier(.bcp47)
        let modules = [selected.module]
        let state = await AssetInventory.status(forModules: modules)
        try Task.checkCancellation()
        switch state {
        case .installed: return
        case .unsupported: throw unavailable(language)
        case .supported, .downloading: break
        @unknown default: throw EngineError("The Apple model status for \(language) is unavailable.")
        }

        do {
            if let installation = try await AssetInventory.assetInstallationRequest(supporting: modules) {
                try Task.checkCancellation()
                if let onStatus {
                    try await install(installation, language: language, onStatus: onStatus)
                } else {
                    try await installation.downloadAndInstall()
                }
            }
            try Task.checkCancellation()
            try await requireInstalled(selected)
            try Task.checkCancellation()
            await onStatus?(.readyOffline(language: language))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            let failure = error as? EngineError ?? EngineError("Apple couldn’t install the on-device model. Check your connection and available storage, then try again.")
            await onStatus?(.downloadFailed(language: language, reason: failure.message))
            throw failure
        }
    }

    private static func install(_ installation: AssetInstallationRequest, language: String,
                                onStatus: @escaping ModelStatus.Update) async throws {
        let progress = installation.progress
        let initial = measuredFraction(of: progress)
        await onStatus(.downloading(language: language, progress: initial))
        try Task.checkCancellation()
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await withTaskCancellationHandler {
                    try Task.checkCancellation()
                    try await installation.downloadAndInstall()
                } onCancel: {
                    if progress.isCancellable { progress.cancel() }
                }
            }
            group.addTask {
                var last = initial
                while true {
                    try await Task.sleep(for: .milliseconds(250))
                    let fraction = measuredFraction(of: progress)
                    if fraction != last {
                        await onStatus(.downloading(language: language, progress: fraction))
                        last = fraction
                    }
                }
            }
            // The reporter only exits on cancellation; success must come from the installer.
            try await group.next()
            group.cancelAll()
        }
    }

    static func measuredFraction(of progress: Progress) -> Double? {
        guard !progress.isIndeterminate, progress.totalUnitCount > 0 else { return nil }
        let fraction = progress.fractionCompleted
        return (0...1).contains(fraction) ? fraction : nil
    }

    static func transcribe(_ request: EngineRequest) async throws -> String {
        try Task.checkCancellation()
        let model = try Model(request.model)
        let requestedLocale = try locale(for: request)
        let audio = try SpeechInput.openWAV(request.audioURL)
        guard try SpeechInput.hasNonzeroAudio(audio) else { return "" }
        let selected = try await selection(for: model, locale: requestedLocale)
        try await requireInstalled(selected)
        try Task.checkCancellation()
        do {
            switch selected {
            case let .speech(module, _):
                return try await analyze(audio, using: module)
            case let .dictation(module, _):
                return try await analyze(audio, using: module)
            }
        } catch let error as EngineError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            throw EngineError("Apple couldn’t transcribe this recording on this Mac.")
        }
    }

    private enum Selection {
        case speech(SpeechTranscriber, Locale)
        case dictation(DictationTranscriber, Locale)

        var module: any SpeechModule {
            switch self {
            case let .speech(module, _): module
            case let .dictation(module, _): module
            }
        }

        var locale: Locale {
            switch self {
            case let .speech(_, locale), let .dictation(_, locale): locale
            }
        }
    }

    private enum Model: String {
        case speech, dictation

        init(_ id: String) throws {
            guard let model = Self(rawValue: id) else { throw EngineError("This Apple speech model isn’t supported.") }
            self = model
        }
    }

    private static func locale(for request: EngineRequest) throws -> Locale {
        // The Apple modules need a locale. Automatic / System means system locale, not detection.
        try SpeechInput.languageTag(request.language).map(Locale.init(identifier:)) ?? .current
    }

    private static func selection(for model: Model, locale requested: Locale) async throws -> Selection {
        let tag = requested.identifier(.bcp47)
        switch model {
        case .speech:
            guard SpeechTranscriber.isAvailable else {
                throw EngineError("Apple Speech Standard isn’t available on this Mac.")
            }
            guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: requested) else {
                throw EngineError("Apple Speech Standard doesn’t support \(tag) on this Mac.")
            }
            return .speech(SpeechTranscriber(locale: locale, preset: .transcription), locale)
        case .dictation:
            guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: requested) else {
                throw EngineError("Apple Speech Extended Languages doesn’t support \(tag) on this Mac.")
            }
            // On macOS 26.7.3, .shortDictation returned no final text for the complete QA WAV.
            return .dictation(DictationTranscriber(locale: locale, preset: .longDictation), locale)
        }
    }

    private static func requireInstalled(_ selected: Selection) async throws {
        let locale = selected.locale.identifier(.bcp47)
        switch await AssetInventory.status(forModules: [selected.module]) {
        case .installed: return
        case .supported:
            throw EngineError("Download the Apple model for \(locale) before transcribing.")
        case .downloading:
            throw EngineError("The Apple model for \(locale) is still downloading.")
        case .unsupported:
            throw unavailable(locale)
        @unknown default:
            throw EngineError("The Apple model status for \(locale) is unavailable.")
        }
    }

    private static func unavailable(_ language: String) -> EngineError {
        EngineError("The Apple model for \(language) isn’t available on this Mac.")
    }

    private static func analyze<Module: SpeechModule>(_ audio: AVAudioFile, using module: Module) async throws -> String
    where Module.Result: TextSpeechResult {
        let analyzer = SpeechAnalyzer(modules: [module])
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withThrowingTaskGroup(of: String?.self, returning: String.self) { group in
                group.addTask {
                    var text = ""
                    for try await result in module.results where result.isFinal {
                        text += String(result.text.characters)
                    }
                    return text.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                group.addTask {
                    if let lastSample = try await analyzer.analyzeSequence(from: audio) {
                        try await analyzer.finalizeAndFinish(through: lastSample)
                    } else {
                        await analyzer.cancelAndFinishNow()
                    }
                    return nil
                }
                do {
                    var transcript = ""
                    for try await result in group {
                        if let result { transcript = result }
                    }
                    try Task.checkCancellation()
                    return transcript
                } catch {
                    group.cancelAll()
                    await analyzer.cancelAndFinishNow()
                    throw error
                }
            }
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }
}

private protocol TextSpeechResult: SpeechModuleResult {
    var text: AttributedString { get }
}

extension SpeechTranscriber.Result: TextSpeechResult {}
extension DictationTranscriber.Result: TextSpeechResult {}
