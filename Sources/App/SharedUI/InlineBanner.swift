import SwiftUI

struct InlineBanner: View {
    let message: String
    var tone: StatusTone = .warning
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(tone.color)
                .frame(width: 6, height: 6)
            Text(message)
                .font(.system(size: 12, weight: .regular))
                .foregroundColor(DesignColors.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(message)
            Spacer(minLength: 8)
            if let title = actionTitle, let action = action {
                Button(title, action: action)
                    .buttonStyle(SecondaryActionButtonStyle())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(DesignColors.surfaceBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(DesignColors.separator, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
