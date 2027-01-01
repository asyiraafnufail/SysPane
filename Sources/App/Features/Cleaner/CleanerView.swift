import SwiftUI
import AppKit
import SysPaneCore

struct CleanerView: View {
    @EnvironmentObject private var appState: AppState
    @State private var tier1Expanded = true
    @State private var tier2Expanded = true
    @State private var tier3Expanded = false
    @State private var showTrashConfirm = false
    @State private var showSkippedDetails = false
    @State private var focusedEntryID: String?

    private var visibleNavigableEntries: [CacheEntry] {
        var result: [CacheEntry] = []
        if tier1Expanded { result.append(contentsOf: tier1Entries) }
        if tier2Expanded { result.append(contentsOf: tier2Entries) }
        return result
    }

    private var tier1Entries: [CacheEntry] {
        appState.cacheEntries.filter { $0.tier == .tier1Safe }
    }

    private var tier2Entries: [CacheEntry] {
        appState.cacheEntries.filter { $0.tier == .tier2Redownloadable }
    }

    private var tier3Entries: [CacheEntry] {
        appState.cacheEntries.filter { $0.tier == .tier3Protected }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center) {
                    Text(L10n.tr("nav.cleaner", fallback: "Cleaner"))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(DesignColors.primaryText)
                    Spacer()
                }

