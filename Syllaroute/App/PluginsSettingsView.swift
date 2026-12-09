import SwiftUI
import UniformTypeIdentifiers

struct PluginsSettingsView: View {
    let controller: DictationController
    let readiness: ModelReadiness
    @State private var importing = false
    private let catalog = PluginCatalog.configured
    @State private var discover: DiscoverState = .loading
    @State private var refresh = 0
    @State private var installing: UUID?
    @State private var tab: StoreTab = .discover
    @State private var query = ""
    @State private var location: ProcessingFilter = .all
    @State private var managedConnectionID: UUID?

    private enum StoreTab: String, CaseIterable {
        case discover = "Discover", installed = "Installed"
    }

    private enum ProcessingFilter: String, CaseIterable {
        case all = "All", onDevice = "On-device", network = "Network"

        func includes(_ entry: PluginCatalogEntry) -> Bool {
            let usesServer = entry.isConfigurable || entry.destination != nil
            return switch self {
            case .all: true
            case .onDevice: !usesServer
            case .network: usesServer
            }
        }
    }

    private enum DiscoverState {
        case loading, unavailable, notConfigured
        case ready([PluginCatalogEntry])
    }
    @State private var sheet: Sheet?

    private enum Sheet: Identifiable {
        case review(PluginManifest)
        case settings(EngineConnection)
        case removal(EngineConnection)
        case api(EngineConnection)
        case catalog(PluginCatalogEntry)

