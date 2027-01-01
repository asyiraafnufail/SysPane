import SwiftUI

struct MetricRow: View {
    let label: String
    let value: String
    var tone: StatusTone? = nil
    var useMiddleTruncation: Bool = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(label)
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(DesignColors.primaryText)
                .lineLimit(1)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 12, weight: .regular, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(tone?.color ?? DesignColors.primaryText)
                .lineLimit(1)
                .truncationMode(useMiddleTruncation ? .middle : .tail)
                .help(value)
        }
        .frame(minHeight: 28)
        .padding(.horizontal, 12)
    }
}
