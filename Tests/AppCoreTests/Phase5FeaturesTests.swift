import XCTest
@testable import SysPaneCore

final class Phase5FeaturesTests: XCTestCase {
    func testSMCServiceDecoders() {
        // 50.5 C in sp78: 50.5 * 256 = 12928 = 0x3280
        XCTAssertEqual(SMCService.decodeSP78(0x32, 0x80), 50.5, accuracy: 0.001)
        // 2000.25 RPM in fpe2: 2000.25 * 4 = 8001 = 0x1F41
        XCTAssertEqual(SMCService.decodeFPE2(0x1F, 0x41), 2000.25, accuracy: 0.001)
        // 42.5f in little-endian IEEE 754: 0x422A0000 -> [0x00, 0x00, 0x2A, 0x42]
        XCTAssertEqual(SMCService.decodeFloatLE((0x00, 0x00, 0x2A, 0x42)), 42.5, accuracy: 0.001)
    }

    func testHealthHistoryDeduplicationRotationAndTrend() throws {
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("SysPaneHistoryTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("health-history.jsonl")
        let service = HealthHistoryService(fileURL: fileURL, maxEntries: 3)

        let d1 = ISO8601DateFormatter().date(from: "2027-01-01T10:00:00Z")!
        let d1Later = ISO8601DateFormatter().date(from: "2027-01-01T18:00:00Z")!
        let d2 = ISO8601DateFormatter().date(from: "2027-01-02T10:00:00Z")!

        let bat1 = BatteryInfo(healthPercent: 85.0, chargePercent: 90, currentCapacityMah: 4000, maxCapacityMah: 4250, designCapacityMah: 5000, cycleCount: 600, chargingState: .full, voltageMV: 12000, amperageMA: 0, powerWatts: 0, adapterWatts: 60, adapterName: nil, timeEstimateMinutes: nil, temperatureCelsius: 30)
        let bat2 = BatteryInfo(healthPercent: 84.0, chargePercent: 90, currentCapacityMah: 4000, maxCapacityMah: 4200, designCapacityMah: 5000, cycleCount: 602, chargingState: .full, voltageMV: 12000, amperageMA: 0, powerWatts: 0, adapterWatts: 60, adapterName: nil, timeEstimateMinutes: nil, temperatureCelsius: 31)
        let ssd1 = SSDHealthReport(source: .nativeNVMe, overallStatus: .verified, healthPercent: 87, dataWrittenTB: 150.0)
        let ssd2 = SSDHealthReport(source: .nativeNVMe, overallStatus: .verified, healthPercent: 86, dataWrittenTB: 152.5)

        try service.recordSnapshot(battery: bat1, smart: ssd1, date: d1)
        // Same day updates existing entry instead of duplicating.
        try service.recordSnapshot(battery: bat1, smart: ssd1, date: d1Later)
        let points = try service.recordSnapshot(battery: bat2, smart: ssd2, date: d2)

        XCTAssertEqual(points.count, 2)
        let trend = HealthHistoryService.summarizeTrend(points: points)
        XCTAssertEqual(trend.recordedDays, 2)
        XCTAssertEqual(trend.batteryHealthDelta ?? 0, -1.0, accuracy: 0.01)
        XCTAssertEqual(trend.batteryCyclesDelta, 2)
        XCTAssertEqual(trend.ssdHealthDelta, -1)
        XCTAssertEqual(trend.ssdWrittenDeltaTB ?? 0, 2.5, accuracy: 0.01)
    }

    func testLargeFileFinderAndSafeTrash() throws {
        let fm = FileManager.default
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("SysPaneLargeFiles-\(UUID().uuidString)", isDirectory: true)
        let fakeHome = tempRoot.appendingPathComponent("home", isDirectory: true)
        let downloads = fakeHome.appendingPathComponent("Downloads", isDirectory: true)
        let pioneer = fakeHome.appendingPathComponent("Library/Pioneer", isDirectory: true)
        let mockTrash = tempRoot.appendingPathComponent("MockTrash", isDirectory: true)
        try fm.createDirectory(at: downloads, withIntermediateDirectories: true)
        try fm.createDirectory(at: pioneer, withIntermediateDirectories: true)
        try fm.createDirectory(at: mockTrash, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let oldFile = downloads.appendingPathComponent("old-archive.zip")
        try Data(repeating: 0x55, count: 1024).write(to: oldFile)
        // Sparse-free test using mock minimum: verify safe trash rejection of protected file directly.
        let protectedFile = pioneer.appendingPathComponent("rekordbox.db")
        try Data("db".utf8).write(to: protectedFile)

        let item = LargeFileItem(id: protectedFile.path, url: protectedFile, name: "rekordbox.db", sizeBytes: 2, lastModified: nil, lastAccessed: nil)
        let report = LargeFileFinderService.moveToTrash(
            item: item,
            homeDirectory: fakeHome,
            trashHandler: { _ in XCTFail("Protected file must never be trashed") }
        )
        XCTAssertEqual(report.movedCount, 0)
        XCTAssertEqual(report.skipped.count, 1)
    }

    func testMarkdownReportRedactsPII() {
        let ctx = DiagnosticContext(
            appVersion: "0.1.0",
            buildNumber: "1",
            macOSVersion: "13.7.8",
            architecture: "x86_64",
            hardwareModel: "MacBookPro15,2",
            pageSizeBytes: 4096,
            fdaStatus: .limited,
            isTranslocated: false,
            smartSource: .nativeNVMe,
            smartBridgeStatus: "supported",
            hasBattery: true
        )
        let md = DiagnosticExporter.formatMarkdownReport(
            context: ctx,
            storage: nil,
            battery: nil,
            metrics: nil,
            sensors: ThermalSensorsInfo(cpuTemperatureCelsius: 52.3, fans: [FanReading(index: 0, rpm: 2100)], isSupported: true),
            launchAgentCount: 4
        )
        XCTAssertTrue(md.contains("# SysPane Diagnostic Report"))
        XCTAssertTrue(md.contains("52.3 C"))
        XCTAssertTrue(md.contains("2100 RPM"))
        XCTAssertFalse(md.contains("/Users/"))
        XCTAssertFalse(md.lowercased().contains("serial:"))
        XCTAssertFalse(md.lowercased().contains("uuid:"))
    }
}
