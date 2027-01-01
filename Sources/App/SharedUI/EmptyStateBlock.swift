import SwiftUI

struct EmptyStateBlock: View {
    let systemImage: String
    let title: String
    let description: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 24, weight: .regular))
                .foregroundColor(DesignColors.secondaryText)
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(DesignColors.primaryText)
            Text(description)
                .font(.system(size: 12, weight: .regular))
                .foregroundColor(DesignColors.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
