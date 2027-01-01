import SwiftUI
import SysPaneCore

struct BatteryView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        if let bat = appState.battery {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(alignment: .center) {
                        Text(L10n.tr("nav.battery", fallback: "Battery"))
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(DesignColors.primaryText)
                        Spacer()
                        Button(L10n.tr("action.refresh", fallback: "Refresh")) {
                            appState.refreshAll()
                        }
                        .buttonStyle(PrimaryActionButtonStyle())
                        .disabled(appState.isRefreshing)
                    }

                    // Top summary block
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 32) {
                            summaryColumn(
                                label: L10n.tr("battery.health", fallback: "HEALTH"),
                                value: bat.healthPercent.map { String(format: "%.1f%%", $0) } ?? "—",
                                statusWord: healthWord(bat.healthPercent),
                                tone: healthTone(bat.healthPercent)
                            )
                            summaryColumn(
                                label: L10n.tr("battery.cycle_count", fallback: "CYCLE COUNT"),
                                value: "\(bat.cycleCount)",
                                tone: .neutral
                            )
                            summaryColumn(
                                label: L10n.tr("battery.state", fallback: "STATE"),
                                value: chargingLabel(bat.chargingState),
                                tone: .neutral
                            )
                            Spacer()
                        }

                        FlatBar(
                            fraction: min(1.0, max(0.0, (bat.healthPercent ?? 0) / 100.0)),
                            tone: healthTone(bat.healthPercent),
                            height: 4
                        )
                    }
                    .padding(16)
                    .background(DesignColors.surfaceBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(DesignColors.separator, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    // Specifications table
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(L10n.tr("battery.specifications", fallback: "Specifications"))
                        VStack(spacing: 0) {
                            Group {
                                MetricRow(
                                    label: L10n.tr("battery.max_design", fallback: "Current Max / Design"),
                                    value: "\(bat.maxCapacityMah) / \(bat.designCapacityMah) mAh"
                                )
                                Divider()
                                MetricRow(
                                    label: L10n.tr("battery.current_charge", fallback: "Current Charge"),
                                    value: bat.chargePercent.map { String(format: "%.0f%% (%d mAh)", $0, bat.currentCapacityMah) } ?? "\(bat.currentCapacityMah) mAh"
                                )
                                Divider()
                                MetricRow(label: L10n.tr("battery.voltage", fallback: "Voltage"), value: "\(bat.voltageMV) mV")
                                Divider()
                                MetricRow(label: L10n.tr("battery.amperage", fallback: "Amperage"), value: "\(bat.amperageMA) mA")
                                Divider()
                            }
                            Group {
                                MetricRow(label: L10n.tr("battery.power_draw", fallback: "Power Draw"), value: String(format: "%.2f W", bat.powerWatts))
                                Divider()
                                MetricRow(
                                    label: L10n.tr("battery.adapter_rated", fallback: "Adapter Rated"),
                                    value: adapterText(bat)
                                )
                                Divider()
                                MetricRow(
                                    label: L10n.tr("battery.time_estimate", fallback: "Time Estimate"),
                                    value: formatTimeEstimate(bat.timeEstimateMinutes)
                                )
                                Divider()
                                MetricRow(
                                    label: L10n.tr("battery.temperature", fallback: "Temperature"),
                                    value: bat.temperatureCelsius.map { String(format: "%.2f °C", $0) } ?? "—"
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

                    if appState.healthHistory.contains(where: { $0.batteryHealthPercent != nil }) {
                        batteryHistorySection
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
            }
        } else {
            EmptyStateBlock(
                systemImage: "battery.0",
                title: L10n.tr("status.no_battery", fallback: "No internal battery detected"),
                description: L10n.tr("battery.desktop_description", fallback: "This Mac appears to be powered directly by AC without an internal battery pack.")
            )
        }
    }

    private var batteryHistorySection: some View {
        let trend = HealthHistoryService.summarizeTrend(points: appState.healthHistory)
        let recent = Array(appState.healthHistory.suffix(5).reversed())
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(L10n.tr("history.title", fallback: "Health History")) {
                if let hd = trend.batteryHealthDelta, let cd = trend.batteryCyclesDelta {
                    Text(L10n.fmt("history.battery_trend_format", fallback: "Battery Δ %+.1f%% · Cycles Δ +%d", hd, cd))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(DesignColors.secondaryText)
                } else {
                    Text(L10n.fmt("history.days_format", fallback: "%d days recorded", trend.recordedDays))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(DesignColors.tertiaryText)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(recent.enumerated()), id: \.element.id) { idx, pt in
                    let hp = pt.batteryHealthPercent.map { String(format: "%.1f%%", $0) } ?? "—"
                    let cyc = pt.batteryCycles.map { "\($0) cycles" } ?? "—"
                    MetricRow(label: pt.dayKey, value: "\(hp) · \(cyc)")
                    if idx < recent.count - 1 { Divider() }
                }
            }
            .background(DesignColors.surfaceBackground)
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(DesignColors.separator, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func summaryColumn(label: String, value: String, statusWord: String? = nil, tone: StatusTone) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.6)
                .foregroundColor(DesignColors.secondaryText)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(.system(size: 26, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(tone == .neutral ? DesignColors.primaryText : tone.color)
                if let statusWord = statusWord {
                    Text(statusWord)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(tone.color)
                }
            }
        }
    }

    private func healthWord(_ health: Double?) -> String? {
        guard let h = health else { return nil }
        if h < 80 { return L10n.tr("status.critical", fallback: "Critical") }
        if h < 85 { return L10n.tr("status.fair", fallback: "Fair") }
        return L10n.tr("status.nominal", fallback: "Nominal")
    }

    private func healthTone(_ health: Double?) -> StatusTone {
        guard let h = health else { return .neutral }
        if h < 80 { return .critical }
        if h < 85 { return .warning }
        return .good
    }

    private func chargingLabel(_ state: BatteryChargingState) -> String {
        switch state {
        case .charging: return L10n.tr("status.charging", fallback: "Charging")
        case .discharging: return L10n.tr("status.discharging", fallback: "Discharging")
        case .acConnected: return L10n.tr("status.ac_connected", fallback: "AC Connected")
        case .full: return L10n.tr("status.full", fallback: "Full")
        case .unknown: return L10n.tr("status.unknown", fallback: "Unknown")
        }
    }

    private func adapterText(_ bat: BatteryInfo) -> String {
        if let watts = bat.adapterWatts {
            if let name = bat.adapterName, !name.isEmpty {
                return "\(watts) W · \(name)"
            }
            return "\(watts) W"
        }
        return L10n.tr("battery.not_connected", fallback: "Not connected")
    }

    private func formatTimeEstimate(_ minutes: Int?) -> String {
        guard let mins = minutes, mins > 0 else { return "—" }
        let h = mins / 60
        let m = mins % 60
        return String(format: "%dh %02dm", h, m)
    }
}
