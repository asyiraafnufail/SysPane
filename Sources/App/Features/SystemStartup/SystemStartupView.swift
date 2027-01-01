import SwiftUI
import AppKit
import UniformTypeIdentifiers
import SysPaneCore

struct SystemStartupView: View {
    @EnvironmentObject private var appState: AppState
    @State private var inspectedAgent: LaunchAgentItem?
    @State private var inspectedPlistText: String = ""
    @State private var agentSearchText: String = ""
    @State private var agentScopeFilter: LaunchAgentScope? = nil

    private var filteredLaunchAgents: [LaunchAgentItem] {
        let query = agentSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return appState.launchAgents.filter { agent in
            if let scope = agentScopeFilter, agent.scope != scope { return false }
            if !query.isEmpty && !agent.label.lowercased().contains(query) { return false }
            return true
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .center) {
                    Text(L10n.tr("nav.system", fallback: "System & Startup"))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(DesignColors.primaryText)
                    Spacer()
                    Button(L10n.tr("action.refresh", fallback: "Refresh")) {
                        appState.refreshAll()
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                    .disabled(appState.isRefreshing)
                }

                memorySection
                if let sensors = appState.thermalSensors, sensors.cpuTemperatureCelsius != nil || !sensors.fans.isEmpty {
                    thermalFansSection(sensors)
                }
                launchAgentsSection
                quickActionsSection
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        .sheet(item: $inspectedAgent) { agent in
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(agent.label)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(DesignColors.primaryText)
                        Text(agent.plistURL.path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(DesignColors.secondaryText)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button(L10n.tr("action.close", fallback: "Close")) {
                        inspectedAgent = nil
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                }

                Divider()

                ScrollView {
                    Text(inspectedPlistText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(DesignColors.primaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(12)
                }
                .background(DesignColors.surfaceBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(DesignColors.separator, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .padding(20)
            .frame(minWidth: 540, minHeight: 380)
            .background(DesignColors.windowBackground)
        }
    }

    private var memorySection: some View {
        let mem = appState.systemMetrics?.memory
        let swap = appState.systemMetrics?.swap
        let total = max(1, Double(mem?.totalBytes ?? 0))

        let segments: [BarSegment] = [
            BarSegment(id: "active", fraction: Double(mem?.activeBytes ?? 0) / total, color: DesignColors.primaryText),
            BarSegment(id: "wired", fraction: Double(mem?.wiredBytes ?? 0) / total, color: DesignColors.primaryText.opacity(0.65)),
            BarSegment(id: "compressed", fraction: Double(mem?.compressedBytes ?? 0) / total, color: Color.secondary.opacity(0.5)),
            BarSegment(id: "free", fraction: Double(mem?.freeBytes ?? 0) / total, color: Color.clear)
        ]

        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(L10n.tr("system.memory_swap", fallback: "Memory & Swap")) {
                if let ps = mem?.pageSize, ps > 0 {
                    Text(L10n.fmt("system.page_size_format", fallback: "Page Size: %llu B", ps))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(DesignColors.tertiaryText)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                SegmentedFlatBar(segments: segments, height: 6)
                    .padding(.horizontal, 12)
                    .padding(.top, 12)

                Divider()

                VStack(spacing: 0) {
                    MetricRow(label: L10n.tr("system.active", fallback: "Active"), value: mem.map { ByteFormatter.formatMemoryGiB($0.activeBytes) } ?? "—")
                    Divider()
                    MetricRow(label: L10n.tr("system.wired", fallback: "Wired"), value: mem.map { ByteFormatter.formatMemoryGiB($0.wiredBytes) } ?? "—")
                    Divider()
                    MetricRow(label: L10n.tr("system.compressed", fallback: "Compressed"), value: mem.map { ByteFormatter.formatMemoryGiB($0.compressedBytes) } ?? "—")
                    Divider()
                    MetricRow(label: L10n.tr("system.free", fallback: "Free"), value: mem.map { ByteFormatter.formatMemoryGiB($0.freeBytes) } ?? "—")
                    Divider()
                    MetricRow(
                        label: L10n.tr("system.swap_used", fallback: "Swap Used"),
                        value: swap.map { "\(ByteFormatter.formatMemoryGiB($0.usedBytes)) / \(ByteFormatter.formatMemoryGiB($0.totalBytes))" } ?? "—"
                    )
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

    private func thermalFansSection(_ sensors: ThermalSensorsInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(L10n.tr("system.thermal_fans", fallback: "Thermal & Fans")) {
                Text(L10n.tr("status.read_only", fallback: "Read-only"))
                    .font(.system(size: 11))
                    .foregroundColor(DesignColors.tertiaryText)
            }
            VStack(spacing: 0) {
                if let cpu = sensors.cpuTemperatureCelsius {
                    MetricRow(
                        label: L10n.tr("system.cpu_temperature", fallback: "CPU Temperature"),
                        value: String(format: "%.1f °C", cpu),
                        tone: cpu > 90 ? .critical : (cpu > 75 ? .warning : .good)
                    )
                }
                ForEach(Array(sensors.fans.enumerated()), id: \.element.id) { idx, fan in
                    if idx > 0 || sensors.cpuTemperatureCelsius != nil { Divider() }
                    MetricRow(
                        label: L10n.fmt("system.fan_speed_format", fallback: "Fan %d", fan.index + 1),
                        value: "\(fan.rpm) RPM"
                    )
                }
            }
            .background(DesignColors.surfaceBackground)
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(DesignColors.separator, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private var launchAgentsSection: some View {
        let agents = filteredLaunchAgents
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(L10n.tr("system.launch_agents", fallback: "LaunchAgents & Daemons")) {
                Text(L10n.fmt("system.showing_count_format", fallback: "Showing %d / %d", agents.count, appState.launchAgents.count))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(DesignColors.tertiaryText)
            }

            HStack(spacing: 8) {
                TextField(L10n.tr("system.search_placeholder", fallback: "Filter labels..."), text: $agentSearchText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                scopeFilterButton(nil, title: L10n.tr("system.scope_all", fallback: "All"))
                scopeFilterButton(.userAgent, title: L10n.tr("system.scope_user", fallback: "User"))
                scopeFilterButton(.systemAgent, title: L10n.tr("system.scope_system", fallback: "System"))
                scopeFilterButton(.systemDaemon, title: L10n.tr("system.scope_daemon", fallback: "Daemon"))
            }

            LazyVStack(spacing: 0) {
                if agents.isEmpty {
                    MetricRow(label: L10n.tr("system.no_plists", fallback: "No third-party plists found"), value: "0", tone: .neutral)
                } else {
                    ForEach(Array(agents.enumerated()), id: \.element.id) { index, agent in
                        HStack(spacing: 12) {
                            Text(agent.label)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(DesignColors.primaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(agent.plistURL.path)
                            Spacer(minLength: 8)
                            Text(scopeLabel(agent.scope))
                                .font(.system(size: 11))
                                .foregroundColor(DesignColors.secondaryText)
                                .frame(width: 56, alignment: .trailing)
                            Text(stateLabel(agent.state))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(DesignColors.secondaryText)
                                .frame(width: 56, alignment: .trailing)
                            Button(L10n.tr("action.reveal_in_finder", fallback: "Reveal")) {
                                NSWorkspace.shared.activateFileViewerSelecting([agent.plistURL])
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(DesignColors.primaryText)
                            Button(L10n.tr("action.inspect", fallback: "Inspect")) {
                                inspectPlist(agent)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(DesignColors.secondaryText)
                        }
                        .frame(minHeight: 28)
                        .padding(.horizontal, 12)
                        if index < agents.count - 1 {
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

    private var quickActionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(L10n.tr("system.quick_actions", fallback: "Quick Actions & Support"))

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Button(L10n.tr("system.flush_dns", fallback: "Flush DNS Cache")) {
                            appState.flushDNSCache()
                        }
                        .buttonStyle(SecondaryActionButtonStyle())

                        Button(L10n.tr("system.restart_finder", fallback: "Restart Finder")) {
                            appState.restartFinder()
                        }
                        .buttonStyle(SecondaryActionButtonStyle())
                        Spacer()
                    }

                    HStack(spacing: 10) {
                        Button(L10n.tr("action.copy_diagnostic_info", fallback: "Copy Diagnostic Info")) {
                            appState.copyDiagnosticInfo()
                        }
                        .buttonStyle(SecondaryActionButtonStyle())

                        Button(L10n.tr("action.export_report", fallback: "Export Report...")) {
                            exportReportViaSavePanel()
                        }
                        .buttonStyle(SecondaryActionButtonStyle())

                        Button(L10n.tr("action.check_for_updates", fallback: "Check for Updates")) {
                            appState.checkForUpdates()
                        }
                        .buttonStyle(SecondaryActionButtonStyle())
                        .disabled(appState.isCheckingUpdates)
                        Spacer()
                    }
                }

                Text(L10n.tr("system.flush_dns_note", fallback: "Flush DNS Cache requires administrator password when clicked."))
                    .font(.system(size: 11))
                    .foregroundColor(DesignColors.tertiaryText)

                if let feedback = appState.actionFeedback {
                    Text(feedback)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(DesignColors.secondaryText)
                }

                if let status = appState.updateStatusText {
                    HStack(spacing: 8) {
                        Text(status)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(DesignColors.secondaryText)
                        if let url = appState.updateReleaseURL {
                            Button(L10n.tr("action.open_release_page", fallback: "Open Release Page")) {
                                NSWorkspace.shared.open(url)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(DesignColors.primaryText)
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
    }

    private func scopeFilterButton(_ scope: LaunchAgentScope?, title: String) -> some View {
        let selected = agentScopeFilter == scope
        return Button(title) {
            agentScopeFilter = scope
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: selected ? .semibold : .regular))
        .foregroundColor(selected ? DesignColors.primaryText : DesignColors.secondaryText)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(selected ? DesignColors.surfaceBackground : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(selected ? DesignColors.separator : Color.clear, lineWidth: 1))
    }

    private func exportReportViaSavePanel() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "syspane-report.md"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            appState.exportDiagnosticReport(to: url)
        }
    }

    private func inspectPlist(_ agent: LaunchAgentItem) {
        let url = agent.plistURL
        inspectedPlistText = L10n.tr("status.reading", fallback: "Reading...")
        inspectedAgent = agent
        let maxBytes = 512 * 1024

        Task.detached(priority: .userInitiated) {
            let text: String
            if let handle = try? FileHandle(forReadingFrom: url) {
                defer { try? handle.close() }
                let data = (try? handle.read(upToCount: maxBytes + 1)) ?? Data()
                let truncated = data.count > maxBytes
                let slice = truncated ? data.prefix(maxBytes) : data[...]
                if let utf8 = String(data: slice, encoding: .utf8) {
                    text = truncated ? (utf8 + "\n\n... [Truncated at 512 KB]") : utf8
                } else if !truncated,
                          let plist = try? PropertyListSerialization.propertyList(from: Data(slice), options: [], format: nil) {
                    text = String(describing: plist)
                } else {
                    text = L10n.tr("system.plist_read_error", fallback: "Unable to read plist contents.")
                }
            } else {
                text = L10n.tr("system.plist_read_error", fallback: "Unable to read plist contents.")
            }

            await MainActor.run {
                if inspectedAgent?.id == agent.id {
                    inspectedPlistText = text
                }
            }
        }
    }

    private func scopeLabel(_ scope: LaunchAgentScope) -> String {
        switch scope {
        case .userAgent: return L10n.tr("system.scope_user", fallback: "User")
        case .systemAgent: return L10n.tr("system.scope_system", fallback: "System")
        case .systemDaemon: return L10n.tr("system.scope_daemon", fallback: "Daemon")
        }
    }

    private func stateLabel(_ state: LaunchAgentState) -> String {
        switch state {
        case .loaded: return L10n.tr("system.state_loaded", fallback: "Loaded")
        case .idle: return L10n.tr("system.state_idle", fallback: "Idle")
        }
    }
}