        var id: String {
            switch self {
            case .review: "review"
            case .settings: "settings"
            case .removal: "removal"
            case .api(let connection): "api-\(connection.id.uuidString)"
            case .catalog(let entry): "catalog-\(entry.id)"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text("Plugins").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Picker("Plugins view", selection: $tab) {
                    ForEach(StoreTab.allCases, id: \.self) { page in
                        Text(page.rawValue).tag(page)
                            .accessibilityIdentifier("plugins.tab.\(page.rawValue.lowercased())")
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            .padding(20)
            Divider()
            switch tab {
            case .discover: discoverPage
            case .installed: installedPage
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: tab) { _, page in
            if page == .discover { managedConnectionID = nil }
        }
        .task(id: refresh) { await loadCatalog() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                sheet = .review(try PluginManifest.load(from: url))
            } catch { controller.settingsMessage = error.localizedDescription }
        }
        .sheet(item: $sheet) { presented in
            switch presented {
            case .review(let manifest): pluginReview(manifest)
            case .settings(let connection): PluginSettingsEditor(controller: controller, connection: connection)
            case .removal(let connection): removalReview(connection)
            case .api(let connection): APIEditor(controller: controller, connection: connection)
            case .catalog(let entry): catalogReview(entry)
            }
        }
    }

    private func loadCatalog() async {
        guard let catalog else { discover = .notConfigured; return }
        discover = .loading
        do {
            let entries = try await catalog.entries()
            guard !Task.isCancelled else { return }
            discover = .ready(entries)
        } catch {
            if !Task.isCancelled { discover = .unavailable }
        }
    }

    private var discoverPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("Search plugins", text: $query, prompt: Text("Search by name, author, or model"))
                        .textFieldStyle(.plain)
                        .accessibilityLabel("Search plugins by name, author, or model")
                        .accessibilityIdentifier("catalog.search")
                    if !query.isEmpty {
                        Button("Clear Search", systemImage: "xmark.circle.fill") { query = "" }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(8)
                .background(.background, in: RoundedRectangle(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.separator) }
                Picker("Processing location", selection: $location) {
                    ForEach(ProcessingFilter.allCases, id: \.self) { filter in
                        Text(filter.rawValue).tag(filter)
                            .accessibilityIdentifier("catalog.location.\(filter.rawValue.lowercased())")
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                .accessibilityIdentifier("catalog.location")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    catalogResults
                }
                .frame(maxWidth: 780)
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder private var catalogResults: some View {
        switch discover {
        case .loading:
            ProgressView("Loading plugin catalog…")
                .controlSize(.small)
                .frame(maxWidth: .infinity, minHeight: 180)
        case .notConfigured:
            ContentUnavailableView {
                Label("Catalog Not Configured", systemImage: "puzzlepiece.extension")
            } description: {
                Text("No public catalog is configured for this build. You can still install a trusted manifest from a file.")
            } actions: {
                Button("Open Installed") { tab = .installed }
                    .accessibilityIdentifier("catalog.openInstalled")
            }
        case .unavailable:
            ContentUnavailableView {
                Label("The plugin catalog is unavailable.", systemImage: "network.slash")
            } description: {
                Text("Check your connection and try again. Installed plugins are still listed under Installed.")
            } actions: {
                Button("Try Again") { refresh += 1 }
                    .accessibilityIdentifier("catalog.retry")
            }
        case .ready(let entries):
            let matching = matchingEntries(entries)
            if entries.isEmpty {
                ContentUnavailableView("No Compatible Releases", systemImage: "puzzlepiece.extension",
                    description: Text("The catalog has no releases for this Mac."))
            } else if matching.isEmpty {
                ContentUnavailableView {
                    Label("No Matching Plugins", systemImage: "magnifyingglass")
                } description: {
                    Text("Try a different name, author, model, or processing filter.")
                } actions: {
                    Button("Clear Search and Filters") { query = ""; location = .all }
                }
            } else {
                ForEach(matching) { entry in catalogCard(entry) }
                Text("Catalog releases are reviewed and built by Syllaroute maintainers. Installation neither assigns a workflow nor approves sending audio.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
        }
    }

    private func matchingEntries(_ entries: [PluginCatalogEntry]) -> [PluginCatalogEntry] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            location.includes(entry) && (search.isEmpty || ([entry.name, entry.author] + entry.models)
                .contains { $0.localizedStandardContains(search) })
        }
    }

    private func installedPlugin(for entry: PluginCatalogEntry) -> EngineConnection? {
        controller.settings.connections.first { $0.kind == .plugin && $0.manifest?.id == entry.id.uuidString.lowercased() }
    }

    private func showInstalled(_ connection: EngineConnection?) {
        managedConnectionID = connection?.id
        tab = .installed
    }

    private func catalogCard(_ entry: PluginCatalogEntry) -> some View {
        let server = entry.isConfigurable || entry.destination != nil
        return card {
            HStack(alignment: .top, spacing: 12) {
                pluginIcon(server ? "network" : "waveform")
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.name).font(.headline)
                    Text("By \(entry.author)").font(.caption).foregroundStyle(.secondary)
                    Text(entry.summary).font(.callout).fixedSize(horizontal: false, vertical: true)
                    if !entry.isConfigurable {
                        Text("Models: \(entry.models.joined(separator: ", "))")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    HStack(spacing: 6) {
                        badge(entry.isOfficial ? "Official" : "Community")
                        badge(entry.isConfigurable ? "Configurable server" : server ? "Network" : "On-device")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                if installing == entry.id {
                    ProgressView().controlSize(.small).accessibilityLabel("Installing \(entry.name)")
                } else if let installed = installedPlugin(for: entry) {
                    VStack(alignment: .trailing, spacing: 4) {
                        Button("Manage") { showInstalled(installed) }
                            .accessibilityLabel("Manage \(entry.name)")
                            .accessibilityIdentifier("catalog.manage.\(entry.id.uuidString)")
                        Text("Installed").font(.caption).foregroundStyle(.secondary)
                    }
                    .fixedSize()
                } else {
                    Button("Review & Install…") { sheet = .catalog(entry) }
                        .accessibilityLabel("Review and install \(entry.name)")
                        .accessibilityIdentifier("catalog.review.\(entry.id.uuidString)")
                        .disabled(installing != nil)
                        .fixedSize()
                }
            }
        }
    }

    private var installedPage: some View {
        let plugins = controller.settings.connections.filter { $0.kind == .plugin }
        let existingAPIs = controller.settings.connections.filter { $0.kind == .api }
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Installed Plugins").font(.headline).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button("Install from File…", systemImage: "plus") { importing = true }
                            .accessibilityIdentifier("plugins.installFromFile")
                            .help("Review a trusted speech plugin manifest from this Mac.")
                    }
                    if plugins.isEmpty {
                        card {
                            Text("No speech plugins installed.").foregroundStyle(.secondary)
                        }
                    }
                    ForEach(plugins) { connection in
                        installedCard(connection).id(connection.id)
                    }
                    if !existingAPIs.isEmpty {
                        Text("Existing API Connections").font(.headline).accessibilityAddTraits(.isHeader).padding(.top, 10)
                        Text("These connections still work without a plugin. To move one, open the connection controls on OpenAI Compatible after installing it.")
                            .font(.caption).foregroundStyle(.secondary)
                        ForEach(existingAPIs) { connection in
                            legacyAPICard(connection)
                        }
                    }
                    DisclosureGroup("Developer options") {
                        Text("Install from File accepts a Syllaroute speech plugin manifest (.json). Keep its executable on this Mac and review its location and audio destination before installing. Setup examples are in the repository’s Examples folder.")
                            .font(.callout).foregroundStyle(.secondary).padding(.top, 6)
                    }
                    .padding(.top, 8)
                    .accessibilityIdentifier("plugins.developerOptions")
                }
                .frame(maxWidth: 780)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .onAppear {
                if let managedConnectionID { proxy.scrollTo(managedConnectionID, anchor: .top) }
            }
            .onChange(of: managedConnectionID) { _, id in
                if let id { proxy.scrollTo(id, anchor: .top) }
            }
        }
    }

    private func installedCard(_ connection: EngineConnection) -> some View {
        let configurable = connection.officialPlugin == .compatible
        let isLocal = connection.officialPlugin?.isLocal == true
        let destination = connection.destination
        return card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    pluginIcon(configurable || destination != nil ? "network" : "waveform")
                    VStack(alignment: .leading, spacing: 4) {
                        Text(connection.name).font(.headline)
                        if let version = connection.catalogVersion {
                            Text("Catalog · \(version)").font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text("Installed from file").font(.caption).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 6) {
                            if connection.catalogVersion != nil {
                                badge(connection.officialPlugin == nil ? "Community" : "Official")
                            }
                            badge(configurable ? "Configurable server" : destination != nil ? "Network" :
                                connection.catalogVersion == nil ? "No server declared" : "On-device")
                        }
                        if let destination {
                            Text(verbatim: destination).font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    if !isLocal && !configurable {
                        Button("Settings") { sheet = .settings(connection) }
                            .accessibilityLabel("Settings for \(connection.name)")
                    }
                    removeButton(connection)
                }
                if isLocal {
                    Divider()
                    OfficialModelSetup(controller: controller, connection: connection, readiness: readiness)
                } else if configurable {
                    Divider()
                    OfficialConnectionsView(controller: controller, plugin: connection)
                }
            }
        }
    }

    private func legacyAPICard(_ connection: EngineConnection) -> some View {
        card {
            HStack(alignment: .top, spacing: 12) {
                pluginIcon("network")
                VStack(alignment: .leading, spacing: 4) {
                    Text(connection.name).font(.headline)
                    if let destination = connection.destination {
                        Text(verbatim: destination).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("Edit") { sheet = .api(connection) }.accessibilityLabel("Edit \(connection.name)")
                removeButton(connection)
            }
        }
    }

    private func removeButton(_ connection: EngineConnection) -> some View {
        Button("Remove…", role: .destructive) { sheet = .removal(connection) }
            .accessibilityLabel("Remove \(connection.name)")
            .accessibilityIdentifier("plugins.remove.\(connection.id.uuidString)")
            .fixedSize()
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
    }

    private func pluginIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Color.accentColor)
            .frame(width: 36, height: 36)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
    }

    private func badge(_ title: String) -> some View {
        Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.fill.tertiary, in: Capsule())
    }

