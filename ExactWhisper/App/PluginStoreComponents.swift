import AppKit
import SwiftUI

struct PluginArtwork: View {
    let official: OfficialPlugin?
    let network: Bool
    var size: CGFloat = 46
    var experimentalCodex = false
    var builtInSpeech = false

    var tint: Color {
        if builtInSpeech { return .blue }
        if experimentalCodex { return .purple }
        return switch official {
        case .cohere: .teal
        case .parakeet: .indigo
        case .compatible: .blue
        case .deepgram: .mint
        case nil: .secondary
        }
    }

    private static let cohereMark = NSImage(named: "CoherePluginMark")
    private static let codexMark = NSImage(named: "CodexDictationMark")

    private var symbol: String {
        if builtInSpeech { return "waveform" }
        if experimentalCodex { return "terminal" }
        return switch official {
        case .cohere: "waveform"
        case .parakeet: "bird"
        case .compatible: "network"
        case .deepgram: "waveform"
        case nil: network ? "network" : "puzzlepiece.extension"
        }
    }

    var body: some View {
        Group {
            if experimentalCodex, let mark = Self.codexMark {
                Image(nsImage: mark).renderingMode(.original).resizable().scaledToFit()
                    .frame(width: size, height: size)
            } else if official == .cohere, let mark = Self.cohereMark {
                Image(nsImage: mark).renderingMode(.original).resizable().scaledToFit()
                    .frame(width: size * 0.57, height: size * 0.57)
                    .frame(width: size, height: size)
                    .background(Color(red: 0.94, green: 0.98, blue: 0.98), in: tile)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.49, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: size, height: size)
                    .background(tint.opacity(0.14), in: tile)
            }
        }
        .accessibilityHidden(true)
    }

    private var tile: RoundedRectangle { RoundedRectangle(cornerRadius: size * 0.27) }
}

private struct PluginBadges: View {
    let labels: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) { badges }
            VStack(alignment: .leading, spacing: 5) { badges }
        }
    }

    private var badges: some View {
        ForEach(labels, id: \.self) { label in
            Text(label).font(.caption.weight(.medium)).padding(.horizontal, 7).padding(.vertical, 3)
                .background(.fill.tertiary, in: Capsule())
        }
    }
}

struct PluginStoreCard: View {
    let name: String
    let byline: String
    let summary: String?
    let artwork: PluginArtwork
    let badges: [String]
    let footer: String
    let status: ModelStatus?
    var modelCount: (ready: Int, total: Int)? = nil
    let action: () -> Void
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    artwork
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(.headline).lineLimit(1).minimumScaleFactor(0.85)
                        Text(byline).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                PluginBadges(labels: badges)
                if let summary {
                    Text(summary).font(.callout).foregroundStyle(.secondary).lineLimit(3, reservesSpace: true)
                }
                HStack {
                    Text(footer).font(.caption.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                if let status {
                    modelSummary(status.storeSummary, symbol: status.storeSymbol)
                } else if let count = modelCount {
                    modelSummary("\(count.ready) of \(count.total) models ready",
                                 symbol: count.ready == count.total ? "checkmark.circle" : "arrow.down.circle")
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(hovering ? artwork.tint : Color.secondary.opacity(contrast == .increased ? 0.6 : 0.24))
            }
            .contentShape(RoundedRectangle(cornerRadius: 14))
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .help(name)
        .onHover { hovering = $0 }
    }

    private func modelSummary(_ text: String, symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            .accessibilityIdentifier("plugins.card.modelStatus")
    }
}

struct PluginDetailHeader: View {
    let name: String
    let byline: String
    let summary: String?
    let artwork: PluginArtwork
    let badges: [String]
    var notice: PageNotice?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 14) {
                PluginArtwork(official: artwork.official, network: artwork.network, size: 60,
                              experimentalCodex: artwork.experimentalCodex, builtInSpeech: artwork.builtInSpeech)
                VStack(alignment: .leading, spacing: 4) {
                    SettingsHeading(title: name, titleFont: .title.weight(.semibold), notice: notice,
                                    identifier: "plugins.detail.message", titleIdentifier: "plugins.detail.title")
                    Text(byline).font(.callout).foregroundStyle(.secondary)
                }
            }
            PluginBadges(labels: badges)
            if let summary { Text(summary).font(.callout).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .trailing) {
            Image(systemName: "waveform.path")
                .font(.system(size: 104, weight: .ultraLight))
                .foregroundStyle(artwork.tint.opacity(0.09)).padding(.trailing, 24)
                .accessibilityHidden(true)
        }
        .background(artwork.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

struct PluginPackageProgress: View {
    let status: PluginInstallStatus
    let tint: Color

    var body: some View {
        switch status {
        case .connecting:
            PluginTransferMeter(title: "Connecting to download the plugin…", name: "Plugin download progress", identifier: "plugin.package", tint: tint)
        case .downloading(let received, let total):
            PluginTransferMeter(title: "Downloading plugin…", name: "Plugin download progress", identifier: "plugin.package", tint: tint,
                                transfer: .init(received: Int64(received), total: Int64(total)))
        case .verifying:
            PluginTransferMeter(title: "Verifying plugin…", name: "Plugin verification", identifier: "plugin.package", tint: tint)
        }
    }
}

struct PluginTransferMeter: View {
    let title: String
    let name: String
    let identifier: String
    let tint: Color
    var transfer: ModelTransfer? = nil
    var indeterminate = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title).font(.callout.weight(.medium))
                if let transfer, !indeterminate {
                    Spacer()
                    Text(transfer.fraction, format: .percent.precision(.fractionLength(0)).rounded(rule: .down)).monospacedDigit()
                        .accessibilityHidden(true)
                }
            }
            if let transfer {
                ProgressView(value: indeterminate ? nil : transfer.fraction)
                    .accessibilityLabel(name)
                    .accessibilityIdentifier("\(identifier).progress")
                Text("\(Self.bytes(transfer.received)) of \(Self.bytes(transfer.total)) · \(Self.bytes(transfer.remaining)) left")
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                    .accessibilityIdentifier("\(identifier).bytes")
            } else {
                ProgressView().accessibilityLabel(name).accessibilityIdentifier("\(identifier).progress")
            }
        }
        .progressViewStyle(.linear)
        .tint(tint)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func bytes(_ value: Int64) -> String {
        value == 0 ? "0 bytes" : ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }
}

private extension ModelStatus {
    var storeSummary: String {
        switch self {
        case .transferring(_, let transfer): "Downloading model · \(transfer.fraction.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down)))"
        case .retrying: "Retrying model download…"
        case .downloading: "Connecting to download the model…"
        case .verifying: "Verifying model…"
        case .cancelling: "Cancelling model download…"
        case .downloadRequired: "Model download required"
        case .downloadFailed: "Model download failed"
        case .unavailable: "Model unavailable"
        case .readyOffline: "Ready offline"
        case .unknown, .checking, .configured: "Checking model…"
        }
    }

    var storeSymbol: String {
        switch self {
        case .readyOffline: "checkmark.circle"
        case .downloadFailed, .unavailable: "exclamationmark.circle"
        default: "arrow.down.circle"
        }
    }
}
