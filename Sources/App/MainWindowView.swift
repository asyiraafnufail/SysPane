import SwiftUI
import SysPaneCore

struct MainWindowView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 0) {
                // Compact wordmark header
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(L10n.tr("app.name", fallback: "SysPane"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(DesignColors.primaryText)
                    Text("v\(appState.appVersion)")
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundColor(DesignColors.tertiaryText)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)

                // 5 flat navigation items
                VStack(spacing: 2) {
                    ForEach(NavigationTab.allCases) { tab in
                        SidebarItemRow(
                            tab: tab,
                            isSelected: appState.selectedTab == tab
                        ) {
                            appState.selectedTab = tab
                        }
                    }
                }
                .padding(.horizontal, 8)

                Spacer()

                Divider()

                // Sidebar footer: FDA status + Settings text link
                HStack(spacing: 8) {
                    Text(appState.fdaStatus == .active
                         ? L10n.tr("status.fda_active", fallback: "FDA: Active")
                         : L10n.tr("status.fda_limited", fallback: "FDA: Limited"))
                        .font(.system(size: 11, weight: .regular))
                        .foregroundColor(appState.fdaStatus == .active ? DesignColors.secondaryText : Color.orange)
                    Spacer()
                    Button(L10n.tr("nav.settings", fallback: "Settings")) {
                        appState.showSettingsSheet = true
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(DesignColors.secondaryText)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .frame(minWidth: 192, idealWidth: 192, maxWidth: 210)
            .background(DesignColors.windowBackground)
        } detail: {
            VStack(spacing: 0) {
                if appState.isTranslocated || appState.hasDiskAccessError || (appState.selectedTab == .cleaner && appState.fdaStatus == .limited) {
                    VStack(spacing: 8) {
                        if appState.isTranslocated {
                            InlineBanner(
                                message: L10n.tr("banner.translocation", fallback: "SysPane is running from a translocated path. Move it to /Applications for normal operation."),
                                tone: .warning
                            )
                        }
                        if appState.hasDiskAccessError {
                            InlineBanner(
                                message: L10n.tr("banner.disk_error", fallback: "Unable to read boot disk metadata. Some storage details may be incomplete."),
                                tone: .critical,
                                actionTitle: L10n.tr("action.refresh", fallback: "Refresh")
                            ) {
                                appState.refreshAll()
                            }
                        }
                        if appState.selectedTab == .cleaner && appState.fdaStatus == .limited {
                            InlineBanner(
                                message: L10n.tr("banner.fda_limited", fallback: "Full Disk Access is limited. Some browser and system cache folders cannot be scanned."),
                                tone: .warning,
                                actionTitle: L10n.tr("action.open_settings", fallback: "Open System Settings")
                            ) {
                                PermissionsChecker.openFullDiskAccessSettings()
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                }

                Group {
                    switch appState.selectedTab {
                    case .overview:
                        OverviewView()
                    case .cleaner:
                        CleanerView()
                    case .storage:
                        StorageView()
                    case .battery:
                        BatteryView()
                    case .system:
                        SystemStartupView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(DesignColors.windowBackground)
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $appState.showSettingsSheet) {
            SettingsSheetView()
                .environmentObject(appState)
        }
    }
}

private struct SidebarItemRow: View {
    let tab: NavigationTab
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 13, weight: .regular))
                    .frame(width: 16, alignment: .center)
                    .foregroundColor(isSelected ? DesignColors.primaryText : DesignColors.secondaryText)
                Text(tab.title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundColor(isSelected ? DesignColors.primaryText : DesignColors.secondaryText)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? DesignColors.surfaceBackground : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isSelected ? DesignColors.separator : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
