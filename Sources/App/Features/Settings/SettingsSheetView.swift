import SwiftUI
import AppKit
import SysPaneCore

struct SettingsSheetView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(L10n.tr("nav.settings", fallback: "Settings"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(DesignColors.primaryText)
                Spacer()
                Button(L10n.tr("action.done", fallback: "Done")) {
                    dismiss()
                }
                .buttonStyle(PrimaryActionButtonStyle())
            }

            // Custom Exclusions
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(L10n.tr("settings.custom_exclusions", fallback: "Custom Exclusions")) {
                    Button(L10n.tr("action.add_folder", fallback: "Add Folder...")) {
                        pickExclusionFolder()
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                }

                VStack(spacing: 0) {
                    if appState.customExclusions.isEmpty {
                        Text(L10n.tr("settings.no_exclusions", fallback: "No custom exclusions configured."))
                            .font(.system(size: 12))
                            .foregroundColor(DesignColors.tertiaryText)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(appState.customExclusions.enumerated()), id: \.element) { index, path in
                                    HStack(spacing: 8) {
                                        Text(path)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(DesignColors.primaryText)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                            .help(path)
                                        Spacer()
                                        Button(L10n.tr("action.remove", fallback: "Remove")) {
                                            appState.removeExclusion(path: path)
                                        }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(DesignColors.secondaryText)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 28)
                                    if index < appState.customExclusions.count - 1 {
                                        Divider()
                                    }
                                }
                            }
                        }
                        .frame(maxHeight: 180)
                    }
                }
                .background(DesignColors.surfaceBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(DesignColors.separator, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            // Permissions & Audit Log
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(L10n.tr("settings.permissions_privacy", fallback: "Permissions & Privacy"))
                VStack(spacing: 0) {
                    HStack {
                        Text(L10n.tr("settings.full_disk_access", fallback: "Full Disk Access"))
                            .font(.system(size: 13))
                        Spacer()
                        Text(appState.fdaStatus == .active
                             ? L10n.tr("status.active", fallback: "Active")
                             : L10n.tr("status.limited", fallback: "Limited"))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(appState.fdaStatus == .active ? Color.green : Color.orange)
                        Button(L10n.tr("action.open_settings", fallback: "Open System Settings")) {
                            PermissionsChecker.openFullDiskAccessSettings()
                        }
                        .buttonStyle(SecondaryActionButtonStyle())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    Divider()
                    HStack {
                        Text(L10n.tr("settings.local_audit_log", fallback: "Local Audit Log"))
                            .font(.system(size: 13))
                        Spacer()
                        Button(L10n.tr("action.open_audit_log", fallback: "Open Audit Log")) {
                            appState.openAuditLogFolder()
                        }
                        .buttonStyle(SecondaryActionButtonStyle())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .background(DesignColors.surfaceBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(DesignColors.separator, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            Text(L10n.tr("settings.privacy_note", fallback: "SysPane runs locally with zero telemetry and no background agents. The only network request occurs when you manually click Check for Updates."))
                .font(.system(size: 11))
                .foregroundColor(DesignColors.tertiaryText)
        }
        .padding(24)
        .frame(width: 520)
        .background(DesignColors.windowBackground)
    }

    private func pickExclusionFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = L10n.tr("action.exclude", fallback: "Exclude")
        if panel.runModal() == .OK, let url = panel.url {
            appState.addExclusion(path: url.path)
        }
    }
}