                // Top action bar
                let summary = appState.cleanerSelectionSummary
                HStack(spacing: 12) {
                    if appState.isScanning {
                        Button(L10n.tr("action.cancel", fallback: "Cancel")) {
                            appState.cancelScan()
                        }
                        .buttonStyle(PrimaryActionButtonStyle())
                        Text(L10n.tr("cleaner.scanning", fallback: "Scanning..."))
                            .font(.system(size: 12, weight: .regular, design: .monospaced))
                            .foregroundColor(DesignColors.secondaryText)
                    } else {
                        Button(L10n.tr("action.scan", fallback: "Scan")) {
                            appState.startScan()
                        }
                        .buttonStyle(PrimaryActionButtonStyle())
                        .disabled(appState.isMovingToTrash)
                    }

                    Text(L10n.fmt("cleaner.selected_format", fallback: "Selected: %@ · %d items", ByteFormatter.formatDisk(summary.totalBytes), summary.totalItems))
                        .font(.system(size: 12, weight: .regular, design: .monospaced))
                        .monospacedDigit()
                        .foregroundColor(DesignColors.secondaryText)
                        .lineLimit(1)

                    Spacer()

                    Button(L10n.tr("action.move_to_trash", fallback: "Move to Trash")) {
                        showTrashConfirm = true
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                    .disabled(summary.entries.isEmpty || appState.isScanning || appState.isMovingToTrash)
                }

                // Inline cleanup report
                if let report = appState.lastCleanupReport {
                    cleanupReportBanner(report)
                }

                // Tier 1 — Safe
                tierSection(
                    title: L10n.tr("cleaner.tier1_title", fallback: "Tier 1 — Safe"),
                    entries: tier1Entries,
                    isExpanded: $tier1Expanded,
                    isProtected: false,
                    showSafeSelectActions: true
                )

                // Tier 2 — Re-downloadable
                tierSection(
                    title: L10n.tr("cleaner.tier2_title", fallback: "Tier 2 — Re-downloadable"),
                    entries: tier2Entries,
                    isExpanded: $tier2Expanded,
                    isProtected: false,
                    showSafeSelectActions: false
                )

                // Tier 3 — Protected
                tierSection(
                    title: L10n.tr("cleaner.tier3_title", fallback: "Tier 3 — Protected"),
                    entries: tier3Entries,
                    isExpanded: $tier3Expanded,
                    isProtected: true,
                    showSafeSelectActions: false
                )

                // Bottom links
                HStack(spacing: 16) {
                    Button(L10n.tr("action.manage_exclusions", fallback: "Manage Exclusions")) {
                        appState.showSettingsSheet = true
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(DesignColors.primaryText)

                    Button(L10n.tr("audit.view_history", fallback: "View History")) {
                        appState.openAuditLogSheet()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(DesignColors.secondaryText)

                    Button(L10n.tr("action.open_audit_log", fallback: "Open Audit Log")) {
                        appState.openAuditLogFolder()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(DesignColors.secondaryText)

                    Spacer()
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        .sheet(isPresented: $appState.showAuditLogSheet) {
            AuditLogSheetView()
                .environmentObject(appState)
        }
        .alert(L10n.tr("cleaner.alert_title", fallback: "Move Selected Items to Trash?"), isPresented: $showTrashConfirm) {
            Button(L10n.tr("action.cancel", fallback: "Cancel"), role: .cancel) {}
            Button(L10n.tr("action.move_to_trash", fallback: "Move to Trash"), role: .destructive) {
                appState.moveSelectedToTrash()
            }
        } message: {
            let summary = appState.cleanerSelectionSummary
            Text(L10n.fmt("cleaner.alert_message_format", fallback: "%d items (%@) will be moved to Trash. Protected paths and running apps remain locked.", summary.totalItems, ByteFormatter.formatDisk(summary.totalBytes)))
        }
        .background(
            Group {
                if !showTrashConfirm && !appState.showSettingsSheet {
                    Button("") {
                        toggleFocusedEntry()
                    }
                    .keyboardShortcut(.space, modifiers: [])
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    Button("") {
                        moveFocus(delta: -1)
                    }
                    .keyboardShortcut(.upArrow, modifiers: [])
                    .opacity(0)
                    .frame(width: 0, height: 0)
                    Button("") {
                        moveFocus(delta: 1)
                    }
                    .keyboardShortcut(.downArrow, modifiers: [])
                    .opacity(0)
                    .frame(width: 0, height: 0)
                }
            }
        )
    }

    private func toggleFocusedEntry() {
        guard let id = focusedEntryID,
              let entry = visibleNavigableEntries.first(where: { $0.id == id }),
              entry.isSelectable else {
            return
        }
        appState.toggleSelection(for: entry)
    }

    private func moveFocus(delta: Int) {
        let items = visibleNavigableEntries
        guard !items.isEmpty else {
            focusedEntryID = nil
            return
        }
        if let currentID = focusedEntryID, let idx = items.firstIndex(where: { $0.id == currentID }) {
            let nextIdx = min(items.count - 1, max(0, idx + delta))
            focusedEntryID = items[nextIdx].id
        } else {
            focusedEntryID = delta > 0 ? items.first?.id : items.last?.id
        }
    }

    private func cleanupReportBanner(_ report: CleanupReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(L10n.fmt("cleaner.report_format", fallback: "Moved %d items (%@) to Trash · %d skipped", report.movedCount, ByteFormatter.formatDisk(report.movedBytes), report.skipped.count))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(DesignColors.primaryText)
                Spacer()
                if !report.skipped.isEmpty {
                    Button(showSkippedDetails
                           ? L10n.tr("cleaner.hide_details", fallback: "Hide Details")
                           : L10n.tr("cleaner.show_skipped", fallback: "Show Skipped")) {
                        showSkippedDetails.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(DesignColors.secondaryText)
                }
            }
            if showSkippedDetails && !report.skipped.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(report.skipped.prefix(12)) { skip in
                        HStack(alignment: .top, spacing: 8) {
                            Text(skip.path)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(DesignColors.primaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(skip.path)
                            Spacer()
                            Text(skip.reason)
                                .font(.system(size: 11))
                                .foregroundColor(DesignColors.secondaryText)
                                .lineLimit(1)
                        }
                    }
                    if report.skipped.count > 12 {
                        Text(L10n.fmt("cleaner.more_skipped_format", fallback: "...and %d more (see Audit Log).", report.skipped.count - 12))
                            .font(.system(size: 11))
                            .foregroundColor(DesignColors.tertiaryText)
                    }
                }
            }
        }
        .padding(12)
        .background(DesignColors.surfaceBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(DesignColors.separator, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func tierSection(
        title: String,
        entries: [CacheEntry],
        isExpanded: Binding<Bool>,
        isProtected: Bool,
        showSafeSelectActions: Bool
    ) -> some View {
        var totalBytes: Int64 = 0
        var hasSelectable = false
        var allSelected = true
        for entry in entries {
            totalBytes += entry.sizeBytes
            if entry.isSelectable {
                hasSelectable = true
                if !appState.selectedCacheIDs.contains(entry.id) {
                    allSelected = false
                }
            }
        }
        if !hasSelectable {
            allSelected = false
        }
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title) {
                HStack(spacing: 10) {
                    if showSafeSelectActions && hasSelectable {
                        Button(allSelected
                               ? L10n.tr("cleaner.clear_selection", fallback: "Clear")
                               : L10n.tr("cleaner.select_all_safe", fallback: "Select All Safe")) {
                            if allSelected {
                                appState.clearSafeSelection()
                            } else {
                                appState.selectAllSafeCaches()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(DesignColors.primaryText)
                    }
                    if !isProtected && totalBytes > 0 {
                        Text(ByteFormatter.formatDisk(totalBytes))
                            .font(.system(size: 11, design: .monospaced))
                            .monospacedDigit()
                            .foregroundColor(DesignColors.secondaryText)
                    } else {
                        Text("\(entries.count)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(DesignColors.tertiaryText)
                    }
                    Button(isExpanded.wrappedValue
                           ? L10n.tr("action.hide", fallback: "Hide")
                           : L10n.tr("action.show", fallback: "Show")) {
                        isExpanded.wrappedValue.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(DesignColors.secondaryText)
                }
            }

            if isExpanded.wrappedValue {
                if entries.isEmpty {
                    Text(L10n.tr("cleaner.no_directories", fallback: "No directories detected."))
                        .font(.system(size: 12))
                        .foregroundColor(DesignColors.tertiaryText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(DesignColors.surfaceBackground)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(DesignColors.separator, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            CacheEntryRow(
                                entry: entry,
                                isSelected: appState.selectedCacheIDs.contains(entry.id),
                                isFocused: focusedEntryID == entry.id,
                                onToggle: {
                                    focusedEntryID = entry.id
                                    appState.toggleSelection(for: entry)
                                },
                                onFocus: {
                                    focusedEntryID = entry.id
                                }
                            )
                            if index < entries.count - 1 {
                                Divider()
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
        }
    }
}

private struct CacheEntryRow: View {
    let entry: CacheEntry
    let isSelected: Bool
    let isFocused: Bool
    let onToggle: () -> Void
    let onFocus: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if entry.tier != .tier3Protected {
                Button(action: onToggle) {
                    Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundColor(entry.isSelectable ? DesignColors.primaryText : DesignColors.tertiaryText)
                }
                .buttonStyle(.plain)
                .disabled(!entry.isSelectable)
            } else {
                Spacer().frame(width: 14)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundColor(entry.tier == .tier3Protected ? DesignColors.secondaryText : DesignColors.primaryText)
                    .lineLimit(1)
                if let note = entry.impactNote, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundColor(DesignColors.secondaryText)
                        .lineLimit(1)
                } else {
                    let displayPath = Self.abbreviateHome(entry.path.path)
                    Text(displayPath)
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundColor(DesignColors.tertiaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(displayPath)
                }
            }

            Spacer(minLength: 12)

            if entry.status != .missing && entry.path.path.hasPrefix("/") && !entry.path.path.hasPrefix("/dev/") {
                Button(L10n.tr("action.reveal_in_finder", fallback: "Reveal")) {
                    NSWorkspace.shared.activateFileViewerSelecting([entry.path])
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .regular))
                .foregroundColor(DesignColors.tertiaryText)
            }

            trailingLabel
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(isFocused ? DesignColors.separator.opacity(0.22) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture {
            if entry.tier != .tier3Protected {
                onFocus()
            }
        }
    }

    private static func abbreviateHome(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    @ViewBuilder
    private var trailingLabel: some View {
        switch entry.status {
        case .protected:
            Text(L10n.tr("status.protected", fallback: "Protected"))
                .font(.system(size: 12, weight: .regular))
                .foregroundColor(DesignColors.secondaryText)
        case .runningApp:
            Text(L10n.tr("status.running", fallback: "Running"))
                .font(.system(size: 12, weight: .regular))
                .foregroundColor(DesignColors.secondaryText)
        case .permissionDenied:
            Text(L10n.tr("cleaner.fda_required", fallback: "FDA Required"))
                .font(.system(size: 11, weight: .regular))
                .foregroundColor(Color.orange)
        case .missing:
            Text("—")
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(DesignColors.tertiaryText)
        case .ready:
            if entry.itemCount > 0 {
                Text("\(ByteFormatter.formatDisk(entry.sizeBytes)) · \(entry.itemCount)")
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(DesignColors.primaryText)
            } else {
                Text("—")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(DesignColors.tertiaryText)
            }
        }
    }
}
