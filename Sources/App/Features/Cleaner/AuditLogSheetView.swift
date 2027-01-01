import SwiftUI
import AppKit
import SysPaneCore

struct AuditLogSheetView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var expandedIndex: Int?

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        return df
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L10n.tr("audit.title", fallback: "Cleanup Audit Log"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(DesignColors.primaryText)
                Spacer()
                Button(L10n.tr("audit.open_folder", fallback: "Open Folder")) {
                    appState.openAuditLogFolder()
                }
                .buttonStyle(SecondaryActionButtonStyle())
                Button(L10n.tr("action.close", fallback: "Close")) {
                    dismiss()
                }
                .buttonStyle(PrimaryActionButtonStyle())
            }

            if appState.auditLogEntries.isEmpty {
                Text(L10n.tr("audit.empty", fallback: "No cleanup sessions recorded yet."))
                    .font(.system(size: 12))
                    .foregroundColor(DesignColors.tertiaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        let recent = Array(appState.auditLogEntries.suffix(20).reversed())
                        ForEach(Array(recent.enumerated()), id: \.offset) { idx, entry in
                            VStack(alignment: .leading, spacing: 6) {
                                Button {
                                    expandedIndex = (expandedIndex == idx) ? nil : idx
                                } label: {
                                    HStack(spacing: 10) {
                                        Text(Self.dateFormatter.string(from: entry.timestamp))
                                            .font(.system(size: 12, design: .monospaced))
                                            .foregroundColor(DesignColors.primaryText)
                                        Spacer()
                                        Text(L10n.fmt(
                                            "audit.entry_format",
                                            fallback: "%d moved (%@) · %d skipped",
                                            entry.movedCount,
                                            ByteFormatter.formatDisk(entry.movedBytes),
                                            entry.skipped.count
                                        ))
                                        .font(.system(size: 11, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundColor(DesignColors.secondaryText)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if expandedIndex == idx {
                                    VStack(alignment: .leading, spacing: 4) {
                                        ForEach(entry.movedPaths.prefix(15), id: \.self) { path in
                                            Text("+ \(path)")
                                                .font(.system(size: 10, design: .monospaced))
                                                .foregroundColor(DesignColors.secondaryText)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                                .help(path)
                                        }
                                        ForEach(entry.skipped.prefix(10)) { skip in
                                            Text("- \(skip.path) — \(skip.reason)")
                                                .font(.system(size: 10, design: .monospaced))
                                                .foregroundColor(Color.orange)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                                .help("\(skip.path): \(skip.reason)")
                                        }
                                    }
                                    .padding(.top, 2)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            if idx < recent.count - 1 {
                                Divider()
                            }
                        }
                    }
                }
                .background(DesignColors.surfaceBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(DesignColors.separator, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(20)
        .frame(width: 560, height: 420)
        .background(DesignColors.windowBackground)
    }
}
