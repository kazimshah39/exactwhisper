import SwiftUI

/// The installed card and the Recovery shortcut use the same setup page.
struct AppleSpeechSetup: View {
    static let summary = "Set up Apple’s on-device dictation models and manage their languages."
    static var artwork: PluginArtwork { .init(official: nil, network: false, builtInSpeech: true) }
    static let badges = ["Built in", "On-device"]

    let controller: DictationController
    let readiness: ModelReadiness
    @State var model: ModelChoice = .apple
    @State var language: String?
    @State private var inventory: Inventory?

    private struct Inventory {
        let model: ModelChoice
        let languages: [String]
    }

    private var selection: ModelReadiness.Selection { .init(choice: model, language: language) }
    private var languages: [String] { inventory?.model == model ? inventory?.languages ?? [] : [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PluginDetailHeader(name: "Apple Speech", byline: "Provided by macOS", summary: Self.summary,
                                   artwork: Self.artwork, badges: Self.badges)
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Model", selection: $model) {
                        Text("Standard").tag(ModelChoice.apple)
                        Text("Extended Languages").tag(ModelChoice.appleExtended)
                    }.accessibilityIdentifier("plugins.appleSpeech.model")
                    Picker("Language", selection: $language) {
                        Text("Automatic / System").tag(String?.none)
                        if let language, !languages.contains(language) {
                            Text(languageName(language)).tag(Optional(language))
                        }
                        ForEach(languages, id: \.self) { tag in Text(languageName(tag)).tag(Optional(tag)) }
                    }.accessibilityIdentifier("plugins.appleSpeech.language")
                    setupStatus
                }
                .padding(16)
                .background(.background, in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 0) {
                    AppleSpeechLanguageReservations(controller: controller, readiness: readiness)
                }
                .padding(16)
                .background(.background, in: RoundedRectangle(cornerRadius: 14))
            }
            .frame(maxWidth: 780).padding(20).frame(maxWidth: .infinity, alignment: .top)
        }
        .task(id: model) {
            let choice = model
            let tags = await LocalSpeech.supportedLanguageTags(model: choice.model)
            guard !Task.isCancelled, model == choice else { return }
            inventory = Inventory(model: choice, languages: tags.sorted {
                languageName($0).localizedStandardCompare(languageName($1)) == .orderedAscending
            })
        }
        .task(id: selection) { await readiness.watch([selection], controller: controller) }
    }

    private var setupStatus: some View {
        let status = readiness.status(selection)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                if case .downloadRequired = status {
                    Label("Setup required", systemImage: "arrow.down.circle").foregroundStyle(.secondary)
                } else {
                    ModelStatusLabel(status: status)
                }
                Spacer()
                ModelDownloadAction(controller: controller, readiness: readiness, selection: selection,
                                    setupLabel: setupAction(status))
            }
            if status.canDownload {
                Text("macOS checks the language files and downloads what’s missing.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if case .cancelling = status {
                Text("macOS may continue a shared download.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func setupAction(_ status: ModelStatus) -> String {
        if case .downloadFailed = status { return "Try Setup Again" }
        return "Set Up"
    }

    private func languageName(_ tag: String) -> String { Locale.current.localizedString(forIdentifier: tag) ?? tag }
}