    private func catalogReview(_ entry: PluginCatalogEntry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Install \(entry.name)?").font(.title2.weight(.semibold))
            LabeledContent("Author", value: entry.author)
            LabeledContent("Catalog listing", value: entry.isOfficial ? "Official" : "Community")
            LabeledContent("Version", value: entry.version)
            LabeledContent("Compatibility", value: "macOS \(entry.minimumMacOS) or later · Apple Silicon")
            LabeledContent("Audio destination") {
                Text(entry.isConfigurable ? "Transcription server you configure after installation" :
                    entry.destination ?? "On this Mac, as declared by the plugin")
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(entry.requirements).font(.callout).fixedSize(horizontal: false, vertical: true)
            Text("Built and signed by Syllaroute maintainers. A plugin runs with your macOS account’s permissions. Installing it does not assign it to a workflow or approve sending audio to a server.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { sheet = nil }.keyboardShortcut(.cancelAction)
                Button("Install Plugin") {
                    guard let catalog, installing == nil else { return }
                    sheet = nil
                    installing = entry.id
                    Task {
                        defer { installing = nil }
                        do {
                            try await controller.installCatalogPlugin(entry, from: catalog)
                            showInstalled(installedPlugin(for: entry))
                        }
                        catch let error as EngineError { controller.settingsMessage = error.localizedDescription }
                        catch { controller.settingsMessage = "Couldn’t download or install the plugin. Check the connection and try again." }
                    }
                }.accessibilityIdentifier("catalog.confirmInstall")
            }
        }.padding(22).frame(width: 495)
    }

