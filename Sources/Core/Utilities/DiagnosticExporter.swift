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
}
