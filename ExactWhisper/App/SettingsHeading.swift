import SwiftUI

/// A page-level outcome, not progress or validation for a particular control.
enum PageFeedback: Equatable, Sendable {
    case success(String), error(String), warning(String), info(String)

    var text: String {
        switch self {
        case .success(let text), .error(let text), .warning(let text), .info(let text): text
        }
    }

    fileprivate var style: (name: String, icon: String, color: Color) {
        switch self {
        case .success: ("Success", "checkmark.circle.fill", .green)
        case .error: ("Error", "xmark.octagon.fill", .red)
        case .warning: ("Warning", "exclamationmark.triangle.fill", .orange)
        case .info: ("Information", "info.circle.fill", .blue)
        }
    }
}

struct PageNotice {
    let feedback: PageFeedback
    var button: String = "Dismiss"
    let action: () -> Void
}

extension EnvironmentValues {
    @Entry var settingsNotice: PageNotice? = nil
}

/// Owns the trailing message slot. Keep text neutral for contrast; the icon carries the status color.
struct SettingsHeading: View {
    let title: String
    var titleFont: Font = .title2.weight(.semibold)
    var notice: PageNotice?
    var identifier = "settings.message"
    var titleIdentifier = "settings.title"
    @Environment(\.settingsNotice) private var sharedNotice

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: title)
                .font(titleFont).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(titleIdentifier)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            Spacer(minLength: 0)
            if let visible = sharedNotice ?? notice {
                let style = visible.feedback.style
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: style.icon).foregroundStyle(style.color).accessibilityHidden(true)
                    Text(verbatim: visible.feedback.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("\(style.name): \(visible.feedback.text)")
                        .accessibilityIdentifier(identifier)
                    Button(action: visible.action) {
                        if visible.button == "Dismiss" {
                            Image(systemName: "xmark").accessibilityLabel("Dismiss message")
                        } else {
                            Text(verbatim: visible.button)
                        }
                    }
                    .buttonStyle(.borderless).controlSize(.small)
                    .help(visible.button)
                }
                .font(.callout)
            }
        }
    }
}
