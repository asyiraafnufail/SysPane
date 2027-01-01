import Foundation
import AppKit

public struct DiagnosticContext: Equatable, Sendable {
    public let appVersion: String
    public let buildNumber: String
    public let macOSVersion: String
    public let architecture: String
    public let hardwareModel: String
    public let pageSizeBytes: UInt64
    public let fdaStatus: FullDiskAccessStatus
    public let isTranslocated: Bool
    public let smartSource: SmartDataSource
    public let smartBridgeStatus: String?
    public let hasBattery: Bool

    public init(
        appVersion: String,
        buildNumber: String,
        macOSVersion: String,
        architecture: String,
        hardwareModel: String,
        pageSizeBytes: UInt64,
        fdaStatus: FullDiskAccessStatus,
        isTranslocated: Bool,
        smartSource: SmartDataSource,
        smartBridgeStatus: String?,
        hasBattery: Bool
    ) {
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.macOSVersion = macOSVersion
        self.architecture = architecture
        self.hardwareModel = hardwareModel
        self.pageSizeBytes = pageSizeBytes
        self.fdaStatus = fdaStatus
        self.isTranslocated = isTranslocated
        self.smartSource = smartSource
        self.smartBridgeStatus = smartBridgeStatus
        self.hasBattery = hasBattery
    }
}

public enum DiagnosticExporter {
    /// Formats a redacted plain-text diagnostic summary omitting usernames, serial numbers, UUIDs, and personal paths.
    public static func formatPlainText(_ ctx: DiagnosticContext) -> String {
        let lines: [String] = [
            "SysPane Diagnostic Summary",
            "App Version: \(ctx.appVersion) (\(ctx.buildNumber))",
            "macOS Version: \(ctx.macOSVersion)",
            "Architecture: \(ctx.architecture)",
            "Hardware Model: \(ctx.hardwareModel)",
            "Memory Page Size: \(ctx.pageSizeBytes) B",
            "Full Disk Access: \(ctx.fdaStatus.rawValue)",
            "App Translocation: \(ctx.isTranslocated ? "yes" : "no")",
            "SMART Source: \(ctx.smartSource.rawValue)",
            "SMART Native Bridge: \(ctx.smartBridgeStatus ?? "n/a")",
            "Internal Battery: \(ctx.hasBattery ? "present" : "none")"
        ]
        return lines.joined(separator: "\n")
    }

    public static func copyToPasteboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Formats a full redacted Markdown diagnostic report suitable for local archiving or GitHub issues.
    public static func formatMarkdownReport(
        context: DiagnosticContext,
        storage: StorageOverview?,
        battery: BatteryInfo?,
        metrics: SystemMetricsSnapshot?,
        sensors: ThermalSensorsInfo?,
        launchAgentCount: Int
    ) -> String {
        var lines: [String] = [
            "# SysPane Diagnostic Report",
            "",
            "## System",
            "- **App Version:** \(context.appVersion) (\(context.buildNumber))",
            "- **macOS Version:** \(context.macOSVersion)",
            "- **Architecture:** \(context.architecture)",
            "- **Hardware Model:** \(context.hardwareModel)",
            "- **Memory Page Size:** \(context.pageSizeBytes) B",
            "- **Full Disk Access:** \(context.fdaStatus.rawValue)",
            "- **App Translocation:** \(context.isTranslocated ? "yes" : "no")"
        ]

        if let m = metrics {
            lines.append("- **Thermal State:** \(m.thermal.rawValue)")
            lines.append("- **RAM Used:** \(ByteFormatter.formatMemoryGiB(m.memory.usedBytes)) / \(ByteFormatter.formatMemoryGiB(m.memory.totalBytes))")
            lines.append("- **Swap Used:** \(ByteFormatter.formatMemoryGiB(m.swap.usedBytes)) / \(ByteFormatter.formatMemoryGiB(m.swap.totalBytes))")
        }

        if let s = sensors, s.isSupported {
            if let cpu = s.cpuTemperatureCelsius {
                lines.append(String(format: "- **CPU Temperature:** %.1f C", cpu))
            }
            for fan in s.fans {
                lines.append("- **Fan #\(fan.index):** \(fan.rpm) RPM")
            }
        }

        lines.append("")
        lines.append("## Storage & SSD")
        if let st = storage {
            lines.append("- **Boot Disk:** /dev/\(st.apfs.bootDiskIdentifier)")
            lines.append("- **Total Capacity:** \(ByteFormatter.formatDisk(st.apfs.totalBytes))")
            lines.append("- **Available (Important):** \(ByteFormatter.formatDisk(st.apfs.importantAvailableBytes))")
            lines.append("- **Purgeable:** \(ByteFormatter.formatDisk(st.apfs.purgeableBytes))")
            lines.append("- **SMART Source:** \(st.smart.source.rawValue)")
            lines.append("- **SMART Status:** \(st.smart.overallStatus.rawValue)")
            if let h = st.smart.healthPercent {
                lines.append("- **SSD Health:** \(h)%")
            }
            if let tb = st.smart.dataWrittenTB {
                lines.append(String(format: "- **Data Written:** %.2f TB", tb))
            }
            if let me = st.smart.mediaErrors {
                lines.append("- **Media Errors:** \(me)")
            }
            lines.append("- **APFS Local Snapshots:** \(st.snapshots.count)")
        } else {
            lines.append("- Unavailable")
        }

        lines.append("")
        lines.append("## Battery")
        if let b = battery {
            if let h = b.healthPercent {
                lines.append(String(format: "- **Health:** %.1f%%", h))
            }
            lines.append("- **Cycle Count:** \(b.cycleCount)")
            lines.append("- **State:** \(b.chargingState.rawValue)")
            lines.append("- **Max / Design Capacity:** \(b.maxCapacityMah) / \(b.designCapacityMah) mAh")
            lines.append("- **Voltage / Amperage:** \(b.voltageMV) mV / \(b.amperageMA) mA")
            if let t = b.temperatureCelsius {
                lines.append(String(format: "- **Temperature:** %.2f C", t))
            }
        } else {
            lines.append("- No internal battery detected")
        }

        lines.append("")
        lines.append("## Startup")
        lines.append("- **LaunchAgents & Daemons (read-only count):** \(launchAgentCount)")
        lines.append("")
        lines.append("_Generated locally by SysPane. Usernames, serial numbers, UUIDs, and personal paths are omitted._")
        return lines.joined(separator: "\n") + "\n"
    }
}