    private func pluginReview(_ manifest: PluginManifest) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Install \(manifest.name)?").font(.title2.weight(.semibold))
            Text("Only install a program you trust. It runs with your macOS account’s permissions; a separate process is not a sandbox.")
            LabeledContent("Executable") { Text(verbatim: manifest.executable).textSelection(.enabled) }
            LabeledContent("Audio destination", value: manifest.destination ?? "On this Mac, as declared by the plugin")
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { sheet = nil }.keyboardShortcut(.cancelAction)
                Button("Install Plugin") { controller.install(manifest); sheet = nil }.keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("plugins.confirmInstall")
            }
        }.padding(22).frame(width: 525)
    }

    private func removalReview(_ connection: EngineConnection) -> some View {
        let affected = controller.settings.shortcuts.filter {
            $0.primary.connectionID == connection.id || $0.backup?.connectionID == connection.id
        }
        let profiles = connection.officialPlugin == .compatible ? controller.connectorProfiles : []
        return VStack(alignment: .leading, spacing: 12) {
            Text("Remove \(connection.name)?").font(.title2.weight(.semibold))
            if connection.catalogVersion != nil {
                Text("This removes the plugin and its executable from Syllaroute.")
                if connection.officialPlugin?.isLocal == true {
                    Text("To free the separate model’s storage, use Remove Download in Installed before uninstalling the plugin.")
                }
            } else if connection.kind == .plugin {
                Text("This removes the plugin from Syllaroute. It does not delete the executable or manifest from your Mac.")
            } else {
                Text("This removes the connection and its saved API key from Syllaroute.")
            }
            if !profiles.isEmpty {
                Text("Installed connections: \(profiles.count)").fontWeight(.semibold)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(profiles) { profile in Text(profile.name) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: min(CGFloat(profiles.count) * 24, 120))
                Text("Remove its connections in Installed before uninstalling. Saved workflow choices are not changed automatically.")
            }
            if !affected.isEmpty {
                Text("Affected workflows").fontWeight(.semibold)
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(affected) { shortcut in
                            LabeledContent(shortcut.name, value: affectedRoute(in: shortcut, connection: connection))
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: min(CGFloat(affected.count) * 40, 160))
                Text("These engine selections will stay saved but unavailable. Existing fallback settings still apply.")
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { sheet = nil }.keyboardShortcut(.cancelAction)
                Button(connection.kind == .plugin ? "Remove Plugin" : "Remove Connection", role: .destructive) {
                    controller.removeConnection(connection)
                    sheet = nil
                }.accessibilityIdentifier(connection.kind == .plugin ? "plugins.confirmRemove" : "plugins.confirmRemoveConnection")
                    .disabled(!profiles.isEmpty || (connection.kind == .plugin && (controller.busy || controller.changingModelStorage)))
            }
        }.padding(22).frame(width: 525)
    }

    private func affectedRoute(in shortcut: DictationShortcut, connection: EngineConnection) -> String {
        let isPrimary = shortcut.primary.connectionID == connection.id
        let isBackup = shortcut.backup?.connectionID == connection.id
        if isPrimary && isBackup { return "Primary and backup" }
        return isPrimary ? "Primary engine" : "Backup engine"
    }
}

private struct APIEditor: View {
    let controller: DictationController
    let connection: EngineConnection
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var endpoint = ""
    @State private var model = ""
    @State private var key = ""
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Existing Connection").font(.title2.weight(.semibold))
            Form {
                TextField("Name", text: $name)
                TextField("Transcription URL", text: $endpoint, prompt: Text("https://api.openai.com/v1/audio/transcriptions"))
                TextField("Model", text: $model, prompt: Text("whisper-1"))
                SecureField("API key (optional)", text: $key, prompt: Text(connection.tokenReference == nil ? "Stored in Keychain" : "Leave blank to keep the existing key"))
                    .accessibilityIdentifier("legacyConnection.key")
            }
            Text("Use the full OpenAI-compatible transcription URL. Editing it removes the old destination’s approval and does not carry its key to the new destination.")
                .font(.caption).foregroundStyle(.secondary)
            if let message { Text(message).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save Connection") {
                    do { try controller.saveAPI(id: connection.id, name: name, endpoint: endpoint, model: model, key: key); dismiss() }
                    catch { message = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 585)
        .onAppear {
            name = connection.name
            endpoint = connection.endpoint ?? ""
            model = connection.configuredModel ?? ""
        }
    }
}

private struct PluginSettingsEditor: View {
    let controller: DictationController
    let connection: EngineConnection
    @Environment(\.dismiss) private var dismiss
    @State private var document = "{}"
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(connection.name) Settings").font(.title2.weight(.semibold))
            Text("Use the setting names and values documented by the plugin. Enter a JSON object with text values. Do not enter secrets here.")
                .font(.callout).foregroundStyle(.secondary)
            TextEditor(text: $document).font(.system(.body, design: .monospaced)).frame(height: 160)
                .accessibilityLabel("Plugin settings JSON")
            if let message { Text(message).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save Settings") {
                    do {
                        guard document.utf8.count <= 8192,
                              let settings = try? JSONDecoder().decode([String: String].self, from: Data(document.utf8)) else {
                            throw EngineError("Enter a JSON object with text values, for example {\"mode\": \"fast\"}.")
                        }
                        try controller.savePluginSettings(settings, connection: connection)
                        dismiss()
                    } catch { message = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 495)
        .onAppear {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(connection.pluginSettings ?? [:]) {
                document = String(decoding: data, as: UTF8.self)
            }
        }
    }
}
