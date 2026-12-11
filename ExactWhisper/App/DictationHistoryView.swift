import SwiftUI

struct DictationHistoryView: View {
    let history: DictationHistory
    @State private var showingSettings = false
    @State private var confirmingClear = false
    @State private var copiedID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(20)
            Divider()
            if let message = history.message {
                HStack {
                    Label(message, systemImage: "exclamationmark.circle")
                    Spacer()
                    Button("Refresh") { history.refresh() }
                }.padding(16)
                Divider()
            }
            if history.entries.isEmpty {
                ContentUnavailableView("No dictation history", systemImage: "clock",
                                       description: Text("Finished dictations will appear here."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(history.entries) { entry in row(entry) }
                    .listStyle(.plain)
                    .accessibilityIdentifier("history.entries")
            }
        }
        .onAppear { history.refresh() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("History").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Clear All") { confirmingClear = true }
                    .disabled(history.entries.isEmpty)
                    .accessibilityIdentifier("history.clearAll")
                    .confirmationDialog("Clear all dictation history?", isPresented: $confirmingClear, titleVisibility: .visible) {
                        Button("Clear All", role: .destructive) { history.clear() }
                    } message: {
                        Text("This deletes your History from this Mac.")
                    }
                Button { showingSettings.toggle() } label: {
                    Label("History Settings", systemImage: "gearshape").labelStyle(.iconOnly)
                }
                .help("History Settings")
                .accessibilityIdentifier("history.settings")
                .popover(isPresented: $showingSettings) { settings }
            }
            Text("Keeps the last 20 dictations for up to \(history.retention.label). Text stays on this Mac.")
                .foregroundStyle(.secondary)
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("History Settings").font(.headline)
            Picker("Keep history for", selection: Binding(get: { history.retention }, set: { history.setRetention($0) })) {
                ForEach(DictationHistory.Retention.allCases) { option in Text(option.label).tag(option) }
            }.accessibilityIdentifier("history.retention")
            Text("Choosing a shorter time deletes older entries.")
                .font(.caption).foregroundStyle(.secondary)
            if let message = history.message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    private func row(_ entry: DictationHistory.Entry) -> some View {
        let time = entry.createdAt.formatted(date: .abbreviated, time: .shortened)
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(time).fixedSize()
                    if let engine = entry.engine {
                        Text("·").accessibilityHidden(true)
                        Text(verbatim: engine).lineLimit(1).help(engine)
                            .accessibilityLabel("Transcribed with \(engine)")
                    }
                }.font(.caption).foregroundStyle(.secondary)
                Text(verbatim: entry.text).lineLimit(4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(copiedID == entry.id ? "Copied" : "Copy") {
                TextInsertion.explicitCopy(entry.text)
                copiedID = entry.id
            }
            .accessibilityLabel("\(copiedID == entry.id ? "Copied" : "Copy") dictation from \(time)")
            Button(role: .destructive) { history.delete(entry.id) } label: {
                Label("Delete", systemImage: "trash").labelStyle(.iconOnly)
            }
            .help("Delete this dictation")
            .accessibilityLabel("Delete dictation from \(time)")
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 8)
    }
}
