import SwiftUI
import SysPaneCore

struct StorageView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .center) {
                    Text(L10n.tr("nav.storage", fallback: "Storage & SSD"))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(DesignColors.primaryText)
                    Spacer()
                    Button(L10n.tr("action.refresh", fallback: "Refresh")) {
                        appState.refreshAll()
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                    .disabled(appState.isRefreshing)
                }

                apfsSection
                smartSection
                snapshotsSection

                if let bootCamp = appState.storage?.bootCampVolumes, !bootCamp.isEmpty {
                    bootCampSection(bootCamp)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
    }

    private var apfsSection: some View {
        let apfs = appState.storage?.apfs
        let total = max(1, Double(apfs?.totalBytes ?? 0))
        let used = Double(apfs?.usedBytes ?? 0)
        let purgeable = Double(apfs?.purgeableBytes ?? 0)
        let actualUsed = max(0, used - purgeable)
        let free = Double(apfs?.availableBytes ?? 0)

        let segments: [BarSegment] = [
            BarSegment(id: "used", fraction: actualUsed / total, color: DesignColors.primaryText),
            BarSegment(id: "purgeable", fraction: purgeable / total, color: Color.secondary.opacity(0.65)),
            BarSegment(id: "free", fraction: free / total, color: Color.clear)
        ]

        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(L10n.tr("storage.apfs_volume", fallback: "APFS Volume")) {
                if let name = apfs?.volumeName {
                    Text(name)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(DesignColors.secondaryText)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    SegmentedFlatBar(segments: segments, height: 8)
                    HStack(spacing: 16) {
                        legendDot(color: DesignColors.primaryText, label: L10n.tr("storage.used", fallback: "Used"))
                        legendDot(color: Color.secondary.opacity(0.65), label: L10n.tr("storage.purgeable", fallback: "Purgeable"))
                        legendDot(color: DesignColors.separator.opacity(0.35), label: L10n.tr("storage.free", fallback: "Free"))
                        Spacer()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)

                Divider()

                VStack(spacing: 0) {
                    MetricRow(label: L10n.tr("storage.total_capacity", fallback: "Total Capacity"), value: apfs.map { ByteFormatter.formatDisk($0.totalBytes) } ?? "—")
                    Divider()
                    MetricRow(label: L10n.tr("storage.available_important", fallback: "Available (Important)"), value: apfs.map { ByteFormatter.formatDisk($0.importantAvailableBytes) } ?? "—")
                    Divider()
                    MetricRow(label: L10n.tr("storage.free_standard", fallback: "Free (Standard)"), value: apfs.map { ByteFormatter.formatDisk($0.availableBytes) } ?? "—")
                    Divider()
                    MetricRow(label: L10n.tr("storage.purgeable", fallback: "Purgeable"), value: apfs.map { ByteFormatter.formatDisk($0.purgeableBytes) } ?? "—")
                    Divider()
                    MetricRow(label: L10n.tr("storage.boot_disk", fallback: "Boot Disk"), value: bootDiskLabel(apfs), useMiddleTruncation: true)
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

    private var smartSection: some View {
        let smart = appState.storage?.smart
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(L10n.tr("storage.smart_health", fallback: "SMART Health")) {
                Text(sourceLabel(smart?.source ?? .unavailable))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(DesignColors.secondaryText)
            }

            if let s = smart, s.healthPercent != nil || s.dataWrittenTB != nil || s.powerOnHours != nil {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        MetricRow(
                            label: L10n.tr("storage.health", fallback: "Health"),
                            value: healthValueText(s),
                            tone: healthTone(s)
                        )
                        Rectangle().fill(DesignColors.separator).frame(width: 1)
                        MetricRow(
                            label: L10n.tr("storage.available_spare", fallback: "Available Spare"),
                            value: s.availableSparePercent.map { "\($0)%" } ?? "—"
                        )
                    }
                    Divider()
                    HStack(spacing: 0) {
                        MetricRow(
                            label: L10n.tr("storage.data_written", fallback: "Data Written"),
                            value: s.dataWrittenTB.map { String(format: "%.2f TB", $0) } ?? "—"
                        )
                        Rectangle().fill(DesignColors.separator).frame(width: 1)
                        MetricRow(
                            label: L10n.tr("storage.temperature", fallback: "Temperature"),
                            value: s.temperatureCelsius.map { String(format: "%.1f °C", $0) } ?? "—"
                        )
                    }
                    Divider()
                    HStack(spacing: 0) {
                        MetricRow(
                            label: L10n.tr("storage.power_on_hours", fallback: "Power-On Hours"),
                            value: s.powerOnHours.map { "\($0) h" } ?? "—"
                        )
                        Rectangle().fill(DesignColors.separator).frame(width: 1)
                        MetricRow(
                            label: L10n.tr("storage.media_errors", fallback: "Media Errors"),
                            value: s.mediaErrors.map { "\($0)" } ?? "—",
                            tone: (s.mediaErrors ?? 0) > 0 ? .critical : .good
                        )
                    }
                }
                .background(DesignColors.surfaceBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(DesignColors.separator, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    MetricRow(
                        label: L10n.tr("storage.os_smart_status", fallback: "OS SMART Status"),
                        value: smartStatusText(smart?.overallStatus ?? .unknown),
                        tone: smart?.overallStatus == .failing ? .critical : (smart?.overallStatus == .verified ? .good : .neutral)
                    )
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

    private var snapshotsSection: some View {
        let snaps = appState.storage?.snapshots ?? []
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(L10n.tr("storage.local_snapshots", fallback: "APFS Local Snapshots")) {
                Text(L10n.tr("status.read_only", fallback: "Read-only"))
                    .font(.system(size: 11))
                    .foregroundColor(DesignColors.tertiaryText)
            }

            VStack(spacing: 0) {
                if snaps.isEmpty {
                    MetricRow(label: L10n.tr("storage.no_snapshots", fallback: "No local snapshots found"), value: "0", tone: .neutral)
                } else {
                    ForEach(Array(snaps.enumerated()), id: \.element.id) { index, snap in
                        MetricRow(
                            label: snap.dateString ?? L10n.tr("storage.snapshot", fallback: "Snapshot"),
                            value: snap.name,
                            useMiddleTruncation: true
                        )
                        if index < snaps.count - 1 {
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

    private func bootCampSection(_ volumes: [BootCampVolume]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(L10n.tr("storage.boot_camp_partition", fallback: "Boot Camp Partition")) {
                Text(L10n.tr("status.read_only", fallback: "Read-only"))
                    .font(.system(size: 11))
                    .foregroundColor(DesignColors.tertiaryText)
            }
            VStack(spacing: 0) {
                ForEach(Array(volumes.enumerated()), id: \.element.id) { index, vol in
                    MetricRow(label: vol.volumeName, value: bootCampDetail(vol), tone: .neutral)
                    if index < volumes.count - 1 {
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

    private func bootCampDetail(_ vol: BootCampVolume) -> String {
        if let avail = vol.availableBytes {
            return L10n.fmt("storage.bootcamp_free_format", fallback: "%@ free / %@", ByteFormatter.formatDisk(avail), ByteFormatter.formatDisk(vol.sizeBytes))
        }
        return "\(ByteFormatter.formatDisk(vol.sizeBytes)) · \(vol.deviceIdentifier)"
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1)
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(DesignColors.secondaryText)
        }
    }

    private func bootDiskLabel(_ apfs: APFSStorageInfo?) -> String {
        guard let apfs = apfs else { return "—" }
        if let model = apfs.bootDiskMediaName, !model.isEmpty {
            return "/dev/\(apfs.bootDiskIdentifier) (\(model))"
        }
        return "/dev/\(apfs.bootDiskIdentifier)"
    }

    private func sourceLabel(_ source: SmartDataSource) -> String {
        switch source {
        case .nativeNVMe: return L10n.tr("source.native_nvme", fallback: "Native NVMe")
        case .smartctl: return L10n.tr("source.smartctl", fallback: "smartctl")
        case .diskutil: return L10n.tr("source.diskutil", fallback: "OS Diskutil")
        case .unavailable: return L10n.tr("source.unavailable", fallback: "Unavailable")
        }
    }

    private func smartStatusText(_ status: SmartOverallStatus) -> String {
        switch status {
        case .verified: return L10n.tr("status.verified", fallback: "Verified")
        case .failing: return L10n.tr("status.failing", fallback: "Failing")
        case .notSupported: return L10n.tr("status.not_supported", fallback: "Not Supported")
        case .unknown: return L10n.tr("status.unknown", fallback: "Unknown")
        }
    }

    private func healthValueText(_ s: SSDHealthReport) -> String {
        guard let h = s.healthPercent else {
            return smartStatusText(s.overallStatus)
        }
        let word: String
        if s.overallStatus == .failing || (s.mediaErrors ?? 0) > 0 || h < 80 {
            word = s.overallStatus == .failing
                ? L10n.tr("status.failing", fallback: "Failing")
                : L10n.tr("status.critical", fallback: "Critical")
        } else if h < 85 {
            word = L10n.tr("status.fair", fallback: "Fair")
        } else {
            word = L10n.tr("status.verified", fallback: "Verified")
        }
        return "\(h)% · \(word)"
    }

    private func healthTone(_ s: SSDHealthReport) -> StatusTone {
        if s.overallStatus == .failing || (s.mediaErrors ?? 0) > 0 || (s.healthPercent ?? 100) < 80 {
            return .critical
        }
        if (s.healthPercent ?? 100) < 85 {
            return .warning
        }
        return .good
    }
}
