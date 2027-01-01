import SwiftUI

struct FlatBar: View {
    let fraction: Double
    var tone: StatusTone = .neutral
    var height: CGFloat = 4
    var monochrome: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var clamped: Double {
        min(1.0, max(0.0, fraction))
    }

    var body: some View {
        GeometryReader { geo in
            let fillWidth = max(0, geo.size.width * clamped)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(DesignColors.separator.opacity(0.45))
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(monochrome ? DesignColors.primaryText : tone.color)
                    .frame(width: fillWidth)
            }
            .animation(reduceMotion ? nil : .linear(duration: 0.15), value: clamped)
        }
        .frame(height: height)
    }
}

struct BarSegment: Identifiable {
    let id: String
    let fraction: Double
    let color: Color
}

struct SegmentedFlatBar: View {
    let segments: [BarSegment]
    var height: CGFloat = 8

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(DesignColors.separator.opacity(0.35))
                HStack(spacing: 1) {
                    ForEach(segments) { seg in
                        let w = max(0, geo.size.width * min(1.0, max(0.0, seg.fraction)))
                        if w > 0.5 {
                            Rectangle()
                                .fill(seg.color)
                                .frame(width: w)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            }
            .animation(reduceMotion ? nil : .linear(duration: 0.15), value: segments.map(\.fraction))
        }
        .frame(height: height)
    }
}
