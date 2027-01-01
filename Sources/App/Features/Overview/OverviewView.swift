import SwiftUI
import SysPaneCore

struct OverviewView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Header
                HStack(alignment: .center) {
                    Text(L10n.tr("nav.overview", fallback: "Overview"))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(DesignColors.primaryText)
                    Spacer()
                    Button(L10n.tr("action.refresh", fallback: "Refresh")) {
                        appState.refreshAll()
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                    .disabled(appState.isRefreshing)
                }

                // Flat 2 x 2 grid separated by hairline borders
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ssdFreeCell
                        Rectangle().fill(DesignColors.separator).frame(width: 1)
                        ssdHealthCell
                    }
                    Rectangle().fill(DesignColors.separator).frame(height: 1)
                    HStack(spacing: 0) {
                        batteryCell
                        Rectangle().fill(DesignColors.separator).frame(width: 1)
                        ramSwapCell
                    }
                }
                .background(DesignColors.surfaceBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(DesignColors.separator, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                // System State 2-column table
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(L10n.tr("overview.system_state", fallback: "System State"))
                    VStack(spacing: 0) {
                        MetricRow(
                            label: L10n.tr("overview.thermal_state", fallback: "Thermal State"),
                            value: thermalText,
                            tone: thermalTone
                        )
                        Divider()
                        MetricRow(
                            label: L10n.tr("overview.spotlight_indexing", fallback: "Spotlight Indexing"),
                            value: spotlightText,
                            tone: .neutral
                        )
                        Divider()
                        MetricRow(
                            label: L10n.tr("overview.boot_volume", fallback: "Boot Volume"),
                            value: bootVolumeText,
                            useMiddleTruncation: true
                        )
                        Divider()
                        MetricRow(
                            label: L10n.tr("overview.architecture", fallback: "Architecture"),
                            value: architectureText
                        )
                        if let cpu = appState.thermalSensors?.cpuTemperatureCelsius {
                            Divider()
                            MetricRow(
                                label: L10n.tr("system.cpu_temperature", fallback: "CPU Temperature"),
                                value: String(format: "%.1f °C", cpu)
                            )
                        }
                        if let firstFan = appState.thermalSensors?.fans.first {
                            Divider()
                            MetricRow(
                                label: L10n.tr("system.fan_speed", fallback: "Fan Speed"),
                                value: "\(firstFan.rpm) RPM"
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
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
    }

    private var ssdFreeCell: some View {
        let apfs = appState.storage?.apfs
        let total = Double(apfs?.totalBytes ?? 0)
        let freeBytes = apfs?.importantAvailableBytes ?? 0
        let freeFraction = total > 0 ? Double(freeBytes) / total : 0
        let tone: StatusTone
        let statusWord: String
        if total == 0 {
            tone = .neutral
            statusWord = "—"
        } else if freeFraction < 0.10 {
            tone = .critical
            statusWord = L10n.tr("status.critical", fallback: "Critical")
        } else if freeFraction < 0.20 {
            tone = .warning
            statusWord = L10n.tr("status.low", fallback: "Low")
        } else {
            tone = .good
            statusWord = L10n.tr("status.nominal", fallback: "Nominal")
        }

        let usedFraction = total > 0 ? max(0, min(1, 1.0 - freeFraction)) : 0

        return MetricCell(
            title: L10n.tr("overview.ssd_free", fallback: "SSD FREE"),
            heroValue: apfs != nil ? ByteFormatter.formatDisk(freeBytes) : "—",
            heroUnit: statusWord,
            tone: tone,
            barFraction: usedFraction,
            detail: apfs != nil
                ? L10n.fmt("overview.purgeable_format", fallback: "Purgeable: %@", ByteFormatter.formatDisk(apfs!.purgeableBytes))
                : L10n.tr("overview.reading_volume", fallback: "Reading volume...")
        )
    }

    private var ssdHealthCell: some View {
        let smart = appState.storage?.smart
        let hero: String
        let statusWord: String
        let tone: StatusTone
        let fraction: Double
        let detail: String

        if let s = smart {
            if let health = s.healthPercent {
                hero = "\(health)%"
                fraction = Double(health) / 100.0
                if s.overallStatus == .failing || (s.mediaErrors ?? 0) > 0 || health < 80 {
                    tone = .critical
                    statusWord = L10n.tr("status.critical", fallback: "Critical")
                } else if health < 85 {
                    tone = .warning
                    statusWord = L10n.tr("status.fair", fallback: "Fair")
                } else {
                    tone = .good
                    statusWord = L10n.tr("status.verified", fallback: "Verified")
                }
            } else {
                hero = s.overallStatus == .verified
                    ? L10n.tr("status.verified", fallback: "Verified")
                    : (s.overallStatus == .failing ? L10n.tr("status.failing", fallback: "Failing") : "—")
                statusWord = sourceLabel(s.source)
                tone = s.overallStatus == .failing ? .critical : (s.overallStatus == .verified ? .good : .neutral)
                fraction = s.overallStatus == .verified ? 1.0 : 0.0
            }
            if let tb = s.dataWrittenTB {
                detail = L10n.fmt("overview.written_source_format", fallback: "Written: %.1f TB · %@", tb, sourceLabel(s.source))
            } else {
                detail = L10n.fmt("overview.source_format", fallback: "Source: %@", sourceLabel(s.source))
            }
        } else {
            hero = "—"
            statusWord = L10n.tr("status.reading", fallback: "Reading")
            tone = .neutral
            fraction = 0
            detail = L10n.tr("overview.checking_smart", fallback: "Checking SMART status...")
        }

        return MetricCell(
            title: L10n.tr("overview.ssd_health", fallback: "SSD HEALTH"),
            heroValue: hero,
            heroUnit: statusWord,
            tone: tone,
            barFraction: fraction,
            detail: detail
        )
    }

    private var batteryCell: some View {
        guard let bat = appState.battery else {
            return MetricCell(
                title: L10n.tr("overview.battery", fallback: "BATTERY"),
                heroValue: L10n.tr("status.na", fallback: "N/A"),
                heroUnit: "",
                tone: .neutral,
                barFraction: 0,
                detail: L10n.tr("status.no_battery", fallback: "No internal battery detected")
            )
        }

        let health = bat.healthPercent ?? 0
        let tone: StatusTone
        let statusWord: String
        if bat.healthPercent == nil {
            tone = .neutral
            statusWord = "—"
        } else if health < 80 {
            tone = .critical
            statusWord = L10n.tr("status.critical", fallback: "Critical")
        } else if health < 85 {
            tone = .warning
            statusWord = L10n.tr("status.fair", fallback: "Fair")
        } else {
            tone = .good
            statusWord = L10n.tr("status.nominal", fallback: "Nominal")
        }

        let hero = bat.healthPercent.map { String(format: "%.0f%%", $0) } ?? "—"
        let detail = L10n.fmt("overview.cycles_format", fallback: "Cycles: %d · %@", bat.cycleCount, chargingLabel(bat.chargingState))

        return MetricCell(
            title: L10n.tr("overview.battery", fallback: "BATTERY"),
            heroValue: hero,
            heroUnit: statusWord,
            tone: tone,
            barFraction: min(1.0, max(0.0, health / 100.0)),
            detail: detail
        )
    }

    private var ramSwapCell: some View {
        let mem = appState.systemMetrics?.memory
        let swap = appState.systemMetrics?.swap
        let usedStr = mem.map { ByteFormatter.formatMemoryGiB($0.usedBytes) } ?? "—"
        let totalStr = mem.map { ByteFormatter.formatMemoryGiB($0.totalBytes) } ?? "—"
        let swapStr = swap.map { ByteFormatter.formatMemoryGiB($0.usedBytes) } ?? "—"
        let fraction = mem?.usedFraction ?? 0

        return MetricCell(
            title: L10n.tr("overview.ram_swap", fallback: "RAM & SWAP"),
            heroValue: usedStr,
            heroUnit: "/ \(totalStr)",
            tone: .neutral,
            barFraction: fraction,
            detail: L10n.fmt("overview.swap_used_format", fallback: "Swap Used: %@", swapStr),
            monochromeBar: true
        )
    }

    private var thermalText: String {
        switch appState.systemMetrics?.thermal ?? .nominal {
        case .nominal: return L10n.tr("status.nominal", fallback: "Nominal")
        case .fair: return L10n.tr("status.fair", fallback: "Fair")
        case .serious: return L10n.tr("status.serious", fallback: "Serious")
        case .critical: return L10n.tr("status.critical", fallback: "Critical")
        }
    }

    private var thermalTone: StatusTone {
        switch appState.systemMetrics?.thermal ?? .nominal {
        case .nominal: return .good
        case .fair: return .warning
        case .serious, .critical: return .critical
        }
    }

    private var spotlightText: String {
        switch appState.systemMetrics?.spotlight ?? .unknown("—") {
        case .enabled: return L10n.tr("status.enabled", fallback: "Enabled")
        case .disabled: return L10n.tr("status.disabled", fallback: "Disabled")
        case .indexing: return L10n.tr("status.indexing", fallback: "Indexing")
        case .unknown(let msg): return msg.isEmpty ? L10n.tr("status.unknown", fallback: "Unknown") : msg
        }
    }

    private var bootVolumeText: String {
        guard let apfs = appState.storage?.apfs else { return "—" }
        if let model = apfs.bootDiskMediaName, !model.isEmpty {
            return "\(apfs.bootDiskIdentifier) · \(model)"
        }
        return apfs.bootDiskIdentifier
    }

    private var architectureText: String {
        guard let m = appState.systemMetrics else { return "—" }
        return "\(m.architecture) · \(m.hardwareModel) · macOS \(m.osVersion)"
    }

    private func sourceLabel(_ source: SmartDataSource) -> String {
        switch source {
        case .nativeNVMe: return L10n.tr("source.native_nvme", fallback: "Native NVMe")
        case .smartctl: return L10n.tr("source.smartctl", fallback: "smartctl")
        case .diskutil: return L10n.tr("source.diskutil", fallback: "OS Diskutil")
        case .unavailable: return L10n.tr("source.unavailable", fallback: "Unavailable")
        }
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
}

private struct MetricCell: View {
    let title: String
    let heroValue: String
    let heroUnit: String
    let tone: StatusTone
    let barFraction: Double
    let detail: String
    var monochromeBar: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.6)
                .foregroundColor(DesignColors.secondaryText)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(heroValue)
                    .font(.system(size: 26, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(DesignColors.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if !heroUnit.isEmpty {
                    Text(heroUnit)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(tone == .neutral ? DesignColors.secondaryText : tone.color)
                        .lineLimit(1)
                }
            }

            FlatBar(fraction: barFraction, tone: tone, height: 4, monochrome: monochromeBar)

            Text(detail)
                .font(.system(size: 11, weight: .regular))
                .monospacedDigit()
                .foregroundColor(DesignColors.secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
