import SwiftUI
import AppKit

enum DesignColors {
    static let windowBackground = Color(nsColor: .windowBackgroundColor)
    static let surfaceBackground = Color(nsColor: .controlBackgroundColor)
    static let separator = Color(nsColor: .separatorColor)
    static let primaryText = Color.primary
    static let secondaryText = Color.secondary
    static let tertiaryText = Color(nsColor: .tertiaryLabelColor)
}

enum StatusTone {
    case good
    case warning
    case critical
    case neutral

    var color: Color {
        switch self {
        case .good:
            return Color.green
        case .warning:
            return Color.orange
        case .critical:
            return Color.red
        case .neutral:
            return Color.secondary
        }
    }
}

struct PrimaryActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .foregroundColor(DesignColors.windowBackground)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(DesignColors.primaryText.opacity(isEnabled ? (configuration.isPressed ? 0.78 : 1.0) : 0.35))
            )
    }
}

struct SecondaryActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundColor(isEnabled ? DesignColors.primaryText : DesignColors.tertiaryText)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(DesignColors.surfaceBackground.opacity(configuration.isPressed ? 0.75 : 1.0))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(DesignColors.separator, lineWidth: 1)
            )
    }
}
