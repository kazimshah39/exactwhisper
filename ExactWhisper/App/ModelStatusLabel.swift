import SwiftUI

struct ModelStatusLabel: View {
    let status: ModelStatus
    var showsLanguage = true
    var usesNeutralText = false

    private var presentation: (title: String, symbol: String, color: Color, detail: String?) {
        switch status {
        case .unknown: ("Not checked", "questionmark.circle", .secondary, nil)
        case .checking: ("Checking…", "ellipsis.circle", .secondary, nil)
        case .configured: ("Configured", "slider.horizontal.3", .secondary, nil)
        case .readyOffline: ("Ready offline", "checkmark.circle.fill", .green, nil)
        case let .downloadRequired(_, bytes):
            ("Download required", "arrow.down.circle", .secondary,
             bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) })
        case .downloading, .transferring: ("Downloading…", "arrow.down.circle", .secondary, nil)
        case .retrying: ("Retrying download…", "arrow.clockwise", .secondary, nil)
        case .verifying: ("Verifying model…", "checkmark.shield", .secondary, nil)
        case .cancelling: ("Cancelling…", "xmark.circle", .secondary, nil)
        case let .downloadFailed(_, reason): ("Download failed", "exclamationmark.circle", .orange, reason)
        case let .unavailable(_, reason): ("Unavailable", "exclamationmark.circle", .orange, reason)
        }
    }

    var summary: some View {
        let state = presentation
        return Label {
            Text(state.title).foregroundStyle(usesNeutralText ? Color.primary : state.color)
        } icon: {
            Image(systemName: state.symbol).foregroundStyle(state.color)
        }.font(usesNeutralText ? .callout : .caption)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            summary
            if showsLanguage, let tag = status.language {
                Text(Locale.current.localizedString(forIdentifier: tag) ?? tag).foregroundStyle(.secondary)
            }
            if let detail = presentation.detail { Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            ModelTransferDetails(status: status)
        }
        .font(.caption)
        .accessibilityElement(children: .combine)
    }
}

struct ModelTransferDetails: View {
    let status: ModelStatus

    var body: some View {
        switch status {
        case let .transferring(_, transfer):
            meter(transfer.fraction)
            Text("\(bytes(transfer.received)) of \(bytes(transfer.total)) · \(bytes(transfer.remaining)) left")
                .monospacedDigit().foregroundStyle(.secondary)
            if let seconds = transfer.secondsLeft {
                Text("About \(timeLeft(seconds)) left").foregroundStyle(.secondary)
            }
        case let .downloading(_, fraction):
            if let fraction, fraction.isFinite { meter(min(1, max(0, fraction))) }
            else { ProgressView().controlSize(.small) }
        case .retrying, .verifying, .cancelling:
            ProgressView().controlSize(.small)
        default: EmptyView()
        }
    }

    private func meter(_ fraction: Double) -> some View {
        HStack(spacing: 8) {
            ProgressView(value: fraction).frame(width: 86).accessibilityLabel("Model download progress")
            Text(fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                .accessibilityHidden(true)
        }
    }

    private func bytes(_ value: Int64) -> String {
        if value == 0 { return "0 bytes" }
        return ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    private func timeLeft(_ seconds: Int) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : (seconds >= 60 ? [.minute, .second] : [.second])
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        return formatter.string(from: TimeInterval(seconds)) ?? "\(seconds) sec"
    }
}

extension ModelStatus {
    var downloadAction: String {
        if case .downloadFailed = self { return "Retry Download" }
        return "Download"
    }
}
