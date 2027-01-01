import XCTest
import Darwin
@testable import SysPaneCore

final class Phase4UtilitiesTests: XCTestCase {
    func testUpdateCheckVersionComparison() {
        XCTAssertTrue(UpdateCheckService.isNewer(remoteTag: "v0.2.0", currentVersion: "0.1.0"))
        XCTAssertTrue(UpdateCheckService.isNewer(remoteTag: "v1.0.0", currentVersion: "0.9.9"))
        XCTAssertFalse(UpdateCheckService.isNewer(remoteTag: "v0.1.0", currentVersion: "0.1.0"))
        XCTAssertFalse(UpdateCheckService.isNewer(remoteTag: "v0.0.9", currentVersion: "0.1.0"))
    }

    func testUpdateCheckParsesReleaseJSON() {
        let json = """
        {
          "tag_name": "v1.0.0",
          "html_url": "https://github.com/asyiraafnufail/SysPane/releases/tag/v1.0.0",
          "published_at": "2027-01-01T12:00:00Z"
        }
        """.data(using: .utf8)!
        let info = UpdateCheckService.parseLatestRelease(json)
        XCTAssertEqual(info?.tagName, "v1.0.0")
        XCTAssertEqual(info?.htmlURL.absoluteString, "https://github.com/asyiraafnufail/SysPane/releases/tag/v1.0.0")
    }

    func testDiagnosticExporterOmitsPersonalIdentifiers() {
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
        let text = DiagnosticExporter.formatPlainText(ctx)
        XCTAssertTrue(text.contains("App Version: 0.1.0 (1)"))
        XCTAssertTrue(text.contains("Hardware Model: MacBookPro15,2"))
        XCTAssertTrue(text.contains("SMART Source: nativeNVMe"))
        XCTAssertFalse(text.contains("/Users/"))
        XCTAssertFalse(text.lowercased().contains("serial"))
        XCTAssertFalse(text.lowercased().contains("uuid"))
    }

    func testPermissionsCheckerMockReadableAndUnreadable() throws {
        let fm = FileManager.default
        let tempHome = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("SysPaneFDATest-\(UUID().uuidString)", isDirectory: true)
        let safariDir = tempHome.appendingPathComponent("Library/Safari", isDirectory: true)
        try fm.createDirectory(at: safariDir, withIntermediateDirectories: true)
        defer {
            chmod(safariDir.path, 0o700)
            try? fm.removeItem(at: tempHome)
        }

        XCTAssertEqual(PermissionsChecker.checkFullDiskAccess(homeDirectory: tempHome, fileManager: fm), .active)

        if geteuid() != 0 {
            chmod(safariDir.path, 0o000)
            XCTAssertEqual(PermissionsChecker.checkFullDiskAccess(homeDirectory: tempHome, fileManager: fm), .limited)
        }
    }

    func testScanCancellationReturnsCleanly() async {
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("SysPaneCancelTest-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let entry = CacheEntry(id: "cancel:1", name: "Temp", path: tempDir, tier: .tier1Safe, status: .ready)
        let task = Task {
            await CacheCleanerService.scan(entries: [entry])
        }
        task.cancel()
        let result = await task.value
        XCTAssertEqual(result.count, 1)
    }
}
